#ifndef TAMALOCK_LINUX_DROP_TARGET_H_
#define TAMALOCK_LINUX_DROP_TARGET_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

#include <atomic>
#include <memory>

namespace tamalock {

// Native GTK3 drag-and-drop receiver for `com.aokazenozomi.tamalock/desktop_drop`.
// Accepts `text/uri-list` drops on the Flutter view widget, extracts metadata
// & GdkPixbuf thumbnails off the UI thread, and emits `dragEntered`,
// `dragExited`, and `filesDropped`.
class LinuxDropTarget {
 public:
  LinuxDropTarget(FlBinaryMessenger* messenger, GtkWidget* target_widget);
  ~LinuxDropTarget();

  LinuxDropTarget(const LinuxDropTarget&) = delete;
  LinuxDropTarget& operator=(const LinuxDropTarget&) = delete;

 private:
  static gboolean OnDragMotion(GtkWidget* widget,
                               GdkDragContext* context,
                               gint x,
                               gint y,
                               guint time,
                               gpointer user_data);
  static void OnDragLeave(GtkWidget* widget,
                          GdkDragContext* context,
                          guint time,
                          gpointer user_data);
  static void OnDragDataReceived(GtkWidget* widget,
                                 GdkDragContext* context,
                                 gint x,
                                 gint y,
                                 GtkSelectionData* selection_data,
                                 guint info,
                                 guint time,
                                 gpointer user_data);

  void EmitDragEntered();
  void EmitDragExited();

  FlMethodChannel* channel_ = nullptr;
  GtkWidget* target_widget_ = nullptr;
  gulong motion_handler_id_ = 0;
  gulong leave_handler_id_ = 0;
  gulong data_handler_id_ = 0;
  bool is_dragging_ = false;
  std::shared_ptr<std::atomic<bool>> alive_;
};

}  // namespace tamalock

#endif  // TAMALOCK_LINUX_DROP_TARGET_H_
