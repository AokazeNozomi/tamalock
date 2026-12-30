#include "windows_drop_target.h"

#include <flutter/standard_method_codec.h>

#pragma warning(push)
#pragma warning(disable : 4201)
#include <objidl.h>
#include <ole2.h>
#include <shellapi.h>
#pragma warning(pop)

#include <cmath>
#include <cwctype>
#include <utility>
#include <variant>

#include "windows_com_helpers.h"
#include "windows_media_metadata.h"
#include "windows_outgoing_drag.h"
#include "windows_path_guard.h"
#include "windows_ui_thread_dispatcher.h"

namespace tamalock {
namespace {

constexpr size_t kMaxDroppedFiles = 512;

void ScreenPointToLogical(HWND hwnd, POINTL pt, double* out_x, double* out_y) {
  POINT client_pt{pt.x, pt.y};
  if (hwnd != nullptr) {
    ::ScreenToClient(hwnd, &client_pt);
  }
  UINT dpi = 96;
  using GetDpiForWindowFn = UINT(WINAPI*)(HWND);
  static const GetDpiForWindowFn get_dpi_fn = []() -> GetDpiForWindowFn {
    HMODULE user32 = ::GetModuleHandleW(L"user32.dll");
    if (user32 == nullptr) {
      return nullptr;
    }
    return reinterpret_cast<GetDpiForWindowFn>(
        ::GetProcAddress(user32, "GetDpiForWindow"));
  }();
  if (get_dpi_fn != nullptr && hwnd != nullptr) {
    const UINT queried = get_dpi_fn(hwnd);
    if (queried > 0) {
      dpi = queried;
    }
  }
  *out_x = static_cast<double>(client_pt.x) * 96.0 / static_cast<double>(dpi);
  *out_y = static_cast<double>(client_pt.y) * 96.0 / static_cast<double>(dpi);
}

bool IsTamalockBundleDir(const std::wstring& path) {
  const std::wstring trimmed = WindowsPathGuard::StripTrailingSlashes(path);
  return WindowsPathGuard::EndsWithInsensitive(trimmed, L".tamalock");
}

bool IsSafeLocalPath(const std::wstring& path) {
  if (path.size() < 3 || path.find(L'\0') != std::wstring::npos) {
    return false;
  }
  if (path[0] == L'\\' || path[0] == L'/') {
    return false;
  }
  return std::iswalpha(path[0]) != 0 && path[1] == L':' &&
         (path[2] == L'\\' || path[2] == L'/');
}

void CollectRegularFiles(const std::wstring& path,
                         std::vector<std::wstring>* out_files,
                         int depth,
                         const std::atomic<bool>* stop_requested) {
  if ((stop_requested != nullptr &&
       stop_requested->load(std::memory_order_acquire)) ||
      out_files->size() >= kMaxDroppedFiles || depth > 8 ||
      !IsSafeLocalPath(path)) {
    return;
  }
  const DWORD attrs = ::GetFileAttributesW(path.c_str());
  if (attrs == INVALID_FILE_ATTRIBUTES ||
      (attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0) {
    return;
  }
  if ((attrs & FILE_ATTRIBUTE_DIRECTORY) == 0) {
    out_files->push_back(path);
    return;
  }

  // Never recurse into .tamalock vault bundle directories.
  if (IsTamalockBundleDir(path)) {
    return;
  }

  const std::wstring pattern = WindowsPathGuard::JoinPath(path, L"*");
  WIN32_FIND_DATAW find_data{};
  HANDLE handle = ::FindFirstFileW(pattern.c_str(), &find_data);
  if (handle == INVALID_HANDLE_VALUE) {
    return;
  }

  do {
    if ((stop_requested != nullptr &&
         stop_requested->load(std::memory_order_acquire)) ||
        out_files->size() >= kMaxDroppedFiles) {
      break;
    }
    const std::wstring name(find_data.cFileName);
    if (name == L"." || name == L"..") {
      continue;
    }
    const std::wstring child = WindowsPathGuard::JoinPath(path, name);
    CollectRegularFiles(child, out_files, depth + 1, stop_requested);
  } while (::FindNextFileW(handle, &find_data) != FALSE);

  ::FindClose(handle);
}

}  // namespace

struct WindowsDropTarget::PendingDropJob {
  std::vector<std::wstring> raw_paths;
  bool has_position = false;
  double x = 0.0;
  double y = 0.0;
};

struct WindowsDropTarget::CompletedDropBatch {
  flutter::EncodableList files;
  bool has_position = false;
  double x = 0.0;
  double y = 0.0;
};

class OleDropTargetImpl final : public IDropTarget {
 public:
  explicit OleDropTargetImpl(WindowsDropTarget* owner) : owner_(owner) {}

  void InvalidateOwner() { owner_ = nullptr; }

  // IUnknown:
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid,
                                           void** ppv_object) override {
    if (ppv_object == nullptr) {
      return E_POINTER;
    }
    if (riid == IID_IUnknown || riid == IID_IDropTarget) {
      *ppv_object = static_cast<IDropTarget*>(this);
      AddRef();
      return S_OK;
    }
    *ppv_object = nullptr;
    return E_NOINTERFACE;
  }

  ULONG STDMETHODCALLTYPE AddRef() override {
    return static_cast<ULONG>(ref_count_.fetch_add(1) + 1);
  }

  ULONG STDMETHODCALLTYPE Release() override {
    const LONG remaining = ref_count_.fetch_sub(1) - 1;
    if (remaining == 0) {
      delete this;
      return 0;
    }
    return static_cast<ULONG>(remaining);
  }

  // IDropTarget:
  HRESULT STDMETHODCALLTYPE DragEnter(IDataObject* data_obj,
                                      DWORD /*grf_key_state*/,
                                      POINTL pt,
                                      DWORD* pdw_effect) override {
    if (pdw_effect == nullptr) {
      return E_INVALIDARG;
    }
    const DWORD allowed_copy = (*pdw_effect & DROPEFFECT_COPY);
    accepting_ = false;
    if (owner_ != nullptr && owner_->outgoing_drag_ &&
        owner_->outgoing_drag_->IsLocalDragActive()) {
      *pdw_effect = DROPEFFECT_NONE;
      return S_OK;
    }
    if (allowed_copy != 0 && owner_ != nullptr && data_obj != nullptr) {
      FORMATETC fmt = MakeHdropFormatEtc();
      if (data_obj->QueryGetData(&fmt) == S_OK) {
        accepting_ = true;
        *pdw_effect = allowed_copy;
        double lx = 0.0;
        double ly = 0.0;
        ScreenPointToLogical(owner_->target_hwnd_, pt, &lx, &ly);
        owner_->EmitDragEntered(lx, ly);
        return S_OK;
      }
    }
    *pdw_effect = DROPEFFECT_NONE;
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE DragOver(DWORD /*grf_key_state*/,
                                     POINTL pt,
                                     DWORD* pdw_effect) override {
    if (pdw_effect == nullptr) {
      return E_INVALIDARG;
    }
    if (accepting_ && owner_ != nullptr) {
      *pdw_effect = (*pdw_effect & DROPEFFECT_COPY);
      double lx = 0.0;
      double ly = 0.0;
      ScreenPointToLogical(owner_->target_hwnd_, pt, &lx, &ly);
      owner_->EmitDragUpdated(lx, ly);
      return S_OK;
    }
    *pdw_effect = DROPEFFECT_NONE;
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE DragLeave() override {
    if (accepting_) {
      accepting_ = false;
      if (owner_ != nullptr) {
        owner_->EmitDragExited();
      }
    }
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE Drop(IDataObject* data_obj,
                                 DWORD /*grf_key_state*/,
                                 POINTL pt,
                                 DWORD* pdw_effect) override {
    if (pdw_effect == nullptr) {
      return E_INVALIDARG;
    }
    const DWORD allowed_copy = (*pdw_effect & DROPEFFECT_COPY);
    const bool was_accepting = accepting_;
    accepting_ = false;

    if (!was_accepting || allowed_copy == 0 || owner_ == nullptr ||
        data_obj == nullptr) {
      *pdw_effect = DROPEFFECT_NONE;
      if (was_accepting && owner_ != nullptr) {
        owner_->EmitDragExited();
      }
      return S_OK;
    }

    FORMATETC fmt = MakeHdropFormatEtc();
    STGMEDIUM medium{};
    if (FAILED(data_obj->GetData(&fmt, &medium))) {
      *pdw_effect = DROPEFFECT_NONE;
      owner_->EmitDragExited();
      return S_OK;
    }

    std::vector<std::wstring> raw_paths;
    if (medium.tymed == TYMED_HGLOBAL && medium.hGlobal != nullptr) {
      HDROP hdrop = static_cast<HDROP>(medium.hGlobal);
      const UINT count = ::DragQueryFileW(hdrop, 0xFFFFFFFFU, nullptr, 0);
      raw_paths.reserve(count > kMaxDroppedFiles ? kMaxDroppedFiles
                                                 : static_cast<size_t>(count));
      for (UINT i = 0; i < count && raw_paths.size() < kMaxDroppedFiles; ++i) {
        const UINT len = ::DragQueryFileW(hdrop, i, nullptr, 0);
        if (len == 0) {
          continue;
        }
        std::wstring path(static_cast<size_t>(len) + 1U, L'\0');
        const UINT copied = ::DragQueryFileW(hdrop, i, path.data(), len + 1U);
        if (copied > 0) {
          path.resize(static_cast<size_t>(copied));
          raw_paths.push_back(std::move(path));
        }
      }
    }
    ::ReleaseStgMedium(&medium);

    if (!raw_paths.empty()) {
      *pdw_effect = allowed_copy;
      double lx = 0.0;
      double ly = 0.0;
      ScreenPointToLogical(owner_->target_hwnd_, pt, &lx, &ly);
      owner_->EnqueueDroppedPaths(std::move(raw_paths), true, lx, ly);
    } else {
      *pdw_effect = DROPEFFECT_NONE;
      owner_->EmitDragExited();
    }
    return S_OK;
  }

 private:
  std::atomic<LONG> ref_count_{1};
  WindowsDropTarget* owner_ = nullptr;
  bool accepting_ = false;
};

WindowsDropTarget::WindowsDropTarget(flutter::BinaryMessenger* messenger,
                                     HWND notify_hwnd)
    : notify_hwnd_(notify_hwnd),
      dispatcher_(std::make_shared<WindowsUiThreadDispatcher>(
          notify_hwnd,
          kMsgDropInspectReady)),
      outgoing_drag_(std::make_unique<WindowsOutgoingDrag>(notify_hwnd,
                                                           kTimerDragCleanup)) {
  if (messenger != nullptr) {
    channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
        messenger, "com.aokazenozomi.tamalock/desktop_drop",
        &flutter::StandardMethodCodec::GetInstance());
    outgoing_drag_->SetChannel(channel_.get());
    channel_->SetMethodCallHandler(
        [this](const flutter::MethodCall<flutter::EncodableValue>& call,
               std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                   result) { HandleMethodCall(call, std::move(result)); });
  }
}

WindowsDropTarget::~WindowsDropTarget() {
  Detach();
}

bool WindowsDropTarget::Attach(HWND hwnd) {
  Detach();
  if (hwnd == nullptr) {
    return false;
  }
  if (dispatcher_) {
    dispatcher_->Attach(notify_hwnd_);
  }
  if (outgoing_drag_) {
    outgoing_drag_->ResetAlive();
    outgoing_drag_->SetChannel(channel_.get());
  }
  com_target_ = new OleDropTargetImpl(this);
  const HRESULT hr = ::RegisterDragDrop(hwnd, com_target_);
  if (FAILED(hr)) {
    com_target_->InvalidateOwner();
    com_target_->Release();
    com_target_ = nullptr;
    return false;
  }
  target_hwnd_ = hwnd;
  stop_requested_.store(false, std::memory_order_release);
  {
    std::lock_guard<std::mutex> lock(worker_mutex_);
    stop_worker_ = false;
  }
  worker_thread_ = std::thread(&WindowsDropTarget::WorkerLoop, this);
  return true;
}

void WindowsDropTarget::Detach() {
  if (outgoing_drag_) {
    outgoing_drag_->Detach();
  }
  if (dispatcher_) {
    dispatcher_->Detach();
  }
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
  }
  stop_requested_.store(true, std::memory_order_release);
  if (target_hwnd_ != nullptr) {
    ::RevokeDragDrop(target_hwnd_);
    target_hwnd_ = nullptr;
  }
  if (com_target_ != nullptr) {
    com_target_->InvalidateOwner();
    com_target_->Release();
    com_target_ = nullptr;
  }
  {
    std::lock_guard<std::mutex> lock(worker_mutex_);
    stop_worker_ = true;
    pending_jobs_.clear();
  }
  worker_cv_.notify_all();
  if (worker_thread_.joinable()) {
    worker_thread_.join();
  }
  {
    std::lock_guard<std::mutex> lock(worker_mutex_);
    completed_batches_.clear();
  }
}

bool WindowsDropTarget::HandleWindowMessage(UINT message,
                                            WPARAM wparam,
                                            LPARAM /*lparam*/) {
  if (message == WM_TIMER && wparam == kTimerDragCleanup) {
    if (outgoing_drag_) {
      outgoing_drag_->ProcessGraceCleanupTimer();
    }
    return true;
  }
  if (message != kMsgDropInspectReady) {
    return false;
  }

  std::vector<CompletedDropBatch> batches;
  {
    std::lock_guard<std::mutex> lock(worker_mutex_);
    batches.swap(completed_batches_);
  }

  if (!channel_) {
    return true;
  }
  for (auto& batch : batches) {
    if (batch.files.empty()) {
      EmitDragExited();
    } else {
      flutter::EncodableMap args;
      args[flutter::EncodableValue("files")] =
          flutter::EncodableValue(std::move(batch.files));
      if (batch.has_position) {
        args[flutter::EncodableValue("x")] = flutter::EncodableValue(batch.x);
        args[flutter::EncodableValue("y")] = flutter::EncodableValue(batch.y);
      }
      channel_->InvokeMethod("filesDropped",
                             std::make_unique<flutter::EncodableValue>(args));
    }
  }
  return true;
}

void WindowsDropTarget::CancelExternalDragsForBox(const std::string& box_id) {
  if (outgoing_drag_) {
    outgoing_drag_->CancelForBox(box_id);
  }
}

void WindowsDropTarget::CancelAllActiveExternalDrags() {
  if (outgoing_drag_) {
    outgoing_drag_->CancelAll();
  }
}

void WindowsDropTarget::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  if (call.method_name() != "startExternalDrag") {
    result->NotImplemented();
    return;
  }
  if (!outgoing_drag_) {
    result->Success(flutter::EncodableValue(false));
    return;
  }
  const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
  outgoing_drag_->HandleStartExternalDrag(args, std::move(result));
}

void WindowsDropTarget::EmitDragEntered(double x, double y) {
  last_drag_x_ = x;
  last_drag_y_ = y;
  if (!channel_) {
    return;
  }
  flutter::EncodableMap args;
  args[flutter::EncodableValue("x")] = flutter::EncodableValue(x);
  args[flutter::EncodableValue("y")] = flutter::EncodableValue(y);
  channel_->InvokeMethod("dragEntered",
                         std::make_unique<flutter::EncodableValue>(args));
}

void WindowsDropTarget::EmitDragUpdated(double x, double y) {
  if (std::fabs(x - last_drag_x_) < 1.0 && std::fabs(y - last_drag_y_) < 1.0) {
    return;
  }
  last_drag_x_ = x;
  last_drag_y_ = y;
  if (!channel_) {
    return;
  }
  flutter::EncodableMap args;
  args[flutter::EncodableValue("x")] = flutter::EncodableValue(x);
  args[flutter::EncodableValue("y")] = flutter::EncodableValue(y);
  channel_->InvokeMethod("dragUpdated",
                         std::make_unique<flutter::EncodableValue>(args));
}

void WindowsDropTarget::EmitDragExited() {
  last_drag_x_ = -1000.0;
  last_drag_y_ = -1000.0;
  if (!channel_) {
    return;
  }
  channel_->InvokeMethod("dragExited",
                         std::make_unique<flutter::EncodableValue>());
}

void WindowsDropTarget::EnqueueDroppedPaths(std::vector<std::wstring> raw_paths,
                                            bool has_position,
                                            double x,
                                            double y) {
  if (raw_paths.empty()) {
    EmitDragExited();
    return;
  }
  {
    std::lock_guard<std::mutex> lock(worker_mutex_);
    if (stop_worker_) {
      return;
    }
    PendingDropJob job;
    job.raw_paths = std::move(raw_paths);
    job.has_position = has_position;
    job.x = x;
    job.y = y;
    pending_jobs_.push_back(std::move(job));
  }
  worker_cv_.notify_one();
}

void WindowsDropTarget::WorkerLoop() {
  ScopedComMtaInit com;
  const std::shared_ptr<WindowsUiThreadDispatcher> dispatcher = dispatcher_;

  for (;;) {
    PendingDropJob job;
    {
      std::unique_lock<std::mutex> lock(worker_mutex_);
      worker_cv_.wait(lock, [this]() {
        return stop_worker_ || !pending_jobs_.empty();
      });
      if (stop_worker_) {
        break;
      }
      job = std::move(pending_jobs_.front());
      pending_jobs_.erase(pending_jobs_.begin());
    }

    std::vector<std::wstring> regular_files;
    regular_files.reserve(job.raw_paths.size());
    for (const auto& path : job.raw_paths) {
      if (stop_requested_.load(std::memory_order_acquire) ||
          regular_files.size() >= kMaxDroppedFiles) {
        break;
      }
      CollectRegularFiles(path, &regular_files, 0, &stop_requested_);
    }

    if (stop_requested_.load(std::memory_order_acquire)) {
      break;
    }

    flutter::EncodableList encoded_files;
    encoded_files.reserve(regular_files.size());
    for (const auto& file_path : regular_files) {
      if (stop_requested_.load(std::memory_order_acquire)) {
        break;
      }
      const StagedFileMetadata meta =
          WindowsMediaMetadata::InspectFile(file_path);
      encoded_files.push_back(
          flutter::EncodableValue(WindowsMediaMetadata::ToEncodableMap(meta)));
    }

    if (stop_requested_.load(std::memory_order_acquire)) {
      break;
    }

    bool should_wake = false;
    {
      std::lock_guard<std::mutex> lock(worker_mutex_);
      if (stop_worker_) {
        break;
      }
      CompletedDropBatch completed;
      completed.files = std::move(encoded_files);
      completed.has_position = job.has_position;
      completed.x = job.x;
      completed.y = job.y;
      completed_batches_.push_back(std::move(completed));
      should_wake = true;
    }
    if (should_wake && dispatcher) {
      dispatcher->PostWake();
    }
  }
}

}  // namespace tamalock
