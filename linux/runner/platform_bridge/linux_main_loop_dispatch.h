#ifndef TAMALOCK_LINUX_MAIN_LOOP_DISPATCH_H_
#define TAMALOCK_LINUX_MAIN_LOOP_DISPATCH_H_

#include <glib-object.h>
#include <glib.h>

#include <atomic>
#include <memory>
#include <type_traits>
#include <utility>

namespace tamalock {

// RAII deleter calling g_object_unref on non-null GObject pointers.
struct GObjectUnrefDeleter {
  void operator()(gpointer obj) const noexcept {
    if (obj != nullptr) {
      g_object_unref(obj);
    }
  }
};

template <typename T>
using UniqueGObject = std::unique_ptr<T, GObjectUnrefDeleter>;

// Marshals callbacks from worker threads onto the default GLib main context
// using g_main_context_invoke_full with guaranteed GDestroyNotify cleanup so
// move-only payloads and GObject refs cannot leak on shutdown.
class LinuxMainLoopDispatch {
 public:
  using TaskFn = void (*)(void*);

  LinuxMainLoopDispatch() = delete;

  // Low-level entry point backed by g_main_context_invoke_full.
  // Takes ownership of |user_data| via |destroy|, which always executes after
  // |fn| (or if the source is destroyed without running).
  static void PostRaw(TaskFn fn, void* user_data, GDestroyNotify destroy);

  // Invokes |fn| on the default GLib main context. Supports move-only callables.
  template <typename Fn>
  static void Post(Fn&& fn) {
    using DecayedFn = std::decay_t<Fn>;
    auto* callable = new DecayedFn(std::forward<Fn>(fn));
    PostRaw(
        [](void* raw) { (*static_cast<DecayedFn*>(raw))(); }, callable,
        [](gpointer raw) { delete static_cast<DecayedFn*>(raw); });
  }

  // Invokes |fn| on the default GLib main context only if |alive| is non-null
  // and still true at execution time. Captures inside |fn| (e.g. UniqueGObject
  // handles and zeroizing RAII structs) are always destroyed afterward.
  template <typename Fn>
  static void PostIfAlive(std::shared_ptr<std::atomic<bool>> alive, Fn&& fn) {
    using DecayedFn = std::decay_t<Fn>;
    struct GuardedTask {
      std::shared_ptr<std::atomic<bool>> alive;
      DecayedFn fn;
    };
    auto* task = new GuardedTask{std::move(alive), std::forward<Fn>(fn)};
    PostRaw(
        [](void* raw) {
          auto* t = static_cast<GuardedTask*>(raw);
          if (t->alive && t->alive->load()) {
            t->fn();
          }
        },
        task, [](gpointer raw) { delete static_cast<GuardedTask*>(raw); });
  }
};

}  // namespace tamalock

#endif  // TAMALOCK_LINUX_MAIN_LOOP_DISPATCH_H_
