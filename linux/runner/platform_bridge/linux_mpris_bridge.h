#ifndef TAMALOCK_LINUX_MPRIS_BRIDGE_H_
#define TAMALOCK_LINUX_MPRIS_BRIDGE_H_

#include <gio/gio.h>
#include <gtk/gtk.h>

#include <cstdint>
#include <functional>
#include <optional>
#include <string>

namespace tamalock {

struct NowPlayingState {
  std::string title;
  std::string artist;
  double duration_seconds = 0.0;
  double position_seconds = 0.0;
  bool is_playing = false;
  double playback_rate = 1.0;
};

// Session D-Bus MPRIS2 server (`org.mpris.MediaPlayer2.tamalock` at
// `/org/mpris/MediaPlayer2`) implementing `org.mpris.MediaPlayer2` and
// `org.mpris.MediaPlayer2.Player`, forwarding Play/Pause/PlayPause/Stop/Next/
// Previous/Seek/SetPosition back to Dart via `remoteCommand`.
class LinuxMprisBridge {
 public:
  using RemoteCommandCallback =
      std::function<void(const std::string& command,
                         std::optional<double> position_seconds)>;

  LinuxMprisBridge(GtkWindow* window, RemoteCommandCallback on_remote_command);
  ~LinuxMprisBridge();

  LinuxMprisBridge(const LinuxMprisBridge&) = delete;
  LinuxMprisBridge& operator=(const LinuxMprisBridge&) = delete;

  void UpdateNowPlaying(const NowPlayingState& state);
  void ClearNowPlaying();

 private:
  static void OnBusAcquired(GDBusConnection* connection,
                            const gchar* name,
                            gpointer user_data);
  static void OnNameLost(GDBusConnection* connection,
                         const gchar* name,
                         gpointer user_data);

  static void OnRootMethodCall(GDBusConnection* connection,
                               const gchar* sender,
                               const gchar* object_path,
                               const gchar* interface_name,
                               const gchar* method_name,
                               GVariant* parameters,
                               GDBusMethodInvocation* invocation,
                               gpointer user_data);
  static GVariant* OnRootGetProperty(GDBusConnection* connection,
                                     const gchar* sender,
                                     const gchar* object_path,
                                     const gchar* interface_name,
                                     const gchar* property_name,
                                     GError** error,
                                     gpointer user_data);

  static void OnPlayerMethodCall(GDBusConnection* connection,
                                 const gchar* sender,
                                 const gchar* object_path,
                                 const gchar* interface_name,
                                 const gchar* method_name,
                                 GVariant* parameters,
                                 GDBusMethodInvocation* invocation,
                                 gpointer user_data);
  static GVariant* OnPlayerGetProperty(GDBusConnection* connection,
                                       const gchar* sender,
                                       const gchar* object_path,
                                       const gchar* interface_name,
                                       const gchar* property_name,
                                       GError** error,
                                       gpointer user_data);

  void EnsureBusOwned();
  void UnregisterObjectsAndReleaseBus();
  std::string CurrentTrackId() const;
  double CurrentPositionSeconds() const;
  GVariant* BuildMetadataVariant() const;
  void EmitPropertiesChanged();

  GtkWindow* window_ = nullptr;
  RemoteCommandCallback on_remote_command_;
  GDBusNodeInfo* introspection_data_ = nullptr;
  GDBusConnection* connection_ = nullptr;
  guint bus_owner_id_ = 0;
  guint root_reg_id_ = 0;
  guint player_reg_id_ = 0;

  bool active_ = false;
  uint64_t track_seq_ = 0;
  NowPlayingState state_;
  int64_t position_anchor_us_ = 0;
};

}  // namespace tamalock

#endif  // TAMALOCK_LINUX_MPRIS_BRIDGE_H_
