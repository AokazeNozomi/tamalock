#ifndef RUNNER_PLATFORM_BRIDGE_WINDOWS_HELLO_STORE_H_
#define RUNNER_PLATFORM_BRIDGE_WINDOWS_HELLO_STORE_H_

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <cstdint>
#include <string>
#include <vector>

namespace tamalock {

// Result returned by WindowsHelloStore biometric seed operations.
struct BiometricSeedResult {
  bool ok = false;
  std::vector<uint8_t> seed;  // 96 bytes on success; caller should SecureZeroMemory.
  std::string error_code;     // "biometric_key_missing" | "biometric_auth_failed" | "biometric_key_error"
  std::string error_message;
};

// Manages live Windows Hello user presence verification (WinRT
// UserConsentVerifier; fails closed when unavailable) and user-scoped DPAPI
// sealed storage for 96-byte PQ biometric seeds and encrypted metadata blobs.
//
// Threat-model note (H-W3): User-scoped DPAPI protects seeds at rest against
// other local accounts and offline disk theft while WinRT UserConsentVerifier
// enforces live Windows Hello presence before unsealing. Hardware-backed TPM
// key binding via KeyCredentialManager / CNG MS_PLATFORM_CRYPTO_PROVIDER is
// tracked as a future hardening milestone.
class WindowsHelloStore {
 public:
  explicit WindowsHelloStore(std::wstring keys_dir);
  ~WindowsHelloStore() = default;

  WindowsHelloStore(const WindowsHelloStore&) = delete;
  WindowsHelloStore& operator=(const WindowsHelloStore&) = delete;

  // Returns true if Windows Hello (UserConsentVerifier) is configured and
  // available for the current user.
  bool IsWindowsHelloAvailable(HWND watched_hwnd = nullptr) const;

  // Prompts live Windows Hello presence, generates 96 cryptographically secure
  // bytes via BCryptGenRandom, seals with user-scoped DPAPI + account entropy,
  // persists to %LOCALAPPDATA%\Tamalock\keys\<sanitized>.dpapi, and returns it.
  BiometricSeedResult CreateBiometricSeed(HWND owner_hwnd,
                                          const std::string& account) const;

  // Verifies live Windows Hello presence, unseals the DPAPI-protected 96-byte
  // seed for |account|, and returns it. Zeroizes intermediate buffers.
  BiometricSeedResult FetchBiometricSeed(HWND owner_hwnd,
                                         const std::string& account,
                                         const std::string& reason) const;

  // Overwrites and deletes the DPAPI seed file for |account|.
  bool DeleteBiometricSeed(const std::string& account) const;

  // General user-scoped DPAPI seal/unseal helpers (also used for labels.dpapi).
  static bool DpapiProtect(const std::vector<uint8_t>& plaintext,
                           const std::string& entropy_tag,
                           std::vector<uint8_t>* out_ciphertext);

  static bool DpapiUnprotect(const std::vector<uint8_t>& ciphertext,
                             const std::string& entropy_tag,
                             std::vector<uint8_t>* out_plaintext);

  // Atomically writes bytes to |target_path| via a random-nonce temporary
  // sibling file and MoveFileExW(MOVEFILE_REPLACE_EXISTING |
  // MOVEFILE_WRITE_THROUGH). Rejects reparse points.
  static bool WriteFileAtomic(const std::wstring& target_path,
                              const std::vector<uint8_t>& bytes);

  // Reads all bytes from |source_path| (capped at 32 MiB, rejecting reparse
  // points). When |out_error| is non-null, writes the Win32 error code on
  // failure (e.g. ERROR_FILE_NOT_FOUND) or ERROR_SUCCESS on success.
  static bool ReadFileBytes(const std::wstring& source_path,
                            std::vector<uint8_t>* out_bytes,
                            DWORD* out_error = nullptr);

  // Clears read-only attributes, overwrites regular file contents with zeroes,
  // and deletes the file without traversing reparse points.
  static bool SecureDeleteFile(const std::wstring& file_path);

 private:
  std::wstring BuildKeyFilePath(const std::string& account) const;

  enum class PresenceStatus {
    kVerified,
    kRejectedOrCanceled,
    kUnavailable,
  };

  PresenceStatus VerifyWithWinRtHello(HWND owner_hwnd,
                                      const std::wstring& reason) const;
  bool VerifyUserPresence(HWND owner_hwnd, const std::wstring& reason) const;

  std::wstring keys_dir_;
};

}  // namespace tamalock

#endif  // RUNNER_PLATFORM_BRIDGE_WINDOWS_HELLO_STORE_H_
