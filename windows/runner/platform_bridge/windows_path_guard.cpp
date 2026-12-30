#include "windows_path_guard.h"

#pragma warning(push)
#pragma warning(disable : 4201)
#include <bcrypt.h>
#include <sddl.h>
#include <shlobj.h>
#pragma warning(pop)

#include <algorithm>
#include <cctype>
#include <cstdio>
#include <cwchar>
#include <cwctype>
#include <utility>

namespace tamalock {
namespace {

constexpr size_t kMaxExportFileNameUnits = 180;
constexpr size_t kMaxSanitizedExtensionUnits = 16;

bool FinalizeHandlePath(HANDLE handle, std::wstring* out_canonical) {
  const DWORD needed =
      ::GetFinalPathNameByHandleW(handle, nullptr, 0, FILE_NAME_NORMALIZED);
  if (needed == 0) {
    return false;
  }
  std::wstring buf(static_cast<size_t>(needed), L'\0');
  const DWORD written = ::GetFinalPathNameByHandleW(
      handle, buf.data(), needed, FILE_NAME_NORMALIZED);
  if (written == 0 || written >= needed) {
    return false;
  }
  buf.resize(static_cast<size_t>(written));
  *out_canonical = WindowsPathGuard::StripTrailingSlashes(
      WindowsPathGuard::StripExtendedPrefix(std::move(buf)));
  return !out_canonical->empty();
}

bool IsWindowsReservedDeviceName(const std::wstring& name) {
  const size_t dot = name.find(L'.');
  std::wstring stem = (dot == std::wstring::npos) ? name : name.substr(0, dot);
  while (!stem.empty() && stem.back() == L' ') {
    stem.pop_back();
  }
  std::wstring upper = stem;
  for (wchar_t& ch : upper) {
    ch = static_cast<wchar_t>(std::towupper(ch));
  }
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

std::wstring TruncateFileNameKeepingExtension(const std::wstring& name,
                                              bool trim_leading) {
  const size_t dot = name.find_last_of(L'.');
  const std::wstring raw_ext =
      (dot != std::wstring::npos && dot > 0) ? name.substr(dot)
                                             : std::wstring();
  const bool keep_ext =
      !raw_ext.empty() && raw_ext.size() <= (kMaxExportFileNameUnits / 2);
  const std::wstring ext = keep_ext ? raw_ext : std::wstring();
  const size_t stem_budget = kMaxExportFileNameUnits - ext.size();
  std::wstring stem = TruncateWideWithoutSplittingSurrogates(
      keep_ext ? name.substr(0, dot) : name, stem_budget);
  TrimTrailingDotsAndSpaces(&stem);
  std::wstring out = stem.empty() ? L"item" : (stem + ext);
  if (trim_leading) {
    TrimLeadingDotsAndSpaces(&out);
  }
  TrimTrailingDotsAndSpaces(&out);
  if (out.empty() || out == L"." || out == L"..") {
    return L"item";
  }
  return out;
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
  std::vector<uint8_t> buf(static_cast<size_t>(needed), 0);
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

std::wstring CreatePrivateTempStagingDir(const wchar_t* prefix) {
  if (prefix == nullptr || prefix[0] == L'\0') {
    return std::wstring();
  }
  const std::wstring temp_raw = WindowsPathGuard::GetTempDirPath();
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
    if (::swprintf_s(
            hex, sizeof(hex) / sizeof(hex[0]), L"%016llx%016llx",
            static_cast<unsigned long long>(
                WindowsPathGuard::GenerateRandomNonce64()),
            static_cast<unsigned long long>(
                WindowsPathGuard::GenerateRandomNonce64())) < 0) {
      break;
    }
    const std::wstring candidate =
        WindowsPathGuard::JoinPath(temp_raw, std::wstring(prefix) + hex);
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

  const std::wstring pattern = WindowsPathGuard::JoinPath(dir_path, L"*");
  WIN32_FIND_DATAW find_data{};
  HANDLE find_handle = ::FindFirstFileW(pattern.c_str(), &find_data);
  if (find_handle != INVALID_HANDLE_VALUE) {
    do {
      const std::wstring name(find_data.cFileName);
      if (name == L"." || name == L"..") {
        continue;
      }
      const std::wstring entry = WindowsPathGuard::JoinPath(dir_path, name);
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

void WindowsPathGuard::ZeroizeBytes(std::vector<uint8_t>* buf) {
  if (buf != nullptr && !buf->empty()) {
    ::SecureZeroMemory(buf->data(), buf->size());
    buf->clear();
  }
}

WindowsPathGuard::ScopedShareCleanupDir::ScopedShareCleanupDir(
    std::wstring path)
    : path_(std::move(path)) {}

WindowsPathGuard::ScopedShareCleanupDir::~ScopedShareCleanupDir() {
  std::wstring validated_dir;
  if (WindowsPathGuard::IsValidShareCleanupDir(path_, &validated_dir)) {
    WindowsPathGuard::DeleteDirectoryRecursive(validated_dir);
  }
}

uint64_t WindowsPathGuard::GenerateRandomNonce64() {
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

std::string WindowsPathGuard::GenerateUuidV4() {
  uint8_t bytes[16] = {};
  if (::BCryptGenRandom(nullptr, bytes, static_cast<ULONG>(sizeof(bytes)),
                        BCRYPT_USE_SYSTEM_PREFERRED_RNG) != 0) {
    const ULONGLONG ticks = ::GetTickCount64();
    const DWORD pid = ::GetCurrentProcessId();
    for (size_t i = 0; i < 8; ++i) {
      bytes[i] = static_cast<uint8_t>((ticks >> (i * 8)) & 0xFFU);
    }
    for (size_t i = 0; i < 4; ++i) {
      bytes[8 + i] = static_cast<uint8_t>((pid >> (i * 8)) & 0xFFU);
    }
  }
  bytes[6] = static_cast<uint8_t>((bytes[6] & 0x0FU) | 0x40U);
  bytes[8] = static_cast<uint8_t>((bytes[8] & 0x3FU) | 0x80U);

  char buf[40] = {};
  ::sprintf_s(
      buf,
      "%02x%02x%02x%02x-%02x%02x-%02x%02x-%02x%02x-%02x%02x%02x%02x%02x%02x",
      bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6],
      bytes[7], bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13],
      bytes[14], bytes[15]);
  return std::string(buf);
}

std::string WindowsPathGuard::ToLowerAscii(const std::string& value) {
  std::string out = value;
  for (char& ch : out) {
    ch = static_cast<char>(std::tolower(static_cast<unsigned char>(ch)));
  }
  return out;
}

std::wstring WindowsPathGuard::ToLowerWide(const std::wstring& value) {
  std::wstring out = value;
  for (wchar_t& ch : out) {
    ch = static_cast<wchar_t>(std::towlower(ch));
  }
  return out;
}

std::wstring WindowsPathGuard::JoinPath(const std::wstring& base,
                                        const std::wstring& child) {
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

std::wstring WindowsPathGuard::StripTrailingSlashes(std::wstring path) {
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

std::wstring WindowsPathGuard::StripExtendedPrefix(std::wstring path) {
  if (path.size() >= 4 && path.compare(0, 4, L"\\\\?\\") == 0) {
    if (path.size() >= 8 &&
        ToLowerWide(path.substr(0, 8)) == L"\\\\?\\unc\\") {
      return L"\\\\" + path.substr(8);
    }
    return path.substr(4);
  }
  return path;
}

std::wstring WindowsPathGuard::NormalizeFullPath(const std::wstring& raw) {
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

std::wstring WindowsPathGuard::BaseName(const std::wstring& path) {
  const std::wstring trimmed = StripTrailingSlashes(path);
  const size_t sep = trimmed.find_last_of(L"\\/");
  if (sep == std::wstring::npos) {
    return trimmed;
  }
  return trimmed.substr(sep + 1);
}

std::wstring WindowsPathGuard::ParentDirPath(const std::wstring& path) {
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

bool WindowsPathGuard::StartsWithInsensitive(const std::wstring& value,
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

bool WindowsPathGuard::EndsWithInsensitive(const std::wstring& value,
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

bool WindowsPathGuard::EqualsPathInsensitive(const std::wstring& raw_a,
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

bool WindowsPathGuard::IsSubpathOf(const std::wstring& raw_candidate,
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
  if (root.back() == L'\\' || root.back() == L'/') {
    return true;
  }
  const wchar_t next = candidate[root.size()];
  return next == L'\\' || next == L'/';
}

std::wstring WindowsPathGuard::GetTempDirPath() {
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

bool WindowsPathGuard::EnsureDirectoryExists(const std::wstring& path) {
  if (path.empty()) {
    return false;
  }
  const int res = ::SHCreateDirectoryExW(nullptr, path.c_str(), nullptr);
  return res == ERROR_SUCCESS || res == ERROR_ALREADY_EXISTS ||
         res == ERROR_FILE_EXISTS;
}

bool WindowsPathGuard::DirectoryExists(const std::wstring& path) {
  if (path.empty()) {
    return false;
  }
  const DWORD attrs = ::GetFileAttributesW(path.c_str());
  return attrs != INVALID_FILE_ATTRIBUTES &&
         (attrs & FILE_ATTRIBUTE_DIRECTORY) != 0;
}

bool WindowsPathGuard::CanonicalizeExistingDir(const std::wstring& dir_path,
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
  const bool valid =
      ::GetFileInformationByHandle(handle, &info) != FALSE &&
      (info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0 &&
      (!reject_reparse_point ||
       (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) == 0);
  const bool ok = valid && FinalizeHandlePath(handle, out_canonical);
  ::CloseHandle(handle);
  return ok;
}

bool WindowsPathGuard::CanonicalizeExistingRegularFile(
    const std::wstring& file_path,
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
  const bool valid =
      ::GetFileInformationByHandle(handle, &info) != FALSE &&
      (info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) == 0 &&
      (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) == 0;
  const bool ok = valid && FinalizeHandlePath(handle, out_canonical);
  ::CloseHandle(handle);
  return ok;
}

bool WindowsPathGuard::IsDirectChildNonReparse(const std::wstring& parent_dir,
                                               const std::wstring& child_path) {
  if (parent_dir.empty() || child_path.empty()) {
    return false;
  }
  const DWORD parent_attrs = ::GetFileAttributesW(parent_dir.c_str());
  const DWORD child_attrs = ::GetFileAttributesW(child_path.c_str());
  if (parent_attrs == INVALID_FILE_ATTRIBUTES ||
      child_attrs == INVALID_FILE_ATTRIBUTES ||
      (parent_attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0 ||
      (child_attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0) {
    return false;
  }
  std::wstring norm_parent = parent_dir;
  while (norm_parent.size() > 3 &&
         (norm_parent.back() == L'\\' || norm_parent.back() == L'/')) {
    norm_parent.pop_back();
  }
  if (child_path.size() <= norm_parent.size()) {
    return false;
  }
  for (size_t i = 0; i < norm_parent.size(); ++i) {
    wchar_t a = static_cast<wchar_t>(std::towlower(child_path[i]));
    wchar_t b = static_cast<wchar_t>(std::towlower(norm_parent[i]));
    if (a == L'/') a = L'\\';
    if (b == L'/') b = L'\\';
    if (a != b) {
      return false;
    }
  }
  const wchar_t sep = child_path[norm_parent.size()];
  if (sep != L'\\' && sep != L'/') {
    return false;
  }
  const std::wstring tail = child_path.substr(norm_parent.size() + 1);
  return !tail.empty() && tail.find_first_of(L"\\/") == std::wstring::npos &&
         tail != L"." && tail != L"..";
}

bool WindowsPathGuard::RejectExistingReparseOrDir(
    const std::wstring& file_path) {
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

std::wstring WindowsPathGuard::SanitizeExtension(const std::wstring& raw_ext) {
  std::wstring cleaned;
  cleaned.reserve(kMaxSanitizedExtensionUnits);
  for (wchar_t ch : raw_ext) {
    if (cleaned.empty() && ch == L'.') {
      continue;
    }
    const bool is_ascii_alnum = (ch >= L'0' && ch <= L'9') ||
                                (ch >= L'a' && ch <= L'z') ||
                                (ch >= L'A' && ch <= L'Z');
    if (!is_ascii_alnum) {
      return L"bin";
    }
    if (cleaned.size() >= kMaxSanitizedExtensionUnits) {
      return L"bin";
    }
    cleaned.push_back(static_cast<wchar_t>(std::towlower(ch)));
  }
  return cleaned.empty() ? std::wstring(L"bin") : cleaned;
}

std::wstring WindowsPathGuard::CreateOpaqueStagingFilePath(
    const std::wstring& dir_path,
    const std::wstring& raw_ext) {
  if (dir_path.empty()) {
    return std::wstring();
  }
  const std::string uuid_ascii = GenerateUuidV4();
  std::wstring uuid_wide;
  uuid_wide.reserve(uuid_ascii.size());
  for (char ch : uuid_ascii) {
    uuid_wide.push_back(static_cast<wchar_t>(ch));
  }
  const std::wstring ext = SanitizeExtension(raw_ext);
  return JoinPath(dir_path, uuid_wide + L"." + ext);
}

HANDLE WindowsPathGuard::CreateTempSiblingNoReparse(
    const std::wstring& target_path,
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

bool WindowsPathGuard::WriteFileStrictNewNoReparse(const std::wstring& path,
                                                   const uint8_t* data,
                                                   size_t size) {
  if (path.empty() || data == nullptr || size == 0) {
    return false;
  }
  HANDLE handle = ::CreateFileW(
      path.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_NEW,
      FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
  if (handle == INVALID_HANDLE_VALUE) {
    return false;
  }
  size_t written_total = 0;
  bool ok = true;
  while (written_total < size) {
    const DWORD chunk =
        static_cast<DWORD>(std::min<size_t>(size - written_total, 1U << 24));
    DWORD written_now = 0;
    if (::WriteFile(handle, data + written_total, chunk, &written_now,
                    nullptr) == FALSE ||
        written_now == 0) {
      ok = false;
      break;
    }
    written_total += static_cast<size_t>(written_now);
  }
  ::CloseHandle(handle);
  if (!ok) {
    ::DeleteFileW(path.c_str());
  }
  return ok;
}

bool WindowsPathGuard::WriteBytesAtomicNoReparse(
    const std::wstring& file_path,
    const std::vector<uint8_t>& bytes,
    const std::atomic<bool>* alive) {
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

bool WindowsPathGuard::CopySourceFileToHandle(const std::wstring& src_path,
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
  ScopedZeroizeVector zero_buf(&buf);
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
  ::CloseHandle(in_handle);
  return ok;
}

bool WindowsPathGuard::CopyRegularFileBoundedNoReparse(
    const std::wstring& src_path,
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

bool WindowsPathGuard::CopyFileAtomicNoReparse(const std::wstring& src_path,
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

bool WindowsPathGuard::IsValidTempCleanupDir(
    const std::wstring& cleanup_dir_path,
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

bool WindowsPathGuard::IsValidShareCleanupDir(
    const std::wstring& cleanup_dir_path,
    std::wstring* out_canonical_dir) {
  return IsValidTempCleanupDir(cleanup_dir_path, L"tamalock_share_",
                               out_canonical_dir);
}

bool WindowsPathGuard::ValidateAllStagedFilesInCleanupDir(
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

bool WindowsPathGuard::DeleteDirectoryRecursive(const std::wstring& dir_path) {
  return DeleteDirectoryRecursiveImpl(dir_path, 0);
}

std::wstring WindowsPathGuard::CreatePrivateDragStagingDir() {
  return CreatePrivateTempStagingDir(L"tamalock_drag_");
}

std::wstring WindowsPathGuard::CreatePrivateImportStagingDir() {
  return CreatePrivateTempStagingDir(L"tamalock_stage_");
}

void WindowsPathGuard::CleanupShareTempDir(
    const std::wstring& cleanup_dir_path) {
  std::wstring validated_dir;
  if (IsValidShareCleanupDir(cleanup_dir_path, &validated_dir)) {
    DeleteDirectoryRecursive(validated_dir);
  }
}

void WindowsPathGuard::CleanupDragTempDir(const std::wstring& dir_path) {
  std::wstring validated_dir;
  if (IsValidTempCleanupDir(dir_path, L"tamalock_drag_", &validated_dir)) {
    DeleteDirectoryRecursiveImpl(validated_dir, 0);
  }
}

void WindowsPathGuard::SweepStaleShareTempDirs(bool include_drag_dirs) {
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

std::wstring WindowsPathGuard::SanitizeExportFileName(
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
    clean = TruncateFileNameKeepingExtension(clean, /*trim_leading=*/true);
  }

  if (IsWindowsReservedDeviceName(clean)) {
    clean.insert(clean.begin(), L'_');
    if (clean.size() > kMaxExportFileNameUnits) {
      clean = TruncateFileNameKeepingExtension(clean, /*trim_leading=*/false);
    }
  }
  return clean;
}

std::wstring WindowsPathGuard::DeduplicateExportFileName(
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

}  // namespace tamalock
