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
#include <cctype>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <variant>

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

std::string ToLowerAscii(std::string s) {
  std::transform(s.begin(), s.end(), s.begin(), [](unsigned char c) {
    return static_cast<char>(std::tolower(c));
  });
  return s;
}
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

// ---------------------------------------------------------------------------
// Minimal self-contained flat JSON parser & serializer (zero extra deps)
// ---------------------------------------------------------------------------

using JsonScalar =
    std::variant<std::monostate, bool, int64_t, double, std::string>;

std::string EscapeJsonString(const std::string& input) {
  std::string out;
  out.reserve(input.size() + 2);
  out.push_back('"');
  for (unsigned char c : input) {
    switch (c) {
      case '"':
        out += "\\\"";
        break;
      case '\\':
        out += "\\\\";
        break;
      case '\b':
        out += "\\b";
        break;
      case '\f':
        out += "\\f";
        break;
      case '\n':
        out += "\\n";
        break;
      case '\r':
        out += "\\r";
        break;
      case '\t':
        out += "\\t";
        break;
      default:
        if (c < 0x20) {
          char hex[7];
          std::snprintf(hex, sizeof(hex), "\\u%04x", static_cast<unsigned>(c));
          out += hex;
        } else {
          out.push_back(static_cast<char>(c));
        }
        break;
    }
  }
  out.push_back('"');
  return out;
}

class FlatJsonParser {
 public:
  explicit FlatJsonParser(const std::string& text) : text_(text) {}

  bool ParseObject(std::map<std::string, JsonScalar>* out) {
    out->clear();
    SkipWs();
    if (!Consume('{')) return false;
    SkipWs();
    if (Peek() == '}') {
      ++pos_;
      SkipWs();
      return pos_ == text_.size();
    }
    while (pos_ < text_.size()) {
      SkipWs();
      std::string key;
      if (!ParseString(&key)) return false;
      SkipWs();
      if (!Consume(':')) return false;
      SkipWs();
      JsonScalar val;
      if (!ParseValue(&val)) return false;
      (*out)[std::move(key)] = std::move(val);
      SkipWs();
      if (Consume(',')) continue;
      if (Consume('}')) {
        SkipWs();
        return pos_ == text_.size();
      }
      return false;
    }
    return false;
  }

 private:
  void SkipWs() {
    while (pos_ < text_.size() &&
           (text_[pos_] == ' ' || text_[pos_] == '\t' || text_[pos_] == '\n' ||
            text_[pos_] == '\r')) {
      ++pos_;
    }
  }

  char Peek() const { return pos_ < text_.size() ? text_[pos_] : '\0'; }

  bool Consume(char ch) {
    if (Peek() == ch) {
      ++pos_;
      return true;
    }
    return false;
  }

  void AppendUtf8(uint32_t cp, std::string* out) {
    if (cp <= 0x7f) {
      out->push_back(static_cast<char>(cp));
    } else if (cp <= 0x7ff) {
      out->push_back(static_cast<char>(0xc0 | (cp >> 6)));
      out->push_back(static_cast<char>(0x80 | (cp & 0x3f)));
    } else if (cp <= 0xffff) {
      out->push_back(static_cast<char>(0xe0 | (cp >> 12)));
      out->push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3f)));
      out->push_back(static_cast<char>(0x80 | (cp & 0x3f)));
    } else if (cp <= 0x10ffff) {
      out->push_back(static_cast<char>(0xf0 | (cp >> 18)));
      out->push_back(static_cast<char>(0x80 | ((cp >> 12) & 0x3f)));
      out->push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3f)));
      out->push_back(static_cast<char>(0x80 | (cp & 0x3f)));
    }
  }

  bool ParseHex4(uint32_t* out) {
    if (pos_ + 4 > text_.size()) return false;
    uint32_t val = 0;
    for (int i = 0; i < 4; ++i) {
      const char c = text_[pos_++];
      val <<= 4;
      if (c >= '0' && c <= '9') {
        val |= static_cast<uint32_t>(c - '0');
      } else if (c >= 'a' && c <= 'f') {
        val |= static_cast<uint32_t>(10 + c - 'a');
      } else if (c >= 'A' && c <= 'F') {
        val |= static_cast<uint32_t>(10 + c - 'A');
      } else {
        return false;
      }
    }
    *out = val;
    return true;
  }

  bool ParseString(std::string* out) {
    if (!Consume('"')) return false;
    out->clear();
    while (pos_ < text_.size()) {
      const char c = text_[pos_++];
      if (c == '"') return true;
      if (static_cast<unsigned char>(c) < 0x20) {
        return false;  // RFC 8259 forbids unescaped control characters.
      }
      if (c == '\\') {
        if (pos_ >= text_.size()) return false;
        const char esc = text_[pos_++];
        switch (esc) {
          case '"':
          case '\\':
          case '/':
            out->push_back(esc);
            break;
          case 'b':
            out->push_back('\b');
            break;
          case 'f':
            out->push_back('\f');
            break;
          case 'n':
            out->push_back('\n');
            break;
          case 'r':
            out->push_back('\r');
            break;
          case 't':
            out->push_back('\t');
            break;
          case 'u': {
            uint32_t cp = 0;
            if (!ParseHex4(&cp)) return false;
            if (cp == 0) {
              return false;  // Reject NUL codepoint to avoid C-string truncation.
            }
            if (cp >= 0xD800 && cp <= 0xDBFF) {
              // High surrogate must be followed immediately by a low surrogate.
              if (pos_ + 6 > text_.size() || text_[pos_] != '\\' ||
                  text_[pos_ + 1] != 'u') {
                return false;
              }
              pos_ += 2;
              uint32_t low = 0;
              if (!ParseHex4(&low) || low < 0xDC00 || low > 0xDFFF) {
                return false;
              }
              const uint32_t combined =
                  0x10000U + (((cp - 0xD800U) << 10) | (low - 0xDC00U));
              AppendUtf8(combined, out);
            } else if (cp >= 0xDC00 && cp <= 0xDFFF) {
              // Reject lone low surrogate.
              return false;
            } else {
              AppendUtf8(cp, out);
            }
            break;
          }
          default:
            return false;
        }
      } else {
        out->push_back(c);
      }
    }
    return false;
  }

  bool ParseValue(JsonScalar* out) {
    const char c = Peek();
    if (c == '"') {
      std::string s;
      if (!ParseString(&s)) return false;
      *out = std::move(s);
      return true;
    }
    if (text_.compare(pos_, 4, "true") == 0) {
      pos_ += 4;
      *out = true;
      return true;
    }
    if (text_.compare(pos_, 5, "false") == 0) {
      pos_ += 5;
      *out = false;
      return true;
    }
    if (text_.compare(pos_, 4, "null") == 0) {
      pos_ += 4;
      *out = std::monostate{};
      return true;
    }
    if (c == '-' || (c >= '0' && c <= '9')) {
      const size_t start = pos_;
      bool is_float = false;
      if (text_[pos_] == '-') ++pos_;
      const size_t int_start = pos_;
      while (pos_ < text_.size() &&
             std::isdigit(static_cast<unsigned char>(text_[pos_]))) {
        ++pos_;
      }
      if (pos_ == int_start) {
        return false;  // Require at least one integer digit.
      }
      if (pos_ < text_.size() && text_[pos_] == '.') {
        is_float = true;
        ++pos_;
        const size_t frac_start = pos_;
        while (pos_ < text_.size() &&
               std::isdigit(static_cast<unsigned char>(text_[pos_]))) {
          ++pos_;
        }
        if (pos_ == frac_start) {
          return false;  // Require at least one fractional digit after '.'.
        }
      }
      if (pos_ < text_.size() && (text_[pos_] == 'e' || text_[pos_] == 'E')) {
        is_float = true;
        ++pos_;
        if (pos_ < text_.size() && (text_[pos_] == '+' || text_[pos_] == '-')) {
          ++pos_;
        }
        const size_t exp_start = pos_;
        while (pos_ < text_.size() &&
               std::isdigit(static_cast<unsigned char>(text_[pos_]))) {
          ++pos_;
        }
        if (pos_ == exp_start) {
          return false;  // Require at least one exponent digit.
        }
      }
      const std::string token = text_.substr(start, pos_ - start);
      char* endptr = nullptr;
      if (is_float) {
        errno = 0;
        const double d = g_ascii_strtod(token.c_str(), &endptr);
        if (endptr == token.c_str() || *endptr != '\0' || errno == ERANGE ||
            !std::isfinite(d)) {
          return false;
        }
        *out = d;
      } else {
        errno = 0;
        const long long v = std::strtoll(token.c_str(), &endptr, 10);
        if (endptr == token.c_str() || *endptr != '\0' || errno == ERANGE) {
          return false;
        }
        *out = static_cast<int64_t>(v);
      }
      return true;
    }
    return false;
  }

  const std::string& text_;
  size_t pos_ = 0;
};

std::string SerializeFlatJson(const std::map<std::string, JsonScalar>& map) {
  std::string out = "{\n";
  size_t idx = 0;
  for (const auto& [k, v] : map) {
    out += "  ";
    out += EscapeJsonString(k);
    out += ": ";
    if (std::holds_alternative<std::monostate>(v)) {
      out += "null";
    } else if (std::holds_alternative<bool>(v)) {
      out += std::get<bool>(v) ? "true" : "false";
    } else if (std::holds_alternative<int64_t>(v)) {
      out += std::to_string(std::get<int64_t>(v));
    } else if (std::holds_alternative<double>(v)) {
      char num_buf[G_ASCII_DTOSTR_BUF_SIZE];
      const double d = std::get<double>(v);
      if (std::isfinite(d)) {
        g_ascii_dtostr(num_buf, sizeof(num_buf), d);
        out += num_buf;
        if (std::strchr(num_buf, '.') == nullptr &&
            std::strchr(num_buf, 'e') == nullptr &&
            std::strchr(num_buf, 'E') == nullptr) {
          out += ".0";
        }
      } else {
        out += "0.0";
      }
    } else if (std::holds_alternative<std::string>(v)) {
      out += EscapeJsonString(std::get<std::string>(v));
    }
    if (++idx < map.size()) {
      out.push_back(',');
    }
    out.push_back('\n');
  }
  out += "}\n";
  return out;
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
};

void OnFprintVerifyStatus(GDBusConnection* /*connection*/,
                          const gchar* /*sender_name*/,
                          const gchar* /*object_path*/,
                          const gchar* /*interface_name*/,
                          const gchar* /*signal_name*/,
                          GVariant* parameters,
                          gpointer user_data) {
  auto* ctx = static_cast<FprintVerifyContext*>(user_data);
  if (!ctx || !parameters) return;

  const gchar* result = nullptr;
  gboolean done = FALSE;
  if (!g_variant_is_of_type(parameters, G_VARIANT_TYPE("(sb)"))) {
    return;
  }
  g_variant_get(parameters, "(&sb)", &result, &done);

  if (g_strcmp0(result, "verify-match") == 0) {
    ctx->matched = true;
    ctx->finished = true;
    g_main_loop_quit(ctx->loop);
  } else if (done) {
    ctx->matched = false;
    ctx->finished = true;
    ctx->failure_reason =
        (result != nullptr && result[0] != '\0') ? result : "verify-failed";
    g_main_loop_quit(ctx->loop);
  }
}

gboolean OnFprintVerifyTimeout(gpointer user_data) {
  auto* ctx = static_cast<FprintVerifyContext*>(user_data);
  if (ctx && !ctx->finished) {
    ctx->matched = false;
    ctx->finished = true;
    ctx->failure_reason = "Fingerprint verification timed out.";
    g_main_loop_quit(ctx->loop);
  }
  return G_SOURCE_REMOVE;
}

bool GetDefaultFprintDevicePath(GDBusConnection* system_bus,
                                std::string* device_path_out) {
  g_autoptr(GError) error = nullptr;
  g_autoptr(GVariant) reply = g_dbus_connection_call_sync(
      system_bus, "net.reactivated.Fprint", "/net/reactivated/Fprint/Manager",
      "net.reactivated.Fprint.Manager", "GetDefaultDevice", nullptr,
      G_VARIANT_TYPE("(o)"), G_DBUS_CALL_FLAGS_NONE, 2000, nullptr, &error);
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

LinuxSecretStore::LinuxSecretStore() = default;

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
  if (!GetDefaultFprintDevicePath(system_bus, &device_path)) {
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

  g_autoptr(GError) bus_err = nullptr;
  g_autoptr(GDBusConnection) system_bus =
      g_bus_get_sync(G_BUS_TYPE_SYSTEM, nullptr, &bus_err);
  if (!system_bus) {
    *error_out = "System D-Bus is unavailable for fingerprint verification.";
    return false;
  }

  std::string device_path;
  if (!GetDefaultFprintDevicePath(system_bus, &device_path)) {
    *error_out = "No fprintd fingerprint device is available.";
    return false;
  }

  g_autoptr(GError) claim_err = nullptr;
  g_autoptr(GVariant) claim_reply = g_dbus_connection_call_sync(
      system_bus, "net.reactivated.Fprint", device_path.c_str(),
      "net.reactivated.Fprint.Device", "Claim", g_variant_new("(s)", ""),
      nullptr, G_DBUS_CALL_FLAGS_NONE, 5000, nullptr, &claim_err);
  if (!claim_reply) {
    *error_out = claim_err ? claim_err->message
                           : "Failed to claim fingerprint reader.";
    return false;
  }

  // Dedicated thread-default GMainContext so VerifyStatus signals dispatch
  // cleanly on this worker thread without blocking the GTK UI loop.
  GMainContext* thread_ctx = g_main_context_new();
  g_main_context_push_thread_default(thread_ctx);
  GMainLoop* loop = g_main_loop_new(thread_ctx, FALSE);

  FprintVerifyContext verify_ctx;
  verify_ctx.loop = loop;

  const guint sub_id = g_dbus_connection_signal_subscribe(
      system_bus, "net.reactivated.Fprint", "net.reactivated.Fprint.Device",
      "VerifyStatus", device_path.c_str(), nullptr, G_DBUS_SIGNAL_FLAGS_NONE,
      OnFprintVerifyStatus, &verify_ctx, nullptr);

  GSource* timeout_src =
      g_timeout_source_new_seconds(kFprintVerifyTimeoutSeconds);
  g_source_set_callback(timeout_src, OnFprintVerifyTimeout, &verify_ctx,
                        nullptr);
  g_source_attach(timeout_src, thread_ctx);

  g_autoptr(GError) start_err = nullptr;
  g_autoptr(GVariant) start_reply = g_dbus_connection_call_sync(
      system_bus, "net.reactivated.Fprint", device_path.c_str(),
      "net.reactivated.Fprint.Device", "VerifyStart",
      g_variant_new("(s)", "any"), nullptr, G_DBUS_CALL_FLAGS_NONE, 5000,
      nullptr, &start_err);

  if (!start_reply) {
    *error_out = start_err ? start_err->message
                           : "Failed to start fingerprint verification.";
  } else {
    g_main_loop_run(loop);
    if (!verify_ctx.matched) {
      *error_out = verify_ctx.failure_reason.empty()
                       ? "Fingerprint verification failed."
                       : verify_ctx.failure_reason;
    }
  }

  g_source_destroy(timeout_src);
  g_source_unref(timeout_src);
  g_dbus_connection_signal_unsubscribe(system_bus, sub_id);

  // Best-effort VerifyStop and Release regardless of outcome.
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

  return verify_ctx.matched;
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

bool LinuxSecretStore::LookupBoxLabelsFromSecretService(
    std::map<std::string, std::string>* out) const {
  out->clear();
  ScrubLegacyPlaintextFallbacks();
#if defined(TAMALOCK_HAS_LIBSECRET) && TAMALOCK_HAS_LIBSECRET
  g_autoptr(GError) err = nullptr;
  gchar* raw = secret_password_lookup_sync(
      GetBoxLabelsSchema(), nullptr, &err, "slot", "all",
      static_cast<const gchar*>(nullptr));
  if (err != nullptr) {
    if (raw != nullptr) {
      secret_password_free(raw);
    }
    return false;
  }
  if (raw == nullptr) {
    return true;  // No labels stored yet.
  }

  std::string json(raw);
  secret_password_free(raw);
  std::map<std::string, JsonScalar> parsed;
  FlatJsonParser parser(json);
  const bool parsed_ok = parser.ParseObject(&parsed);
  SecureZeroize(json.data(), json.size());
  if (!parsed_ok) {
    return false;
  }

  for (const auto& [k, v] : parsed) {
    if (std::holds_alternative<std::string>(v)) {
      (*out)[ToLowerAscii(k)] = std::get<std::string>(v);
    }
  }
  return true;
#else
  return false;
#endif
}

std::map<std::string, std::string> LinuxSecretStore::GetBoxLabels() {
  std::map<std::string, std::string> labels;
  // Never hold mutex_ across blocking libsecret D-Bus calls.
  if (!LookupBoxLabelsFromSecretService(&labels)) {
    return {};
  }
  return labels;
}

bool LinuxSecretStore::SetBoxLabel(const std::string& box_id,
                                   const std::string& name) {
  if (box_id.empty() || name.empty()) return false;
#if defined(TAMALOCK_HAS_LIBSECRET) && TAMALOCK_HAS_LIBSECRET
  std::lock_guard<std::mutex> lock(labels_mutex_);
  std::map<std::string, std::string> labels;
  if (!LookupBoxLabelsFromSecretService(&labels)) {
    return false;
  }
  labels[ToLowerAscii(box_id)] = name;

  std::map<std::string, JsonScalar> scalars;
  for (const auto& [k, v] : labels) {
    scalars[k] = v;
  }
  std::string json = SerializeFlatJson(scalars);

  g_autoptr(GError) err = nullptr;
  const gboolean stored = secret_password_store_sync(
      GetBoxLabelsSchema(), SECRET_COLLECTION_DEFAULT, "Tamalock Vault Labels",
      json.c_str(), nullptr, &err, "slot", "all",
      static_cast<const gchar*>(nullptr));
  SecureZeroize(json.data(), json.size());
  return stored != FALSE;
#else
  ScrubLegacyPlaintextFallbacks();
  return false;
#endif
}

bool LinuxSecretStore::DeleteBoxLabel(const std::string& box_id) {
  if (box_id.empty()) return false;
#if defined(TAMALOCK_HAS_LIBSECRET) && TAMALOCK_HAS_LIBSECRET
  std::lock_guard<std::mutex> lock(labels_mutex_);
  std::map<std::string, std::string> labels;
  if (!LookupBoxLabelsFromSecretService(&labels)) {
    return false;
  }
  const std::string key = ToLowerAscii(box_id);
  if (labels.erase(key) == 0) {
    return true;
  }

  std::map<std::string, JsonScalar> scalars;
  for (const auto& [k, v] : labels) {
    scalars[k] = v;
  }
  std::string json = SerializeFlatJson(scalars);

  g_autoptr(GError) err = nullptr;
  const gboolean stored = secret_password_store_sync(
      GetBoxLabelsSchema(), SECRET_COLLECTION_DEFAULT, "Tamalock Vault Labels",
      json.c_str(), nullptr, &err, "slot", "all",
      static_cast<const gchar*>(nullptr));
  SecureZeroize(json.data(), json.size());
  return stored != FALSE;
#else
  ScrubLegacyPlaintextFallbacks();
  return false;
#endif
}

FlValue* LinuxSecretStore::GetPrefs() {
  std::lock_guard<std::mutex> lock(mutex_);
  g_autoptr(FlValue) result = fl_value_new_map();
  const std::string config_dir = GetConfigDir();
  if (config_dir.empty()) {
    return g_steal_pointer(&result);
  }

  std::string content;
  if (ReadFileToString(config_dir + "/prefs.json", &content) !=
      ReadFileStatus::kOk) {
    return g_steal_pointer(&result);
  }

  std::map<std::string, JsonScalar> parsed;
  FlatJsonParser parser(content);
  if (!parser.ParseObject(&parsed)) {
    return g_steal_pointer(&result);
  }

  for (const auto& [k, v] : parsed) {
    if (std::holds_alternative<bool>(v)) {
      fl_value_set_string_take(
          result, k.c_str(),
          fl_value_new_bool(std::get<bool>(v) ? TRUE : FALSE));
    } else if (std::holds_alternative<int64_t>(v)) {
      fl_value_set_string_take(result, k.c_str(),
                               fl_value_new_int(std::get<int64_t>(v)));
    } else if (std::holds_alternative<double>(v)) {
      fl_value_set_string_take(result, k.c_str(),
                               fl_value_new_float(std::get<double>(v)));
    } else if (std::holds_alternative<std::string>(v)) {
      fl_value_set_string_take(
          result, k.c_str(),
          fl_value_new_string(std::get<std::string>(v).c_str()));
    }
  }
  return g_steal_pointer(&result);
}

bool LinuxSecretStore::SetPref(const std::string& key, FlValue* value) {
  if (key.empty()) return false;
  std::lock_guard<std::mutex> lock(mutex_);

  const std::string config_dir = GetConfigDir();
  if (config_dir.empty()) return false;

  const std::string prefs_path = config_dir + "/prefs.json";
  std::map<std::string, JsonScalar> parsed;
  std::string content;
  const ReadFileStatus status = ReadFileToString(prefs_path, &content);
  if (status == ReadFileStatus::kError) {
    // Refuse to overwrite an existing unreadable/symlinked prefs file.
    return false;
  }
  if (status == ReadFileStatus::kOk) {
    FlatJsonParser parser(content);
    if (!parser.ParseObject(&parsed)) {
      // Refuse to overwrite an existing prefs file that failed to parse.
      return false;
    }
  }

  if (value == nullptr || fl_value_get_type(value) == FL_VALUE_TYPE_NULL) {
    parsed.erase(key);
  } else {
    switch (fl_value_get_type(value)) {
      case FL_VALUE_TYPE_BOOL:
        parsed[key] = (fl_value_get_bool(value) != FALSE);
        break;
      case FL_VALUE_TYPE_INT:
        parsed[key] = static_cast<int64_t>(fl_value_get_int(value));
        break;
      case FL_VALUE_TYPE_FLOAT: {
        const double f = fl_value_get_float(value);
        if (!std::isfinite(f)) return false;
        parsed[key] = f;
        break;
      }
      case FL_VALUE_TYPE_STRING:
        parsed[key] = std::string(fl_value_get_string(value));
        break;
      default:
        return false;
    }
  }

  return AtomicWriteFile0600(prefs_path, SerializeFlatJson(parsed));
}

}  // namespace tamalock
