#include "platform_bridge/linux_main_loop_dispatch.h"

namespace tamalock {

namespace {

struct MainLoopTask {
  LinuxMainLoopDispatch::TaskFn fn = nullptr;
  void* user_data = nullptr;
  GDestroyNotify destroy = nullptr;
};

gboolean RunMainLoopTask(gpointer raw) {
  auto* task = static_cast<MainLoopTask*>(raw);
  if (task != nullptr && task->fn != nullptr) {
    task->fn(task->user_data);
  }
  return G_SOURCE_REMOVE;
}

void DestroyMainLoopTask(gpointer raw) {
  auto* task = static_cast<MainLoopTask*>(raw);
  if (task == nullptr) {
    return;
  }
  if (task->destroy != nullptr) {
    task->destroy(task->user_data);
  }
  delete task;
}

}  // namespace

void LinuxMainLoopDispatch::PostRaw(TaskFn fn,
                                    void* user_data,
                                    GDestroyNotify destroy) {
  if (fn == nullptr) {
    if (destroy != nullptr) {
      destroy(user_data);
    }
    return;
  }
  auto* task = new MainLoopTask{fn, user_data, destroy};
  g_main_context_invoke_full(nullptr, G_PRIORITY_DEFAULT_IDLE, RunMainLoopTask,
                             task, DestroyMainLoopTask);
}

}  // namespace tamalock
