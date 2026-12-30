#ifndef TAMALOCK_TEST_STUBS_WINDOWS_H_
#define TAMALOCK_TEST_STUBS_WINDOWS_H_

#include <cstdint>

using HWND = void*;
using UINT = unsigned int;
using WPARAM = uintptr_t;
using LPARAM = intptr_t;
using BOOL = int;

#ifndef TRUE
#define TRUE 1
#endif
#ifndef FALSE
#define FALSE 0
#endif

extern "C" {
BOOL PostMessageW(HWND hWnd, UINT Msg, WPARAM wParam, LPARAM lParam);
}

#endif  // TAMALOCK_TEST_STUBS_WINDOWS_H_
