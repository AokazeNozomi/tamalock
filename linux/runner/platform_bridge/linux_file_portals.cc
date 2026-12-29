#include "platform_bridge/linux_file_portals.h"

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <sys/stat.h>
#include <unistd.h>

#include <algorithm>
#include <atomic>
#include <cctype>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <mutex>
#include <set>
#include <thread>
#include <utility>

#include "platform_bridge/linux_secret_store.h"

namespace tamalock {

struct PortalRuntimeState {
  std::atomic<bool> alive{true};
  std::mutex cleanup_mutex;
  std::set<std::string> pending_cleanup_dirs;

  void TrackCleanupDir(const std::string& dir) {
    if (dir.empty()) return;
    std::lock_guard<std::mutex> lock(cleanup_mutex);
    pending_cleanup_dirs.insert(dir);
  }

  void UntrackCleanupDir(const std::string& dir) {
    if (dir.empty()) return;
    std::lock_guard<std::mutex> lock(cleanup_mutex);
    pending_cleanup_dirs.erase(dir);
  }

  std::vector<std::string> DrainCleanupDirs() {
    std::lock_guard<std::mutex> lock(cleanup_mutex);
    std::vector<std::string> dirs(pending_cleanup_dirs.begin(),
                                  pending_cleanup_dirs.end());
    pending_cleanup_dirs.clear();
    return dirs;
  }
};

namespace {

std::string ToLowerAscii(std::string s) {
  std::transform(s.begin(), s.end(), s.begin(), [](unsigned char c) {
    return static_cast<char>(std::tolower(c));
  });
  return s;
}

std::string CanonicalPath(const std::string& path) {
  char resolved[PATH_MAX];
  if (realpath(path.c_str(), resolved) == nullptr) {
    return "";
  }
  return std::string(resolved);
}

std::string ParentDirOf(const std::string& path) {
  std::string trimmed = path;
  while (trimmed.size() > 1 && trimmed.back() == '/') {
    trimmed.pop_back();
  }
  const size_t pos = trimmed.find_last_of('/');
  if (pos == std::string::npos) return "";
  if (pos == 0) return "/";
  return trimmed.substr(0, pos);
}

std::string BasenameOf(const std::string& path) {
  std::string trimmed = path;
  while (trimmed.size() > 1 && trimmed.back() == '/') {
    trimmed.pop_back();
  }
  const size_t pos = trimmed.find_last_of('/');
  if (pos == std::string::npos) return trimmed;
  return trimmed.substr(pos + 1);
}

bool HasPrefix(const std::string& s, const char* prefix) {
  const size_t len = std::strlen(prefix);
  return s.size() >= len && s.compare(0, len, prefix) == 0;
}

bool EndsWithTamalockCaseInsensitive(const std::string& s) {
  constexpr const char* kSuffix = ".tamalock";
  const size_t kLen = std::strlen(kSuffix);
  if (s.size() < kLen) return false;
  return ToLowerAscii(s.substr(s.size() - kLen)) == kSuffix;
}

std::string RandomHexToken(size_t num_bytes) {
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

void RecursiveDeleteNoFollow(const std::string& path) {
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

bool WriteAllBytesToPath(const std::string& dest_path,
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

bool CopyFdToFdBounded(int in_fd,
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

bool CopyFdToFd(int in_fd, int out_fd) {
  return CopyFdToFdBounded(in_fd, out_fd, /*has_max_bytes=*/false, 0ULL);
}

bool CopyRegularFileNoFollow(const std::string& src_path,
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

  const bool copy_ok = CopyFdToFd(in_fd, out_fd);
  const bool close_ok = (close(out_fd) == 0);
  close(in_fd);
  if (!copy_ok || !close_ok) {
    unlink(dst_path.c_str());
    return false;
  }
  return true;
}

constexpr uint64_t kMaxManifestBytes = 2ULL * 1024ULL * 1024ULL;

std::string ValidateAuthorizedBundleSource(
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
  const std::string canon_src = CanonicalPath(raw_source);
  if (canon_src.empty()) {
    return "";
  }
  if (!EndsWithTamalockCaseInsensitive(BasenameOf(canon_src))) {
    return "";
  }
  const std::string canon_parent = ParentDirOf(canon_src);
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
    const std::string canon_root = CanonicalPath(root);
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

bool CopyRegularFileAtBoundedNoFollow(int src_dir_fd,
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

// TOCTOU-free allowlisted bundle copy anchored to directory file descriptors:
// strictly copies manifest.tml (<= 2 MiB) plus regular non-symlink files inside
// {items, thumbs, subs, meta}.
bool CopyBundleAllowlisted(const std::string& src_dir,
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

  bool ok = CopyRegularFileAtBoundedNoFollow(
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
      if (!CopyRegularFileAtBoundedNoFollow(dfd, ent->d_name, sub_dst_fd,
                                            /*has_max_bytes=*/false, 0ULL)) {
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

bool CreateUniqueSiblingStagingDir(const std::string& parent_dir,
                                   const std::string& safe_name,
                                   std::string* staging_dir_out) {
  const std::string prefix =
      (parent_dir == "/") ? "/" : (parent_dir + "/");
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

std::string ValidateShareCleanupDir(const std::string& raw_path) {
  if (raw_path.empty()) return "";
  struct stat st {};
  if (lstat(raw_path.c_str(), &st) != 0 || S_ISLNK(st.st_mode) ||
      !S_ISDIR(st.st_mode)) {
    return "";
  }
  if (st.st_uid != geteuid()) {
    return "";
  }
  const std::string base = BasenameOf(raw_path);
  if (!HasPrefix(base, "tamalock_share_")) {
    return "";
  }
  const std::string canonical = CanonicalPath(raw_path);
  if (canonical.empty()) return "";
  const std::string parent = ParentDirOf(canonical);

  const std::string tmp_glib = CanonicalPath(g_get_tmp_dir());
  const std::string tmp_sys = CanonicalPath("/tmp");
  if ((tmp_glib.empty() || parent != tmp_glib) &&
      (tmp_sys.empty() || parent != tmp_sys)) {
    return "";
  }
  return canonical;
}

// ---------------------------------------------------------------------------
// Async dialog contexts & main-loop dispatch helpers
// ---------------------------------------------------------------------------

using BoolRespondFn = void (*)(TamalockPigeonMediaImportApiResponseHandle*,
                               gboolean);
using FolderRespondFn = void (*)(TamalockPigeonMediaImportApiResponseHandle*,
                                 const gchar*);

struct BoolResultPayload {
  TamalockPigeonMediaImportApiResponseHandle* response_handle = nullptr;
  std::shared_ptr<PortalRuntimeState> state;
  BoolRespondFn respond = nullptr;
  bool value = false;
};

gboolean DeliverBoolOnMainLoop(gpointer user_data) {
  std::unique_ptr<BoolResultPayload> payload(
      static_cast<BoolResultPayload*>(user_data));
  if (payload->state && payload->state->alive.load() &&
      payload->respond != nullptr) {
    payload->respond(payload->response_handle, payload->value ? TRUE : FALSE);
  }
  g_object_unref(payload->response_handle);
  return G_SOURCE_REMOVE;
}

struct StagedFilesPayload {
  TamalockPigeonMediaImportApiResponseHandle* response_handle = nullptr;
  std::shared_ptr<PortalRuntimeState> state;
  std::vector<StagedFileInfo> files;
};

gboolean DeliverStagedFilesOnMainLoop(gpointer user_data) {
  std::unique_ptr<StagedFilesPayload> payload(
      static_cast<StagedFilesPayload*>(user_data));
  if (payload->state && payload->state->alive.load()) {
    g_autoptr(FlValue) val = StagedFilesToPigeonFlValue(payload->files);
    tamalock_pigeon_media_import_api_respond_pick_files(
        payload->response_handle, val);
  }
  g_object_unref(payload->response_handle);
  return G_SOURCE_REMOVE;
}

struct SimpleFolderDialogCtx {
  LinuxFilePortals* portals = nullptr;
  std::shared_ptr<PortalRuntimeState> state;
  GtkFileChooserNative* dialog = nullptr;
  TamalockPigeonMediaImportApiResponseHandle* response_handle = nullptr;
  FolderRespondFn respond = nullptr;
};

void OnSimpleFolderResponse(GtkNativeDialog* native,
                            gint response_id,
                            gpointer user_data) {
  auto* raw_ctx = static_cast<SimpleFolderDialogCtx*>(user_data);
  if (raw_ctx == nullptr || raw_ctx->portals == nullptr ||
      !raw_ctx->portals->UntrackDialog(native)) {
    return;
  }
  std::unique_ptr<SimpleFolderDialogCtx> ctx(raw_ctx);

  if (ctx->state && ctx->state->alive.load() && ctx->respond != nullptr) {
    if (response_id == GTK_RESPONSE_ACCEPT) {
      g_autofree gchar* folder =
          gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(native));
      if (folder != nullptr && folder[0] != '\0') {
        ctx->respond(ctx->response_handle, folder);
      } else {
        ctx->respond(ctx->response_handle, nullptr);
      }
    } else {
      ctx->respond(ctx->response_handle, nullptr);
    }
  }
  g_object_unref(ctx->response_handle);
  g_object_unref(ctx->dialog);
}

struct PickFilesDialogCtx {
  LinuxFilePortals* portals = nullptr;
  std::shared_ptr<PortalRuntimeState> state;
  GtkFileChooserNative* dialog = nullptr;
  TamalockPigeonMediaImportApiResponseHandle* response_handle = nullptr;
};

void OnPickFilesResponse(GtkNativeDialog* native,
                         gint response_id,
                         gpointer user_data) {
  auto* raw_ctx = static_cast<PickFilesDialogCtx*>(user_data);
  if (raw_ctx == nullptr || raw_ctx->portals == nullptr ||
      !raw_ctx->portals->UntrackDialog(native)) {
    return;
  }
  std::unique_ptr<PickFilesDialogCtx> ctx(raw_ctx);

  if (!ctx->state || !ctx->state->alive.load()) {
    g_object_unref(ctx->response_handle);
    g_object_unref(ctx->dialog);
    return;
  }

  if (response_id != GTK_RESPONSE_ACCEPT) {
    g_autoptr(FlValue) empty = fl_value_new_list();
    tamalock_pigeon_media_import_api_respond_pick_files(ctx->response_handle,
                                                        empty);
    g_object_unref(ctx->response_handle);
    g_object_unref(ctx->dialog);
    return;
  }

  std::vector<std::string> selected_paths;
  GSList* files = gtk_file_chooser_get_filenames(GTK_FILE_CHOOSER(native));
  for (GSList* it = files; it != nullptr; it = it->next) {
    const char* p = static_cast<const char*>(it->data);
    if (p != nullptr && p[0] != '\0') {
      selected_paths.emplace_back(p);
    }
  }
  g_slist_free_full(files, g_free);
  g_object_unref(ctx->dialog);

  TamalockPigeonMediaImportApiResponseHandle* handle = ctx->response_handle;
  std::shared_ptr<PortalRuntimeState> state = std::move(ctx->state);
  std::thread([handle, state = std::move(state),
               paths = std::move(selected_paths)]() {
    auto* payload = new StagedFilesPayload();
    payload->response_handle = handle;
    payload->state = state;
    if (state->alive.load()) {
      payload->files = StagePathsForImport(paths);
    }
    g_idle_add(DeliverStagedFilesOnMainLoop, payload);
  }).detach();
}

struct ExportBundleDialogCtx {
  LinuxFilePortals* portals = nullptr;
  std::shared_ptr<PortalRuntimeState> state;
  GtkFileChooserNative* dialog = nullptr;
  TamalockPigeonMediaImportApiResponseHandle* response_handle = nullptr;
  std::string source_path;
  std::string suggested_name;
  std::vector<std::string> authorized_roots;
};

void OnExportBundleResponse(GtkNativeDialog* native,
                            gint response_id,
                            gpointer user_data) {
  auto* raw_ctx = static_cast<ExportBundleDialogCtx*>(user_data);
  if (raw_ctx == nullptr || raw_ctx->portals == nullptr ||
      !raw_ctx->portals->UntrackDialog(native)) {
    return;
  }
  std::unique_ptr<ExportBundleDialogCtx> ctx(raw_ctx);

  if (!ctx->state || !ctx->state->alive.load()) {
    g_object_unref(ctx->response_handle);
    g_object_unref(ctx->dialog);
    return;
  }

  if (response_id != GTK_RESPONSE_ACCEPT) {
    tamalock_pigeon_media_import_api_respond_export_bundle(ctx->response_handle,
                                                           FALSE);
    g_object_unref(ctx->response_handle);
    g_object_unref(ctx->dialog);
    return;
  }

  g_autofree gchar* dest_folder_raw =
      gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(native));
  std::string dest_folder = dest_folder_raw ? dest_folder_raw : "";
  g_object_unref(ctx->dialog);

  if (dest_folder.empty()) {
    tamalock_pigeon_media_import_api_respond_export_bundle(ctx->response_handle,
                                                           FALSE);
    g_object_unref(ctx->response_handle);
    return;
  }

  TamalockPigeonMediaImportApiResponseHandle* handle = ctx->response_handle;
  std::shared_ptr<PortalRuntimeState> state = std::move(ctx->state);
  std::string src = std::move(ctx->source_path);
  std::string suggested = std::move(ctx->suggested_name);
  std::vector<std::string> authorized_roots = std::move(ctx->authorized_roots);

  std::thread([handle, state = std::move(state), src = std::move(src),
               suggested = std::move(suggested),
               authorized_roots = std::move(authorized_roots),
               dest_folder = std::move(dest_folder)]() {
    bool ok = false;
    const std::string canon_src =
        ValidateAuthorizedBundleSource(src, authorized_roots);
    struct stat src_st {};
    if (!canon_src.empty() && lstat(canon_src.c_str(), &src_st) == 0 &&
        !S_ISLNK(src_st.st_mode) && S_ISDIR(src_st.st_mode)) {
      std::string safe_name =
          LinuxFilePortals::SanitizeExportName(suggested, "Tamalock");
      if (!EndsWithTamalockCaseInsensitive(safe_name)) {
        safe_name += ".tamalock";
      }

      const std::string canon_dest_parent = CanonicalPath(dest_folder);

      if (!canon_dest_parent.empty()) {
        const std::string dest_prefix =
            (canon_dest_parent == "/") ? "/" : (canon_dest_parent + "/");
        const std::string target_dir = dest_prefix + safe_name;

        // Guard against copying a bundle into itself OR onto its own live
        // location (same canonical path or same underlying (st_dev, st_ino)).
        const bool self_nested =
            (canon_dest_parent == canon_src) ||
            (canon_dest_parent.size() > canon_src.size() &&
             canon_dest_parent.compare(0, canon_src.size(), canon_src) == 0 &&
             canon_dest_parent[canon_src.size()] == '/');
        const bool same_path = (target_dir == canon_src);

        bool target_is_unsafe = false;
        struct stat existing_st {};
        if (lstat(target_dir.c_str(), &existing_st) == 0) {
          if (S_ISLNK(existing_st.st_mode) ||
              (existing_st.st_dev == src_st.st_dev &&
               existing_st.st_ino == src_st.st_ino)) {
            target_is_unsafe = true;
          }
        }

        if (!self_nested && !same_path && !target_is_unsafe) {
          // Stage full copy into a unique sibling directory first so an
          // existing target (or failed copy) can never cause data loss.
          std::string staging_dir;
          if (CreateUniqueSiblingStagingDir(canon_dest_parent, safe_name,
                                            &staging_dir)) {
            if (CopyBundleAllowlisted(canon_src, staging_dir)) {
              if (rename(staging_dir.c_str(), target_dir.c_str()) == 0) {
                ok = true;
              } else if (errno == ENOTEMPTY || errno == EEXIST) {
                // Re-verify target inode before moving aside and swapping.
                struct stat recheck_st {};
                const bool safe_to_swap =
                    (lstat(target_dir.c_str(), &recheck_st) == 0) &&
                    !S_ISLNK(recheck_st.st_mode) &&
                    !(recheck_st.st_dev == src_st.st_dev &&
                      recheck_st.st_ino == src_st.st_ino);
                const std::string backup_token = RandomHexToken(8);
                if (safe_to_swap && !backup_token.empty()) {
                  const std::string backup_dir =
                      dest_prefix + "." + safe_name + ".old." + backup_token;
                  if (rename(target_dir.c_str(), backup_dir.c_str()) == 0) {
                    if (rename(staging_dir.c_str(), target_dir.c_str()) == 0) {
                      RecursiveDeleteNoFollow(backup_dir);
                      ok = true;
                    } else {
                      // Restore previous target on rename failure.
                      (void)rename(backup_dir.c_str(), target_dir.c_str());
                      RecursiveDeleteNoFollow(staging_dir);
                    }
                  } else {
                    RecursiveDeleteNoFollow(staging_dir);
                  }
                } else {
                  RecursiveDeleteNoFollow(staging_dir);
                }
              } else {
                RecursiveDeleteNoFollow(staging_dir);
              }
            } else {
              RecursiveDeleteNoFollow(staging_dir);
            }
          }
        }
      }
    }

    auto* payload = new BoolResultPayload{
        handle, state, tamalock_pigeon_media_import_api_respond_export_bundle,
        ok};
    g_idle_add(DeliverBoolOnMainLoop, payload);
  }).detach();
}

struct ShareDecryptedCtx {
  LinuxFilePortals* portals = nullptr;
  std::shared_ptr<PortalRuntimeState> state;
  GtkFileChooserNative* dialog = nullptr;
  TamalockPigeonMediaImportApiResponseHandle* response_handle = nullptr;
  std::vector<DecryptedFilePayload> files;
  bool single_file_save = false;

  ~ShareDecryptedCtx() {
    for (auto& f : files) {
      if (!f.bytes.empty()) {
        SecureZeroize(f.bytes.data(), f.bytes.size());
      }
    }
  }
};

void OnShareDecryptedResponse(GtkNativeDialog* native,
                              gint response_id,
                              gpointer user_data) {
  auto* raw_ctx = static_cast<ShareDecryptedCtx*>(user_data);
  if (raw_ctx == nullptr || raw_ctx->portals == nullptr ||
      !raw_ctx->portals->UntrackDialog(native)) {
    return;
  }
  std::unique_ptr<ShareDecryptedCtx> ctx(raw_ctx);

  if (!ctx->state || !ctx->state->alive.load()) {
    g_object_unref(ctx->response_handle);
    g_object_unref(ctx->dialog);
    return;
  }

  if (response_id != GTK_RESPONSE_ACCEPT) {
    tamalock_pigeon_media_import_api_respond_share_decrypted_files(
        ctx->response_handle, FALSE);
    g_object_unref(ctx->response_handle);
    g_object_unref(ctx->dialog);
    return;
  }

  g_autofree gchar* chosen_raw =
      gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(native));
  std::string chosen = chosen_raw ? chosen_raw : "";
  g_object_unref(ctx->dialog);

  if (chosen.empty()) {
    tamalock_pigeon_media_import_api_respond_share_decrypted_files(
        ctx->response_handle, FALSE);
    g_object_unref(ctx->response_handle);
    return;
  }

  TamalockPigeonMediaImportApiResponseHandle* handle = ctx->response_handle;
  std::shared_ptr<PortalRuntimeState> state = std::move(ctx->state);
  bool single = ctx->single_file_save;
  auto files = std::move(ctx->files);

  std::thread([handle, state = std::move(state), single,
               chosen = std::move(chosen),
               files = std::move(files)]() mutable {
    bool ok = false;
    if (single && !files.empty()) {
      ok = WriteAllBytesToPath(chosen, files[0].bytes.data(),
                               files[0].bytes.size());
    } else if (!files.empty()) {
      ok = true;
      std::set<std::string> used;
      for (size_t i = 0; i < files.size(); ++i) {
        const std::string base = LinuxFilePortals::SanitizeExportName(
            files[i].name, "item_" + std::to_string(i + 1));
        const std::string unique =
            LinuxFilePortals::DeduplicateExportName(base, &used);
        std::string dst = chosen;
        if (!dst.empty() && dst.back() != '/') dst.push_back('/');
        dst += unique;
        if (!WriteAllBytesToPath(dst, files[i].bytes.data(),
                                 files[i].bytes.size())) {
          ok = false;
        }
      }
    }

    for (auto& f : files) {
      if (!f.bytes.empty()) {
        SecureZeroize(f.bytes.data(), f.bytes.size());
      }
    }

    auto* payload = new BoolResultPayload{
        handle, state,
        tamalock_pigeon_media_import_api_respond_share_decrypted_files, ok};
    g_idle_add(DeliverBoolOnMainLoop, payload);
  }).detach();
}

struct ShareStagedCtx {
  LinuxFilePortals* portals = nullptr;
  std::shared_ptr<PortalRuntimeState> state;
  GtkFileChooserNative* dialog = nullptr;
  TamalockPigeonMediaImportApiResponseHandle* response_handle = nullptr;
  std::vector<std::string> safe_paths;
  std::string cleanup_dir;
  bool single_file_save = false;
};

void OnShareStagedResponse(GtkNativeDialog* native,
                           gint response_id,
                           gpointer user_data) {
  auto* raw_ctx = static_cast<ShareStagedCtx*>(user_data);
  if (raw_ctx == nullptr || raw_ctx->portals == nullptr ||
      !raw_ctx->portals->UntrackDialog(native)) {
    return;
  }
  std::unique_ptr<ShareStagedCtx> ctx(raw_ctx);

  g_autofree gchar* chosen_raw =
      (response_id == GTK_RESPONSE_ACCEPT)
          ? gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(native))
          : nullptr;
  std::string chosen = chosen_raw ? chosen_raw : "";
  g_object_unref(ctx->dialog);

  TamalockPigeonMediaImportApiResponseHandle* handle = ctx->response_handle;
  std::shared_ptr<PortalRuntimeState> state = std::move(ctx->state);
  std::string cleanup_dir = std::move(ctx->cleanup_dir);
  auto safe_paths = std::move(ctx->safe_paths);
  bool single = ctx->single_file_save;

  if (!state || !state->alive.load()) {
    RecursiveDeleteNoFollow(cleanup_dir);
    if (state) state->UntrackCleanupDir(cleanup_dir);
    g_object_unref(handle);
    return;
  }

  if (response_id != GTK_RESPONSE_ACCEPT || chosen.empty()) {
    // Always delete cleanup_dir_path even when canceled.
    std::thread([handle, state = std::move(state),
                 cleanup_dir = std::move(cleanup_dir)]() {
      RecursiveDeleteNoFollow(cleanup_dir);
      state->UntrackCleanupDir(cleanup_dir);
      auto* payload = new BoolResultPayload{
          handle, state,
          tamalock_pigeon_media_import_api_respond_share_staged_files, false};
      g_idle_add(DeliverBoolOnMainLoop, payload);
    }).detach();
    return;
  }

  std::thread([handle, state = std::move(state), single,
               chosen = std::move(chosen), safe_paths = std::move(safe_paths),
               cleanup_dir = std::move(cleanup_dir)]() {
    bool ok = false;
    if (single && !safe_paths.empty()) {
      ok = CopyRegularFileNoFollow(safe_paths[0], chosen);
    } else if (!safe_paths.empty()) {
      ok = true;
      std::set<std::string> used;
      for (size_t i = 0; i < safe_paths.size(); ++i) {
        const std::string base = LinuxFilePortals::SanitizeExportName(
            BasenameOf(safe_paths[i]), "item_" + std::to_string(i + 1));
        const std::string unique =
            LinuxFilePortals::DeduplicateExportName(base, &used);
        std::string dst = chosen;
        if (!dst.empty() && dst.back() != '/') dst.push_back('/');
        dst += unique;
        if (!CopyRegularFileNoFollow(safe_paths[i], dst)) {
          ok = false;
        }
      }
    }

    // Mandatory cleanup in ALL outcomes.
    RecursiveDeleteNoFollow(cleanup_dir);
    state->UntrackCleanupDir(cleanup_dir);

    auto* payload = new BoolResultPayload{
        handle, state,
        tamalock_pigeon_media_import_api_respond_share_staged_files, ok};
    g_idle_add(DeliverBoolOnMainLoop, payload);
  }).detach();
}

}  // namespace

FlValue* StagedFilesToPigeonFlValue(const std::vector<StagedFileInfo>& files) {
  FlValue* list = fl_value_new_list();
  for (const auto& info : files) {
    int64_t width_val = 0;
    int64_t* width_ptr = nullptr;
    if (info.width.has_value()) {
      width_val = static_cast<int64_t>(*info.width);
      width_ptr = &width_val;
    }
    int64_t height_val = 0;
    int64_t* height_ptr = nullptr;
    if (info.height.has_value()) {
      height_val = static_cast<int64_t>(*info.height);
      height_ptr = &height_val;
    }
    double duration_val = 0.0;
    double* duration_ptr = nullptr;
    if (info.duration_seconds.has_value()) {
      duration_val = *info.duration_seconds;
      duration_ptr = &duration_val;
    }
    const uint8_t* thumb_ptr =
        info.thumbnail_bytes.empty() ? nullptr : info.thumbnail_bytes.data();
    const size_t thumb_len =
        info.thumbnail_bytes.empty() ? 0 : info.thumbnail_bytes.size();

    g_autoptr(TamalockPigeonHostStagedImportFile) dto =
        tamalock_pigeon_host_staged_import_file_new(
            info.path.c_str(), info.name.c_str(), info.kind.c_str(),
            info.mime_type.c_str(), /*asset_id=*/nullptr, width_ptr, height_ptr,
            duration_ptr, thumb_ptr, thumb_len,
            info.delete_after_import ? TRUE : FALSE);
    fl_value_append_take(
        list,
        fl_value_new_custom_object(tamalock_pigeon_host_staged_import_file_type_id,
                                   G_OBJECT(dto)));
  }
  return list;
}

LinuxFilePortals::LinuxFilePortals()
    : state_(std::make_shared<PortalRuntimeState>()) {}

LinuxFilePortals::~LinuxFilePortals() {
  Shutdown();
}

void LinuxFilePortals::Shutdown() {
  if (state_) {
    state_->alive.store(false);
  }

  auto dialogs = std::move(active_dialogs_);
  active_dialogs_.clear();
  for (auto& [native, entry] : dialogs) {
    if (entry.dialog != nullptr) {
      if (entry.response_handler_id != 0 &&
          g_signal_handler_is_connected(entry.dialog,
                                        entry.response_handler_id)) {
        g_signal_handler_disconnect(entry.dialog, entry.response_handler_id);
      }
      gtk_native_dialog_hide(GTK_NATIVE_DIALOG(entry.dialog));
      gtk_native_dialog_destroy(GTK_NATIVE_DIALOG(entry.dialog));
    }
    if (entry.abort_and_destroy) {
      entry.abort_and_destroy();
    }
  }

  if (state_) {
    const auto dirs = state_->DrainCleanupDirs();
    for (const std::string& dir : dirs) {
      RecursiveDeleteNoFollow(dir);
    }
  }
}

void LinuxFilePortals::TrackDialog(GtkFileChooserNative* dialog,
                                   gulong response_handler_id,
                                   std::function<void()> abort_and_destroy) {
  ActiveDialog entry;
  entry.dialog = dialog;
  entry.response_handler_id = response_handler_id;
  entry.abort_and_destroy = std::move(abort_and_destroy);
  active_dialogs_[GTK_NATIVE_DIALOG(dialog)] = std::move(entry);
}

bool LinuxFilePortals::UntrackDialog(GtkNativeDialog* native) {
  auto it = active_dialogs_.find(native);
  if (it == active_dialogs_.end()) {
    return false;
  }
  active_dialogs_.erase(it);
  return true;
}

void LinuxFilePortals::PickSyncedFolder(
    GtkWindow* parent,
    TamalockPigeonMediaImportApiResponseHandle* response_handle) {
  GtkFileChooserNative* dialog = gtk_file_chooser_native_new(
      "Select Synced Folder", parent, GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER,
      "Select", "Cancel");

  auto* ctx = new SimpleFolderDialogCtx{
      this,
      state_,
      dialog,
      TAMALOCK_PIGEON_MEDIA_IMPORT_API_RESPONSE_HANDLE(
          g_object_ref(response_handle)),
      tamalock_pigeon_media_import_api_respond_pick_synced_folder};
  const gulong handler_id = g_signal_connect(
      dialog, "response", G_CALLBACK(OnSimpleFolderResponse), ctx);
  TrackDialog(dialog, handler_id, [ctx]() {
    g_object_unref(ctx->response_handle);
    g_object_unref(ctx->dialog);
    delete ctx;
  });
  gtk_native_dialog_show(GTK_NATIVE_DIALOG(dialog));
}

void LinuxFilePortals::PickFiles(
    GtkWindow* parent,
    bool allow_multiple,
    TamalockPigeonMediaImportApiResponseHandle* response_handle) {
  GtkFileChooserNative* dialog = gtk_file_chooser_native_new(
      allow_multiple ? "Import Files" : "Import File", parent,
      GTK_FILE_CHOOSER_ACTION_OPEN, "Import", "Cancel");
  gtk_file_chooser_set_select_multiple(GTK_FILE_CHOOSER(dialog),
                                       allow_multiple ? TRUE : FALSE);

  auto* ctx = new PickFilesDialogCtx{
      this, state_, dialog,
      TAMALOCK_PIGEON_MEDIA_IMPORT_API_RESPONSE_HANDLE(
          g_object_ref(response_handle))};
  const gulong handler_id = g_signal_connect(
      dialog, "response", G_CALLBACK(OnPickFilesResponse), ctx);
  TrackDialog(dialog, handler_id, [ctx]() {
    g_object_unref(ctx->response_handle);
    g_object_unref(ctx->dialog);
    delete ctx;
  });
  gtk_native_dialog_show(GTK_NATIVE_DIALOG(dialog));
}

void LinuxFilePortals::PickBundle(
    GtkWindow* parent,
    TamalockPigeonMediaImportApiResponseHandle* response_handle) {
  GtkFileChooserNative* dialog = gtk_file_chooser_native_new(
      "Select Tamalock Bundle", parent, GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER,
      "Open", "Cancel");

  auto* ctx = new SimpleFolderDialogCtx{
      this,
      state_,
      dialog,
      TAMALOCK_PIGEON_MEDIA_IMPORT_API_RESPONSE_HANDLE(
          g_object_ref(response_handle)),
      tamalock_pigeon_media_import_api_respond_pick_bundle};
  const gulong handler_id = g_signal_connect(
      dialog, "response", G_CALLBACK(OnSimpleFolderResponse), ctx);
  TrackDialog(dialog, handler_id, [ctx]() {
    g_object_unref(ctx->response_handle);
    g_object_unref(ctx->dialog);
    delete ctx;
  });
  gtk_native_dialog_show(GTK_NATIVE_DIALOG(dialog));
}

void LinuxFilePortals::ExportBundle(
    GtkWindow* parent,
    std::string source_path,
    std::string suggested_name,
    std::vector<std::string> authorized_roots,
    TamalockPigeonMediaImportApiResponseHandle* response_handle) {
  if (ValidateAuthorizedBundleSource(source_path, authorized_roots).empty()) {
    tamalock_pigeon_media_import_api_respond_export_bundle(response_handle,
                                                           FALSE);
    return;
  }

  GtkFileChooserNative* dialog = gtk_file_chooser_native_new(
      "Export Tamalock Bundle", parent, GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER,
      "Export", "Cancel");

  auto* ctx = new ExportBundleDialogCtx{
      this,
      state_,
      dialog,
      TAMALOCK_PIGEON_MEDIA_IMPORT_API_RESPONSE_HANDLE(
          g_object_ref(response_handle)),
      std::move(source_path),
      std::move(suggested_name),
      std::move(authorized_roots)};
  const gulong handler_id = g_signal_connect(
      dialog, "response", G_CALLBACK(OnExportBundleResponse), ctx);
  TrackDialog(dialog, handler_id, [ctx]() {
    g_object_unref(ctx->response_handle);
    g_object_unref(ctx->dialog);
    delete ctx;
  });
  gtk_native_dialog_show(GTK_NATIVE_DIALOG(dialog));
}

void LinuxFilePortals::ShareDecryptedFiles(
    GtkWindow* parent,
    std::vector<DecryptedFilePayload> files,
    TamalockPigeonMediaImportApiResponseHandle* response_handle) {
  if (files.empty()) {
    tamalock_pigeon_media_import_api_respond_share_decrypted_files(
        response_handle, FALSE);
    return;
  }

  const bool single = (files.size() == 1);
  GtkFileChooserNative* dialog = nullptr;
  if (single) {
    dialog = gtk_file_chooser_native_new(
        "Save Decrypted Copy", parent, GTK_FILE_CHOOSER_ACTION_SAVE, "Save",
        "Cancel");
    gtk_file_chooser_set_do_overwrite_confirmation(GTK_FILE_CHOOSER(dialog),
                                                   TRUE);
    const std::string safe_name =
        LinuxFilePortals::SanitizeExportName(files[0].name, "item");
    gtk_file_chooser_set_current_name(GTK_FILE_CHOOSER(dialog),
                                      safe_name.c_str());
  } else {
    dialog = gtk_file_chooser_native_new(
        "Choose Export Folder", parent, GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER,
        "Export Here", "Cancel");
  }

  auto* ctx = new ShareDecryptedCtx();
  ctx->portals = this;
  ctx->state = state_;
  ctx->dialog = dialog;
  ctx->response_handle = TAMALOCK_PIGEON_MEDIA_IMPORT_API_RESPONSE_HANDLE(
      g_object_ref(response_handle));
  ctx->files = std::move(files);
  ctx->single_file_save = single;

  const gulong handler_id = g_signal_connect(
      dialog, "response", G_CALLBACK(OnShareDecryptedResponse), ctx);
  TrackDialog(dialog, handler_id, [ctx]() {
    g_object_unref(ctx->response_handle);
    g_object_unref(ctx->dialog);
    delete ctx;  // ~ShareDecryptedCtx() zeroizes every decrypted byte buffer.
  });
  gtk_native_dialog_show(GTK_NATIVE_DIALOG(dialog));
}

void LinuxFilePortals::ShareStagedFiles(
    GtkWindow* parent,
    std::vector<std::string> paths,
    std::string cleanup_dir_path,
    TamalockPigeonMediaImportApiResponseHandle* response_handle) {
  const std::string validated_cleanup =
      ValidateShareCleanupDir(cleanup_dir_path);
  if (validated_cleanup.empty()) {
    tamalock_pigeon_media_import_api_respond_share_staged_files(response_handle,
                                                                FALSE);
    return;
  }

  std::vector<std::string> safe_paths;
  for (const std::string& raw : paths) {
    if (raw.empty()) continue;
    struct stat st {};
    if (lstat(raw.c_str(), &st) != 0 || S_ISLNK(st.st_mode) ||
        !S_ISREG(st.st_mode)) {
      continue;
    }
    const std::string canon = CanonicalPath(raw);
    if (canon.empty()) continue;
    if (ParentDirOf(canon) != validated_cleanup) {
      continue;
    }
    safe_paths.push_back(canon);
  }

  if (safe_paths.empty()) {
    RecursiveDeleteNoFollow(validated_cleanup);
    tamalock_pigeon_media_import_api_respond_share_staged_files(response_handle,
                                                                FALSE);
    return;
  }

  state_->TrackCleanupDir(validated_cleanup);

  const bool single = (safe_paths.size() == 1);
  GtkFileChooserNative* dialog = nullptr;
  if (single) {
    dialog = gtk_file_chooser_native_new(
        "Save Decrypted Copy", parent, GTK_FILE_CHOOSER_ACTION_SAVE, "Save",
        "Cancel");
    gtk_file_chooser_set_do_overwrite_confirmation(GTK_FILE_CHOOSER(dialog),
                                                   TRUE);
    const std::string safe_name =
        LinuxFilePortals::SanitizeExportName(BasenameOf(safe_paths[0]), "item");
    gtk_file_chooser_set_current_name(GTK_FILE_CHOOSER(dialog),
                                      safe_name.c_str());
  } else {
    dialog = gtk_file_chooser_native_new(
        "Choose Export Folder", parent, GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER,
        "Export Here", "Cancel");
  }

  auto* ctx = new ShareStagedCtx{
      this,
      state_,
      dialog,
      TAMALOCK_PIGEON_MEDIA_IMPORT_API_RESPONSE_HANDLE(
          g_object_ref(response_handle)),
      std::move(safe_paths),
      validated_cleanup,
      single};
  const gulong handler_id = g_signal_connect(
      dialog, "response", G_CALLBACK(OnShareStagedResponse), ctx);
  TrackDialog(dialog, handler_id, [ctx]() {
    RecursiveDeleteNoFollow(ctx->cleanup_dir);
    if (ctx->state) {
      ctx->state->UntrackCleanupDir(ctx->cleanup_dir);
    }
    g_object_unref(ctx->response_handle);
    g_object_unref(ctx->dialog);
    delete ctx;
  });
  gtk_native_dialog_show(GTK_NATIVE_DIALOG(dialog));
}

void LinuxFilePortals::PurgeTempStaging(bool include_drag_dirs) {
  static constexpr const char* kPrefixes[] = {
      "tamalock_stage_", "tamalock_share_", "tamalock_export_",
      "tamalock_bundle_", "tamalock_comic_", "tamalock_transfer_",
  };

  const char* tmp_dir = g_get_tmp_dir();
  if (!tmp_dir || tmp_dir[0] == '\0') return;

  const int dir_fd = open(tmp_dir, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
  if (dir_fd < 0) return;

  DIR* dir = fdopendir(dir_fd);
  if (!dir) {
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

namespace {

constexpr size_t kMaxExportUtf8Bytes = 180;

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

std::string ValidateDragCleanupDir(const std::string& raw_path) {
  if (raw_path.empty()) return "";
  struct stat st {};
  if (lstat(raw_path.c_str(), &st) != 0 || S_ISLNK(st.st_mode) ||
      !S_ISDIR(st.st_mode) || st.st_uid != geteuid()) {
    return "";
  }
  const std::string base = BasenameOf(raw_path);
  if (!HasPrefix(base, "tamalock_drag_")) return "";
  const std::string canonical = CanonicalPath(raw_path);
  if (canonical.empty()) return "";
  const std::string parent = ParentDirOf(canonical);
  const char* tmp_dir = g_get_tmp_dir();
  if (!tmp_dir || tmp_dir[0] == '\0') return "";
  const std::string canon_tmp = CanonicalPath(tmp_dir);
  if (canon_tmp.empty() || parent != canon_tmp) return "";
  return canonical;
}

std::string CreatePrivateTempStagingDir(const char* prefix) {
  if (!prefix || prefix[0] == '\0') return "";
  const char* tmp_dir = g_get_tmp_dir();
  if (!tmp_dir || tmp_dir[0] == '\0') return "";
  std::string root(tmp_dir);
  if (!root.empty() && root.back() != '/') root.push_back('/');

  for (int attempt = 0; attempt < 8; ++attempt) {
    const std::string token = RandomHexToken(16);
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

}  // namespace

std::string LinuxFilePortals::CreatePrivateDragStagingDir() {
  return CreatePrivateTempStagingDir("tamalock_drag_");
}

std::string LinuxFilePortals::CreatePrivateImportStagingDir() {
  return CreatePrivateTempStagingDir("tamalock_stage_");
}

void LinuxFilePortals::CleanupDragTempDir(const std::string& dir_path) {
  const std::string validated = ValidateDragCleanupDir(dir_path);
  if (!validated.empty()) {
    RecursiveDeleteNoFollow(validated);
  }
}

std::string LinuxFilePortals::SanitizeExportName(const std::string& raw,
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

std::string LinuxFilePortals::DeduplicateExportName(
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
