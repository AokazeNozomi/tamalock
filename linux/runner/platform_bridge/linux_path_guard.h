#ifndef TAMALOCK_LINUX_PATH_GUARD_H_
#define TAMALOCK_LINUX_PATH_GUARD_H_

#include <sys/types.h>

#include <cstddef>
#include <cstdint>
#include <set>
#include <string>

namespace tamalock {

// Shared path-boundary validation, symlink-safe (O_NOFOLLOW) file I/O,
// opaque staging path generation, atomic sibling-temp directory swap,
// and UTF-8-safe export filename sanitization helpers.
class LinuxPathGuard {
 public:
  LinuxPathGuard() = delete;

  static std::string ToLowerAscii(std::string s);
  static bool HasPrefix(const std::string& s, const char* prefix);
  static bool EndsWithTamalockCaseInsensitive(const std::string& s);

  static std::string CanonicalPath(const std::string& path);
  static std::string ParentDirOf(const std::string& path);
  static std::string BasenameOf(const std::string& path);
  static std::string RandomHexToken(size_t num_bytes);

  // Returns true iff both paths exist, neither is a symlink, |parent_dir| is a
  // directory, |child_path| is owned by euid, and |child_path| is a direct
  // single-component child of |parent_dir|.
  static bool IsDirectChildNonSymlink(const std::string& parent_dir,
                                      const std::string& child_path);

  // Keeps only lowercase ASCII alphanumeric characters (up to 16 chars) without
  // leading dots or path separators.
  static std::string SanitizeExtension(const std::string& raw_ext);

  // Builds an opaque `<staging_dir>/<32-hex>[.<sanitized_ext>]` path inside an
  // owner-owned non-symlink directory, avoiding plaintext filenames on disk.
  static std::string CreateOpaqueStagingFilePath(const std::string& staging_dir,
                                                 const std::string& raw_ext);

  // Creates an owner-only (0700) staging directory at
  // `<tmp_dir>/tamalock_drag_<32-hex>`, verifying !S_ISLNK and st_uid == euid.
  static std::string CreatePrivateDragStagingDir();

  // Creates an owner-only (0700) staging directory at
  // `<tmp_dir>/tamalock_stage_<32-hex>`, verifying !S_ISLNK and st_uid == euid.
  static std::string CreatePrivateImportStagingDir();

  // Creates a unique owner-only (0700) sibling staging directory
  // `<parent_dir>/.<safe_name>.tmp.<16-hex>`.
  static bool CreateUniqueSiblingStagingDir(const std::string& parent_dir,
                                            const std::string& safe_name,
                                            std::string* staging_dir_out);

  // Validates that |raw_path| is an owner-owned non-symlink leaf matching the
  // expected prefix inside the allowed temp directory root(s).
  static std::string ValidateShareCleanupDir(const std::string& raw_path);
  static std::string ValidateDragCleanupDir(const std::string& raw_path);

  // Recursively deletes |dir_path| without following symlinks, verifying it is
  // an owner-owned non-symlink `tamalock_drag_*` leaf inside `g_get_tmp_dir()`.
  static void CleanupDragTempDir(const std::string& dir_path);

  // Best-effort cleanup of current-user-owned `tamalock_*` ephemeral staging
  // entries in tmpdir. Safe to run on a background worker thread.
  static void PurgeTempStaging(bool include_drag_dirs = true);

  // Recursively deletes a path without following symlinks (bounded depth).
  static void RecursiveDeleteNoFollow(const std::string& path);

  // Strictly creates a brand-new regular file (O_CREAT | O_EXCL | O_NOFOLLOW,
  // mode 0600) and writes all bytes, unlinking on failure.
  static bool WriteFileStrictNewNoFollow(const std::string& path,
                                         const uint8_t* data,
                                         size_t len);

  // Writes all bytes to a non-symlink file (0600), fsyncing before close.
  static bool WriteAllBytesToPath(const std::string& dest_path,
                                  const uint8_t* data,
                                  size_t size);

  // Copies between file descriptors using a zeroized 64 KiB buffer with an
  // optional byte ceiling.
  static bool CopyFdToFdBounded(int in_fd,
                                int out_fd,
                                bool has_max_bytes,
                                uint64_t max_bytes);

  // Copies a regular non-symlink file to a new/truncated non-symlink destination
  // (mode 0600), unlinking the destination on error.
  static bool CopyRegularFileNoFollow(const std::string& src_path,
                                      const std::string& dst_path);

  // TOCTOU-free dir-fd-anchored copy of a single regular non-symlink file
  // (O_CREAT | O_EXCL | O_NOFOLLOW, mode 0600).
  static bool CopyRegularFileAtBoundedNoFollow(int src_dir_fd,
                                               const char* name,
                                               int dst_dir_fd,
                                               bool has_max_bytes,
                                               uint64_t max_bytes);

  // Atomically moves |staging_dir| into |target_dir|. If |target_dir| exists
  // and is safe (not a symlink, not the same (src_dev, src_ino) inode), moves
  // it aside to a sibling `.old.<token>` backup before swapping and restores on
  // failure. Always removes |staging_dir| on failure.
  static bool AtomicReplaceDirectory(const std::string& staging_dir,
                                     const std::string& target_dir,
                                     const std::string& dest_parent,
                                     const std::string& safe_name,
                                     dev_t src_dev,
                                     ino_t src_ino);

  // UTF-8-safe export filename sanitizer (<= 180 UTF-8 bytes) and
  // budget-aware case-insensitive deduplicator.
  static std::string SanitizeExportName(const std::string& raw,
                                        const std::string& fallback);
  static std::string DeduplicateExportName(const std::string& base,
                                           std::set<std::string>* used_lower);
};

}  // namespace tamalock

#endif  // TAMALOCK_LINUX_PATH_GUARD_H_
