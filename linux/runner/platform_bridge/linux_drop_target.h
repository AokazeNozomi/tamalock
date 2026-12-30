#ifndef TAMALOCK_LINUX_DROP_TARGET_H_
#define TAMALOCK_LINUX_DROP_TARGET_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

#include <atomic>
#include <memory>
#include <string>

namespace tamalock {

class LinuxOutgoingDrag;

// Native GTK3 bidirectional drag-and-drop bridge for
// `com.aokazenozomi.tamalock/desktop_drop`:
// - Accepts `text/uri-list` drops with window coordinates (`x`, `y`)
// - Delegates outgoing `text/uri-list` drags to LinuxOutgoingDrag.
class LinuxDropTarget {
 public:
  LinuxDropTarget(FlBinaryMessenger* messenger, GtkWidget* target_widget);
  ~LinuxDropTarget();

  LinuxDropTarget(const LinuxDropTarget&) = delete;
  LinuxDropTarget& operator=(const LinuxDropTarget&) = delete;

  void CancelExternalDragsForBox(const std::string& box_id);
  void CancelAllActiveExternalDrags();

 private:
  static void OnMethodCall(FlMethodChannel* channel,
                           FlMethodCall* method_call,
                           gpointer user_data);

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

  void EmitDragEntered(double x, double y);
  void EmitDragUpdated(double x, double y);
  void EmitDragExited();

  FlMethodChannel* channel_ = nullptr;
  GtkWidget* target_widget_ = nullptr;
  gulong motion_handler_id_ = 0;
  gulong leave_handler_id_ = 0;
  gulong data_handler_id_ = 0;
  bool is_dragging_ = false;
  double last_drag_x_ = -1000.0;
  double last_drag_y_ = -1000.0;
  std::shared_ptr<std::atomic<bool>> alive_;
  std::unique_ptr<LinuxOutgoingDrag> outgoing_drag_;
};

}  // namespace tamalock

#endif  // TAMALOCK_LINUX_DROP_TARGET_H_
