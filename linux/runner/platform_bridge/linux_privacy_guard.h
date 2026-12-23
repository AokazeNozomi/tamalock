#ifndef TAMALOCK_LINUX_PRIVACY_GUARD_H_
#define TAMALOCK_LINUX_PRIVACY_GUARD_H_

#include <gio/gio.h>

#include <atomic>
#include <cstdint>
#include <functional>
#include <memory>
#include <string>

namespace tamalock {

// Monitors Linux desktop screen-lock and sleep D-Bus signals asynchronously via
// GIO GDBusConnection (never blocking the GTK UI thread at startup):
//   - System Bus: org.freedesktop.login1.Session (Lock)
//   - System Bus: org.freedesktop.login1.Manager (PrepareForSleep == true)
//   - Session Bus: org.gnome.ScreenSaver (ActiveChanged == true)
//   - Session Bus: org.freedesktop.ScreenSaver (ActiveChanged == true)
// Invokes on_session_locked on the GLib main loop whenever the desktop locks.
class LinuxPrivacyGuard {
 public:
  explicit LinuxPrivacyGuard(std::function<void()> on_session_locked);
  ~LinuxPrivacyGuard();

  LinuxPrivacyGuard(const LinuxPrivacyGuard&) = delete;
  LinuxPrivacyGuard& operator=(const LinuxPrivacyGuard&) = delete;

 private:
  struct AsyncCallbackCtx {
    LinuxPrivacyGuard* self = nullptr;
    std::shared_ptr<std::atomic<bool>> alive;
  };

  static void OnSystemBusReady(GObject* source_object,
                               GAsyncResult* res,
                               gpointer user_data);
  static void OnSessionBusReady(GObject* source_object,
                                GAsyncResult* res,
                                gpointer user_data);
  static void OnGetSessionAutoReady(GObject* source_object,
                                    GAsyncResult* res,
                                    gpointer user_data);
  static void OnGetSessionByPidReady(GObject* source_object,
                                     GAsyncResult* res,
                                     gpointer user_data);

  static void OnLogin1LockSignal(GDBusConnection* connection,
                                 const gchar* sender_name,
                                 const gchar* object_path,
                                 const gchar* interface_name,
                                 const gchar* signal_name,
                                 GVariant* parameters,
                                 gpointer user_data);

  static void OnLogin1PrepareForSleep(GDBusConnection* connection,
                                      const gchar* sender_name,
                                      const gchar* object_path,
                                      const gchar* interface_name,
                                      const gchar* signal_name,
                                      GVariant* parameters,
                                      gpointer user_data);

  static void OnScreenSaverActiveChanged(GDBusConnection* connection,
                                         const gchar* sender_name,
                                         const gchar* object_path,
                                         const gchar* interface_name,
                                         const gchar* signal_name,
                                         GVariant* parameters,
                                         gpointer user_data);

  void SubscribeLogin1Lock(const std::string& session_path);
  void NotifyLocked();

  std::function<void()> on_session_locked_;
  std::shared_ptr<std::atomic<bool>> alive_;
  GCancellable* cancellable_ = nullptr;
  GDBusConnection* system_bus_ = nullptr;
  GDBusConnection* session_bus_ = nullptr;
  std::string current_session_path_;
  guint login1_lock_sub_id_ = 0;
  guint login1_sleep_sub_id_ = 0;
  guint gnome_ss_sub_id_ = 0;
  guint fdo_ss_sub_id_ = 0;
  int64_t last_emit_us_ = 0;
};

}  // namespace tamalock

#endif  // TAMALOCK_LINUX_PRIVACY_GUARD_H_
