#ifndef TAMALOCK_LINUX_OUTGOING_DRAG_H_
#define TAMALOCK_LINUX_OUTGOING_DRAG_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

#include <atomic>
#include <memory>
#include <string>
#include <vector>

namespace tamalock {

// Hosts outgoing GTK3 `text/uri-list` drags via
// `gtk_drag_begin_with_coordinates` using owner-only `0700` `tamalock_drag_*`
// staging directories with instant revocation and cleanup on cancel, drag-end,
// lock, or teardown.
class LinuxOutgoingDrag {
 public:
  LinuxOutgoingDrag(FlMethodChannel* channel,
                    GtkWidget* target_widget,
                    std::shared_ptr<std::atomic<bool>> alive);
  ~LinuxOutgoingDrag();

  LinuxOutgoingDrag(const LinuxOutgoingDrag&) = delete;
  LinuxOutgoingDrag& operator=(const LinuxOutgoingDrag&) = delete;

  void StartExternalDrag(FlMethodCall* method_call, FlValue* args);
  void CancelForBox(const std::string& box_id);
  void CancelAll();

  bool IsLocalDragActive() const { return local_drag_active_; }

 private:
  struct ActiveExternalDrag;
  struct GraceCleanupEntry;
  struct FulfillCallbackData;

  static void OnFulfillItemComplete(GObject* source_object,
                                    GAsyncResult* res,
                                    gpointer user_data);
  static gboolean OnGraceCleanupTimer(gpointer user_data);
  static void DestroyGraceCleanupHolder(gpointer user_data);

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

  void FulfillNextDragItem(std::shared_ptr<ActiveExternalDrag> drag);
  void BeginGtkDrag(std::shared_ptr<ActiveExternalDrag> drag);
  void AbortActiveDrag(std::shared_ptr<ActiveExternalDrag> drag, bool rollback);
  bool IsPrimaryMouseButtonPressed() const;

  void EmitCancelExternalDrag(const std::string& drag_id, bool rollback);
  void EmitCommitExternalDrag(const std::string& drag_id,
                              const std::string& item_id,
                              const std::string& destination_path);

  FlMethodChannel* channel_ = nullptr;
  GtkWidget* target_widget_ = nullptr;
  std::shared_ptr<std::atomic<bool>> alive_;
  gulong data_get_handler_id_ = 0;
  gulong drag_end_handler_id_ = 0;
  gulong drag_failed_handler_id_ = 0;
  bool local_drag_active_ = false;
  std::shared_ptr<ActiveExternalDrag> active_drag_;
  std::vector<std::shared_ptr<GraceCleanupEntry>> pending_grace_cleanups_;
};

}  // namespace tamalock

#endif  // TAMALOCK_LINUX_OUTGOING_DRAG_H_
