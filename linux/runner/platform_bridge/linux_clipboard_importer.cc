#include "platform_bridge/linux_clipboard_importer.h"

#include <flutter_linux/flutter_linux.h>
#include <gdk-pixbuf/gdk-pixbuf.h>
#include <gtk/gtk.h>
#include <unistd.h>

#include <cstdint>
#include <cstdio>
#include <ctime>
#include <memory>
#include <string>
#include <thread>
#include <utility>
#include <vector>

#include "platform_bridge/linux_file_portals.h"
#include "platform_bridge/linux_main_loop_dispatch.h"
#include "platform_bridge/linux_media_metadata.h"
#include "platform_bridge/linux_path_guard.h"
#include "platform_bridge/linux_secret_store.h"

namespace tamalock {

namespace {

constexpr size_t kMaxClipboardFiles = 512;
constexpr size_t kMaxClipboardImageBytes = 64U * 1024U * 1024U;
constexpr uint64_t kMaxClipboardImagePixels = 40000000ULL;

using MediaResponseHandlePtr =
    UniqueGObject<TamalockPigeonMediaImportApiResponseHandle>;

struct PngBufferGuard {
  gchar* buf = nullptr;
  gsize len = 0;

  ~PngBufferGuard() {
    if (buf != nullptr) {
      if (len > 0) {
        SecureZeroize(buf, len);
      }
      g_free(buf);
    }
  }
};

struct ClipboardRequestCtx {
  std::shared_ptr<std::atomic<bool>> alive;
  MediaResponseHandlePtr response_handle;
};

struct EphemeralClipboardFileGuard {
  std::string path;
  std::string dir;
  bool armed = true;

  EphemeralClipboardFileGuard(std::string p, std::string d)
      : path(std::move(p)), dir(std::move(d)) {}

  ~EphemeralClipboardFileGuard() {
    if (armed) {
      if (!path.empty()) {
        unlink(path.c_str());
      }
      if (!dir.empty()) {
        rmdir(dir.c_str());
      }
    }
  }
};

std::string FormatClipboardTimestamp() {
  struct timespec ts {};
  clock_gettime(CLOCK_REALTIME, &ts);
  struct tm local_tm {};
  localtime_r(&ts.tv_sec, &local_tm);
  char date_buf[32] = {};
  std::strftime(date_buf, sizeof(date_buf), "%Y%m%d_%H%M%S", &local_tm);
  char full_buf[48] = {};
  std::snprintf(full_buf, sizeof(full_buf), "%s_%03ld", date_buf,
                static_cast<long>(ts.tv_nsec / 1000000L));
  return std::string(full_buf);
}

void RespondEmptyClipboard(
    TamalockPigeonMediaImportApiResponseHandle* response_handle) {
  g_autoptr(FlValue) empty = fl_value_new_list();
  tamalock_pigeon_media_import_api_respond_read_clipboard_for_import(
      response_handle, empty);
}

void OnClipboardImageReceived(GtkClipboard* /*clip*/,
                              GdkPixbuf* pixbuf,
                              gpointer user_data) {
  std::unique_ptr<ClipboardRequestCtx> ctx(
      static_cast<ClipboardRequestCtx*>(user_data));
  if (!ctx->alive || !ctx->alive->load()) {
    return;
  }
  if (pixbuf == nullptr) {
    RespondEmptyClipboard(ctx->response_handle.get());
    return;
  }
  const int w = gdk_pixbuf_get_width(pixbuf);
  const int h = gdk_pixbuf_get_height(pixbuf);
  if (w <= 0 || h <= 0 ||
      static_cast<uint64_t>(w) >
          kMaxClipboardImagePixels / static_cast<uint64_t>(h)) {
    RespondEmptyClipboard(ctx->response_handle.get());
    return;
  }

  // GTK owns the callback pixbuf argument; take our own ref for the worker.
  UniqueGObject<GdkPixbuf> owned_pixbuf(GDK_PIXBUF(g_object_ref(pixbuf)));
  MediaResponseHandlePtr handle = std::move(ctx->response_handle);
  std::shared_ptr<std::atomic<bool>> alive = std::move(ctx->alive);

  std::thread([handle = std::move(handle), alive = std::move(alive),
               owned_pixbuf = std::move(owned_pixbuf)]() mutable {
    std::vector<StagedFileInfo> files;
    std::shared_ptr<EphemeralClipboardFileGuard> file_guard;

    if (alive->load()) {
      PngBufferGuard png;
      g_autoptr(GError) err = nullptr;
      const gboolean encoded = gdk_pixbuf_save_to_buffer(
          owned_pixbuf.get(), &png.buf, &png.len, "png", &err,
          static_cast<const char*>(nullptr));
      if (encoded && png.buf != nullptr && png.len > 0 &&
          png.len <= kMaxClipboardImageBytes) {
        const std::string dir = LinuxPathGuard::CreatePrivateImportStagingDir();
        if (!dir.empty()) {
          const std::string path =
              LinuxPathGuard::CreateOpaqueStagingFilePath(dir, "png");
          const bool wrote =
              !path.empty() && LinuxPathGuard::WriteFileStrictNewNoFollow(
                                   path,
                                   reinterpret_cast<const uint8_t*>(png.buf),
                                   png.len);
          if (wrote) {
            file_guard =
                std::make_shared<EphemeralClipboardFileGuard>(path, dir);
            if (alive->load()) {
              StagedFileInfo info = ExtractStagedFileInfo(path);
              info.name = "Pasted_" + FormatClipboardTimestamp() + ".png";
              info.delete_after_import = true;
              files.push_back(std::move(info));
            } else {
              file_guard.reset();
            }
          } else {
            rmdir(dir.c_str());
          }
        }
      }
    }

    LinuxMainLoopDispatch::PostIfAlive(
        alive,
        [handle = std::move(handle), files = std::move(files),
         file_guard = std::move(file_guard)]() mutable {
          g_autoptr(FlValue) list = StagedFilesToPigeonFlValue(files);
          tamalock_pigeon_media_import_api_respond_read_clipboard_for_import(
              handle.get(), list);
          if (file_guard) {
            file_guard->armed = false;
          }
        });
  }).detach();
}

void OnClipboardUrisReceived(GtkClipboard* clip,
                             gchar** uris,
                             gpointer user_data) {
  std::unique_ptr<ClipboardRequestCtx> ctx(
      static_cast<ClipboardRequestCtx*>(user_data));
  if (!ctx->alive || !ctx->alive->load()) {
    return;
  }

  // GTK owns `uris` in GtkClipboardURIReceivedFunc — do NOT call g_strfreev.
  std::vector<std::string> paths;
  if (uris != nullptr) {
    for (size_t i = 0; uris[i] != nullptr && paths.size() < kMaxClipboardFiles;
         ++i) {
      gchar* filename = g_filename_from_uri(uris[i], nullptr, nullptr);
      if (filename != nullptr) {
        if (filename[0] != '\0') {
          paths.emplace_back(filename);
        }
        g_free(filename);
      }
    }
  }

  if (!paths.empty()) {
    MediaResponseHandlePtr handle = std::move(ctx->response_handle);
    std::shared_ptr<std::atomic<bool>> alive = std::move(ctx->alive);
    std::thread([handle = std::move(handle), alive = std::move(alive),
                 paths = std::move(paths)]() mutable {
      std::vector<StagedFileInfo> files;
      if (alive->load()) {
        files = StagePathsForImport(paths);
      }
      LinuxMainLoopDispatch::PostIfAlive(
          alive,
          [handle = std::move(handle), files = std::move(files)]() mutable {
            g_autoptr(FlValue) list = StagedFilesToPigeonFlValue(files);
            tamalock_pigeon_media_import_api_respond_read_clipboard_for_import(
                handle.get(), list);
          });
    }).detach();
    return;
  }

  if (clip != nullptr) {
    gtk_clipboard_request_image(clip, OnClipboardImageReceived, ctx.release());
    return;
  }

  RespondEmptyClipboard(ctx->response_handle.get());
}

}  // namespace

void LinuxClipboardImporter::ReadForImport(
    std::shared_ptr<std::atomic<bool>> alive,
    TamalockPigeonMediaImportApiResponseHandle* response_handle) {
  GtkClipboard* clip = gtk_clipboard_get(GDK_SELECTION_CLIPBOARD);
  if (clip == nullptr) {
    RespondEmptyClipboard(response_handle);
    return;
  }

  // Async request avoids spinning a nested GMainLoop (no UAF on window close).
  auto* ctx = new ClipboardRequestCtx{
      std::move(alive),
      MediaResponseHandlePtr(TAMALOCK_PIGEON_MEDIA_IMPORT_API_RESPONSE_HANDLE(
          g_object_ref(response_handle))),
  };
  gtk_clipboard_request_uris(clip, OnClipboardUrisReceived, ctx);
}

}  // namespace tamalock
