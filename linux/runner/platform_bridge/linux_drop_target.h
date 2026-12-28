#ifndef TAMALOCK_LINUX_DROP_TARGET_H_
#define TAMALOCK_LINUX_DROP_TARGET_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

#include <atomic>
#include <memory>
#include <string>
#include <vector>

namespace tamalock {

// Native GTK3 bidirectional drag-and-drop bridge for
// `com.aokazenozomi.tamalock/desktop_drop`:
// - Accepts `text/uri-list` drops with window coordinates (`x`, `y`)
// - Hosts outgoing `text/uri-list` drags via `gtk_drag_begin_with_coordinates`
//   using owner-only `0700` `tamalock_drag_*` staging dirs with instant
//   revocation and cleanup on cancel, drag-end, lock, or teardown.
class LinuxDropTarget {
 public:
  LinuxDropTarget(FlBinaryMessenger* messenger, GtkWidget* target_widget);
  ~LinuxDropTarget();

  LinuxDropTarget(const LinuxDropTarget&) = delete;
  LinuxDropTarget& operator=(const LinuxDropTarget&) = delete;

  void CancelExternalDragsForBox(const std::string& box_id);
  void CancelAllActiveExternalDrags();

 private:
  struct ActiveExternalDrag;
  struct GraceCleanupEntry;
  struct FulfillCallbackData;

  static void OnMethodCall(FlMethodChannel* channel,
                           FlMethodCall* method_call,
                           gpointer user_data);
  static void OnFulfillItemComplete(GObject* source_object,
                                    GAsyncResult* res,
                                    gpointer user_data);
  static gboolean OnGraceCleanupTimer(gpointer user_data);
  static void DestroyGraceCleanupHolder(gpointer user_data);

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
  static void OnDragDataGet(GtkWidget* widget,
                            GdkDragContext* context,
                            GtkSelectionData* selection_data,
                            guint info,
                            guint time,
                            gpointer user_data);
  static void OnDragEnd(GtkWidget* widget,
                        GdkDragContext* context,
                        gpointer user_data);
  static gboolean OnDragFailed(GtkWidget* widget,
                               GdkDragContext* context,
                               GtkDragResult result,
                               gpointer user_data);

  void HandleStartExternalDrag(FlMethodCall* method_call, FlValue* args);
  void FulfillNextDragItem(std::shared_ptr<ActiveExternalDrag> drag);
  void BeginGtkDrag(std::shared_ptr<ActiveExternalDrag> drag);
  void AbortActiveDrag(std::shared_ptr<ActiveExternalDrag> drag, bool rollback);
  bool IsPrimaryMouseButtonPressed() const;

  void EmitDragEntered(double x, double y);
  void EmitDragUpdated(double x, double y);
  void EmitDragExited();
  void EmitCancelExternalDrag(const std::string& drag_id, bool rollback);
  void EmitCommitExternalDrag(const std::string& drag_id,
                              const std::string& item_id,
                              const std::string& destination_path);

  FlMethodChannel* channel_ = nullptr;
  GtkWidget* target_widget_ = nullptr;
  gulong motion_handler_id_ = 0;
  gulong leave_handler_id_ = 0;
  gulong data_handler_id_ = 0;
  gulong data_get_handler_id_ = 0;
  gulong drag_end_handler_id_ = 0;
  gulong drag_failed_handler_id_ = 0;
  bool is_dragging_ = false;
  bool local_drag_active_ = false;
  double last_drag_x_ = -1000.0;
  double last_drag_y_ = -1000.0;
  std::shared_ptr<ActiveExternalDrag> active_drag_;
  std::vector<std::shared_ptr<GraceCleanupEntry>> pending_grace_cleanups_;
  std::shared_ptr<std::atomic<bool>> alive_;
};

}  // namespace tamalock

#endif  // TAMALOCK_LINUX_DROP_TARGET_H_
