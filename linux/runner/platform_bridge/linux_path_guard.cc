#include "platform_bridge/linux_path_guard.h"

#include <dirent.h>
#include <fcntl.h>
#include <glib.h>
#include <limits.h>
#include <sys/stat.h>
#include <unistd.h>

#include <algorithm>
#include <cctype>
#include <cerrno>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

#include "platform_bridge/linux_secret_store.h"

namespace tamalock {

namespace {

constexpr size_t kMaxExportUtf8Bytes = 180;
constexpr size_t kMaxSanitizedExtLen = 16;

void RecursiveDeleteAtNoFollow(int dir_fd, int depth) {
  if (dir_fd < 0) return;
  if (depth > 32) {
    close(dir_fd);
    return;
  }

  DIR* dir = fdopendir(dir_fd);
  if (dir == nullptr) {
    close(dir_fd);
    return;
  }

  const int dfd = dirfd(dir);
  while (struct dirent* ent = readdir(dir)) {
    if (std::strcmp(ent->d_name, ".") == 0 ||
        std::strcmp(ent->d_name, "..") == 0) {
      continue;
    }
    struct stat st {};
    if (fstatat(dfd, ent->d_name, &st, AT_SYMLINK_NOFOLLOW) != 0) {
      continue;
    }
    if (S_ISDIR(st.st_mode)) {
      const int child_fd = openat(
          dfd, ent->d_name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
      if (child_fd >= 0) {
        RecursiveDeleteAtNoFollow(child_fd, depth + 1);
      }
      unlinkat(dfd, ent->d_name, AT_REMOVEDIR);
    } else {
      unlinkat(dfd, ent->d_name, 0);
    }
  }
  closedir(dir);  // Closes dir_fd.
}

std::string CreatePrivateTempStagingDir(const char* prefix) {
  if (prefix == nullptr || prefix[0] == '\0') return "";
  const char* tmp_dir = g_get_tmp_dir();
  if (tmp_dir == nullptr || tmp_dir[0] == '\0') return "";
  std::string root(tmp_dir);
  if (!root.empty() && root.back() != '/') root.push_back('/');

  for (int attempt = 0; attempt < 8; ++attempt) {
    const std::string token = LinuxPathGuard::RandomHexToken(16);
    if (token.empty()) return "";
    const std::string candidate = root + prefix + token;
    if (mkdir(candidate.c_str(), 0700) == 0) {
      struct stat st {};
      if (lstat(candidate.c_str(), &st) == 0 && !S_ISLNK(st.st_mode) &&
          S_ISDIR(st.st_mode) && st.st_uid == geteuid()) {
        chmod(candidate.c_str(), 0700);
        return candidate;
      }
      rmdir(candidate.c_str());
      return "";
    }
    if (errno != EEXIST) return "";
  }
  return "";
}

std::string ValidateCleanupDirWithPrefix(const std::string& raw_path,
                                         const char* prefix,
                                         bool allow_sys_tmp) {
  if (raw_path.empty() || prefix == nullptr || prefix[0] == '\0') return "";
  struct stat st {};
  if (lstat(raw_path.c_str(), &st) != 0 || S_ISLNK(st.st_mode) ||
      !S_ISDIR(st.st_mode) || st.st_uid != geteuid()) {
    return "";
  }
  const std::string base = LinuxPathGuard::BasenameOf(raw_path);
  if (!LinuxPathGuard::HasPrefix(base, prefix)) {
    return "";
  }
  const std::string canonical = LinuxPathGuard::CanonicalPath(raw_path);
  if (canonical.empty()) return "";
  const std::string parent = LinuxPathGuard::ParentDirOf(canonical);

  const char* tmp_dir = g_get_tmp_dir();
  const std::string tmp_glib =
      (tmp_dir != nullptr && tmp_dir[0] != '\0')
          ? LinuxPathGuard::CanonicalPath(tmp_dir)
          : std::string();
  if (!tmp_glib.empty() && parent == tmp_glib) {
    return canonical;
  }
  if (allow_sys_tmp) {
    const std::string tmp_sys = LinuxPathGuard::CanonicalPath("/tmp");
    if (!tmp_sys.empty() && parent == tmp_sys) {
      return canonical;
    }
  }
  return "";
}

std::string TruncateUtf8Safe(const std::string& s, size_t max_bytes) {
  if (s.size() <= max_bytes) return s;
  size_t len = max_bytes;
  while (len > 0 && (static_cast<unsigned char>(s[len]) & 0xC0U) == 0x80U) {
    --len;
  }
  return s.substr(0, len);
}

void TrimTrailingDotsAndSpacesUtf8(std::string* s) {
  while (!s->empty() && (s->back() == '.' || s->back() == ' ')) {
    s->pop_back();
  }
}

}  // namespace

std::string LinuxPathGuard::ToLowerAscii(std::string s) {
  std::transform(s.begin(), s.end(), s.begin(), [](unsigned char c) {
    return static_cast<char>(std::tolower(c));
  });
  return s;
}

bool LinuxPathGuard::HasPrefix(const std::string& s, const char* prefix) {
  const size_t len = std::strlen(prefix);
  return s.size() >= len && s.compare(0, len, prefix) == 0;
}

bool LinuxPathGuard::EndsWithTamalockCaseInsensitive(const std::string& s) {
  constexpr const char* kSuffix = ".tamalock";
  const size_t kLen = std::strlen(kSuffix);
  if (s.size() < kLen) return false;
  return ToLowerAscii(s.substr(s.size() - kLen)) == kSuffix;
}

std::string LinuxPathGuard::CanonicalPath(const std::string& path) {
  char resolved[PATH_MAX];
  if (realpath(path.c_str(), resolved) == nullptr) {
    return "";
  }
  return std::string(resolved);
}

std::string LinuxPathGuard::ParentDirOf(const std::string& path) {
  std::string trimmed = path;
  while (trimmed.size() > 1 && trimmed.back() == '/') {
    trimmed.pop_back();
  }
  const size_t pos = trimmed.find_last_of('/');
  if (pos == std::string::npos) return "";
  if (pos == 0) return "/";
  return trimmed.substr(0, pos);
}

std::string LinuxPathGuard::BasenameOf(const std::string& path) {
  std::string trimmed = path;
  while (trimmed.size() > 1 && trimmed.back() == '/') {
    trimmed.pop_back();
  }
  const size_t pos = trimmed.find_last_of('/');
  if (pos == std::string::npos) return trimmed;
  return trimmed.substr(pos + 1);
}

std::string LinuxPathGuard::RandomHexToken(size_t num_bytes) {
  std::vector<uint8_t> raw(num_bytes, 0);
  if (!FillSecureRandom(raw.data(), raw.size())) {
    return "";
  }
  static constexpr char kHex[] = "0123456789abcdef";
  std::string out;
  out.reserve(num_bytes * 2);
  for (uint8_t b : raw) {
    out.push_back(kHex[(b >> 4) & 0x0fU]);
    out.push_back(kHex[b & 0x0fU]);
  }
  return out;
}

bool LinuxPathGuard::IsDirectChildNonSymlink(const std::string& parent_dir,
                                             const std::string& child_path) {
  if (parent_dir.empty() || child_path.empty()) return false;
  struct stat parent_st {};
  struct stat child_st {};
  if (lstat(parent_dir.c_str(), &parent_st) != 0 ||
      lstat(child_path.c_str(), &child_st) != 0 ||
      S_ISLNK(parent_st.st_mode) || S_ISLNK(child_st.st_mode) ||
      !S_ISDIR(parent_st.st_mode) || child_st.st_uid != geteuid()) {
    return false;
  }
  std::string norm_parent = parent_dir;
  while (norm_parent.size() > 1 && norm_parent.back() == '/') {
    norm_parent.pop_back();
  }
  if (child_path.size() <= norm_parent.size() + 1) return false;
  if (child_path.compare(0, norm_parent.size(), norm_parent) != 0 ||
      child_path[norm_parent.size()] != '/') {
    return false;
  }
  const std::string leaf = child_path.substr(norm_parent.size() + 1);
  return !leaf.empty() && leaf.find('/') == std::string::npos && leaf != "." &&
         leaf != "..";
}

std::string LinuxPathGuard::SanitizeExtension(const std::string& raw_ext) {
  std::string clean;
  size_t start = 0;
  if (!raw_ext.empty() && raw_ext[0] == '.') {
    start = 1;
  }
  clean.reserve(std::min(raw_ext.size() - start, kMaxSanitizedExtLen));
  for (size_t i = start; i < raw_ext.size() && clean.size() < kMaxSanitizedExtLen;
       ++i) {
    const unsigned char c = static_cast<unsigned char>(raw_ext[i]);
    if (c >= 'A' && c <= 'Z') {
      clean.push_back(static_cast<char>(c - 'A' + 'a'));
    } else if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9')) {
      clean.push_back(static_cast<char>(c));
    } else {
      return "";
    }
  }
  return clean;
}

std::string LinuxPathGuard::CreateOpaqueStagingFilePath(
    const std::string& staging_dir,
    const std::string& raw_ext) {
  if (staging_dir.empty()) return "";
  struct stat st {};
  if (lstat(staging_dir.c_str(), &st) != 0 || S_ISLNK(st.st_mode) ||
      !S_ISDIR(st.st_mode) || st.st_uid != geteuid()) {
    return "";
  }
  const std::string token = RandomHexToken(16);
  if (token.empty()) return "";
  std::string prefix = staging_dir;
  if (prefix.back() != '/') prefix.push_back('/');
  const std::string ext = SanitizeExtension(raw_ext);
  if (ext.empty()) {
    return prefix + token;
  }
  return prefix + token + "." + ext;
}

std::string LinuxPathGuard::CreatePrivateDragStagingDir() {
  return CreatePrivateTempStagingDir("tamalock_drag_");
}

std::string LinuxPathGuard::CreatePrivateImportStagingDir() {
  return CreatePrivateTempStagingDir("tamalock_stage_");
}

bool LinuxPathGuard::CreateUniqueSiblingStagingDir(
    const std::string& parent_dir,
    const std::string& safe_name,
    std::string* staging_dir_out) {
  if (staging_dir_out == nullptr) return false;
  const std::string prefix = (parent_dir == "/") ? "/" : (parent_dir + "/");
  for (int attempt = 0; attempt < 8; ++attempt) {
    const std::string token = RandomHexToken(8);
    if (token.empty()) return false;
    const std::string candidate = prefix + "." + safe_name + ".tmp." + token;
    if (mkdir(candidate.c_str(), 0700) == 0) {
      *staging_dir_out = candidate;
      return true;
    }
    if (errno != EEXIST) {
      return false;
    }
  }
  return false;
}

std::string LinuxPathGuard::ValidateShareCleanupDir(
    const std::string& raw_path) {
  return ValidateCleanupDirWithPrefix(raw_path, "tamalock_share_",
                                      /*allow_sys_tmp=*/true);
}

std::string LinuxPathGuard::ValidateDragCleanupDir(
    const std::string& raw_path) {
  return ValidateCleanupDirWithPrefix(raw_path, "tamalock_drag_",
                                      /*allow_sys_tmp=*/false);
}

void LinuxPathGuard::CleanupDragTempDir(const std::string& dir_path) {
  const std::string validated = ValidateDragCleanupDir(dir_path);
  if (!validated.empty()) {
    RecursiveDeleteNoFollow(validated);
  }
}

void LinuxPathGuard::PurgeTempStaging(bool include_drag_dirs) {
  static constexpr const char* kPrefixes[] = {
      "tamalock_stage_", "tamalock_share_", "tamalock_export_",
      "tamalock_bundle_", "tamalock_comic_", "tamalock_transfer_",
  };

  const char* tmp_dir = g_get_tmp_dir();
  if (tmp_dir == nullptr || tmp_dir[0] == '\0') return;

  const int dir_fd = open(tmp_dir, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
  if (dir_fd < 0) return;

  DIR* dir = fdopendir(dir_fd);
  if (dir == nullptr) {
    close(dir_fd);
    return;
  }

  const uid_t my_uid = geteuid();
  const int dfd = dirfd(dir);
  while (struct dirent* ent = readdir(dir)) {
    const std::string name(ent->d_name);
    bool match = false;
    for (const char* prefix : kPrefixes) {
      if (HasPrefix(name, prefix)) {
        match = true;
        break;
      }
    }
    if (!match && include_drag_dirs && HasPrefix(name, "tamalock_drag_")) {
      match = true;
    }
    if (!match) continue;

    // Security invariant: only delete entries owned by our effective UID.
    struct stat st {};
    if (fstatat(dfd, ent->d_name, &st, AT_SYMLINK_NOFOLLOW) != 0) {
      continue;
    }
    if (st.st_uid != my_uid) {
      continue;
    }

    std::string full = tmp_dir;
    if (!full.empty() && full.back() != '/') full.push_back('/');
    full += name;
    RecursiveDeleteNoFollow(full);
  }
  closedir(dir);  // Closes dir_fd.
}

void LinuxPathGuard::RecursiveDeleteNoFollow(const std::string& path) {
  if (path.empty() || path == "/") return;
  struct stat st {};
  if (lstat(path.c_str(), &st) != 0) return;

  if (S_ISLNK(st.st_mode) || !S_ISDIR(st.st_mode)) {
    unlink(path.c_str());
    return;
  }

  const int fd =
      open(path.c_str(), O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
  if (fd >= 0) {
    RecursiveDeleteAtNoFollow(fd, 0);
  }
  rmdir(path.c_str());
}

bool LinuxPathGuard::WriteFileStrictNewNoFollow(const std::string& path,
                                                const uint8_t* data,
                                                size_t len) {
  if (path.empty() || data == nullptr || len == 0) {
    return false;
  }
  const int fd = open(path.c_str(),
                      O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC,
                      0600);
  if (fd < 0) {
    return false;
  }
  size_t written_total = 0;
  bool ok = true;
  while (written_total < len) {
    const ssize_t n = write(fd, data + written_total, len - written_total);
    if (n < 0) {
      if (errno == EINTR) continue;
      ok = false;
      break;
    }
    if (n == 0) {
      ok = false;
      break;
    }
    written_total += static_cast<size_t>(n);
  }
  if (close(fd) != 0) {
    ok = false;
  }
  if (!ok) {
    unlink(path.c_str());
  }
  return ok;
}

bool LinuxPathGuard::WriteAllBytesToPath(const std::string& dest_path,
                                         const uint8_t* data,
                                         size_t size) {
  const int fd = open(dest_path.c_str(),
                      O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW | O_CLOEXEC,
                      0600);
  if (fd < 0) return false;

  size_t offset = 0;
  while (offset < size) {
    const ssize_t n = write(fd, data + offset, size - offset);
    if (n > 0) {
      offset += static_cast<size_t>(n);
    } else if (n < 0 && errno == EINTR) {
      continue;
    } else {
      close(fd);
      return false;
    }
  }
  fsync(fd);
  return close(fd) == 0;
}

bool LinuxPathGuard::CopyFdToFdBounded(int in_fd,
                                       int out_fd,
                                       bool has_max_bytes,
                                       uint64_t max_bytes) {
  uint8_t buf[65536];
  uint64_t total = 0;
  bool ok = true;
  for (;;) {
    const ssize_t r = read(in_fd, buf, sizeof(buf));
    if (r == 0) break;
    if (r < 0) {
      if (errno == EINTR) continue;
      ok = false;
      break;
    }
    total += static_cast<uint64_t>(r);
    if (has_max_bytes && total > max_bytes) {
      ok = false;
      break;
    }
    size_t written = 0;
    const size_t to_write = static_cast<size_t>(r);
    while (written < to_write) {
      const ssize_t w = write(out_fd, buf + written, to_write - written);
      if (w > 0) {
        written += static_cast<size_t>(w);
      } else if (w < 0 && errno == EINTR) {
        continue;
      } else {
        ok = false;
        break;
      }
    }
    if (!ok) break;
  }

  SecureZeroize(buf, sizeof(buf));
  if (ok) {
    fsync(out_fd);
  }
  return ok;
}

bool LinuxPathGuard::CopyRegularFileNoFollow(const std::string& src_path,
                                             const std::string& dst_path) {
  const int in_fd = open(src_path.c_str(), O_RDONLY | O_NOFOLLOW | O_CLOEXEC);
  if (in_fd < 0) return false;

  struct stat st {};
  if (fstat(in_fd, &st) != 0 || !S_ISREG(st.st_mode)) {
    close(in_fd);
    return false;
  }

  const int out_fd = open(dst_path.c_str(),
                          O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW | O_CLOEXEC,
                          0600);
  if (out_fd < 0) {
    close(in_fd);
    return false;
  }

  const bool copy_ok =
      CopyFdToFdBounded(in_fd, out_fd, /*has_max_bytes=*/false, 0ULL);
  const bool close_ok = (close(out_fd) == 0);
  close(in_fd);
  if (!copy_ok || !close_ok) {
    unlink(dst_path.c_str());
    return false;
  }
  return true;
}

bool LinuxPathGuard::CopyRegularFileAtBoundedNoFollow(int src_dir_fd,
                                                      const char* name,
                                                      int dst_dir_fd,
                                                      bool has_max_bytes,
                                                      uint64_t max_bytes) {
  const int in_fd = openat(src_dir_fd, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC);
  if (in_fd < 0) return false;

  struct stat st {};
  if (fstat(in_fd, &st) != 0 || !S_ISREG(st.st_mode) || st.st_size < 0 ||
      (has_max_bytes && static_cast<uint64_t>(st.st_size) > max_bytes)) {
    close(in_fd);
    return false;
  }

  const int out_fd = openat(
      dst_dir_fd, name,
      O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
  if (out_fd < 0) {
    close(in_fd);
    return false;
  }

  const bool copy_ok =
      CopyFdToFdBounded(in_fd, out_fd, has_max_bytes, max_bytes);
  const bool close_ok = (close(out_fd) == 0);
  close(in_fd);
  if (!copy_ok || !close_ok) {
    unlinkat(dst_dir_fd, name, 0);
    return false;
  }
  return true;
}

bool LinuxPathGuard::AtomicReplaceDirectory(const std::string& staging_dir,
                                            const std::string& target_dir,
                                            const std::string& dest_parent,
                                            const std::string& safe_name,
                                            dev_t src_dev,
                                            ino_t src_ino) {
  if (std::rename(staging_dir.c_str(), target_dir.c_str()) == 0) {
    return true;
  }
  if (errno == ENOTEMPTY || errno == EEXIST) {
    // Re-verify target inode before moving aside and swapping.
    struct stat recheck_st {};
    const bool safe_to_swap =
        (lstat(target_dir.c_str(), &recheck_st) == 0) &&
        !S_ISLNK(recheck_st.st_mode) &&
        !(recheck_st.st_dev == src_dev && recheck_st.st_ino == src_ino);
    const std::string backup_token = RandomHexToken(8);
    if (safe_to_swap && !backup_token.empty()) {
      const std::string dest_prefix =
          (dest_parent == "/") ? "/" : (dest_parent + "/");
      const std::string backup_dir =
          dest_prefix + "." + safe_name + ".old." + backup_token;
      if (std::rename(target_dir.c_str(), backup_dir.c_str()) == 0) {
        if (std::rename(staging_dir.c_str(), target_dir.c_str()) == 0) {
          RecursiveDeleteNoFollow(backup_dir);
          return true;
        }
        // Restore previous target on rename failure.
        (void)std::rename(backup_dir.c_str(), target_dir.c_str());
      }
    }
  }
  RecursiveDeleteNoFollow(staging_dir);
  return false;
}

std::string LinuxPathGuard::SanitizeExportName(const std::string& raw,
                                               const std::string& fallback) {
  std::string base = BasenameOf(raw);
  std::string clean;
  clean.reserve(base.size());
  for (unsigned char c : base) {
    if (c < 0x20 || c == 0x7f || c == '/' || c == '\\' || c == ':' ||
        c == '*' || c == '?' || c == '"' || c == '<' || c == '>' || c == '|') {
      clean.push_back('_');
    } else {
      clean.push_back(static_cast<char>(c));
    }
  }
  while (!clean.empty() && (clean.front() == ' ' || clean.front() == '.')) {
    clean.erase(clean.begin());
  }
  TrimTrailingDotsAndSpacesUtf8(&clean);
  if (clean.empty() || clean == "." || clean == "..") {
    return fallback;
  }
  if (clean.size() > kMaxExportUtf8Bytes) {
    const size_t dot = clean.find_last_of('.');
    const bool has_ext =
        (dot != std::string::npos && dot > 0 && dot + 1 < clean.size());
    const std::string raw_ext = has_ext ? clean.substr(dot) : "";
    const bool keep_ext =
        !raw_ext.empty() && raw_ext.size() <= (kMaxExportUtf8Bytes / 2);
    const std::string ext = keep_ext ? raw_ext : "";
    const size_t stem_budget = kMaxExportUtf8Bytes - ext.size();
    std::string stem =
        TruncateUtf8Safe(keep_ext ? clean.substr(0, dot) : clean, stem_budget);
    TrimTrailingDotsAndSpacesUtf8(&stem);
    clean = stem.empty() ? fallback : (stem + ext);
    while (!clean.empty() && (clean.front() == '.' || clean.front() == ' ')) {
      clean.erase(clean.begin());
    }
    TrimTrailingDotsAndSpacesUtf8(&clean);
    if (clean.empty() || clean == "." || clean == "..") {
      return fallback;
    }
  }
  return clean;
}

std::string LinuxPathGuard::DeduplicateExportName(
    const std::string& base,
    std::set<std::string>* used_lower) {
  const std::string clean = SanitizeExportName(base, "item");
  if (used_lower == nullptr) return clean;
  if (used_lower->insert(ToLowerAscii(clean)).second) {
    return clean;
  }
  const size_t dot = clean.find_last_of('.');
  const bool has_ext =
      (dot != std::string::npos && dot > 0 && dot + 1 < clean.size());
  const std::string raw_ext = has_ext ? clean.substr(dot) : "";
  const bool keep_ext =
      !raw_ext.empty() && raw_ext.size() <= (kMaxExportUtf8Bytes / 2);
  const std::string ext = keep_ext ? raw_ext : "";
  const std::string stem = keep_ext ? clean.substr(0, dot) : clean;

  for (uint32_t suffix = 2; suffix < 100000U; ++suffix) {
    const std::string tag = " (" + std::to_string(suffix) + ")";
    const size_t overhead = tag.size() + ext.size();
    std::string candidate;
    if (overhead < kMaxExportUtf8Bytes) {
      std::string trimmed =
          TruncateUtf8Safe(stem, kMaxExportUtf8Bytes - overhead);
      TrimTrailingDotsAndSpacesUtf8(&trimmed);
      if (trimmed.empty()) trimmed = "item";
      candidate = trimmed + tag + ext;
    } else {
      candidate = "item_" + std::to_string(suffix);
    }
    if (used_lower->insert(ToLowerAscii(candidate)).second) {
      return candidate;
    }
  }
  return clean;
}

}  // namespace tamalock
