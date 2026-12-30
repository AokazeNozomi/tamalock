#include "platform_bridge/linux_bundle_transfer.h"

#include <dirent.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

#include <cerrno>
#include <cstring>

#include "platform_bridge/linux_path_guard.h"

namespace tamalock {

std::string LinuxBundleTransfer::ValidateAuthorizedBundleSource(
    const std::string& raw_source,
    const std::vector<std::string>& authorized_roots) {
  if (raw_source.empty() || authorized_roots.empty()) {
    return "";
  }
  struct stat src_st {};
  if (lstat(raw_source.c_str(), &src_st) != 0 || S_ISLNK(src_st.st_mode) ||
      !S_ISDIR(src_st.st_mode)) {
    return "";
  }
  const std::string canon_src = LinuxPathGuard::CanonicalPath(raw_source);
  if (canon_src.empty()) {
    return "";
  }
  if (!LinuxPathGuard::EndsWithTamalockCaseInsensitive(
          LinuxPathGuard::BasenameOf(canon_src))) {
    return "";
  }
  const std::string canon_parent = LinuxPathGuard::ParentDirOf(canon_src);
  if (canon_parent.empty()) {
    return "";
  }
  bool authorized = false;
  for (const std::string& root : authorized_roots) {
    if (root.empty()) continue;
    struct stat root_st {};
    if (lstat(root.c_str(), &root_st) != 0 || S_ISLNK(root_st.st_mode) ||
        !S_ISDIR(root_st.st_mode)) {
      continue;
    }
    const std::string canon_root = LinuxPathGuard::CanonicalPath(root);
    if (!canon_root.empty() && canon_parent == canon_root) {
      authorized = true;
      break;
    }
  }
  if (!authorized) {
    return "";
  }
  const std::string manifest_path =
      (canon_src == "/" ? "/" : (canon_src + "/")) + "manifest.tml";
  struct stat man_st {};
  if (lstat(manifest_path.c_str(), &man_st) != 0 || S_ISLNK(man_st.st_mode) ||
      !S_ISREG(man_st.st_mode) || man_st.st_size < 0 ||
      static_cast<uint64_t>(man_st.st_size) > kMaxManifestBytes) {
    return "";
  }
  return canon_src;
}

bool LinuxBundleTransfer::CopyBundleAllowlisted(const std::string& src_dir,
                                                const std::string& dst_dir) {
  const int src_fd =
      open(src_dir.c_str(), O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
  if (src_fd < 0) return false;

  const int dst_fd =
      open(dst_dir.c_str(), O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
  if (dst_fd < 0) {
    close(src_fd);
    return false;
  }

  bool ok = LinuxPathGuard::CopyRegularFileAtBoundedNoFollow(
      src_fd, "manifest.tml", dst_fd, /*has_max_bytes=*/true,
      kMaxManifestBytes);

  static constexpr const char* kAllowedSubdirs[] = {"items", "thumbs", "subs",
                                                    "meta"};
  for (const char* sub_name : kAllowedSubdirs) {
    if (!ok) break;
    struct stat sub_st {};
    if (fstatat(src_fd, sub_name, &sub_st, AT_SYMLINK_NOFOLLOW) != 0) {
      if (errno == ENOENT) {
        continue;
      }
      ok = false;
      break;
    }
    if (S_ISLNK(sub_st.st_mode) || !S_ISDIR(sub_st.st_mode)) {
      ok = false;
      break;
    }
    const int sub_src_fd = openat(
        src_fd, sub_name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (sub_src_fd < 0) {
      ok = false;
      break;
    }
    if (mkdirat(dst_fd, sub_name, 0700) != 0) {
      close(sub_src_fd);
      ok = false;
      break;
    }
    const int sub_dst_fd = openat(
        dst_fd, sub_name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (sub_dst_fd < 0) {
      close(sub_src_fd);
      ok = false;
      break;
    }
    DIR* dir = fdopendir(sub_src_fd);
    if (dir == nullptr) {
      close(sub_src_fd);
      close(sub_dst_fd);
      ok = false;
      break;
    }
    const int dfd = dirfd(dir);
    while (struct dirent* ent = readdir(dir)) {
      if (std::strcmp(ent->d_name, ".") == 0 ||
          std::strcmp(ent->d_name, "..") == 0) {
        continue;
      }
      struct stat child_st {};
      if (fstatat(dfd, ent->d_name, &child_st, AT_SYMLINK_NOFOLLOW) != 0) {
        ok = false;
        break;
      }
      if (S_ISLNK(child_st.st_mode) || !S_ISREG(child_st.st_mode)) {
        continue;
      }
      if (!LinuxPathGuard::CopyRegularFileAtBoundedNoFollow(
              dfd, ent->d_name, sub_dst_fd, /*has_max_bytes=*/false, 0ULL)) {
        ok = false;
        break;
      }
    }
    closedir(dir);  // Closes sub_src_fd.
    close(sub_dst_fd);
  }

  close(dst_fd);
  close(src_fd);
  return ok;
}

bool LinuxBundleTransfer::ExportBundleToDestination(
    const std::string& source_path,
    const std::string& suggested_name,
    const std::vector<std::string>& authorized_roots,
    const std::string& dest_folder) {
  const std::string canon_src =
      ValidateAuthorizedBundleSource(source_path, authorized_roots);
  struct stat src_st {};
  if (canon_src.empty() || lstat(canon_src.c_str(), &src_st) != 0 ||
      S_ISLNK(src_st.st_mode) || !S_ISDIR(src_st.st_mode)) {
    return false;
  }

  std::string safe_name =
      LinuxPathGuard::SanitizeExportName(suggested_name, "Tamalock");
  if (!LinuxPathGuard::EndsWithTamalockCaseInsensitive(safe_name)) {
    safe_name += ".tamalock";
  }

  const std::string canon_dest_parent =
      LinuxPathGuard::CanonicalPath(dest_folder);
  if (canon_dest_parent.empty()) {
    return false;
  }

  const std::string dest_prefix =
      (canon_dest_parent == "/") ? "/" : (canon_dest_parent + "/");
  const std::string target_dir = dest_prefix + safe_name;

  // Guard against copying a bundle into itself OR onto its own live location
  // (same canonical path or same underlying (st_dev, st_ino)).
  const bool self_nested =
      (canon_dest_parent == canon_src) ||
      (canon_dest_parent.size() > canon_src.size() &&
       canon_dest_parent.compare(0, canon_src.size(), canon_src) == 0 &&
       canon_dest_parent[canon_src.size()] == '/');
  const bool same_path = (target_dir == canon_src);
  if (self_nested || same_path) {
    return false;
  }

  struct stat existing_st {};
  if (lstat(target_dir.c_str(), &existing_st) == 0) {
    if (S_ISLNK(existing_st.st_mode) ||
        (existing_st.st_dev == src_st.st_dev &&
         existing_st.st_ino == src_st.st_ino)) {
      return false;
    }
  }

  // Stage full copy into a unique sibling directory first so an existing
  // target (or failed copy) can never cause data loss.
  std::string staging_dir;
  if (!LinuxPathGuard::CreateUniqueSiblingStagingDir(canon_dest_parent,
                                                     safe_name, &staging_dir)) {
    return false;
  }
  if (!CopyBundleAllowlisted(canon_src, staging_dir)) {
    LinuxPathGuard::RecursiveDeleteNoFollow(staging_dir);
    return false;
  }
  return LinuxPathGuard::AtomicReplaceDirectory(
      staging_dir, target_dir, canon_dest_parent, safe_name, src_st.st_dev,
      src_st.st_ino);
}

}  // namespace tamalock
