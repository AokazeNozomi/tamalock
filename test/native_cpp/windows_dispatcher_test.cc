#include <windows.h>

#include <cassert>
#include <cstdio>
#include <vector>

#include "windows_ui_thread_dispatcher.h"

namespace {

BOOL g_post_message_result = TRUE;
int g_post_message_calls = 0;
HWND g_last_hwnd = nullptr;
UINT g_last_msg = 0;

void ResetPostMessageStub(BOOL result) {
  g_post_message_result = result;
  g_post_message_calls = 0;
  g_last_hwnd = nullptr;
  g_last_msg = 0;
}

void TestPostFailsWhenPostMessageFails() {
  int dummy_window = 0;
  const HWND hwnd = &dummy_window;
  constexpr UINT kMsg = 0x8068;

  ResetPostMessageStub(FALSE);
  tamalock::WindowsUiThreadDispatcher dispatcher(hwnd, kMsg);
  assert(dispatcher.IsAlive());

  int calls = 0;
  const bool posted = dispatcher.Post([&calls]() { ++calls; });
  assert(!posted);
  assert(g_post_message_calls == 1);
  assert(g_last_hwnd == hwnd);
  assert(g_last_msg == kMsg);

  dispatcher.Drain();
  assert(calls == 0);
}

void TestPostFifoExecutionOnce() {
  int dummy_window = 0;
  const HWND hwnd = &dummy_window;
  constexpr UINT kMsg = 0x8068;

  ResetPostMessageStub(TRUE);
  tamalock::WindowsUiThreadDispatcher dispatcher(hwnd, kMsg);
  std::vector<int> order;

  assert(dispatcher.Post([&order]() { order.push_back(1); }));
  assert(dispatcher.Post([&order]() { order.push_back(2); }));
  assert(dispatcher.Post([&order]() { order.push_back(3); }));
  assert(g_post_message_calls == 3);
  assert(order.empty());

  dispatcher.Drain();
  assert((order == std::vector<int>{1, 2, 3}));

  // Second Drain() must not re-run callbacks.
  dispatcher.Drain();
  assert((order == std::vector<int>{1, 2, 3}));

  // Empty callback is rejected without calling PostMessageW.
  ResetPostMessageStub(TRUE);
  assert(!dispatcher.Post(nullptr));
  assert(g_post_message_calls == 0);
}

void TestDetachDropsQueuedAndRejectsFurtherPosts() {
  int dummy_window = 0;
  const HWND hwnd = &dummy_window;
  constexpr UINT kMsg = 0x8068;

  ResetPostMessageStub(TRUE);
  tamalock::WindowsUiThreadDispatcher dispatcher(hwnd, kMsg);
  int calls = 0;
  assert(dispatcher.Post([&calls]() { ++calls; }));
  assert(dispatcher.IsAlive());
  assert(dispatcher.alive_ptr()->load());

  dispatcher.Detach();
  assert(!dispatcher.IsAlive());
  assert(!dispatcher.alive_ptr()->load());

  dispatcher.Drain();
  assert(calls == 0);

  ResetPostMessageStub(TRUE);
  assert(!dispatcher.Post([&calls]() { ++calls; }));
  assert(!dispatcher.PostWake());
  assert(g_post_message_calls == 0);

  // Re-attaching restores alive state.
  dispatcher.Attach(hwnd);
  assert(dispatcher.IsAlive());
  assert(dispatcher.Post([&calls]() { ++calls; }));
  dispatcher.Drain();
  assert(calls == 1);
}

void TestDetachMidDrainStopsRemainingCallbacks() {
  int dummy_window = 0;
  const HWND hwnd = &dummy_window;
  constexpr UINT kMsg = 0x8068;

  ResetPostMessageStub(TRUE);
  tamalock::WindowsUiThreadDispatcher dispatcher(hwnd, kMsg);
  int first = 0;
  int second = 0;
  assert(dispatcher.Post([&]() {
    ++first;
    dispatcher.Detach();
  }));
  assert(dispatcher.Post([&second]() { ++second; }));

  dispatcher.Drain();
  assert(first == 1);
  assert(second == 0);
  assert(!dispatcher.IsAlive());
}

}  // namespace

extern "C" BOOL PostMessageW(HWND hWnd,
                             UINT Msg,
                             WPARAM /*wParam*/,
                             LPARAM /*lParam*/) {
  ++g_post_message_calls;
  g_last_hwnd = hWnd;
  g_last_msg = Msg;
  return g_post_message_result;
}

int main() {
  TestPostFailsWhenPostMessageFails();
  TestPostFifoExecutionOnce();
  TestDetachDropsQueuedAndRejectsFurtherPosts();
  TestDetachMidDrainStopsRemainingCallbacks();
  std::puts("windows_dispatcher_test: PASS");
  return 0;
}
