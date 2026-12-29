#ifndef TAMALOCK_LINUX_SECRET_STORE_H_
#define TAMALOCK_LINUX_SECRET_STORE_H_

#include <atomic>
#include <cstddef>
#include <cstdint>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <vector>

namespace tamalock {

// Overwrites memory in a way the compiler cannot optimize away.
void SecureZeroize(void* ptr, size_t len);

// Fills buffer with cryptographically secure random bytes (getrandom / urandom).
bool FillSecureRandom(uint8_t* out, size_t len);

struct BiometricSeedResult {
  bool ok = false;
  std::string error_code;     // "biometric_auth_failed" | "biometric_key_missing"
  std::string error_message;
  std::vector<uint8_t> seed;  // 96 bytes when ok == true

  BiometricSeedResult() = default;
  BiometricSeedResult(const BiometricSeedResult&) = delete;
  BiometricSeedResult& operator=(const BiometricSeedResult&) = delete;
  BiometricSeedResult(BiometricSeedResult&&) noexcept = default;
  BiometricSeedResult& operator=(BiometricSeedResult&&) noexcept = default;

  ~BiometricSeedResult() {
    if (!seed.empty()) {
      SecureZeroize(seed.data(), seed.size());
    }
  }
};

class LinuxSecretStore {
 public:
  LinuxSecretStore();
  ~LinuxSecretStore();

  LinuxSecretStore(const LinuxSecretStore&) = delete;
  LinuxSecretStore& operator=(const LinuxSecretStore&) = delete;

  // Cancels any in-flight fingerprint verification (e.g., on bridge teardown)
  // and prevents new verifications from starting. Safe to call multiple times
  // from any thread without blocking on D-Bus.
  void Shutdown();

  // Ensures $XDG_DATA_HOME/tamalock/boxes exists with 0700 permissions.
  std::string GetLocalBoxesPath();

  // Returns persistent UUID v4 stored in $XDG_CONFIG_HOME/tamalock/device_id
  // (0600 permissions), creating it if missing.
  std::string GetOrCreateDeviceId();

  // Returns true ONLY if TAMALOCK_HAS_LIBSECRET == 1 AND net.reactivated.Fprint
  // (fprintd) reports a default device with at least one enrolled fingerprint.
  // Never returns true for session-unlocked libsecret alone.
  bool HasEnrolledFingerprint() const;

  // Blocking operations intended for worker threads:
  // Both require live fprintd fingerprint verification and libsecret storage
  // (fail closed with zero plaintext disk fallback).
  BiometricSeedResult CreateBiometricSeed(const std::string& account);
  BiometricSeedResult FetchBiometricSeed(const std::string& account,
                                         const std::string& reason);
  bool DeleteBiometricSeed(const std::string& account);

  // One-time migration helper returning raw legacy JSON from libsecret
  // (parsed in Dart; zero C++ JSON parser).
  std::optional<std::string> ReadLegacyBoxLabelsJson() const;

 private:
  std::string GetDataDir() const;
  std::string GetConfigDir() const;
  void ScrubLegacyPlaintextFallbacks() const;

  bool VerifyLiveFingerprint(std::string* error_out) const;

  bool StoreSeedMaterial(const std::string& account,
                         const std::string& base64_seed);
  bool LookupSeedMaterial(const std::string& account,
                          std::string* base64_seed_out);
  bool ClearSeedMaterial(const std::string& account);

  struct VerifyCancelState;

  // Protects only local config/data filesystem operations (never held across
  // blocking libsecret or D-Bus calls).
  mutable std::mutex mutex_;
  // Serializes live fprintd verification attempts (overlapping attempts fail
  // fast via std::try_to_lock).
  mutable std::mutex fprint_mutex_;
  std::atomic<bool> shutting_down_{false};
  mutable std::mutex cancel_mutex_;
  mutable std::shared_ptr<VerifyCancelState> active_cancel_;
  mutable std::once_flag legacy_scrub_once_;
};

}  // namespace tamalock

#endif  // TAMALOCK_LINUX_SECRET_STORE_H_
