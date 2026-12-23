#include "platform_bridge/linux_mpris_bridge.h"

#include <algorithm>
#include <cmath>
#include <utility>

namespace tamalock {

namespace {

constexpr const char* kMprisBusName = "org.mpris.MediaPlayer2.tamalock";
constexpr const char* kMprisObjectPath = "/org/mpris/MediaPlayer2";
constexpr const char* kMprisTrackPrefix = "/org/mpris/MediaPlayer2/Track/";
constexpr double kMinPlaybackRate = 0.25;
constexpr double kMaxPlaybackRate = 4.0;
constexpr double kMaxMediaSeconds = 1e9;

double ClampMediaSeconds(double seconds) {
  if (!std::isfinite(seconds) || seconds < 0.0) {
    return 0.0;
  }
  return std::min(seconds, kMaxMediaSeconds);
}

gint64 SecondsToMicroseconds(double seconds) {
  const double clamped = ClampMediaSeconds(seconds);
  return static_cast<gint64>(std::llround(clamped * 1000000.0));
}

constexpr const char* kMprisIntrospectionXml = R"xml(
<node>
  <interface name='org.mpris.MediaPlayer2'>
    <method name='Raise'/>
    <method name='Quit'/>
    <property name='CanQuit' type='b' access='read'/>
    <property name='CanRaise' type='b' access='read'/>
    <property name='HasTrackList' type='b' access='read'/>
    <property name='Identity' type='s' access='read'/>
    <property name='DesktopEntry' type='s' access='read'/>
    <property name='SupportedUriSchemes' type='as' access='read'/>
    <property name='SupportedMimeTypes' type='as' access='read'/>
  </interface>
  <interface name='org.mpris.MediaPlayer2.Player'>
    <method name='Next'/>
    <method name='Previous'/>
    <method name='Pause'/>
    <method name='PlayPause'/>
    <method name='Stop'/>
    <method name='Play'/>
    <method name='Seek'>
      <arg direction='in' name='Offset' type='x'/>
    </method>
    <method name='SetPosition'>
      <arg direction='in' name='TrackId' type='o'/>
      <arg direction='in' name='Position' type='x'/>
    </method>
    <signal name='Seeked'>
      <arg name='Position' type='x'/>
    </signal>
    <property name='PlaybackStatus' type='s' access='read'/>
    <property name='Rate' type='d' access='read'/>
    <property name='Metadata' type='a{sv}' access='read'/>
    <property name='Volume' type='d' access='read'/>
    <property name='Position' type='x' access='read'/>
    <property name='MinimumRate' type='d' access='read'/>
    <property name='MaximumRate' type='d' access='read'/>
    <property name='CanGoNext' type='b' access='read'/>
    <property name='CanGoPrevious' type='b' access='read'/>
    <property name='CanPlay' type='b' access='read'/>
    <property name='CanPause' type='b' access='read'/>
    <property name='CanSeek' type='b' access='read'/>
    <property name='CanControl' type='b' access='read'/>
  </interface>
</node>
)xml";

}  // namespace

LinuxMprisBridge::LinuxMprisBridge(GtkWindow* window,
                                   RemoteCommandCallback on_remote_command)
    : window_(window), on_remote_command_(std::move(on_remote_command)) {
  g_autoptr(GError) err = nullptr;
  introspection_data_ =
      g_dbus_node_info_new_for_xml(kMprisIntrospectionXml, &err);
  if (!introspection_data_) {
    g_warning("Tamalock: failed to parse MPRIS2 introspection XML: %s",
              err ? err->message : "unknown");
  }
}

LinuxMprisBridge::~LinuxMprisBridge() {
  UnregisterObjectsAndReleaseBus();
  if (introspection_data_ != nullptr) {
    g_dbus_node_info_unref(introspection_data_);
    introspection_data_ = nullptr;
  }
}

std::string LinuxMprisBridge::CurrentTrackId() const {
  const uint64_t seq = track_seq_ == 0 ? 1 : track_seq_;
  return std::string(kMprisTrackPrefix) + std::to_string(seq);
}

void LinuxMprisBridge::UpdateNowPlaying(const NowPlayingState& state) {
  NowPlayingState normalized = state;
  if (normalized.title.empty()) {
    normalized.title = "Tamalock Audio";
  }
  normalized.duration_seconds = ClampMediaSeconds(normalized.duration_seconds);
  normalized.position_seconds = ClampMediaSeconds(normalized.position_seconds);
  if (normalized.duration_seconds > 0.0) {
    normalized.position_seconds =
        std::min(normalized.position_seconds, normalized.duration_seconds);
  }
  if (!std::isfinite(normalized.playback_rate) ||
      normalized.playback_rate <= 0.0) {
    normalized.playback_rate = 1.0;
  } else {
    normalized.playback_rate = std::clamp(normalized.playback_rate,
                                          kMinPlaybackRate, kMaxPlaybackRate);
  }

  const bool track_changed =
      !active_ || track_seq_ == 0 || normalized.title != state_.title ||
      normalized.artist != state_.artist ||
      std::fabs(normalized.duration_seconds - state_.duration_seconds) > 0.5;
  if (track_changed) {
    ++track_seq_;
  }

  state_ = std::move(normalized);
  active_ = true;
  position_anchor_us_ = g_get_monotonic_time();

  EnsureBusOwned();
  EmitPropertiesChanged();
}

void LinuxMprisBridge::ClearNowPlaying() {
  if (!active_ && bus_owner_id_ == 0) {
    return;
  }
  active_ = false;
  state_ = NowPlayingState{};
  position_anchor_us_ = 0;

  if (connection_ != nullptr && player_reg_id_ != 0) {
    EmitPropertiesChanged();
  }
  UnregisterObjectsAndReleaseBus();
}

void LinuxMprisBridge::EnsureBusOwned() {
  if (bus_owner_id_ != 0 || introspection_data_ == nullptr) {
    return;
  }
  bus_owner_id_ = g_bus_own_name(
      G_BUS_TYPE_SESSION, kMprisBusName, G_BUS_NAME_OWNER_FLAGS_NONE,
      OnBusAcquired, nullptr, OnNameLost, this, nullptr);
}

void LinuxMprisBridge::UnregisterObjectsAndReleaseBus() {
  if (connection_ != nullptr) {
    if (root_reg_id_ != 0) {
      g_dbus_connection_unregister_object(connection_, root_reg_id_);
      root_reg_id_ = 0;
    }
    if (player_reg_id_ != 0) {
      g_dbus_connection_unregister_object(connection_, player_reg_id_);
      player_reg_id_ = 0;
    }
    g_clear_object(&connection_);
  }
  if (bus_owner_id_ != 0) {
    g_bus_unown_name(bus_owner_id_);
    bus_owner_id_ = 0;
  }
}

double LinuxMprisBridge::CurrentPositionSeconds() const {
  if (!active_) return 0.0;
  double pos = ClampMediaSeconds(state_.position_seconds);
  if (state_.is_playing && position_anchor_us_ > 0) {
    const int64_t elapsed_us = g_get_monotonic_time() - position_anchor_us_;
    if (elapsed_us > 0) {
      pos += (static_cast<double>(elapsed_us) / 1000000.0) *
             state_.playback_rate;
    }
  }
  pos = ClampMediaSeconds(pos);
  if (state_.duration_seconds > 0.0) {
    pos = std::min(pos, state_.duration_seconds);
  }
  return pos;
}

GVariant* LinuxMprisBridge::BuildMetadataVariant() const {
  GVariantBuilder builder;
  g_variant_builder_init(&builder, G_VARIANT_TYPE("a{sv}"));

  if (active_) {
    const std::string track_id = CurrentTrackId();
    g_variant_builder_add(&builder, "{sv}", "mpris:trackid",
                          g_variant_new_object_path(track_id.c_str()));
    g_variant_builder_add(&builder, "{sv}", "xesam:title",
                          g_variant_new_string(state_.title.c_str()));
    if (!state_.artist.empty()) {
      const gchar* artists[] = {state_.artist.c_str(), nullptr};
      g_variant_builder_add(&builder, "{sv}", "xesam:artist",
                            g_variant_new_strv(artists, 1));
    }
    const gint64 length_us = SecondsToMicroseconds(state_.duration_seconds);
    g_variant_builder_add(&builder, "{sv}", "mpris:length",
                          g_variant_new_int64(length_us));
  }

  return g_variant_builder_end(&builder);
}

void LinuxMprisBridge::EmitPropertiesChanged() {
  if (connection_ == nullptr || player_reg_id_ == 0) {
    return;
  }

  const char* status =
      !active_ ? "Stopped" : (state_.is_playing ? "Playing" : "Paused");
  const gboolean can_operate = active_ ? TRUE : FALSE;

  GVariantBuilder changed;
  g_variant_builder_init(&changed, G_VARIANT_TYPE("a{sv}"));
  g_variant_builder_add(&changed, "{sv}", "PlaybackStatus",
                        g_variant_new_string(status));
  g_variant_builder_add(
      &changed, "{sv}", "Rate",
      g_variant_new_double(active_ ? state_.playback_rate : 1.0));
  g_variant_builder_add(&changed, "{sv}", "Metadata", BuildMetadataVariant());
  g_variant_builder_add(&changed, "{sv}", "CanPlay",
                        g_variant_new_boolean(can_operate));
  g_variant_builder_add(&changed, "{sv}", "CanPause",
                        g_variant_new_boolean(can_operate));
  g_variant_builder_add(&changed, "{sv}", "CanSeek",
                        g_variant_new_boolean(can_operate));
  g_variant_builder_add(&changed, "{sv}", "CanGoNext",
                        g_variant_new_boolean(can_operate));
  g_variant_builder_add(&changed, "{sv}", "CanGoPrevious",
                        g_variant_new_boolean(can_operate));

  GVariantBuilder invalidated;
  g_variant_builder_init(&invalidated, G_VARIANT_TYPE("as"));

  g_autoptr(GError) err = nullptr;
  g_dbus_connection_emit_signal(
      connection_, nullptr, kMprisObjectPath,
      "org.freedesktop.DBus.Properties", "PropertiesChanged",
      g_variant_new("(sa{sv}as)", "org.mpris.MediaPlayer2.Player", &changed,
                    &invalidated),
      &err);
}

void LinuxMprisBridge::OnBusAcquired(GDBusConnection* connection,
                                     const gchar* /*name*/,
                                     gpointer user_data) {
  auto* self = static_cast<LinuxMprisBridge*>(user_data);
  if (self == nullptr || self->introspection_data_ == nullptr ||
      connection == nullptr) {
    return;
  }

  g_clear_object(&self->connection_);
  self->connection_ = G_DBUS_CONNECTION(g_object_ref(connection));

  static const GDBusInterfaceVTable kRootVTable = []() {
    GDBusInterfaceVTable vt{};
    vt.method_call = OnRootMethodCall;
    vt.get_property = OnRootGetProperty;
    return vt;
  }();

  static const GDBusInterfaceVTable kPlayerVTable = []() {
    GDBusInterfaceVTable vt{};
    vt.method_call = OnPlayerMethodCall;
    vt.get_property = OnPlayerGetProperty;
    return vt;
  }();

  g_autoptr(GError) root_err = nullptr;
  self->root_reg_id_ = g_dbus_connection_register_object(
      connection, kMprisObjectPath, self->introspection_data_->interfaces[0],
      &kRootVTable, self, nullptr, &root_err);

  g_autoptr(GError) player_err = nullptr;
  self->player_reg_id_ = g_dbus_connection_register_object(
      connection, kMprisObjectPath, self->introspection_data_->interfaces[1],
      &kPlayerVTable, self, nullptr, &player_err);

  if (self->active_) {
    self->EmitPropertiesChanged();
  }
}

void LinuxMprisBridge::OnNameLost(GDBusConnection* /*connection*/,
                                  const gchar* /*name*/,
                                  gpointer user_data) {
  auto* self = static_cast<LinuxMprisBridge*>(user_data);
  if (self == nullptr) return;
  if (self->connection_ != nullptr) {
    if (self->root_reg_id_ != 0) {
      g_dbus_connection_unregister_object(self->connection_,
                                          self->root_reg_id_);
      self->root_reg_id_ = 0;
    }
    if (self->player_reg_id_ != 0) {
      g_dbus_connection_unregister_object(self->connection_,
                                          self->player_reg_id_);
      self->player_reg_id_ = 0;
    }
    g_clear_object(&self->connection_);
  }
}

void LinuxMprisBridge::OnRootMethodCall(GDBusConnection* /*connection*/,
                                        const gchar* /*sender*/,
                                        const gchar* /*object_path*/,
                                        const gchar* /*interface_name*/,
                                        const gchar* method_name,
                                        GVariant* /*parameters*/,
                                        GDBusMethodInvocation* invocation,
                                        gpointer user_data) {
  auto* self = static_cast<LinuxMprisBridge*>(user_data);
  if (g_strcmp0(method_name, "Raise") == 0) {
    if (self != nullptr && self->window_ != nullptr) {
      gtk_window_present(self->window_);
    }
    g_dbus_method_invocation_return_value(invocation, nullptr);
  } else if (g_strcmp0(method_name, "Quit") == 0) {
    g_dbus_method_invocation_return_value(invocation, nullptr);
  } else {
    g_dbus_method_invocation_return_error(
        invocation, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_METHOD,
        "Unknown method %s", method_name ? method_name : "");
  }
}

GVariant* LinuxMprisBridge::OnRootGetProperty(GDBusConnection* /*connection*/,
                                              const gchar* /*sender*/,
                                              const gchar* /*object_path*/,
                                              const gchar* /*interface_name*/,
                                              const gchar* property_name,
                                              GError** error,
                                              gpointer /*user_data*/) {
  if (g_strcmp0(property_name, "CanQuit") == 0) {
    return g_variant_new_boolean(FALSE);
  }
  if (g_strcmp0(property_name, "CanRaise") == 0) {
    return g_variant_new_boolean(TRUE);
  }
  if (g_strcmp0(property_name, "HasTrackList") == 0) {
    return g_variant_new_boolean(FALSE);
  }
  if (g_strcmp0(property_name, "Identity") == 0) {
    return g_variant_new_string("Tamalock");
  }
  if (g_strcmp0(property_name, "DesktopEntry") == 0) {
    return g_variant_new_string("com.aokazenozomi.tamalock");
  }
  if (g_strcmp0(property_name, "SupportedUriSchemes") == 0 ||
      g_strcmp0(property_name, "SupportedMimeTypes") == 0) {
    const gchar* empty[] = {nullptr};
    return g_variant_new_strv(empty, 0);
  }
  g_set_error(error, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_PROPERTY,
              "Unknown property %s", property_name ? property_name : "");
  return nullptr;
}

void LinuxMprisBridge::OnPlayerMethodCall(GDBusConnection* connection,
                                          const gchar* /*sender*/,
                                          const gchar* /*object_path*/,
                                          const gchar* /*interface_name*/,
                                          const gchar* method_name,
                                          GVariant* parameters,
                                          GDBusMethodInvocation* invocation,
                                          gpointer user_data) {
  auto* self = static_cast<LinuxMprisBridge*>(user_data);
  if (self == nullptr) {
    g_dbus_method_invocation_return_value(invocation, nullptr);
    return;
  }

  if (g_strcmp0(method_name, "Play") == 0) {
    if (self->active_ && self->on_remote_command_) {
      self->on_remote_command_("play", std::nullopt);
    }
  } else if (g_strcmp0(method_name, "Pause") == 0 ||
             g_strcmp0(method_name, "Stop") == 0) {
    if (self->active_ && self->on_remote_command_) {
      self->on_remote_command_("pause", std::nullopt);
    }
  } else if (g_strcmp0(method_name, "PlayPause") == 0) {
    if (self->active_ && self->on_remote_command_) {
      self->on_remote_command_("toggle", std::nullopt);
    }
  } else if (g_strcmp0(method_name, "Next") == 0) {
    if (self->active_ && self->on_remote_command_) {
      self->on_remote_command_("skipForward", std::nullopt);
    }
  } else if (g_strcmp0(method_name, "Previous") == 0) {
    if (self->active_ && self->on_remote_command_) {
      self->on_remote_command_("skipBackward", std::nullopt);
    }
  } else if (g_strcmp0(method_name, "Seek") == 0) {
    gint64 offset_us = 0;
    if (self->active_ && parameters != nullptr &&
        g_variant_is_of_type(parameters, G_VARIANT_TYPE("(x)"))) {
      g_variant_get(parameters, "(x)", &offset_us);
      double target = ClampMediaSeconds(
          self->CurrentPositionSeconds() +
          static_cast<double>(offset_us) / 1000000.0);
      if (self->state_.duration_seconds > 0.0) {
        target = std::clamp(target, 0.0, self->state_.duration_seconds);
      }
      self->state_.position_seconds = target;
      self->position_anchor_us_ = g_get_monotonic_time();
      if (self->on_remote_command_) {
        self->on_remote_command_("seek", target);
      }
      if (connection != nullptr) {
        const gint64 pos_us = SecondsToMicroseconds(target);
        g_dbus_connection_emit_signal(
            connection, nullptr, kMprisObjectPath,
            "org.mpris.MediaPlayer2.Player", "Seeked",
            g_variant_new("(x)", pos_us), nullptr);
      }
    }
  } else if (g_strcmp0(method_name, "SetPosition") == 0) {
    const gchar* track_id = nullptr;
    gint64 position_us = 0;
    if (self->active_ && parameters != nullptr &&
        g_variant_is_of_type(parameters, G_VARIANT_TYPE("(ox)"))) {
      g_variant_get(parameters, "(&ox)", &track_id, &position_us);
      const std::string expected_track_id = self->CurrentTrackId();
      if (g_strcmp0(track_id, expected_track_id.c_str()) == 0 &&
          position_us >= 0) {
        double target =
            ClampMediaSeconds(static_cast<double>(position_us) / 1000000.0);
        if (self->state_.duration_seconds > 0.0) {
          target = std::min(target, self->state_.duration_seconds);
        }
        self->state_.position_seconds = target;
        self->position_anchor_us_ = g_get_monotonic_time();
        if (self->on_remote_command_) {
          self->on_remote_command_("seek", target);
        }
        if (connection != nullptr) {
          const gint64 pos_us = SecondsToMicroseconds(target);
          g_dbus_connection_emit_signal(
              connection, nullptr, kMprisObjectPath,
              "org.mpris.MediaPlayer2.Player", "Seeked",
              g_variant_new("(x)", pos_us), nullptr);
        }
      }
    }
  } else {
    g_dbus_method_invocation_return_error(
        invocation, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_METHOD,
        "Unknown player method %s", method_name ? method_name : "");
    return;
  }

  g_dbus_method_invocation_return_value(invocation, nullptr);
}

GVariant* LinuxMprisBridge::OnPlayerGetProperty(GDBusConnection* /*connection*/,
                                                const gchar* /*sender*/,
                                                const gchar* /*object_path*/,
                                                const gchar* /*interface_name*/,
                                                const gchar* property_name,
                                                GError** error,
                                                gpointer user_data) {
  auto* self = static_cast<LinuxMprisBridge*>(user_data);
  if (self == nullptr) {
    g_set_error(error, G_DBUS_ERROR, G_DBUS_ERROR_FAILED,
                "Player instance unavailable");
    return nullptr;
  }

  if (g_strcmp0(property_name, "PlaybackStatus") == 0) {
    const char* status = !self->active_
                             ? "Stopped"
                             : (self->state_.is_playing ? "Playing" : "Paused");
    return g_variant_new_string(status);
  }
  if (g_strcmp0(property_name, "Rate") == 0) {
    return g_variant_new_double(self->active_ ? self->state_.playback_rate
                                              : 1.0);
  }
  if (g_strcmp0(property_name, "Metadata") == 0) {
    return self->BuildMetadataVariant();
  }
  if (g_strcmp0(property_name, "Volume") == 0) {
    return g_variant_new_double(1.0);
  }
  if (g_strcmp0(property_name, "Position") == 0) {
    return g_variant_new_int64(
        SecondsToMicroseconds(self->CurrentPositionSeconds()));
  }
  if (g_strcmp0(property_name, "MinimumRate") == 0) {
    return g_variant_new_double(kMinPlaybackRate);
  }
  if (g_strcmp0(property_name, "MaximumRate") == 0) {
    return g_variant_new_double(kMaxPlaybackRate);
  }
  if (g_strcmp0(property_name, "CanGoNext") == 0 ||
      g_strcmp0(property_name, "CanGoPrevious") == 0 ||
      g_strcmp0(property_name, "CanPlay") == 0 ||
      g_strcmp0(property_name, "CanPause") == 0 ||
      g_strcmp0(property_name, "CanSeek") == 0) {
    return g_variant_new_boolean(self->active_ ? TRUE : FALSE);
  }
  if (g_strcmp0(property_name, "CanControl") == 0) {
    return g_variant_new_boolean(TRUE);
  }

  g_set_error(error, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_PROPERTY,
              "Unknown player property %s",
              property_name ? property_name : "");
  return nullptr;
}

}  // namespace tamalock
