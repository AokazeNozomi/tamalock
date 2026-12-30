#ifndef RUNNER_PLATFORM_BRIDGE_WINDOWS_PATH_GUARD_H_
#define RUNNER_PLATFORM_BRIDGE_WINDOWS_PATH_GUARD_H_

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <atomic>
#include <cstdint>
#include <set>
#include <string>
#include <vector>

namespace tamalock {

// Shared Win32 path validation, reparse-point rejection, opaque staging path
// generation, atomic sibling-temp file writes/copies, filename sanitization,
// owner-only %TEMP% staging dir management, and safe memory zeroization.
class WindowsPathGuard {
 public:
  // Memory hygiene helpers.
  static void ZeroizeBytes(std::vector<uint8_t>* buf);

  class ScopedZeroizeVector {
   public:
    explicit ScopedZeroizeVector(std::vector<uint8_t>* vec) : vec_(vec) {}
    ~ScopedZeroizeVector() { WindowsPathGuard::ZeroizeBytes(vec_); }

    ScopedZeroizeVector(const ScopedZeroizeVector&) = delete;
    ScopedZeroizeVector& operator=(const ScopedZeroizeVector&) = delete;

   private:
    std::vector<uint8_t>* vec_ = nullptr;
  };

  // RAII cleanup guard for validated %TEMP%\tamalock_share_* directories.
  class ScopedShareCleanupDir {
   public:
    explicit ScopedShareCleanupDir(std::wstring path);
    ~ScopedShareCleanupDir();

    ScopedShareCleanupDir(const ScopedShareCleanupDir&) = delete;
    ScopedShareCleanupDir& operator=(const ScopedShareCleanupDir&) = delete;

   private:
    std::wstring path_;
  };

  // Random nonce / UUID generation.
  static uint64_t GenerateRandomNonce64();
  static std::string GenerateUuidV4();

  // String and path manipulation helpers.
  static std::string ToLowerAscii(const std::string& value);
  static std::wstring ToLowerWide(const std::wstring& value);
  static std::wstring JoinPath(const std::wstring& base,
                               const std::wstring& child);
  static std::wstring StripTrailingSlashes(std::wstring path);
  static std::wstring StripExtendedPrefix(std::wstring path);
  static std::wstring NormalizeFullPath(const std::wstring& raw);
  static std::wstring BaseName(const std::wstring& path);
  static std::wstring ParentDirPath(const std::wstring& path);
  static bool StartsWithInsensitive(const std::wstring& value,
                                    const std::wstring& prefix);
  static bool EndsWithInsensitive(const std::wstring& value,
                                  const std::wstring& suffix);
  static bool EqualsPathInsensitive(const std::wstring& raw_a,
                                    const std::wstring& raw_b);
  static bool IsSubpathOf(const std::wstring& raw_candidate,
                          const std::wstring& raw_root);
  static std::wstring GetTempDirPath();
  static bool EnsureDirectoryExists(const std::wstring& path);
  static bool DirectoryExists(const std::wstring& path);

  // Canonicalization and reparse-point guards.
  static bool CanonicalizeExistingDir(const std::wstring& dir_path,
                                      bool reject_reparse_point,
                                      std::wstring* out_canonical);
  static bool CanonicalizeExistingRegularFile(const std::wstring& file_path,
                                              std::wstring* out_canonical);
  static bool IsDirectChildNonReparse(const std::wstring& parent_dir,
                                      const std::wstring& child_path);
  static bool RejectExistingReparseOrDir(const std::wstring& file_path);

  // Opaque staging path generation (<dir>\<uuid_v4>.<sanitized_ext>).
  static std::wstring SanitizeExtension(const std::wstring& raw_ext);
  static std::wstring CreateOpaqueStagingFilePath(const std::wstring& dir_path,
                                                  const std::wstring& raw_ext);

  // Safe file write & copy helpers (no reparse traversal, atomic sibling swap).
  static HANDLE CreateTempSiblingNoReparse(const std::wstring& target_path,
                                           std::wstring* out_temp_path);
  static bool WriteFileStrictNewNoReparse(const std::wstring& path,
                                          const uint8_t* data,
                                          size_t size);
  static bool WriteBytesAtomicNoReparse(
      const std::wstring& file_path,
      const std::vector<uint8_t>& bytes,
      const std::atomic<bool>* alive = nullptr);
  static bool CopySourceFileToHandle(const std::wstring& src_path,
                                     HANDLE out_handle,
                                     bool has_max_bytes,
                                     uint64_t max_bytes,
                                     const std::atomic<bool>* alive);
  static bool CopyRegularFileBoundedNoReparse(const std::wstring& src_path,
                                              const std::wstring& dst_path,
                                              bool has_max_bytes,
                                              uint64_t max_bytes,
                                              const std::atomic<bool>* alive);
  static bool CopyFileAtomicNoReparse(const std::wstring& src_path,
                                      const std::wstring& dst_path,
                                      const std::atomic<bool>* alive);

  // Staging directory validation, creation, and deletion.
  static bool IsValidTempCleanupDir(const std::wstring& cleanup_dir_path,
                                    const std::wstring& required_prefix,
                                    std::wstring* out_canonical_dir);
  static bool IsValidShareCleanupDir(const std::wstring& cleanup_dir_path,
                                     std::wstring* out_canonical_dir);
  static bool ValidateAllStagedFilesInCleanupDir(
      const std::vector<std::wstring>& paths,
      const std::wstring& cleanup_dir_path,
      std::vector<std::wstring>* out_validated_files,
      std::wstring* out_validated_cleanup_dir);
  static bool DeleteDirectoryRecursive(const std::wstring& dir_path);
  static std::wstring CreatePrivateDragStagingDir();
  static std::wstring CreatePrivateImportStagingDir();
  static void CleanupShareTempDir(const std::wstring& cleanup_dir_path);
  static void CleanupDragTempDir(const std::wstring& dir_path);
  static void SweepStaleShareTempDirs(bool include_drag_dirs = true);

  // Export filename sanitization and deduplication (UTF-16 length <= 180).
  static std::wstring SanitizeExportFileName(const std::wstring& raw_name);
  static std::wstring DeduplicateExportFileName(
      const std::wstring& sanitized,
      std::set<std::wstring>* used_lower);
};

}  // namespace tamalock

#endif  // RUNNER_PLATFORM_BRIDGE_WINDOWS_PATH_GUARD_H_
