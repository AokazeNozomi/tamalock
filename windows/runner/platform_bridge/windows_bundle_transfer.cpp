#include "windows_bundle_transfer.h"

#pragma warning(push)
#pragma warning(disable : 4201)
#include <shlobj.h>
#pragma warning(pop)

#include <cwchar>
#include <set>
#include <utility>

#include "windows_path_guard.h"

namespace tamalock {
namespace {

constexpr uint64_t kMaxManifestBytes = 2ULL * 1024ULL * 1024ULL;

bool CopyBundleAllowlistedImpl(const std::wstring& src_dir,
                               const std::wstring& dst_dir,
                               const std::atomic<bool>* alive) {
  if (alive != nullptr && !alive->load(std::memory_order_acquire)) {
    return false;
  }
  const int mk = ::SHCreateDirectoryExW(nullptr, dst_dir.c_str(), nullptr);
  if (mk != ERROR_SUCCESS && mk != ERROR_ALREADY_EXISTS &&
      mk != ERROR_FILE_EXISTS) {
    return false;
  }

  // Strictly copy manifest.tml (regular non-reparse, <= 2 MiB).
  if (!WindowsPathGuard::CopyRegularFileBoundedNoReparse(
          WindowsPathGuard::JoinPath(src_dir, L"manifest.tml"),
          WindowsPathGuard::JoinPath(dst_dir, L"manifest.tml"),
          /*has_max_bytes=*/true, kMaxManifestBytes, alive)) {
    return false;
  }

  static constexpr const wchar_t* kAllowedSubdirs[] = {L"items", L"thumbs",
                                                       L"subs", L"meta"};
  for (const wchar_t* sub_name : kAllowedSubdirs) {
    if (alive != nullptr && !alive->load(std::memory_order_acquire)) {
      return false;
    }
    const std::wstring src_sub = WindowsPathGuard::JoinPath(src_dir, sub_name);
    const DWORD sub_attrs = ::GetFileAttributesW(src_sub.c_str());
    if (sub_attrs == INVALID_FILE_ATTRIBUTES) {
      continue;
    }
    if ((sub_attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0 ||
        (sub_attrs & FILE_ATTRIBUTE_DIRECTORY) == 0) {
      return false;
    }
    std::wstring canon_sub;
    if (!WindowsPathGuard::CanonicalizeExistingDir(
            src_sub, /*reject_reparse_point=*/true, &canon_sub)) {
      return false;
    }
    const std::wstring dst_sub = WindowsPathGuard::JoinPath(dst_dir, sub_name);
    if (::CreateDirectoryW(dst_sub.c_str(), nullptr) == FALSE &&
        ::GetLastError() != ERROR_ALREADY_EXISTS) {
      return false;
    }
    const std::wstring pattern = WindowsPathGuard::JoinPath(canon_sub, L"*");
    WIN32_FIND_DATAW find_data{};
    HANDLE find_handle = ::FindFirstFileW(pattern.c_str(), &find_data);
    if (find_handle == INVALID_HANDLE_VALUE) {
      if (::GetLastError() == ERROR_FILE_NOT_FOUND) {
        continue;
      }
      return false;
    }
    bool sub_ok = true;
    do {
      if (alive != nullptr && !alive->load(std::memory_order_acquire)) {
        sub_ok = false;
        break;
      }
      const std::wstring entry_name(find_data.cFileName);
      if (entry_name == L"." || entry_name == L"..") {
        continue;
      }
      if ((find_data.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0 ||
          (find_data.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0) {
        continue;
      }
      if (!WindowsPathGuard::CopyRegularFileBoundedNoReparse(
              WindowsPathGuard::JoinPath(canon_sub, entry_name),
              WindowsPathGuard::JoinPath(dst_sub, entry_name),
              /*has_max_bytes=*/false, 0ULL, alive)) {
        sub_ok = false;
        break;
      }
    } while (::FindNextFileW(find_handle, &find_data) != FALSE);
    ::FindClose(find_handle);
    if (!sub_ok) {
      return false;
    }
  }
  return true;
}

}  // namespace

bool WindowsBundleTransfer::ValidateAuthorizedBundleSource(
    const std::wstring& source_path,
    const std::vector<std::wstring>& authorized_roots,
    std::wstring* out_canonical_source) {
  if (source_path.empty() || authorized_roots.empty()) {
    return false;
  }
  const DWORD src_attrs = ::GetFileAttributesW(source_path.c_str());
  if (src_attrs == INVALID_FILE_ATTRIBUTES ||
      (src_attrs & FILE_ATTRIBUTE_DIRECTORY) == 0 ||
      (src_attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0) {
    return false;
  }
  std::wstring canon_source;
  if (!WindowsPathGuard::CanonicalizeExistingDir(
          source_path, /*reject_reparse_point=*/true, &canon_source)) {
    return false;
  }
  const std::wstring leaf = WindowsPathGuard::BaseName(canon_source);
  if (!WindowsPathGuard::EndsWithInsensitive(leaf, L".tamalock")) {
    return false;
  }
  const std::wstring canon_parent =
      WindowsPathGuard::ParentDirPath(canon_source);
  if (canon_parent.empty()) {
    return false;
  }
  bool authorized = false;
  for (const auto& root : authorized_roots) {
    if (root.empty()) {
      continue;
    }
    std::wstring canon_root;
    if (!WindowsPathGuard::CanonicalizeExistingDir(
            root, /*reject_reparse_point=*/true, &canon_root)) {
      continue;
    }
    if (WindowsPathGuard::EqualsPathInsensitive(canon_parent, canon_root)) {
      authorized = true;
      break;
    }
  }
  if (!authorized) {
    return false;
  }
  const std::wstring manifest_path =
      WindowsPathGuard::JoinPath(canon_source, L"manifest.tml");
  const DWORD manifest_attrs = ::GetFileAttributesW(manifest_path.c_str());
  if (manifest_attrs == INVALID_FILE_ATTRIBUTES ||
      (manifest_attrs & FILE_ATTRIBUTE_DIRECTORY) != 0 ||
      (manifest_attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0) {
    return false;
  }
  if (out_canonical_source != nullptr) {
    *out_canonical_source = std::move(canon_source);
  }
  return true;
}

bool WindowsBundleTransfer::ExportBundleToDestination(
    const std::wstring& source_path,
    const std::wstring& dest_root,
    const std::wstring& suggested_name,
    const std::vector<std::wstring>& authorized_roots,
    const std::atomic<bool>* alive) {
  if (dest_root.empty() ||
      (alive != nullptr && !alive->load(std::memory_order_acquire))) {
    return false;
  }
  std::wstring canon_source;
  if (!ValidateAuthorizedBundleSource(source_path, authorized_roots,
                                      &canon_source)) {
    return false;
  }

  std::wstring bundle_name = WindowsPathGuard::SanitizeExportFileName(
      suggested_name.empty() ? std::wstring(L"Tamalock") : suggested_name);
  if (!WindowsPathGuard::EndsWithInsensitive(bundle_name, L".tamalock")) {
    bundle_name.append(L".tamalock");
  }

  const std::wstring norm_dest_root =
      WindowsPathGuard::NormalizeFullPath(dest_root);
  const std::wstring dest_bundle =
      WindowsPathGuard::JoinPath(norm_dest_root, bundle_name);

  // Reject exporting onto source_path itself or anywhere inside source_path.
  if (WindowsPathGuard::IsSubpathOf(dest_bundle, canon_source)) {
    return false;
  }
  std::wstring canon_dest_root;
  if (WindowsPathGuard::CanonicalizeExistingDir(
          dest_root, /*reject_reparse_point=*/false, &canon_dest_root)) {
    const std::wstring canon_dest_bundle =
        WindowsPathGuard::JoinPath(canon_dest_root, bundle_name);
    if (WindowsPathGuard::IsSubpathOf(canon_dest_bundle, canon_source)) {
      return false;
    }
  }

  // Reject existing destination reparse points or non-directory targets.
  const DWORD existing_dest_attrs = ::GetFileAttributesW(dest_bundle.c_str());
  if (existing_dest_attrs != INVALID_FILE_ATTRIBUTES) {
    if ((existing_dest_attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0 ||
        (existing_dest_attrs & FILE_ATTRIBUTE_DIRECTORY) == 0) {
      return false;
    }
  }

  // Stage copy into a fresh sibling temp directory inside dest_root.
  std::wstring staging_dir;
  bool created_staging = false;
  for (int attempt = 0; attempt < 4; ++attempt) {
    wchar_t nonce_buf[48] = {};
    ::swprintf_s(nonce_buf, sizeof(nonce_buf) / sizeof(nonce_buf[0]),
                 L".tamalock_export_%016llx.tmp",
                 static_cast<unsigned long long>(
                     WindowsPathGuard::GenerateRandomNonce64()));
    staging_dir = WindowsPathGuard::JoinPath(norm_dest_root, nonce_buf);
    if (::CreateDirectoryW(staging_dir.c_str(), nullptr) != FALSE) {
      created_staging = true;
      break;
    }
    if (::GetLastError() != ERROR_ALREADY_EXISTS) {
      return false;
    }
  }
  if (!created_staging) {
    return false;
  }

  if (!CopyBundleAllowlistedImpl(canon_source, staging_dir, alive)) {
    WindowsPathGuard::DeleteDirectoryRecursive(staging_dir);
    return false;
  }

  if (alive != nullptr && !alive->load(std::memory_order_acquire)) {
    WindowsPathGuard::DeleteDirectoryRecursive(staging_dir);
    return false;
  }

  // Atomically swap staging_dir into dest_bundle.
  const DWORD pre_swap_attrs = ::GetFileAttributesW(dest_bundle.c_str());
  if (pre_swap_attrs != INVALID_FILE_ATTRIBUTES) {
    if ((pre_swap_attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0 ||
        (pre_swap_attrs & FILE_ATTRIBUTE_DIRECTORY) == 0) {
      WindowsPathGuard::DeleteDirectoryRecursive(staging_dir);
      return false;
    }
    wchar_t bak_buf[48] = {};
    ::swprintf_s(bak_buf, sizeof(bak_buf) / sizeof(bak_buf[0]),
                 L".tamalock_export_%016llx.bak",
                 static_cast<unsigned long long>(
                     WindowsPathGuard::GenerateRandomNonce64()));
    const std::wstring backup_dir =
        WindowsPathGuard::JoinPath(norm_dest_root, bak_buf);
    if (::MoveFileW(dest_bundle.c_str(), backup_dir.c_str()) == FALSE) {
      WindowsPathGuard::DeleteDirectoryRecursive(staging_dir);
      return false;
    }
    if (::MoveFileW(staging_dir.c_str(), dest_bundle.c_str()) == FALSE) {
      ::MoveFileW(backup_dir.c_str(), dest_bundle.c_str());
      WindowsPathGuard::DeleteDirectoryRecursive(staging_dir);
      return false;
    }
    WindowsPathGuard::DeleteDirectoryRecursive(backup_dir);
    return true;
  }

  if (::MoveFileW(staging_dir.c_str(), dest_bundle.c_str()) == FALSE) {
    WindowsPathGuard::DeleteDirectoryRecursive(staging_dir);
    return false;
  }
  return true;
}

bool WindowsBundleTransfer::WriteDecryptedFilesToDestination(
    const ShareDestination& destination,
    const std::vector<MemoryFileToSave>& files,
    const std::atomic<bool>* alive) {
  if (files.empty() || destination.path.empty() ||
      (alive != nullptr && !alive->load(std::memory_order_acquire))) {
    return false;
  }
  if (destination.is_single_file) {
    return WindowsPathGuard::WriteBytesAtomicNoReparse(destination.path,
                                                       files[0].bytes, alive);
  }

  std::set<std::wstring> used_names;
  bool any_saved = false;
  for (const auto& file : files) {
    if (alive != nullptr && !alive->load(std::memory_order_acquire)) {
      return false;
    }
    const std::wstring unique_name =
        WindowsPathGuard::DeduplicateExportFileName(file.name, &used_names);
    const std::wstring target =
        WindowsPathGuard::JoinPath(destination.path, unique_name);
    if (WindowsPathGuard::WriteBytesAtomicNoReparse(target, file.bytes,
                                                    alive)) {
      any_saved = true;
    }
  }
  return any_saved;
}

bool WindowsBundleTransfer::CopyStagedFilesToDestination(
    const ShareDestination& destination,
    const std::vector<std::wstring>& paths,
    const std::wstring& cleanup_dir_path,
    const std::atomic<bool>* alive) {
  // Always recursively clean up the validated %TEMP%\tamalock_share_* staging
  // directory on every exit path (success, cancel, abort, or failure).
  WindowsPathGuard::ScopedShareCleanupDir cleanup_guard(cleanup_dir_path);

  if (destination.path.empty() ||
      (alive != nullptr && !alive->load(std::memory_order_acquire))) {
    return false;
  }
  std::vector<std::wstring> validated_files;
  if (!WindowsPathGuard::ValidateAllStagedFilesInCleanupDir(
          paths, cleanup_dir_path, &validated_files, nullptr) ||
      validated_files.empty()) {
    return false;
  }
  if (destination.is_single_file) {
    return WindowsPathGuard::CopyFileAtomicNoReparse(validated_files[0],
                                                     destination.path, alive);
  }

  std::set<std::wstring> used_names;
  bool any_saved = false;
  for (const auto& src : validated_files) {
    if (alive != nullptr && !alive->load(std::memory_order_acquire)) {
      return false;
    }
    const std::wstring unique_name = WindowsPathGuard::DeduplicateExportFileName(
        WindowsPathGuard::BaseName(src), &used_names);
    const std::wstring target =
        WindowsPathGuard::JoinPath(destination.path, unique_name);
    if (WindowsPathGuard::CopyFileAtomicNoReparse(src, target, alive)) {
      any_saved = true;
    }
  }
  return any_saved;
}

void WindowsBundleTransfer::ZeroMemoryFiles(
    std::vector<MemoryFileToSave>* files) {
  if (files == nullptr) {
    return;
  }
  for (auto& entry : *files) {
    WindowsPathGuard::ZeroizeBytes(&entry.bytes);
  }
}

}  // namespace tamalock
