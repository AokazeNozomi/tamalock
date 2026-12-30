#include "platform_bridge/linux_secret_store.h"

#include <errno.h>
#include <fcntl.h>
#include <gio/gio.h>
#include <sys/stat.h>
#include <unistd.h>

#if defined(__linux__)
#include <sys/random.h>
#endif

#if defined(TAMALOCK_HAS_LIBSECRET) && TAMALOCK_HAS_LIBSECRET
#include <libsecret/secret.h>
#endif

#include <algorithm>
#include <atomic>
#include <cstdio>
#include <cstdlib>
#include <cstring>

namespace tamalock {

void SecureZeroize(void* ptr, size_t len) {
  if (ptr == nullptr || len == 0) return;
  volatile uint8_t* p = static_cast<volatile uint8_t*>(ptr);
  for (size_t i = 0; i < len; ++i) {
    p[i] = 0;
  }
  std::atomic_signal_fence(std::memory_order_seq_cst);
}

bool FillSecureRandom(uint8_t* out, size_t len) {
  if (out == nullptr || len == 0) return true;
  size_t offset = 0;
#if defined(__linux__)
  bool use_urandom = false;
  while (offset < len) {
    const ssize_t n = getrandom(out + offset, len - offset, 0);
    if (n > 0) {
      offset += static_cast<size_t>(n);
    } else if (n < 0 && errno == EINTR) {
      continue;
    } else {
      use_urandom = true;
      break;
    }
  }
  if (!use_urandom && offset == len) {
    return true;
  }
#endif
  const int fd = open("/dev/urandom", O_RDONLY | O_CLOEXEC);
  if (fd < 0) return false;
  while (offset < len) {
    const ssize_t n = read(fd, out + offset, len - offset);
    if (n > 0) {
      offset += static_cast<size_t>(n);
    } else if (n < 0 && errno == EINTR) {
      continue;
    } else {
      close(fd);
      return false;
    }
  }
  close(fd);
  return true;
}

namespace {

constexpr guint kFprintVerifyTimeoutSeconds = 30;
constexpr size_t kMaxAccountLength = 128;

#if defined(TAMALOCK_HAS_LIBSECRET) && TAMALOCK_HAS_LIBSECRET
constexpr size_t kBiometricSeedBytes = 96;
#endif

// Validates biometric account identifiers against ^[A-Za-z0-9._:@-]{1,128}$.
bool IsValidBiometricAccount(const std::string& account) {
  if (account.empty() || account.size() > kMaxAccountLength) {
    return false;
  }
  for (unsigned char c : account) {
    const bool valid = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
                       (c >= '0' && c <= '9') || c == '.' || c == '_' ||
                       c == ':' || c == '@' || c == '-';
    if (!valid) {
      return false;
    }
  }
  return true;
}

bool EnsureDirectory0700(const std::string& path) {
  if (path.empty()) return false;
  if (g_mkdir_with_parents(path.c_str(), 0700) != 0) {
    return false;
  }
  const int dir_fd =
      open(path.c_str(), O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
  if (dir_fd < 0) {
    return false;
  }
  const bool ok = (fchmod(dir_fd, 0700) == 0);
  close(dir_fd);
  return ok;
}

enum class ReadFileStatus {
  kOk,
  kNotFound,
  kError,
};

ReadFileStatus ReadFileToString(const std::string& path, std::string* out) {
  out->clear();
  const int fd = open(path.c_str(), O_RDONLY | O_NOFOLLOW | O_CLOEXEC);
  if (fd < 0) {
    return (errno == ENOENT) ? ReadFileStatus::kNotFound
                             : ReadFileStatus::kError;
  }

  struct stat st {};
  if (fstat(fd, &st) != 0 || !S_ISREG(st.st_mode) ||
      st.st_size > 16 * 1024 * 1024) {
    close(fd);
    return ReadFileStatus::kError;
  }

  out->reserve(static_cast<size_t>(st.st_size));
  char buf[4096];
  for (;;) {
    const ssize_t n = read(fd, buf, sizeof(buf));
    if (n > 0) {
      out->append(buf, static_cast<size_t>(n));
    } else if (n == 0) {
      break;
    } else if (errno == EINTR) {
      continue;
    } else {
      close(fd);
      out->clear();
      return ReadFileStatus::kError;
    }
  }
  close(fd);
  return ReadFileStatus::kOk;
}

void ScrubAndUnlinkFile(const std::string& path) {
  if (path.empty()) return;
  struct stat st {};
  if (lstat(path.c_str(), &st) != 0) {
    return;
  }
  if (!S_ISLNK(st.st_mode) && S_ISREG(st.st_mode) && st.st_size > 0) {
    const int fd = open(path.c_str(), O_RDWR | O_NOFOLLOW | O_CLOEXEC);
    if (fd >= 0) {
      uint8_t zeros[4096];
      std::memset(zeros, 0, sizeof(zeros));
      off_t remaining = st.st_size;
      while (remaining > 0) {
        const size_t chunk = static_cast<size_t>(
            std::min<off_t>(remaining, static_cast<off_t>(sizeof(zeros))));
        const ssize_t written = write(fd, zeros, chunk);
        if (written > 0) {
          remaining -= written;
        } else if (written < 0 && errno == EINTR) {
          continue;
        } else {
          break;
        }
      }
      fsync(fd);
      close(fd);
    }
  }
  unlink(path.c_str());
}

bool AtomicWriteFile0600(const std::string& path, const std::string& content) {
  const size_t slash = path.find_last_of('/');
  if (slash != std::string::npos) {
    const std::string parent = path.substr(0, slash);
    if (!EnsureDirectory0700(parent)) {
      return false;
    }
  }

  std::string tmpl = path + ".tmp.XXXXXX";
  std::vector<char> tmpl_buf(tmpl.begin(), tmpl.end());
  tmpl_buf.push_back('\0');

  const int fd = mkostemp(tmpl_buf.data(), O_CLOEXEC);
  if (fd < 0) return false;

  if (fchmod(fd, 0600) != 0) {
    close(fd);
    unlink(tmpl_buf.data());
    return false;
  }

  size_t written = 0;
  while (written < content.size()) {
    const ssize_t n =
        write(fd, content.data() + written, content.size() - written);
    if (n > 0) {
      written += static_cast<size_t>(n);
    } else if (n < 0 && errno == EINTR) {
      continue;
    } else {
      close(fd);
      unlink(tmpl_buf.data());
      return false;
    }
  }

  fsync(fd);
  if (close(fd) != 0) {
    unlink(tmpl_buf.data());
    return false;
  }

  if (rename(tmpl_buf.data(), path.c_str()) != 0) {
    unlink(tmpl_buf.data());
    return false;
  }
  return true;
}

std::string GenerateUuidV4() {
  uint8_t bytes[16];
  if (!FillSecureRandom(bytes, sizeof(bytes))) {
    std::memset(bytes, 0, sizeof(bytes));
  }
  bytes[6] = static_cast<uint8_t>((bytes[6] & 0x0fU) | 0x40U);  // Version 4
  bytes[8] = static_cast<uint8_t>((bytes[8] & 0x3fU) | 0x80U);  // Variant 1

  char out[37];
  std::snprintf(
      out, sizeof(out),
      "%02x%02x%02x%02x-%02x%02x-%02x%02x-%02x%02x-%02x%02x%02x%02x%02x%02x",
      bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6],
      bytes[7], bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13],
      bytes[14], bytes[15]);
  return std::string(out);
}

#if defined(TAMALOCK_HAS_LIBSECRET) && TAMALOCK_HAS_LIBSECRET
const SecretSchema* GetBiometricSeedSchema() {
  static SecretSchema schema = []() {
    SecretSchema s{};
    s.name = "com.aokazenozomi.tamalock.BiometricSeed";
    s.flags = SECRET_SCHEMA_NONE;
    s.attributes[0] = {"account", SECRET_SCHEMA_ATTRIBUTE_STRING};
    s.attributes[1] = {nullptr, static_cast<SecretSchemaAttributeType>(0)};
    return s;
  }();
  return &schema;
}

const SecretSchema* GetBoxLabelsSchema() {
  static SecretSchema schema = []() {
    SecretSchema s{};
    s.name = "com.aokazenozomi.tamalock.BoxLabels";
    s.flags = SECRET_SCHEMA_NONE;
    s.attributes[0] = {"slot", SECRET_SCHEMA_ATTRIBUTE_STRING};
    s.attributes[1] = {nullptr, static_cast<SecretSchemaAttributeType>(0)};
    return s;
  }();
  return &schema;
}
#endif

// ---------------------------------------------------------------------------
// fprintd D-Bus live fingerprint verification context
// ---------------------------------------------------------------------------

struct FprintVerifyContext {
  GMainLoop* loop = nullptr;
  bool matched = false;
  bool finished = false;
  std::string failure_reason;

  ~FprintVerifyContext() {
    if (loop != nullptr) {
      g_main_loop_unref(loop);
      loop = nullptr;
    }
  }
};

void DestroyVerifyContextRef(gpointer user_data) {
  delete static_cast<std::shared_ptr<FprintVerifyContext>*>(user_data);
}

void OnFprintVerifyStatus(GDBusConnection* /*connection*/,
                          const gchar* /*sender_name*/,
                          const gchar* /*object_path*/,
                          const gchar* /*interface_name*/,
                          const gchar* /*signal_name*/,
                          GVariant* parameters,
                          gpointer user_data) {
  auto* ctx_ref =
      static_cast<std::shared_ptr<FprintVerifyContext>*>(user_data);
  if (!ctx_ref || !(*ctx_ref) || !parameters) return;
  FprintVerifyContext& ctx = **ctx_ref;
  if (ctx.finished) return;

  const gchar* result = nullptr;
  gboolean done = FALSE;
  if (!g_variant_is_of_type(parameters, G_VARIANT_TYPE("(sb)"))) {
    return;
  }
  g_variant_get(parameters, "(&sb)", &result, &done);

  if (g_strcmp0(result, "verify-match") == 0) {
    ctx.matched = true;
    ctx.finished = true;
    if (ctx.loop != nullptr) {
      g_main_loop_quit(ctx.loop);
    }
  } else if (done) {
    ctx.matched = false;
    ctx.finished = true;
    ctx.failure_reason =
        (result != nullptr && result[0] != '\0') ? result : "verify-failed";
    if (ctx.loop != nullptr) {
      g_main_loop_quit(ctx.loop);
    }
  }
}

gboolean OnFprintVerifyTimeout(gpointer user_data) {
  auto* ctx_ref =
      static_cast<std::shared_ptr<FprintVerifyContext>*>(user_data);
  if (ctx_ref && *ctx_ref && !(*ctx_ref)->finished) {
    FprintVerifyContext& ctx = **ctx_ref;
    ctx.matched = false;
    ctx.finished = true;
    ctx.failure_reason = "Fingerprint verification timed out.";
    if (ctx.loop != nullptr) {
      g_main_loop_quit(ctx.loop);
    }
  }
  return G_SOURCE_REMOVE;
}

gboolean OnFprintVerifyCancelled(GCancellable* /*cancellable*/,
                                 gpointer user_data) {
  auto* ctx_ref =
      static_cast<std::shared_ptr<FprintVerifyContext>*>(user_data);
  if (ctx_ref && *ctx_ref && !(*ctx_ref)->finished) {
    FprintVerifyContext& ctx = **ctx_ref;
    ctx.matched = false;
    ctx.finished = true;
    ctx.failure_reason = "Fingerprint verification cancelled.";
    if (ctx.loop != nullptr) {
      g_main_loop_quit(ctx.loop);
    }
  }
  return G_SOURCE_REMOVE;
}

bool GetDefaultFprintDevicePath(GDBusConnection* system_bus,
                                GCancellable* cancellable,
                                std::string* device_path_out) {
  g_autoptr(GError) error = nullptr;
  g_autoptr(GVariant) reply = g_dbus_connection_call_sync(
      system_bus, "net.reactivated.Fprint", "/net/reactivated/Fprint/Manager",
      "net.reactivated.Fprint.Manager", "GetDefaultDevice", nullptr,
      G_VARIANT_TYPE("(o)"), G_DBUS_CALL_FLAGS_NONE, 2000, cancellable, &error);
  if (!reply) {
    return false;
  }
  const gchar* path = nullptr;
  g_variant_get(reply, "(&o)", &path);
  if (path == nullptr || path[0] == '\0') {
    return false;
  }
  *device_path_out = path;
  return true;
}

}  // namespace

struct LinuxSecretStore::VerifyCancelState {
  GCancellable* cancellable = nullptr;

  VerifyCancelState() : cancellable(g_cancellable_new()) {}
  ~VerifyCancelState() { g_clear_object(&cancellable); }

  VerifyCancelState(const VerifyCancelState&) = delete;
  VerifyCancelState& operator=(const VerifyCancelState&) = delete;
};

LinuxSecretStore::LinuxSecretStore() = default;

LinuxSecretStore::~LinuxSecretStore() {
  Shutdown();
}

void LinuxSecretStore::Shutdown() {
  shutting_down_.store(true, std::memory_order_release);
  std::shared_ptr<VerifyCancelState> cancel_state;
  {
    std::lock_guard<std::mutex> lock(cancel_mutex_);
    cancel_state = active_cancel_;
  }
  if (cancel_state && cancel_state->cancellable != nullptr) {
    g_cancellable_cancel(cancel_state->cancellable);
  }
}

std::string LinuxSecretStore::GetDataDir() const {
  const char* base_raw = g_get_user_data_dir();
  if (base_raw == nullptr || base_raw[0] != '/') {
    return "";
  }
  std::string base(base_raw);
  while (base.size() > 1 && base.back() == '/') {
    base.pop_back();
  }
  return base + "/tamalock";
}

std::string LinuxSecretStore::GetConfigDir() const {
  const char* base_raw = g_get_user_config_dir();
  if (base_raw == nullptr || base_raw[0] != '/') {
    return "";
  }
  std::string base(base_raw);
  while (base.size() > 1 && base.back() == '/') {
    base.pop_back();
  }
  return base + "/tamalock";
}

void LinuxSecretStore::ScrubLegacyPlaintextFallbacks() const {
  std::call_once(legacy_scrub_once_, [this]() {
    const std::string data_dir = GetDataDir();
    if (data_dir.empty()) return;
    ScrubAndUnlinkFile(data_dir + "/biometric_seeds.json");
    ScrubAndUnlinkFile(data_dir + "/labels.json");
  });
}

std::string LinuxSecretStore::GetLocalBoxesPath() {
  ScrubLegacyPlaintextFallbacks();
  std::lock_guard<std::mutex> lock(mutex_);
  const std::string data_dir = GetDataDir();
  if (data_dir.empty()) return "";
  if (!EnsureDirectory0700(data_dir)) return "";
  const std::string boxes_dir = data_dir + "/boxes";
  if (!EnsureDirectory0700(boxes_dir)) return "";
  return boxes_dir;
}

std::string LinuxSecretStore::GetOrCreateDeviceId() {
  std::lock_guard<std::mutex> lock(mutex_);
  const std::string config_dir = GetConfigDir();
  if (config_dir.empty() || !EnsureDirectory0700(config_dir)) {
    return "";
  }
  const std::string id_path = config_dir + "/device_id";

  std::string existing;
  if (ReadFileToString(id_path, &existing) == ReadFileStatus::kOk) {
    while (!existing.empty() &&
           (existing.back() == '\n' || existing.back() == '\r' ||
            existing.back() == ' ')) {
      existing.pop_back();
    }
    if (existing.size() >= 32) {
      return existing;
    }
  }

  const std::string fresh = GenerateUuidV4();
  AtomicWriteFile0600(id_path, fresh + "\n");
  return fresh;
}

bool LinuxSecretStore::HasEnrolledFingerprint() const {
#if !(defined(TAMALOCK_HAS_LIBSECRET) && TAMALOCK_HAS_LIBSECRET)
  return false;
#else
  g_autoptr(GError) error = nullptr;
  g_autoptr(GDBusConnection) system_bus =
      g_bus_get_sync(G_BUS_TYPE_SYSTEM, nullptr, &error);
  if (!system_bus) {
    return false;
  }

  std::string device_path;
  if (!GetDefaultFprintDevicePath(system_bus, nullptr, &device_path)) {
    return false;
  }

  // Pass "" consistently (matching Claim("")) so fprintd resolves the calling
  // user from D-Bus peer credentials.
  g_autoptr(GError) list_err = nullptr;
  g_autoptr(GVariant) reply = g_dbus_connection_call_sync(
      system_bus, "net.reactivated.Fprint", device_path.c_str(),
      "net.reactivated.Fprint.Device", "ListEnrolledFingers",
      g_variant_new("(s)", ""), G_VARIANT_TYPE("(as)"), G_DBUS_CALL_FLAGS_NONE,
      2000, nullptr, &list_err);
  if (!reply) {
    return false;
  }

  g_autoptr(GVariantIter) iter = nullptr;
  g_variant_get(reply, "(as)", &iter);
  const gsize count = iter ? g_variant_iter_n_children(iter) : 0;
  return count > 0;
#endif
}

bool LinuxSecretStore::VerifyLiveFingerprint(std::string* error_out) const {
  std::unique_lock<std::mutex> fprint_lock(fprint_mutex_, std::try_to_lock);
  if (!fprint_lock.owns_lock()) {
    *error_out = "Fingerprint verification is already in progress.";
    return false;
  }

  auto cancel_state = std::make_shared<VerifyCancelState>();
  {
    std::lock_guard<std::mutex> lock(cancel_mutex_);
    if (shutting_down_.load(std::memory_order_acquire)) {
      *error_out = "Fingerprint verification cancelled.";
      return false;
    }
    active_cancel_ = cancel_state;
  }
  struct ScopedActiveCancelReset {
    std::mutex* mutex;
    std::shared_ptr<VerifyCancelState>* slot;
    ~ScopedActiveCancelReset() {
      std::lock_guard<std::mutex> lock(*mutex);
      slot->reset();
    }
  } reset_active_cancel{&cancel_mutex_, &active_cancel_};

  g_autoptr(GError) bus_err = nullptr;
  g_autoptr(GDBusConnection) system_bus = g_bus_get_sync(
      G_BUS_TYPE_SYSTEM, cancel_state->cancellable, &bus_err);
  if (!system_bus) {
    *error_out = g_cancellable_is_cancelled(cancel_state->cancellable)
                     ? "Fingerprint verification cancelled."
                     : "System D-Bus is unavailable for fingerprint "
                       "verification.";
    return false;
  }

  std::string device_path;
  if (!GetDefaultFprintDevicePath(system_bus, cancel_state->cancellable,
                                  &device_path)) {
    *error_out = g_cancellable_is_cancelled(cancel_state->cancellable)
                     ? "Fingerprint verification cancelled."
                     : "No fprintd fingerprint device is available.";
    return false;
  }

  g_autoptr(GError) claim_err = nullptr;
  g_autoptr(GVariant) claim_reply = g_dbus_connection_call_sync(
      system_bus, "net.reactivated.Fprint", device_path.c_str(),
      "net.reactivated.Fprint.Device", "Claim", g_variant_new("(s)", ""),
      nullptr, G_DBUS_CALL_FLAGS_NONE, 5000, cancel_state->cancellable,
      &claim_err);
  if (!claim_reply) {
    *error_out = g_cancellable_is_cancelled(cancel_state->cancellable)
                     ? "Fingerprint verification cancelled."
                     : (claim_err ? claim_err->message
                                  : "Failed to claim fingerprint reader.");
    return false;
  }

  // Dedicated thread-default GMainContext so VerifyStatus signals dispatch
  // cleanly on this worker thread without blocking the GTK UI loop.
  GMainContext* thread_ctx = g_main_context_new();
  g_main_context_push_thread_default(thread_ctx);
  GMainLoop* loop = g_main_loop_new(thread_ctx, FALSE);

  auto verify_ctx = std::make_shared<FprintVerifyContext>();
  verify_ctx->loop = g_main_loop_ref(loop);

  const guint sub_id = g_dbus_connection_signal_subscribe(
      system_bus, "net.reactivated.Fprint", "net.reactivated.Fprint.Device",
      "VerifyStatus", device_path.c_str(), nullptr, G_DBUS_SIGNAL_FLAGS_NONE,
      OnFprintVerifyStatus, new std::shared_ptr<FprintVerifyContext>(verify_ctx),
      DestroyVerifyContextRef);

  GSource* timeout_src =
      g_timeout_source_new_seconds(kFprintVerifyTimeoutSeconds);
  g_source_set_callback(timeout_src, OnFprintVerifyTimeout,
                        new std::shared_ptr<FprintVerifyContext>(verify_ctx),
                        DestroyVerifyContextRef);
  g_source_attach(timeout_src, thread_ctx);

  GSource* cancel_src = g_cancellable_source_new(cancel_state->cancellable);
  g_source_set_callback(cancel_src, G_SOURCE_FUNC(OnFprintVerifyCancelled),
                        new std::shared_ptr<FprintVerifyContext>(verify_ctx),
                        DestroyVerifyContextRef);
  g_source_attach(cancel_src, thread_ctx);

  g_autoptr(GError) start_err = nullptr;
  g_autoptr(GVariant) start_reply = g_dbus_connection_call_sync(
      system_bus, "net.reactivated.Fprint", device_path.c_str(),
      "net.reactivated.Fprint.Device", "VerifyStart",
      g_variant_new("(s)", "any"), nullptr, G_DBUS_CALL_FLAGS_NONE, 5000,
      cancel_state->cancellable, &start_err);

  if (!start_reply) {
    *error_out = g_cancellable_is_cancelled(cancel_state->cancellable)
                     ? "Fingerprint verification cancelled."
                     : (start_err ? start_err->message
                                  : "Failed to start fingerprint verification.");
  } else if (g_cancellable_is_cancelled(cancel_state->cancellable)) {
    verify_ctx->matched = false;
    verify_ctx->finished = true;
    verify_ctx->failure_reason = "Fingerprint verification cancelled.";
    *error_out = verify_ctx->failure_reason;
  } else {
    g_main_loop_run(loop);
    if (!verify_ctx->matched) {
      *error_out = verify_ctx->failure_reason.empty()
                       ? "Fingerprint verification failed."
                       : verify_ctx->failure_reason;
    }
  }

  g_source_destroy(cancel_src);
  g_source_unref(cancel_src);
  g_source_destroy(timeout_src);
  g_source_unref(timeout_src);
  if (sub_id != 0) {
    g_dbus_connection_signal_unsubscribe(system_bus, sub_id);
  }

  // Best-effort VerifyStop and Release regardless of outcome (including
  // cancellation, so the fingerprint reader is not left claimed).
  g_autoptr(GVariant) stop_reply = g_dbus_connection_call_sync(
      system_bus, "net.reactivated.Fprint", device_path.c_str(),
      "net.reactivated.Fprint.Device", "VerifyStop", nullptr, nullptr,
      G_DBUS_CALL_FLAGS_NONE, 2000, nullptr, nullptr);
  (void)stop_reply;

  g_autoptr(GVariant) release_reply = g_dbus_connection_call_sync(
      system_bus, "net.reactivated.Fprint", device_path.c_str(),
      "net.reactivated.Fprint.Device", "Release", nullptr, nullptr,
      G_DBUS_CALL_FLAGS_NONE, 2000, nullptr, nullptr);
  (void)release_reply;

  g_main_loop_unref(loop);
  g_main_context_pop_thread_default(thread_ctx);
  g_main_context_unref(thread_ctx);

  return verify_ctx->matched;
}

bool LinuxSecretStore::StoreSeedMaterial(const std::string& account,
                                         const std::string& base64_seed) {
  ScrubLegacyPlaintextFallbacks();
#if defined(TAMALOCK_HAS_LIBSECRET) && TAMALOCK_HAS_LIBSECRET
  g_autoptr(GError) err = nullptr;
  const std::string label = "Tamalock PQ Biometric Seed (" + account + ")";
  const gboolean stored = secret_password_store_sync(
      GetBiometricSeedSchema(), SECRET_COLLECTION_DEFAULT, label.c_str(),
      base64_seed.c_str(), nullptr, &err, "account", account.c_str(),
      static_cast<const gchar*>(nullptr));
  return stored != FALSE;
#else
  (void)account;
  (void)base64_seed;
  return false;
#endif
}

bool LinuxSecretStore::LookupSeedMaterial(const std::string& account,
                                          std::string* base64_seed_out) {
  ScrubLegacyPlaintextFallbacks();
  base64_seed_out->clear();
#if defined(TAMALOCK_HAS_LIBSECRET) && TAMALOCK_HAS_LIBSECRET
  g_autoptr(GError) err = nullptr;
  gchar* secret = secret_password_lookup_sync(
      GetBiometricSeedSchema(), nullptr, &err, "account", account.c_str(),
      static_cast<const gchar*>(nullptr));
  if (secret != nullptr) {
    *base64_seed_out = secret;
    secret_password_free(secret);
    return true;
  }
  return false;
#else
  (void)account;
  return false;
#endif
}

bool LinuxSecretStore::ClearSeedMaterial(const std::string& account) {
  ScrubLegacyPlaintextFallbacks();
#if defined(TAMALOCK_HAS_LIBSECRET) && TAMALOCK_HAS_LIBSECRET
  g_autoptr(GError) err = nullptr;
  const gboolean cleared = secret_password_clear_sync(
      GetBiometricSeedSchema(), nullptr, &err, "account", account.c_str(),
      static_cast<const gchar*>(nullptr));
  return (cleared != FALSE) || (err == nullptr);
#else
  (void)account;
  return false;
#endif
}

BiometricSeedResult LinuxSecretStore::CreateBiometricSeed(
    const std::string& account) {
  BiometricSeedResult result;
  if (!IsValidBiometricAccount(account)) {
    result.error_code = "biometric_auth_failed";
    result.error_message = "Invalid biometric seed account identifier.";
    return result;
  }

#if !(defined(TAMALOCK_HAS_LIBSECRET) && TAMALOCK_HAS_LIBSECRET)
  ScrubLegacyPlaintextFallbacks();
  result.error_code = "biometric_auth_failed";
  result.error_message =
      "Secret Service (libsecret) is unavailable on this build.";
  return result;
#else
  std::string verify_err;
  if (!VerifyLiveFingerprint(&verify_err)) {
    result.error_code = "biometric_auth_failed";
    result.error_message = verify_err;
    return result;
  }

  std::vector<uint8_t> raw(kBiometricSeedBytes);
  if (!FillSecureRandom(raw.data(), raw.size())) {
    SecureZeroize(raw.data(), raw.size());
    result.error_code = "biometric_auth_failed";
    result.error_message = "Failed to generate cryptographically random seed.";
    return result;
  }

  gchar* b64_raw = g_base64_encode(raw.data(), raw.size());
  if (!b64_raw) {
    SecureZeroize(raw.data(), raw.size());
    result.error_code = "biometric_auth_failed";
    result.error_message = "Failed to encode biometric seed.";
    return result;
  }
  std::string b64_str(b64_raw);
  SecureZeroize(b64_raw, std::strlen(b64_raw));
  g_free(b64_raw);

  // Never hold mutex_ across blocking libsecret D-Bus calls.
  const bool stored = StoreSeedMaterial(account, b64_str);
  SecureZeroize(b64_str.data(), b64_str.size());

  if (!stored) {
    SecureZeroize(raw.data(), raw.size());
    result.error_code = "biometric_auth_failed";
    result.error_message =
        "Failed to persist biometric seed in Secret Service.";
    return result;
  }

  result.ok = true;
  result.seed = std::move(raw);
  return result;
#endif
}

BiometricSeedResult LinuxSecretStore::FetchBiometricSeed(
    const std::string& account,
    const std::string& /*reason*/) {
  BiometricSeedResult result;
  if (!IsValidBiometricAccount(account)) {
    result.error_code = "biometric_key_missing";
    result.error_message = "Invalid biometric seed account identifier.";
    return result;
  }

#if !(defined(TAMALOCK_HAS_LIBSECRET) && TAMALOCK_HAS_LIBSECRET)
  ScrubLegacyPlaintextFallbacks();
  result.error_code = "biometric_key_missing";
  result.error_message =
      "Secret Service (libsecret) is unavailable on this build.";
  return result;
#else
  // Always verify live hardware fingerprint presence FIRST.
  std::string verify_err;
  if (!VerifyLiveFingerprint(&verify_err)) {
    result.error_code = "biometric_auth_failed";
    result.error_message = verify_err;
    return result;
  }

  std::string b64_str;
  // Never hold mutex_ across blocking libsecret D-Bus calls.
  const bool found = LookupSeedMaterial(account, &b64_str);

  if (!found || b64_str.empty()) {
    if (!b64_str.empty()) {
      SecureZeroize(b64_str.data(), b64_str.size());
    }
    result.error_code = "biometric_key_missing";
    result.error_message = "Biometric PQ seed not found on this device.";
    return result;
  }

  gsize decoded_len = 0;
  guchar* decoded = g_base64_decode(b64_str.c_str(), &decoded_len);
  SecureZeroize(b64_str.data(), b64_str.size());

  if (!decoded || decoded_len != kBiometricSeedBytes) {
    if (decoded) {
      SecureZeroize(decoded, decoded_len);
      g_free(decoded);
    }
    result.error_code = "biometric_key_missing";
    result.error_message = "Stored biometric PQ seed is corrupted or invalid.";
    return result;
  }

  result.seed.assign(decoded, decoded + decoded_len);
  SecureZeroize(decoded, decoded_len);
  g_free(decoded);
  result.ok = true;
  return result;
#endif
}

bool LinuxSecretStore::DeleteBiometricSeed(const std::string& account) {
  if (!IsValidBiometricAccount(account)) return false;
  return ClearSeedMaterial(account);
}

std::optional<std::string> LinuxSecretStore::ReadLegacyBoxLabelsJson() const {
  ScrubLegacyPlaintextFallbacks();
#if defined(TAMALOCK_HAS_LIBSECRET) && TAMALOCK_HAS_LIBSECRET
  g_autoptr(GError) err = nullptr;
  gchar* raw = secret_password_lookup_sync(
      GetBoxLabelsSchema(), nullptr, &err, "slot", "all",
      static_cast<const gchar*>(nullptr));
  if (err != nullptr || raw == nullptr) {
    if (raw != nullptr) {
      secret_password_free(raw);
    }
    return std::nullopt;
  }
  std::string json(raw);
  secret_password_free(raw);
  if (json.empty()) {
    return std::nullopt;
  }
  return json;
#else
  return std::nullopt;
#endif
}

}  // namespace tamalock
