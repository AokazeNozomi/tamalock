#ifndef TAMALOCK_TEST_STUBS_GLIB_H_
#define TAMALOCK_TEST_STUBS_GLIB_H_

using gpointer = void*;
using gboolean = int;
using gint = int;
using GSourceFunc = gboolean (*)(gpointer);
using GDestroyNotify = void (*)(gpointer);

#ifndef TRUE
#define TRUE 1
#endif
#ifndef FALSE
#define FALSE 0
#endif

constexpr gboolean G_SOURCE_REMOVE = FALSE;
constexpr gint G_PRIORITY_DEFAULT_IDLE = 200;

extern "C" {
const char* g_get_tmp_dir(void);
void g_main_context_invoke_full(void* context,
                                gint priority,
                                GSourceFunc function,
                                gpointer data,
                                GDestroyNotify notify);
}

#endif  // TAMALOCK_TEST_STUBS_GLIB_H_
