#include "platform_bridge/linux_privacy_guard.h"

#include <unistd.h>

#include <utility>

namespace tamalock {

namespace {

constexpr int64_t kLockDebounceUs = 500000;  // 500 ms

std::string ExtractSessionObjectPath(GVariant* reply) {
  if (reply == nullptr || !g_variant_is_of_type(reply, G_VARIANT_TYPE("(o)"))) {
    return "";
  }
  const gchar* path = nullptr;
  g_variant_get(reply, "(&o)", &path);
  return (path != nullptr && path[0] != '\0') ? std::string(path)
                                              : std::string();
}

}  // namespace

LinuxPrivacyGuard::LinuxPrivacyGuard(std::function<void()> on_session_locked)
    : on_session_locked_(std::move(on_session_locked)),
      alive_(std::make_shared<std::atomic<bool>>(true)),
      cancellable_(g_cancellable_new()) {
  g_bus_get(G_BUS_TYPE_SYSTEM, cancellable_, OnSystemBusReady,
            new AsyncCallbackCtx{this, alive_});
  g_bus_get(G_BUS_TYPE_SESSION, cancellable_, OnSessionBusReady,
            new AsyncCallbackCtx{this, alive_});
}

LinuxPrivacyGuard::~LinuxPrivacyGuard() {
  if (alive_) {
    alive_->store(false);
  }
  if (cancellable_ != nullptr) {
    g_cancellable_cancel(cancellable_);
    g_clear_object(&cancellable_);
  }

  if (system_bus_ != nullptr) {
    if (login1_lock_sub_id_ != 0) {
      g_dbus_connection_signal_unsubscribe(system_bus_, login1_lock_sub_id_);
      login1_lock_sub_id_ = 0;
    }
    if (login1_sleep_sub_id_ != 0) {
      g_dbus_connection_signal_unsubscribe(system_bus_, login1_sleep_sub_id_);
      login1_sleep_sub_id_ = 0;
    }
    g_clear_object(&system_bus_);
  }

  if (session_bus_ != nullptr) {
    if (gnome_ss_sub_id_ != 0) {
      g_dbus_connection_signal_unsubscribe(session_bus_, gnome_ss_sub_id_);
      gnome_ss_sub_id_ = 0;
    }
    if (fdo_ss_sub_id_ != 0) {
      g_dbus_connection_signal_unsubscribe(session_bus_, fdo_ss_sub_id_);
      fdo_ss_sub_id_ = 0;
    }
    g_clear_object(&session_bus_);
  }
}

void LinuxPrivacyGuard::OnSystemBusReady(GObject* /*source_object*/,
                                         GAsyncResult* res,
                                         gpointer user_data) {
  std::unique_ptr<AsyncCallbackCtx> ctx(
      static_cast<AsyncCallbackCtx*>(user_data));
  g_autoptr(GError) err = nullptr;
  GDBusConnection* bus = g_bus_get_finish(res, &err);
  if (bus == nullptr) {
    return;
  }
  if (!ctx || !ctx->alive || !ctx->alive->load() || ctx->self == nullptr) {
    g_object_unref(bus);
    return;
  }

  LinuxPrivacyGuard* self = ctx->self;
  self->system_bus_ = bus;

  self->login1_sleep_sub_id_ = g_dbus_connection_signal_subscribe(
      self->system_bus_, "org.freedesktop.login1",
      "org.freedesktop.login1.Manager", "PrepareForSleep",
      "/org/freedesktop/login1", nullptr, G_DBUS_SIGNAL_FLAGS_NONE,
      OnLogin1PrepareForSleep, self, nullptr);

  // Prefer GetSession("auto") so Flatpak PID namespaces still resolve the
  // active graphical user session cleanly without blocking the UI thread.
  g_dbus_connection_call(
      self->system_bus_, "org.freedesktop.login1", "/org/freedesktop/login1",
      "org.freedesktop.login1.Manager", "GetSession",
      g_variant_new("(s)", "auto"), G_VARIANT_TYPE("(o)"),
      G_DBUS_CALL_FLAGS_NONE, 2000, self->cancellable_, OnGetSessionAutoReady,
      new AsyncCallbackCtx{self, self->alive_});
}

void LinuxPrivacyGuard::OnGetSessionAutoReady(GObject* source_object,
                                              GAsyncResult* res,
                                              gpointer user_data) {
  std::unique_ptr<AsyncCallbackCtx> ctx(
      static_cast<AsyncCallbackCtx*>(user_data));
  g_autoptr(GError) err = nullptr;
  g_autoptr(GVariant) reply = g_dbus_connection_call_finish(
      G_DBUS_CONNECTION(source_object), res, &err);

  if (!ctx || !ctx->alive || !ctx->alive->load() || ctx->self == nullptr) {
    return;
  }
  LinuxPrivacyGuard* self = ctx->self;
  if (self->system_bus_ == nullptr) {
    return;
  }

  const std::string session_path = ExtractSessionObjectPath(reply);
  if (!session_path.empty()) {
    self->SubscribeLogin1Lock(session_path);
    return;
  }

  // Fallback to GetSessionByPID for older systemd versions.
  const guint32 pid = static_cast<guint32>(getpid());
  g_dbus_connection_call(
      self->system_bus_, "org.freedesktop.login1", "/org/freedesktop/login1",
      "org.freedesktop.login1.Manager", "GetSessionByPID",
      g_variant_new("(u)", pid), G_VARIANT_TYPE("(o)"), G_DBUS_CALL_FLAGS_NONE,
      2000, self->cancellable_, OnGetSessionByPidReady,
      new AsyncCallbackCtx{self, self->alive_});
}

void LinuxPrivacyGuard::OnGetSessionByPidReady(GObject* source_object,
                                               GAsyncResult* res,
                                               gpointer user_data) {
  std::unique_ptr<AsyncCallbackCtx> ctx(
      static_cast<AsyncCallbackCtx*>(user_data));
  g_autoptr(GError) err = nullptr;
  g_autoptr(GVariant) reply = g_dbus_connection_call_finish(
      G_DBUS_CONNECTION(source_object), res, &err);

  if (!ctx || !ctx->alive || !ctx->alive->load() || ctx->self == nullptr) {
    return;
  }
  LinuxPrivacyGuard* self = ctx->self;
  if (self->system_bus_ == nullptr) {
    return;
  }

  // Subscribe to the resolved session path or fall back to matching any
  // login1.Session Lock signal (fail-closed toward locking).
  self->SubscribeLogin1Lock(ExtractSessionObjectPath(reply));
}

void LinuxPrivacyGuard::SubscribeLogin1Lock(const std::string& session_path) {
  if (system_bus_ == nullptr || login1_lock_sub_id_ != 0) {
    return;
  }
  current_session_path_ = session_path;
  const gchar* path_filter =
      current_session_path_.empty() ? nullptr : current_session_path_.c_str();
  login1_lock_sub_id_ = g_dbus_connection_signal_subscribe(
      system_bus_, "org.freedesktop.login1", "org.freedesktop.login1.Session",
      "Lock", path_filter, nullptr, G_DBUS_SIGNAL_FLAGS_NONE,
      OnLogin1LockSignal, this, nullptr);
}

void LinuxPrivacyGuard::OnSessionBusReady(GObject* /*source_object*/,
                                          GAsyncResult* res,
                                          gpointer user_data) {
  std::unique_ptr<AsyncCallbackCtx> ctx(
      static_cast<AsyncCallbackCtx*>(user_data));
  g_autoptr(GError) err = nullptr;
  GDBusConnection* bus = g_bus_get_finish(res, &err);
  if (bus == nullptr) {
    return;
  }
  if (!ctx || !ctx->alive || !ctx->alive->load() || ctx->self == nullptr) {
    g_object_unref(bus);
    return;
  }

  LinuxPrivacyGuard* self = ctx->self;
  self->session_bus_ = bus;

  self->gnome_ss_sub_id_ = g_dbus_connection_signal_subscribe(
      self->session_bus_, nullptr, "org.gnome.ScreenSaver", "ActiveChanged",
      nullptr, nullptr, G_DBUS_SIGNAL_FLAGS_NONE, OnScreenSaverActiveChanged,
      self, nullptr);

  self->fdo_ss_sub_id_ = g_dbus_connection_signal_subscribe(
      self->session_bus_, nullptr, "org.freedesktop.ScreenSaver",
      "ActiveChanged", nullptr, nullptr, G_DBUS_SIGNAL_FLAGS_NONE,
      OnScreenSaverActiveChanged, self, nullptr);
}

void LinuxPrivacyGuard::OnLogin1LockSignal(GDBusConnection* /*connection*/,
                                           const gchar* /*sender_name*/,
                                           const gchar* /*object_path*/,
                                           const gchar* /*interface_name*/,
                                           const gchar* /*signal_name*/,
                                           GVariant* /*parameters*/,
                                           gpointer user_data) {
  auto* self = static_cast<LinuxPrivacyGuard*>(user_data);
  if (self != nullptr) {
    self->NotifyLocked();
  }
}

void LinuxPrivacyGuard::OnLogin1PrepareForSleep(
    GDBusConnection* /*connection*/,
    const gchar* /*sender_name*/,
    const gchar* /*object_path*/,
    const gchar* /*interface_name*/,
    const gchar* /*signal_name*/,
    GVariant* parameters,
    gpointer user_data) {
  auto* self = static_cast<LinuxPrivacyGuard*>(user_data);
  if (self == nullptr || parameters == nullptr) return;
  if (!g_variant_is_of_type(parameters, G_VARIANT_TYPE("(b)"))) return;

  gboolean going_to_sleep = FALSE;
  g_variant_get(parameters, "(b)", &going_to_sleep);
  if (going_to_sleep) {
    self->NotifyLocked();
  }
}

void LinuxPrivacyGuard::OnScreenSaverActiveChanged(
    GDBusConnection* /*connection*/,
    const gchar* /*sender_name*/,
    const gchar* /*object_path*/,
    const gchar* /*interface_name*/,
    const gchar* /*signal_name*/,
    GVariant* parameters,
    gpointer user_data) {
  auto* self = static_cast<LinuxPrivacyGuard*>(user_data);
  if (self == nullptr || parameters == nullptr) return;
  if (!g_variant_is_of_type(parameters, G_VARIANT_TYPE("(b)"))) return;

  gboolean active = FALSE;
  g_variant_get(parameters, "(b)", &active);
  if (active) {
    self->NotifyLocked();
  }
}

void LinuxPrivacyGuard::NotifyLocked() {
  const int64_t now_us = g_get_monotonic_time();
  if (last_emit_us_ != 0 && (now_us - last_emit_us_) < kLockDebounceUs) {
    return;
  }
  last_emit_us_ = now_us;
  if (on_session_locked_) {
    on_session_locked_();
  }
}

}  // namespace tamalock
