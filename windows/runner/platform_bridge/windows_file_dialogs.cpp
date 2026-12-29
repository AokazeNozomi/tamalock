#include "windows_file_dialogs.h"
#include "windows_com_helpers.h"

#pragma warning(push)
#pragma warning(disable : 4201)
#include <bcrypt.h>
#include <objbase.h>
#include <sddl.h>
#include <shlobj.h>
#include <shobjidl.h>
#pragma warning(pop)

#include <cstdio>
#include <cwctype>
#include <set>
#include <utility>

namespace tamalock {
namespace {

uint64_t GenerateRandomNonce64() {
  uint64_t nonce = 0;
  if (::BCryptGenRandom(nullptr, reinterpret_cast<PUCHAR>(&nonce),
                        static_cast<ULONG>(sizeof(nonce)),
                        BCRYPT_USE_SYSTEM_PREFERRED_RNG) == 0 &&
      nonce != 0) {
    return nonce;
  }
  const uint64_t ticks = static_cast<uint64_t>(::GetTickCount64());
  const uint64_t pid = static_cast<uint64_t>(::GetCurrentProcessId());
  const uint64_t tid = static_cast<uint64_t>(::GetCurrentThreadId());
  return (ticks << 16) ^ (pid << 8) ^ tid ^ 0x9E3779B97F4A7C15ULL;
}

std::wstring ToLowerWide(const std::wstring& value) {
  std::wstring out = value;
  for (wchar_t& ch : out) {
    ch = static_cast<wchar_t>(std::towlower(ch));
  }
  return out;
}

std::wstring JoinPath(const std::wstring& base, const std::wstring& child) {
  if (base.empty()) {
    return child;
  }
  std::wstring result = base;
  if (result.back() != L'\\' && result.back() != L'/') {
    result.push_back(L'\\');
  }
  result.append(child);
  return result;
}

std::wstring StripTrailingSlashes(std::wstring path) {
  while (path.size() > 1 && (path.back() == L'\\' || path.back() == L'/')) {
    // Preserve drive root "C:\" or extended drive root "\\?\C:\".
    if (path.size() == 3 && std::iswalpha(path[0]) != 0 && path[1] == L':') {
      break;
    }
    if (path.size() == 7 && path.compare(0, 4, L"\\\\?\\") == 0 &&
        std::iswalpha(path[4]) != 0 && path[5] == L':') {
      break;
    }
    path.pop_back();
  }
  return path;
}

std::wstring StripExtendedPrefix(std::wstring path) {
  if (path.size() >= 4 && path.compare(0, 4, L"\\\\?\\") == 0) {
    if (path.size() >= 8 &&
        ToLowerWide(path.substr(0, 8)) == L"\\\\?\\unc\\") {
      return L"\\\\" + path.substr(8);
    }
    return path.substr(4);
  }
  return path;
}

std::wstring NormalizeFullPath(const std::wstring& raw) {
  if (raw.empty()) {
    return std::wstring();
  }
  const DWORD needed = ::GetFullPathNameW(raw.c_str(), 0, nullptr, nullptr);
  if (needed == 0) {
    return StripTrailingSlashes(raw);
  }
  std::wstring buf(static_cast<size_t>(needed), L'\0');
  const DWORD written =
      ::GetFullPathNameW(raw.c_str(), needed, buf.data(), nullptr);
  if (written == 0 || written >= needed) {
    return StripTrailingSlashes(raw);
  }
  buf.resize(static_cast<size_t>(written));
  return StripTrailingSlashes(StripExtendedPrefix(std::move(buf)));
}

bool CanonicalizeExistingDir(const std::wstring& dir_path,
                             bool reject_reparse_point,
                             std::wstring* out_canonical) {
  if (dir_path.empty() || out_canonical == nullptr) {
    return false;
  }
  out_canonical->clear();

  const DWORD flags =
      FILE_FLAG_BACKUP_SEMANTICS |
      (reject_reparse_point ? FILE_FLAG_OPEN_REPARSE_POINT : 0U);
  HANDLE handle = ::CreateFileW(
      dir_path.c_str(), FILE_READ_ATTRIBUTES,
      FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
      OPEN_EXISTING, flags, nullptr);
  if (handle == INVALID_HANDLE_VALUE) {
    return false;
  }

  BY_HANDLE_FILE_INFORMATION info{};
  if (::GetFileInformationByHandle(handle, &info) == FALSE ||
      (info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) == 0 ||
      (reject_reparse_point &&
       (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0)) {
    ::CloseHandle(handle);
    return false;
  }

  const DWORD needed =
      ::GetFinalPathNameByHandleW(handle, nullptr, 0, FILE_NAME_NORMALIZED);
  if (needed == 0) {
    ::CloseHandle(handle);
    return false;
  }
  std::wstring buf(static_cast<size_t>(needed), L'\0');
  const DWORD written = ::GetFinalPathNameByHandleW(
      handle, buf.data(), needed, FILE_NAME_NORMALIZED);
  ::CloseHandle(handle);
  if (written == 0 || written >= needed) {
    return false;
  }
  buf.resize(static_cast<size_t>(written));
  *out_canonical = StripTrailingSlashes(StripExtendedPrefix(std::move(buf)));
  return !out_canonical->empty();
}

std::wstring GetTempDirPath() {
  const DWORD needed = ::GetTempPathW(0, nullptr);
  if (needed == 0) {
    return std::wstring();
  }
  std::wstring buf(static_cast<size_t>(needed), L'\0');
  const DWORD written = ::GetTempPathW(needed, buf.data());
  if (written == 0 || written >= needed) {
    return std::wstring();
  }
  buf.resize(static_cast<size_t>(written));
  return StripTrailingSlashes(std::move(buf));
}

std::wstring BaseName(const std::wstring& path) {
  const std::wstring trimmed = StripTrailingSlashes(path);
  const size_t sep = trimmed.find_last_of(L"\\/");
  if (sep == std::wstring::npos) {
    return trimmed;
  }
  return trimmed.substr(sep + 1);
}

std::wstring ParentDirPath(const std::wstring& path) {
  const std::wstring trimmed = StripTrailingSlashes(path);
  const size_t sep = trimmed.find_last_of(L"\\/");
  if (sep == std::wstring::npos) {
    return std::wstring();
  }
  if (sep == 2 && std::iswalpha(trimmed[0]) != 0 && trimmed[1] == L':') {
    return trimmed.substr(0, 3);
  }
  return trimmed.substr(0, sep);
}

bool EqualsPathInsensitive(const std::wstring& raw_a,
                           const std::wstring& raw_b) {
  const std::wstring a = StripTrailingSlashes(raw_a);
  const std::wstring b = StripTrailingSlashes(raw_b);
  if (a.size() != b.size()) {
    return false;
  }
  for (size_t i = 0; i < a.size(); ++i) {
    wchar_t ca = static_cast<wchar_t>(std::towlower(a[i]));
    wchar_t cb = static_cast<wchar_t>(std::towlower(b[i]));
    if (ca == L'/') ca = L'\\';
    if (cb == L'/') cb = L'\\';
    if (ca != cb) {
      return false;
    }
  }
  return true;
}

bool CanonicalizeExistingRegularFile(const std::wstring& file_path,
                                     std::wstring* out_canonical) {
  if (file_path.empty() || out_canonical == nullptr) {
    return false;
  }
  out_canonical->clear();

  HANDLE handle = ::CreateFileW(
      file_path.c_str(), FILE_READ_ATTRIBUTES,
      FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
      OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
  if (handle == INVALID_HANDLE_VALUE) {
    return false;
  }

  BY_HANDLE_FILE_INFORMATION info{};
  if (::GetFileInformationByHandle(handle, &info) == FALSE ||
      (info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0 ||
      (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0) {
    ::CloseHandle(handle);
    return false;
  }

  const DWORD needed =
      ::GetFinalPathNameByHandleW(handle, nullptr, 0, FILE_NAME_NORMALIZED);
  if (needed == 0) {
    ::CloseHandle(handle);
    return false;
  }
  std::wstring buf(static_cast<size_t>(needed), L'\0');
  const DWORD written = ::GetFinalPathNameByHandleW(
      handle, buf.data(), needed, FILE_NAME_NORMALIZED);
  ::CloseHandle(handle);
  if (written == 0 || written >= needed) {
    return false;
  }
  buf.resize(static_cast<size_t>(written));
  *out_canonical = StripTrailingSlashes(StripExtendedPrefix(std::move(buf)));
  return !out_canonical->empty();
}

bool StartsWithInsensitive(const std::wstring& value,
                           const std::wstring& prefix) {
  if (value.size() < prefix.size()) {
    return false;
  }
  for (size_t i = 0; i < prefix.size(); ++i) {
    if (std::towlower(value[i]) != std::towlower(prefix[i])) {
      return false;
    }
  }
  return true;
}

bool EndsWithInsensitive(const std::wstring& value,
                         const std::wstring& suffix) {
  if (value.size() < suffix.size()) {
    return false;
  }
  const size_t offset = value.size() - suffix.size();
  for (size_t i = 0; i < suffix.size(); ++i) {
    if (std::towlower(value[offset + i]) != std::towlower(suffix[i])) {
      return false;
    }
  }
  return true;
}

bool IsSubpathOf(const std::wstring& raw_candidate,
                 const std::wstring& raw_root) {
  const std::wstring candidate = StripTrailingSlashes(raw_candidate);
  const std::wstring root = StripTrailingSlashes(raw_root);
  if (root.empty() || candidate.size() < root.size()) {
    return false;
  }
  for (size_t i = 0; i < root.size(); ++i) {
    wchar_t a = static_cast<wchar_t>(std::towlower(candidate[i]));
    wchar_t b = static_cast<wchar_t>(std::towlower(root[i]));
    if (a == L'/') a = L'\\';
    if (b == L'/') b = L'\\';
    if (a != b) {
      return false;
    }
  }
  if (candidate.size() == root.size()) {
    return true;
  }
  // If root already ends with a drive slash (e.g. "C:\"), candidate[root.size() - 1]
  // was the separator and any longer matching path is strictly inside root.
  if (root.back() == L'\\' || root.back() == L'/') {
    return true;
  }
  const wchar_t next = candidate[root.size()];
  return next == L'\\' || next == L'/';
}

bool IsWindowsReservedDeviceName(const std::wstring& name) {
  const size_t dot = name.find(L'.');
  std::wstring stem = (dot == std::wstring::npos) ? name : name.substr(0, dot);
  while (!stem.empty() && stem.back() == L' ') {
    stem.pop_back();
  }
  const std::wstring upper = [&stem]() {
    std::wstring u = stem;
    for (wchar_t& ch : u) {
      ch = static_cast<wchar_t>(std::towupper(ch));
    }
    return u;
  }();

  if (upper == L"CON" || upper == L"PRN" || upper == L"AUX" ||
      upper == L"NUL") {
    return true;
  }
  if (upper.size() == 4 &&
      (upper.compare(0, 3, L"COM") == 0 || upper.compare(0, 3, L"LPT") == 0) &&
      upper[3] >= L'1' && upper[3] <= L'9') {
    return true;
  }
  return false;
}

bool IsValidTempCleanupDir(const std::wstring& cleanup_dir_path,
                           const std::wstring& required_prefix,
                           std::wstring* out_canonical_dir) {
  if (cleanup_dir_path.empty() || required_prefix.empty()) {
    return false;
  }
  const DWORD raw_attrs = ::GetFileAttributesW(cleanup_dir_path.c_str());
  if (raw_attrs == INVALID_FILE_ATTRIBUTES ||
      (raw_attrs & FILE_ATTRIBUTE_DIRECTORY) == 0 ||
      (raw_attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0) {
    return false;
  }

  const std::wstring temp_raw = GetTempDirPath();
  std::wstring canon_temp;
  std::wstring canon_dir;
  if (!CanonicalizeExistingDir(temp_raw, /*reject_reparse_point=*/false,
                               &canon_temp) ||
      !CanonicalizeExistingDir(cleanup_dir_path, /*reject_reparse_point=*/true,
                               &canon_dir)) {
    return false;
  }

  // Require strict containment directly inside %TEMP% with the expected leaf
  // prefix.
  if (canon_dir.size() <= canon_temp.size() ||
      !IsSubpathOf(canon_dir, canon_temp)) {
    return false;
  }

  size_t rel_start = canon_temp.size();
  while (rel_start < canon_dir.size() &&
         (canon_dir[rel_start] == L'\\' || canon_dir[rel_start] == L'/')) {
    ++rel_start;
  }
  const std::wstring leaf = canon_dir.substr(rel_start);
  if (leaf.empty() || leaf.find_first_of(L"\\/") != std::wstring::npos ||
      !StartsWithInsensitive(leaf, required_prefix)) {
    return false;
  }

  if (out_canonical_dir != nullptr) {
    *out_canonical_dir = std::move(canon_dir);
  }
  return true;
}

bool IsValidShareCleanupDir(const std::wstring& cleanup_dir_path,
                            std::wstring* out_canonical_dir) {
  return IsValidTempCleanupDir(cleanup_dir_path, L"tamalock_share_",
                               out_canonical_dir);
}

bool ValidateAllStagedFilesInCleanupDir(
    const std::vector<std::wstring>& paths,
    const std::wstring& cleanup_dir_path,
    std::vector<std::wstring>* out_validated_files,
    std::wstring* out_validated_cleanup_dir) {
  if (out_validated_files != nullptr) {
    out_validated_files->clear();
  }
  if (out_validated_cleanup_dir != nullptr) {
    out_validated_cleanup_dir->clear();
  }
  std::wstring canon_cleanup;
  if (!IsValidShareCleanupDir(cleanup_dir_path, &canon_cleanup) ||
      paths.empty()) {
    return false;
  }

  std::vector<std::wstring> validated;
  validated.reserve(paths.size());
  for (const auto& path : paths) {
    if (path.empty()) {
      return false;
    }
    const DWORD raw_attrs = ::GetFileAttributesW(path.c_str());
    if (raw_attrs == INVALID_FILE_ATTRIBUTES ||
        (raw_attrs & FILE_ATTRIBUTE_DIRECTORY) != 0 ||
        (raw_attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0) {
      return false;
    }
    std::wstring canon_file;
    if (!CanonicalizeExistingRegularFile(path, &canon_file)) {
      return false;
    }
    if (canon_file.size() <= canon_cleanup.size() ||
        !IsSubpathOf(canon_file, canon_cleanup)) {
      return false;
    }
    // Reject any reparse point along the raw ancestor chain up to cleanup dir.
    std::wstring cur = ParentDirPath(path);
    while (!cur.empty()) {
      const DWORD dir_attrs = ::GetFileAttributesW(cur.c_str());
      if (dir_attrs == INVALID_FILE_ATTRIBUTES ||
          (dir_attrs & FILE_ATTRIBUTE_DIRECTORY) == 0 ||
          (dir_attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0) {
        return false;
      }
      std::wstring canon_cur;
      if (!CanonicalizeExistingDir(cur, /*reject_reparse_point=*/true,
                                   &canon_cur)) {
        return false;
      }
      if (EqualsPathInsensitive(canon_cur, canon_cleanup)) {
        break;
      }
      const std::wstring next_parent = ParentDirPath(cur);
      if (next_parent.empty() || EqualsPathInsensitive(next_parent, cur)) {
        return false;
      }
      cur = next_parent;
    }
    validated.push_back(std::move(canon_file));
  }

  if (out_validated_files != nullptr) {
    *out_validated_files = std::move(validated);
  }
  if (out_validated_cleanup_dir != nullptr) {
    *out_validated_cleanup_dir = std::move(canon_cleanup);
  }
  return true;
}

constexpr uint64_t kMaxManifestBytes = 2ULL * 1024ULL * 1024ULL;

bool ValidateAuthorizedBundleSource(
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
  if (!CanonicalizeExistingDir(source_path, /*reject_reparse_point=*/true,
                               &canon_source)) {
    return false;
  }
  const std::wstring leaf = BaseName(canon_source);
  if (!EndsWithInsensitive(leaf, L".tamalock")) {
    return false;
  }
  const std::wstring canon_parent = ParentDirPath(canon_source);
  if (canon_parent.empty()) {
    return false;
  }
  bool authorized = false;
  for (const auto& root : authorized_roots) {
    if (root.empty()) {
      continue;
    }
    std::wstring canon_root;
    if (!CanonicalizeExistingDir(root, /*reject_reparse_point=*/true,
                                 &canon_root)) {
      continue;
    }
    if (EqualsPathInsensitive(canon_parent, canon_root)) {
      authorized = true;
      break;
    }
  }
  if (!authorized) {
    return false;
  }
  const std::wstring manifest_path = JoinPath(canon_source, L"manifest.tml");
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

class ScopedCleanupDir {
 public:
  explicit ScopedCleanupDir(std::wstring path) : path_(std::move(path)) {}
  ~ScopedCleanupDir() {
    std::wstring validated_dir;
    if (IsValidShareCleanupDir(path_, &validated_dir)) {
      WindowsFileDialogs::DeleteDirectoryRecursive(validated_dir);
    }
  }

  ScopedCleanupDir(const ScopedCleanupDir&) = delete;
  ScopedCleanupDir& operator=(const ScopedCleanupDir&) = delete;

 private:
  std::wstring path_;
};

bool RejectExistingReparseOrDir(const std::wstring& file_path) {
  if (file_path.empty()) {
    return false;
  }
  HANDLE existing = ::CreateFileW(
      file_path.c_str(), FILE_READ_ATTRIBUTES,
      FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
      OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
  if (existing == INVALID_HANDLE_VALUE) {
    return ::GetLastError() == ERROR_FILE_NOT_FOUND;
  }
  BY_HANDLE_FILE_INFORMATION info{};
  const BOOL got_info = ::GetFileInformationByHandle(existing, &info);
  ::CloseHandle(existing);
  if (got_info == FALSE) {
    return false;
  }
  return (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) == 0 &&
         (info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) == 0;
}

HANDLE CreateTempSiblingNoReparse(const std::wstring& target_path,
                                  std::wstring* out_temp_path) {
  if (out_temp_path == nullptr || target_path.empty()) {
    return INVALID_HANDLE_VALUE;
  }
  out_temp_path->clear();
  const std::wstring parent = ParentDirPath(target_path);
  for (int attempt = 0; attempt < 8; ++attempt) {
    wchar_t nonce_buf[64] = {};
    if (::swprintf_s(nonce_buf, sizeof(nonce_buf) / sizeof(nonce_buf[0]),
                     L".tamalock_tmp_%016llx%016llx",
                     static_cast<unsigned long long>(GenerateRandomNonce64()),
                     static_cast<unsigned long long>(GenerateRandomNonce64())) <
        0) {
      return INVALID_HANDLE_VALUE;
    }
    const std::wstring candidate =
        parent.empty() ? std::wstring(nonce_buf) : JoinPath(parent, nonce_buf);
    HANDLE handle = ::CreateFileW(
        candidate.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_NEW,
        FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
    if (handle != INVALID_HANDLE_VALUE) {
      BY_HANDLE_FILE_INFORMATION info{};
      if (::GetFileInformationByHandle(handle, &info) == FALSE ||
          (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0 ||
          (info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0) {
        ::CloseHandle(handle);
        ::DeleteFileW(candidate.c_str());
        return INVALID_HANDLE_VALUE;
      }
      *out_temp_path = candidate;
      return handle;
    }
    const DWORD err = ::GetLastError();
    if (err != ERROR_FILE_EXISTS && err != ERROR_ALREADY_EXISTS) {
      return INVALID_HANDLE_VALUE;
    }
  }
  return INVALID_HANDLE_VALUE;
}

bool WriteBytesToFile(const std::wstring& file_path,
                      const std::vector<uint8_t>& bytes,
                      const std::atomic<bool>* alive = nullptr) {
  if ((alive != nullptr && !alive->load(std::memory_order_acquire)) ||
      !RejectExistingReparseOrDir(file_path)) {
    return false;
  }

  std::wstring temp_path;
  HANDLE file = CreateTempSiblingNoReparse(file_path, &temp_path);
  if (file == INVALID_HANDLE_VALUE) {
    return false;
  }

  bool ok = true;
  size_t offset = 0;
  while (offset < bytes.size()) {
    if (alive != nullptr && !alive->load(std::memory_order_acquire)) {
      ok = false;
      break;
    }
    const size_t remaining = bytes.size() - offset;
    const DWORD chunk = static_cast<DWORD>(
        remaining > (1024U * 1024U) ? (1024U * 1024U) : remaining);
    DWORD written = 0;
    if (::WriteFile(file, bytes.data() + offset, chunk, &written, nullptr) ==
            FALSE ||
        written == 0) {
      ok = false;
      break;
    }
    offset += static_cast<size_t>(written);
  }
  if (ok) {
    ::FlushFileBuffers(file);
  }
  ::CloseHandle(file);

  if (!ok || (alive != nullptr && !alive->load(std::memory_order_acquire)) ||
      !RejectExistingReparseOrDir(file_path)) {
    ::DeleteFileW(temp_path.c_str());
    return false;
  }

  if (::MoveFileExW(temp_path.c_str(), file_path.c_str(),
                    MOVEFILE_REPLACE_EXISTING) == FALSE) {
    ::DeleteFileW(temp_path.c_str());
    return false;
  }
  return true;
}

bool CopySourceFileToHandle(const std::wstring& src_path,
                            HANDLE out_handle,
                            bool has_max_bytes,
                            uint64_t max_bytes,
                            const std::atomic<bool>* alive) {
  if (out_handle == INVALID_HANDLE_VALUE ||
      (alive != nullptr && !alive->load(std::memory_order_acquire))) {
    return false;
  }
  HANDLE in_handle = ::CreateFileW(
      src_path.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING,
      FILE_FLAG_OPEN_REPARSE_POINT | FILE_FLAG_SEQUENTIAL_SCAN, nullptr);
  if (in_handle == INVALID_HANDLE_VALUE) {
    return false;
  }
  BY_HANDLE_FILE_INFORMATION info{};
  if (::GetFileInformationByHandle(in_handle, &info) == FALSE ||
      (info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0 ||
      (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0) {
    ::CloseHandle(in_handle);
    return false;
  }
  LARGE_INTEGER file_size{};
  if (::GetFileSizeEx(in_handle, &file_size) == FALSE ||
      file_size.QuadPart < 0 ||
      (has_max_bytes &&
       static_cast<uint64_t>(file_size.QuadPart) > max_bytes)) {
    ::CloseHandle(in_handle);
    return false;
  }

  std::vector<uint8_t> buf(65536U);
  uint64_t total = 0;
  bool ok = true;
  for (;;) {
    if (alive != nullptr && !alive->load(std::memory_order_acquire)) {
      ok = false;
      break;
    }
    DWORD read_bytes = 0;
    if (::ReadFile(in_handle, buf.data(), static_cast<DWORD>(buf.size()),
                   &read_bytes, nullptr) == FALSE) {
      ok = false;
      break;
    }
    if (read_bytes == 0) {
      break;
    }
    total += static_cast<uint64_t>(read_bytes);
    if (has_max_bytes && total > max_bytes) {
      ok = false;
      break;
    }
    DWORD offset = 0;
    while (offset < read_bytes) {
      DWORD written = 0;
      if (::WriteFile(out_handle, buf.data() + offset, read_bytes - offset,
                      &written, nullptr) == FALSE ||
          written == 0) {
        ok = false;
        break;
      }
      offset += written;
    }
    if (!ok) {
      break;
    }
  }
  if (ok) {
    ::FlushFileBuffers(out_handle);
  }
  ::SecureZeroMemory(buf.data(), buf.size());
  ::CloseHandle(in_handle);
  return ok;
}

bool CopyRegularFileBoundedNoReparse(const std::wstring& src_path,
                                     const std::wstring& dst_path,
                                     bool has_max_bytes,
                                     uint64_t max_bytes,
                                     const std::atomic<bool>* alive) {
  if (alive != nullptr && !alive->load(std::memory_order_acquire)) {
    return false;
  }
  HANDLE out_handle = ::CreateFileW(
      dst_path.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_NEW,
      FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
  if (out_handle == INVALID_HANDLE_VALUE) {
    return false;
  }
  const bool ok = CopySourceFileToHandle(src_path, out_handle, has_max_bytes,
                                         max_bytes, alive);
  ::CloseHandle(out_handle);
  if (!ok) {
    ::DeleteFileW(dst_path.c_str());
  }
  return ok;
}

bool CopyFileAtomicNoReparse(const std::wstring& src_path,
                             const std::wstring& dst_path,
                             const std::atomic<bool>* alive) {
  if ((alive != nullptr && !alive->load(std::memory_order_acquire)) ||
      !RejectExistingReparseOrDir(dst_path)) {
    return false;
  }
  std::wstring temp_path;
  HANDLE out_handle = CreateTempSiblingNoReparse(dst_path, &temp_path);
  if (out_handle == INVALID_HANDLE_VALUE) {
    return false;
  }
  const bool ok = CopySourceFileToHandle(src_path, out_handle,
                                         /*has_max_bytes=*/false, 0ULL, alive);
  ::CloseHandle(out_handle);
  if (!ok || (alive != nullptr && !alive->load(std::memory_order_acquire)) ||
      !RejectExistingReparseOrDir(dst_path)) {
    ::DeleteFileW(temp_path.c_str());
    return false;
  }
  if (::MoveFileExW(temp_path.c_str(), dst_path.c_str(),
                    MOVEFILE_REPLACE_EXISTING) == FALSE) {
    ::DeleteFileW(temp_path.c_str());
    return false;
  }
  return true;
}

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
  if (!CopyRegularFileBoundedNoReparse(
          JoinPath(src_dir, L"manifest.tml"),
          JoinPath(dst_dir, L"manifest.tml"),
          /*has_max_bytes=*/true, kMaxManifestBytes, alive)) {
    return false;
  }

  static constexpr const wchar_t* kAllowedSubdirs[] = {L"items", L"thumbs",
                                                       L"subs", L"meta"};
  for (const wchar_t* sub_name : kAllowedSubdirs) {
    if (alive != nullptr && !alive->load(std::memory_order_acquire)) {
      return false;
    }
    const std::wstring src_sub = JoinPath(src_dir, sub_name);
    const DWORD sub_attrs = ::GetFileAttributesW(src_sub.c_str());
    if (sub_attrs == INVALID_FILE_ATTRIBUTES) {
      continue;
    }
    if ((sub_attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0 ||
        (sub_attrs & FILE_ATTRIBUTE_DIRECTORY) == 0) {
      return false;
    }
    std::wstring canon_sub;
    if (!CanonicalizeExistingDir(src_sub, /*reject_reparse_point=*/true,
                                 &canon_sub)) {
      return false;
    }
    const std::wstring dst_sub = JoinPath(dst_dir, sub_name);
    if (::CreateDirectoryW(dst_sub.c_str(), nullptr) == FALSE &&
        ::GetLastError() != ERROR_ALREADY_EXISTS) {
      return false;
    }
    const std::wstring pattern = JoinPath(canon_sub, L"*");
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
      if (!CopyRegularFileBoundedNoReparse(JoinPath(canon_sub, entry_name),
                                           JoinPath(dst_sub, entry_name),
                                           /*has_max_bytes=*/false, 0ULL,
                                           alive)) {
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

std::optional<std::wstring> PickFolderWithTitle(HWND owner_hwnd,
                                                const wchar_t* title) {
  ComPtr<IFileOpenDialog> dialog;
  if (FAILED(::CoCreateInstance(CLSID_FileOpenDialog, nullptr,
                                CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(dialog.Put())))) {
    return std::nullopt;
  }

  DWORD options = 0;
  if (SUCCEEDED(dialog->GetOptions(&options))) {
    dialog->SetOptions(options | FOS_PICKFOLDERS | FOS_FORCEFILESYSTEM |
                       FOS_PATHMUSTEXIST | FOS_NOCHANGEDIR);
  }
  if (title != nullptr) {
    dialog->SetTitle(title);
  }

  if (FAILED(dialog->Show(owner_hwnd))) {
    return std::nullopt;
  }

  ComPtr<IShellItem> item;
  if (FAILED(dialog->GetResult(item.Put())) || !item) {
    return std::nullopt;
  }

  PWSTR raw_path = nullptr;
  if (FAILED(item->GetDisplayName(SIGDN_FILESYSPATH, &raw_path)) ||
      raw_path == nullptr) {
    return std::nullopt;
  }

  std::wstring result(raw_path);
  ::CoTaskMemFree(raw_path);
  return result;
}

std::optional<std::wstring> PickSaveFilePath(HWND owner_hwnd,
                                             const std::wstring& default_name) {
  ComPtr<IFileSaveDialog> dialog;
  if (FAILED(::CoCreateInstance(CLSID_FileSaveDialog, nullptr,
                                CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(dialog.Put())))) {
    return std::nullopt;
  }

  DWORD options = 0;
  if (SUCCEEDED(dialog->GetOptions(&options))) {
    dialog->SetOptions(options | FOS_OVERWRITEPROMPT | FOS_FORCEFILESYSTEM |
                       FOS_NOCHANGEDIR);
  }
  dialog->SetTitle(L"Save Decrypted Copy");

  const std::wstring sanitized =
      WindowsFileDialogs::SanitizeExportFileName(default_name);
  dialog->SetFileName(sanitized.c_str());

  const COMDLG_FILTERSPEC all_files[] = {{L"All Files", L"*.*"}};
  dialog->SetFileTypes(1, all_files);

  if (FAILED(dialog->Show(owner_hwnd))) {
    return std::nullopt;
  }

  ComPtr<IShellItem> item;
  if (FAILED(dialog->GetResult(item.Put())) || !item) {
    return std::nullopt;
  }

  PWSTR raw_path = nullptr;
  if (FAILED(item->GetDisplayName(SIGDN_FILESYSPATH, &raw_path)) ||
      raw_path == nullptr) {
    return std::nullopt;
  }

  std::wstring result(raw_path);
  ::CoTaskMemFree(raw_path);
  return result;
}

bool DeleteDirectoryRecursiveImpl(const std::wstring& dir_path, int depth) {
  if (dir_path.size() <= 3 || depth > 32) {
    return false;
  }
  const DWORD attrs = ::GetFileAttributesW(dir_path.c_str());
  if (attrs == INVALID_FILE_ATTRIBUTES) {
    return true;
  }
  // Never traverse a reparse point root; reject at root level.
  if ((attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0) {
    if (depth == 0) {
      return false;
    }
    if ((attrs & FILE_ATTRIBUTE_DIRECTORY) != 0) {
      return ::RemoveDirectoryW(dir_path.c_str()) != FALSE;
    }
    return ::DeleteFileW(dir_path.c_str()) != FALSE;
  }
  if ((attrs & FILE_ATTRIBUTE_DIRECTORY) == 0) {
    ::SetFileAttributesW(dir_path.c_str(), FILE_ATTRIBUTE_NORMAL);
    return ::DeleteFileW(dir_path.c_str()) != FALSE;
  }

  const std::wstring pattern = JoinPath(dir_path, L"*");
  WIN32_FIND_DATAW find_data{};
  HANDLE find_handle = ::FindFirstFileW(pattern.c_str(), &find_data);
  if (find_handle != INVALID_HANDLE_VALUE) {
    do {
      const std::wstring name(find_data.cFileName);
      if (name == L"." || name == L"..") {
        continue;
      }
      const std::wstring entry = JoinPath(dir_path, name);
      if ((find_data.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0) {
        if ((find_data.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0) {
          ::RemoveDirectoryW(entry.c_str());
        } else {
          ::DeleteFileW(entry.c_str());
        }
      } else if ((find_data.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0) {
        DeleteDirectoryRecursiveImpl(entry, depth + 1);
      } else {
        ::SetFileAttributesW(entry.c_str(), FILE_ATTRIBUTE_NORMAL);
        ::DeleteFileW(entry.c_str());
      }
    } while (::FindNextFileW(find_handle, &find_data) != FALSE);
    ::FindClose(find_handle);
  }

  ::SetFileAttributesW(dir_path.c_str(), FILE_ATTRIBUTE_NORMAL);
  return ::RemoveDirectoryW(dir_path.c_str()) != FALSE;
}

}  // namespace

std::optional<std::wstring> WindowsFileDialogs::PickSyncedFolder(
    HWND owner_hwnd) {
  return PickFolderWithTitle(owner_hwnd, L"Select Synced Folder");
}

std::vector<std::wstring> WindowsFileDialogs::PickFiles(HWND owner_hwnd,
                                                        bool allow_multiple) {
  std::vector<std::wstring> paths;
  ComPtr<IFileOpenDialog> dialog;
  if (FAILED(::CoCreateInstance(CLSID_FileOpenDialog, nullptr,
                                CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(dialog.Put())))) {
    return paths;
  }

  DWORD options = 0;
  if (SUCCEEDED(dialog->GetOptions(&options))) {
    options |= FOS_FORCEFILESYSTEM | FOS_FILEMUSTEXIST | FOS_NOCHANGEDIR;
    if (allow_multiple) {
      options |= FOS_ALLOWMULTISELECT;
    }
    dialog->SetOptions(options);
  }
  dialog->SetTitle(L"Import into Tamalock");

  const COMDLG_FILTERSPEC filters[] = {
      {L"All Files", L"*.*"},
      {L"Photos",
       L"*.jpg;*.jpeg;*.png;*.webp;*.gif;*.heic;*.bmp;*.tif;*.tiff;*.avif"},
      {L"Videos", L"*.mp4;*.m4v;*.mov;*.mkv;*.webm;*.avi;*.wmv;*.ts"},
      {L"Audio", L"*.mp3;*.m4a;*.aac;*.flac;*.wav;*.ogg;*.opus;*.wma"},
      {L"Comics & PDFs", L"*.cbz;*.cbr;*.cb7;*.cbt;*.pdf;*.epub"},
  };
  dialog->SetFileTypes(static_cast<UINT>(sizeof(filters) / sizeof(filters[0])),
                       filters);

  if (FAILED(dialog->Show(owner_hwnd))) {
    return paths;
  }

  ComPtr<IShellItemArray> items;
  if (FAILED(dialog->GetResults(items.Put())) || !items) {
    return paths;
  }

  DWORD count = 0;
  if (FAILED(items->GetCount(&count))) {
    return paths;
  }

  paths.reserve(static_cast<size_t>(count));
  for (DWORD i = 0; i < count; ++i) {
    ComPtr<IShellItem> item;
    if (FAILED(items->GetItemAt(i, item.Put())) || !item) {
      continue;
    }
    PWSTR raw_path = nullptr;
    if (SUCCEEDED(item->GetDisplayName(SIGDN_FILESYSPATH, &raw_path)) &&
        raw_path != nullptr) {
      paths.emplace_back(raw_path);
      ::CoTaskMemFree(raw_path);
    }
  }
  return paths;
}

std::optional<std::wstring> WindowsFileDialogs::PickBundle(HWND owner_hwnd) {
  return PickFolderWithTitle(owner_hwnd, L"Select Tamalock Bundle (.tamalock)");
}

std::optional<std::wstring> WindowsFileDialogs::PickExportBundleDestination(
    HWND owner_hwnd,
    const std::wstring& source_path,
    const std::vector<std::wstring>& authorized_roots) {
  std::wstring canon_source;
  if (!ValidateAuthorizedBundleSource(source_path, authorized_roots,
                                      &canon_source)) {
    return std::nullopt;
  }
  return PickFolderWithTitle(owner_hwnd, L"Export Tamalock Bundle");
}

bool WindowsFileDialogs::ExportBundleToDestination(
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

  std::wstring bundle_name = SanitizeExportFileName(
      suggested_name.empty() ? std::wstring(L"Tamalock") : suggested_name);
  if (!EndsWithInsensitive(bundle_name, L".tamalock")) {
    bundle_name.append(L".tamalock");
  }

  const std::wstring norm_dest_root = NormalizeFullPath(dest_root);
  const std::wstring dest_bundle = JoinPath(norm_dest_root, bundle_name);

  // Reject exporting onto source_path itself or anywhere inside source_path.
  if (IsSubpathOf(dest_bundle, canon_source)) {
    return false;
  }
  std::wstring canon_dest_root;
  if (CanonicalizeExistingDir(dest_root, /*reject_reparse_point=*/false,
                              &canon_dest_root)) {
    const std::wstring canon_dest_bundle =
        JoinPath(canon_dest_root, bundle_name);
    if (IsSubpathOf(canon_dest_bundle, canon_source)) {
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
    ::swprintf_s(nonce_buf, L".tamalock_export_%016llx.tmp",
                 static_cast<unsigned long long>(GenerateRandomNonce64()));
    staging_dir = JoinPath(norm_dest_root, nonce_buf);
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
    DeleteDirectoryRecursiveImpl(staging_dir, 0);
    return false;
  }

  if (alive != nullptr && !alive->load(std::memory_order_acquire)) {
    DeleteDirectoryRecursiveImpl(staging_dir, 0);
    return false;
  }

  // Atomically swap staging_dir into dest_bundle.
  const DWORD pre_swap_attrs = ::GetFileAttributesW(dest_bundle.c_str());
  if (pre_swap_attrs != INVALID_FILE_ATTRIBUTES) {
    if ((pre_swap_attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0 ||
        (pre_swap_attrs & FILE_ATTRIBUTE_DIRECTORY) == 0) {
      DeleteDirectoryRecursiveImpl(staging_dir, 0);
      return false;
    }
    wchar_t bak_buf[48] = {};
    ::swprintf_s(bak_buf, L".tamalock_export_%016llx.bak",
                 static_cast<unsigned long long>(GenerateRandomNonce64()));
    const std::wstring backup_dir = JoinPath(norm_dest_root, bak_buf);
    if (::MoveFileW(dest_bundle.c_str(), backup_dir.c_str()) == FALSE) {
      DeleteDirectoryRecursiveImpl(staging_dir, 0);
      return false;
    }
    if (::MoveFileW(staging_dir.c_str(), dest_bundle.c_str()) == FALSE) {
      ::MoveFileW(backup_dir.c_str(), dest_bundle.c_str());
      DeleteDirectoryRecursiveImpl(staging_dir, 0);
      return false;
    }
    DeleteDirectoryRecursiveImpl(backup_dir, 0);
    return true;
  }

  if (::MoveFileW(staging_dir.c_str(), dest_bundle.c_str()) == FALSE) {
    DeleteDirectoryRecursiveImpl(staging_dir, 0);
    return false;
  }
  return true;
}

std::optional<ShareDestination>
WindowsFileDialogs::PickShareDestinationForMemoryFiles(
    HWND owner_hwnd,
    const std::vector<MemoryFileToSave>& files) {
  if (files.empty()) {
    return std::nullopt;
  }
  if (files.size() == 1) {
    const std::optional<std::wstring> save_path =
        PickSaveFilePath(owner_hwnd, files[0].name);
    if (!save_path.has_value() || save_path->empty()) {
      return std::nullopt;
    }
    ShareDestination dest;
    dest.is_single_file = true;
    dest.path = *save_path;
    return dest;
  }

  const std::optional<std::wstring> folder =
      PickFolderWithTitle(owner_hwnd, L"Save Decrypted Copies");
  if (!folder.has_value() || folder->empty()) {
    return std::nullopt;
  }
  ShareDestination dest;
  dest.is_single_file = false;
  dest.path = *folder;
  return dest;
}

bool WindowsFileDialogs::WriteDecryptedFilesToDestination(
    const ShareDestination& destination,
    const std::vector<MemoryFileToSave>& files,
    const std::atomic<bool>* alive) {
  if (files.empty() || destination.path.empty() ||
      (alive != nullptr && !alive->load(std::memory_order_acquire))) {
    return false;
  }
  if (destination.is_single_file) {
    return WriteBytesToFile(destination.path, files[0].bytes, alive);
  }

  std::set<std::wstring> used_names;
  bool any_saved = false;
  for (const auto& file : files) {
    if (alive != nullptr && !alive->load(std::memory_order_acquire)) {
      return false;
    }
    const std::wstring unique_name =
        DeduplicateExportFileName(file.name, &used_names);
    const std::wstring target = JoinPath(destination.path, unique_name);
    if (WriteBytesToFile(target, file.bytes, alive)) {
      any_saved = true;
    }
  }
  return any_saved;
}

std::optional<ShareDestination> WindowsFileDialogs::PickShareDestinationForPaths(
    HWND owner_hwnd,
    const std::vector<std::wstring>& paths,
    const std::wstring& cleanup_dir_path) {
  std::vector<std::wstring> validated_files;
  if (!ValidateAllStagedFilesInCleanupDir(paths, cleanup_dir_path,
                                          &validated_files, nullptr) ||
      validated_files.empty()) {
    return std::nullopt;
  }
  if (validated_files.size() == 1) {
    const std::optional<std::wstring> save_path =
        PickSaveFilePath(owner_hwnd, BaseName(validated_files[0]));
    if (!save_path.has_value() || save_path->empty()) {
      return std::nullopt;
    }
    ShareDestination dest;
    dest.is_single_file = true;
    dest.path = *save_path;
    return dest;
  }

  const std::optional<std::wstring> folder =
      PickFolderWithTitle(owner_hwnd, L"Save Decrypted Copies");
  if (!folder.has_value() || folder->empty()) {
    return std::nullopt;
  }
  ShareDestination dest;
  dest.is_single_file = false;
  dest.path = *folder;
  return dest;
}

bool WindowsFileDialogs::CopyStagedFilesToDestination(
    const ShareDestination& destination,
    const std::vector<std::wstring>& paths,
    const std::wstring& cleanup_dir_path,
    const std::atomic<bool>* alive) {
  // Always recursively clean up the validated %TEMP%\tamalock_share_* staging
  // directory on every exit path (success, cancel, abort, or failure).
  ScopedCleanupDir cleanup_guard(cleanup_dir_path);

  if (destination.path.empty() ||
      (alive != nullptr && !alive->load(std::memory_order_acquire))) {
    return false;
  }
  std::vector<std::wstring> validated_files;
  if (!ValidateAllStagedFilesInCleanupDir(paths, cleanup_dir_path,
                                          &validated_files, nullptr) ||
      validated_files.empty()) {
    return false;
  }
  if (destination.is_single_file) {
    return CopyFileAtomicNoReparse(validated_files[0], destination.path,
                                   alive);
  }

  std::set<std::wstring> used_names;
  bool any_saved = false;
  for (const auto& src : validated_files) {
    if (alive != nullptr && !alive->load(std::memory_order_acquire)) {
      return false;
    }
    const std::wstring unique_name =
        DeduplicateExportFileName(BaseName(src), &used_names);
    const std::wstring target = JoinPath(destination.path, unique_name);
    if (CopyFileAtomicNoReparse(src, target, alive)) {
      any_saved = true;
    }
  }
  return any_saved;
}

void WindowsFileDialogs::CleanupShareTempDir(
    const std::wstring& cleanup_dir_path) {
  std::wstring validated_dir;
  if (IsValidShareCleanupDir(cleanup_dir_path, &validated_dir)) {
    DeleteDirectoryRecursive(validated_dir);
  }
}

bool WindowsFileDialogs::DeleteDirectoryRecursive(
    const std::wstring& dir_path) {
  return DeleteDirectoryRecursiveImpl(dir_path, 0);
}

void WindowsFileDialogs::SweepStaleShareTempDirs(bool include_drag_dirs) {
  const std::wstring temp_raw = GetTempDirPath();
  if (temp_raw.empty()) {
    return;
  }
  std::vector<const wchar_t*> prefixes = {
      L"tamalock_share_",
      L"tamalock_transfer_",
      L"tamalock_stage_",
  };
  if (include_drag_dirs) {
    prefixes.push_back(L"tamalock_drag_");
  }
  for (const wchar_t* prefix : prefixes) {
    const std::wstring pattern = JoinPath(temp_raw, std::wstring(prefix) + L"*");
    WIN32_FIND_DATAW find_data{};
    HANDLE find_handle = ::FindFirstFileW(pattern.c_str(), &find_data);
    if (find_handle == INVALID_HANDLE_VALUE) {
      continue;
    }

    do {
      const std::wstring name(find_data.cFileName);
      if (name == L"." || name == L"..") {
        continue;
      }
      if ((find_data.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) == 0 ||
          (find_data.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0) {
        continue;
      }
      const std::wstring candidate = JoinPath(temp_raw, name);
      std::wstring validated;
      if (IsValidTempCleanupDir(candidate, prefix, &validated)) {
        DeleteDirectoryRecursiveImpl(validated, 0);
      }
    } while (::FindNextFileW(find_handle, &find_data) != FALSE);

    ::FindClose(find_handle);
  }
}

namespace {

constexpr size_t kMaxExportFileNameUnits = 180;

std::wstring TruncateWideWithoutSplittingSurrogates(const std::wstring& value,
                                                   size_t max_units) {
  if (value.size() <= max_units) {
    return value;
  }
  size_t len = max_units;
  if (len > 0 && value[len - 1] >= 0xD800 && value[len - 1] <= 0xDBFF) {
    --len;
  }
  return value.substr(0, len);
}

void TrimLeadingDotsAndSpaces(std::wstring* s) {
  size_t start = 0;
  while (start < s->size() && ((*s)[start] == L'.' || (*s)[start] == L' ')) {
    ++start;
  }
  if (start > 0) {
    s->erase(0, start);
  }
}

void TrimTrailingDotsAndSpaces(std::wstring* s) {
  while (!s->empty() && (s->back() == L'.' || s->back() == L' ')) {
    s->pop_back();
  }
}

std::wstring BuildOwnerOnlySecurityDescriptorString() {
  HANDLE token = nullptr;
  if (::OpenProcessToken(::GetCurrentProcess(), TOKEN_QUERY, &token) == FALSE) {
    return std::wstring();
  }
  DWORD needed = 0;
  ::GetTokenInformation(token, TokenUser, nullptr, 0, &needed);
  if (needed == 0) {
    ::CloseHandle(token);
    return std::wstring();
  }
  std::vector<uint8_t> buf(needed, 0);
  if (::GetTokenInformation(token, TokenUser, buf.data(), needed, &needed) ==
      FALSE) {
    ::CloseHandle(token);
    return std::wstring();
  }
  ::CloseHandle(token);

  const auto* token_user = reinterpret_cast<const TOKEN_USER*>(buf.data());
  LPWSTR sid_str = nullptr;
  if (::ConvertSidToStringSidW(token_user->User.Sid, &sid_str) == FALSE ||
      sid_str == nullptr) {
    return std::wstring();
  }
  std::wstring sddl =
      L"D:P(A;OICI;GA;;;SY)(A;OICI;GA;;;" + std::wstring(sid_str) + L")";
  ::LocalFree(sid_str);
  return sddl;
}

}  // namespace

std::wstring WindowsFileDialogs::SanitizeExportFileName(
    const std::wstring& raw_name) {
  std::wstring clean;
  clean.reserve(raw_name.size() + 1U);
  for (wchar_t ch : raw_name) {
    if (ch < 32 || ch == L'<' || ch == L'>' || ch == L':' || ch == L'"' ||
        ch == L'/' || ch == L'\\' || ch == L'|' || ch == L'?' || ch == L'*') {
      clean.push_back(L'_');
    } else {
      clean.push_back(ch);
    }
  }
  TrimLeadingDotsAndSpaces(&clean);
  TrimTrailingDotsAndSpaces(&clean);
  if (clean.empty() || clean == L"." || clean == L"..") {
    return L"item";
  }

  if (clean.size() > kMaxExportFileNameUnits) {
    const size_t dot = clean.find_last_of(L'.');
    const std::wstring raw_ext =
        (dot != std::wstring::npos && dot > 0) ? clean.substr(dot)
                                               : std::wstring();
    const bool keep_ext =
        !raw_ext.empty() && raw_ext.size() <= (kMaxExportFileNameUnits / 2);
    const std::wstring ext = keep_ext ? raw_ext : std::wstring();
    const size_t stem_budget = kMaxExportFileNameUnits - ext.size();
    std::wstring stem = TruncateWideWithoutSplittingSurrogates(
        keep_ext ? clean.substr(0, dot) : clean, stem_budget);
    TrimTrailingDotsAndSpaces(&stem);
    clean = stem.empty() ? L"item" : (stem + ext);
    TrimLeadingDotsAndSpaces(&clean);
    TrimTrailingDotsAndSpaces(&clean);
    if (clean.empty() || clean == L"." || clean == L"..") {
      clean = L"item";
    }
  }

  if (IsWindowsReservedDeviceName(clean)) {
    clean.insert(clean.begin(), L'_');
    if (clean.size() > kMaxExportFileNameUnits) {
      const size_t dot = clean.find_last_of(L'.');
      const std::wstring raw_ext =
          (dot != std::wstring::npos && dot > 0) ? clean.substr(dot)
                                                 : std::wstring();
      const bool keep_ext =
          !raw_ext.empty() && raw_ext.size() <= (kMaxExportFileNameUnits / 2);
      const std::wstring ext = keep_ext ? raw_ext : std::wstring();
      const size_t stem_budget = kMaxExportFileNameUnits - ext.size();
      std::wstring stem = TruncateWideWithoutSplittingSurrogates(
          keep_ext ? clean.substr(0, dot) : clean, stem_budget);
      TrimTrailingDotsAndSpaces(&stem);
      clean = stem.empty() ? L"item" : (stem + ext);
      TrimTrailingDotsAndSpaces(&clean);
      if (clean.empty() || clean == L"." || clean == L"..") {
        clean = L"item";
      }
    }
  }
  return clean;
}

std::wstring WindowsFileDialogs::DeduplicateExportFileName(
    const std::wstring& sanitized,
    std::set<std::wstring>* used_lower) {
  std::wstring clean = SanitizeExportFileName(sanitized);
  if (used_lower == nullptr) {
    return clean;
  }
  if (used_lower->insert(ToLowerWide(clean)).second) {
    return clean;
  }

  const size_t dot = clean.find_last_of(L'.');
  const bool has_ext =
      (dot != std::wstring::npos && dot > 0 && dot + 1 < clean.size());
  const std::wstring raw_ext = has_ext ? clean.substr(dot) : std::wstring();
  const bool keep_ext =
      !raw_ext.empty() && raw_ext.size() <= (kMaxExportFileNameUnits / 2);
  const std::wstring ext = keep_ext ? raw_ext : std::wstring();
  const std::wstring stem = keep_ext ? clean.substr(0, dot) : clean;

  for (uint32_t suffix = 2; suffix < 100000U; ++suffix) {
    const std::wstring tag = L" (" + std::to_wstring(suffix) + L")";
    const size_t overhead = tag.size() + ext.size();
    std::wstring candidate;
    if (overhead < kMaxExportFileNameUnits) {
      std::wstring trimmed = TruncateWideWithoutSplittingSurrogates(
          stem, kMaxExportFileNameUnits - overhead);
      TrimTrailingDotsAndSpaces(&trimmed);
      if (trimmed.empty()) {
        trimmed = L"item";
      }
      candidate = trimmed + tag + ext;
    } else {
      candidate = L"item_" + std::to_wstring(suffix);
    }
    if (used_lower->insert(ToLowerWide(candidate)).second) {
      return candidate;
    }
  }
  return clean;
}

namespace {

std::wstring CreatePrivateTempStagingDir(const wchar_t* prefix) {
  if (prefix == nullptr || prefix[0] == L'\0') {
    return std::wstring();
  }
  const std::wstring temp_raw = GetTempDirPath();
  if (temp_raw.empty()) {
    return std::wstring();
  }
  const std::wstring sddl = BuildOwnerOnlySecurityDescriptorString();
  if (sddl.empty()) {
    return std::wstring();
  }

  PSECURITY_DESCRIPTOR sd = nullptr;
  if (::ConvertStringSecurityDescriptorToSecurityDescriptorW(
          sddl.c_str(), SDDL_REVISION_1, &sd, nullptr) == FALSE ||
      sd == nullptr) {
    return std::wstring();
  }

  SECURITY_ATTRIBUTES sa{};
  sa.nLength = sizeof(sa);
  sa.lpSecurityDescriptor = sd;
  sa.bInheritHandle = FALSE;

  std::wstring created;
  for (int attempt = 0; attempt < 8; ++attempt) {
    wchar_t hex[40] = {};
    if (::swprintf_s(hex, sizeof(hex) / sizeof(hex[0]), L"%016llx%016llx",
                     static_cast<unsigned long long>(GenerateRandomNonce64()),
                     static_cast<unsigned long long>(GenerateRandomNonce64())) <
        0) {
      break;
    }
    const std::wstring candidate = JoinPath(temp_raw, std::wstring(prefix) + hex);
    if (::CreateDirectoryW(candidate.c_str(), &sa) != FALSE) {
      const DWORD attrs = ::GetFileAttributesW(candidate.c_str());
      if (attrs != INVALID_FILE_ATTRIBUTES &&
          (attrs & FILE_ATTRIBUTE_DIRECTORY) != 0 &&
          (attrs & FILE_ATTRIBUTE_REPARSE_POINT) == 0) {
        created = candidate;
      } else {
        ::RemoveDirectoryW(candidate.c_str());
      }
      break;
    }
    if (::GetLastError() != ERROR_ALREADY_EXISTS) {
      break;
    }
  }

  ::LocalFree(sd);
  return created;
}

}  // namespace

std::wstring WindowsFileDialogs::CreatePrivateDragStagingDir() {
  return CreatePrivateTempStagingDir(L"tamalock_drag_");
}

std::wstring WindowsFileDialogs::CreatePrivateImportStagingDir() {
  return CreatePrivateTempStagingDir(L"tamalock_stage_");
}

void WindowsFileDialogs::CleanupDragTempDir(const std::wstring& dir_path) {
  std::wstring validated_dir;
  if (IsValidTempCleanupDir(dir_path, L"tamalock_drag_", &validated_dir)) {
    DeleteDirectoryRecursiveImpl(validated_dir, 0);
  }
}

}  // namespace tamalock
