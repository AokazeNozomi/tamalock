#include "windows_drop_target.h"

#include <flutter/standard_method_codec.h>

#pragma warning(push)
#pragma warning(disable : 4201)
#include <objidl.h>
#include <ole2.h>
#include <shellapi.h>
#pragma warning(pop)

#include <atomic>
#include <cwctype>
#include <utility>

#include "windows_media_metadata.h"

namespace tamalock {
namespace {

constexpr size_t kMaxDroppedFiles = 512;

FORMATETC MakeHdropFormatEtc() {
  FORMATETC fmt{};
  fmt.cfFormat = CF_HDROP;
  fmt.ptd = nullptr;
  fmt.dwAspect = DVASPECT_CONTENT;
  fmt.lindex = -1;
  fmt.tymed = TYMED_HGLOBAL;
  return fmt;
}

bool EndsWithInsensitive(const std::wstring& value,
                         const std::wstring& suffix) {
  if (value.size() < suffix.size()) {
    return false;
  }
  const size_t offset = value.size() - suffix.size();
  for (size_t i = 0; i < suffix.size(); ++i) {
    if (std::towlower(value[offset + i]) != std::towlower(suffix[i])) {
      return false;
    }
  }
  return true;
}

bool IsTamalockBundleDir(const std::wstring& path) {
  std::wstring trimmed = path;
  while (trimmed.size() > 1 &&
         (trimmed.back() == L'\\' || trimmed.back() == L'/')) {
    trimmed.pop_back();
  }
  return EndsWithInsensitive(trimmed, L".tamalock");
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

  std::wstring pattern = path;
  if (!pattern.empty() && pattern.back() != L'\\' && pattern.back() != L'/') {
    pattern.push_back(L'\\');
  }
  pattern.push_back(L'*');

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
    std::wstring child = path;
    if (!child.empty() && child.back() != L'\\' && child.back() != L'/') {
      child.push_back(L'\\');
    }
    child.append(name);
    CollectRegularFiles(child, out_files, depth + 1, stop_requested);
  } while (::FindNextFileW(handle, &find_data) != FALSE);

  ::FindClose(handle);
}

}  // namespace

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
                                      DWORD grf_key_state,
                                      POINTL pt,
                                      DWORD* pdw_effect) override {
    (void)grf_key_state;
    (void)pt;
    if (pdw_effect == nullptr) {
      return E_INVALIDARG;
    }
    const DWORD allowed_copy = (*pdw_effect & DROPEFFECT_COPY);
    accepting_ = false;
    if (allowed_copy != 0 && owner_ != nullptr && data_obj != nullptr) {
      FORMATETC fmt = MakeHdropFormatEtc();
      if (data_obj->QueryGetData(&fmt) == S_OK) {
        accepting_ = true;
        *pdw_effect = allowed_copy;
        owner_->EmitDragEntered();
        return S_OK;
      }
    }
    *pdw_effect = DROPEFFECT_NONE;
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE DragOver(DWORD grf_key_state,
                                     POINTL pt,
                                     DWORD* pdw_effect) override {
    (void)grf_key_state;
    (void)pt;
    if (pdw_effect == nullptr) {
      return E_INVALIDARG;
    }
    *pdw_effect = accepting_ ? (*pdw_effect & DROPEFFECT_COPY) : DROPEFFECT_NONE;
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
                                 DWORD grf_key_state,
                                 POINTL pt,
                                 DWORD* pdw_effect) override {
    (void)grf_key_state;
    (void)pt;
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
      raw_paths.reserve(
          count > kMaxDroppedFiles ? kMaxDroppedFiles : static_cast<size_t>(count));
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
      owner_->EnqueueDroppedPaths(std::move(raw_paths));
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
    : notify_hwnd_(notify_hwnd) {
  if (messenger != nullptr) {
    channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
        messenger, "com.aokazenozomi.tamalock/desktop_drop",
        &flutter::StandardMethodCodec::GetInstance());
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
                                            LPARAM lparam) {
  (void)wparam;
  (void)lparam;
  if (message != kMsgDropInspectReady) {
    return false;
  }

  std::vector<flutter::EncodableList> batches;
  {
    std::lock_guard<std::mutex> lock(worker_mutex_);
    batches.swap(completed_batches_);
  }

  if (!channel_) {
    return true;
  }
  for (auto& batch : batches) {
    if (batch.empty()) {
      EmitDragExited();
    } else {
      flutter::EncodableMap args;
      args[flutter::EncodableValue("files")] =
          flutter::EncodableValue(std::move(batch));
      channel_->InvokeMethod("filesDropped",
                             std::make_unique<flutter::EncodableValue>(args));
    }
  }
  return true;
}

void WindowsDropTarget::EmitDragEntered() {
  if (!channel_) {
    return;
  }
  channel_->InvokeMethod("dragEntered",
                         std::make_unique<flutter::EncodableValue>());
}

void WindowsDropTarget::EmitDragExited() {
  if (!channel_) {
    return;
  }
  channel_->InvokeMethod("dragExited",
                         std::make_unique<flutter::EncodableValue>());
}

void WindowsDropTarget::EnqueueDroppedPaths(
    std::vector<std::wstring> raw_paths) {
  if (raw_paths.empty()) {
    EmitDragExited();
    return;
  }
  {
    std::lock_guard<std::mutex> lock(worker_mutex_);
    if (stop_worker_) {
      return;
    }
    pending_jobs_.push_back(std::move(raw_paths));
  }
  worker_cv_.notify_one();
}

void WindowsDropTarget::WorkerLoop() {
  const HRESULT com_hr = ::CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  const bool com_init = SUCCEEDED(com_hr);

  for (;;) {
    std::vector<std::wstring> raw_paths;
    {
      std::unique_lock<std::mutex> lock(worker_mutex_);
      worker_cv_.wait(lock, [this]() {
        return stop_worker_ || !pending_jobs_.empty();
      });
      if (stop_worker_) {
        break;
      }
      raw_paths = std::move(pending_jobs_.front());
      pending_jobs_.erase(pending_jobs_.begin());
    }

    std::vector<std::wstring> regular_files;
    regular_files.reserve(raw_paths.size());
    for (const auto& path : raw_paths) {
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

    HWND target_notify = nullptr;
    {
      std::lock_guard<std::mutex> lock(worker_mutex_);
      if (stop_worker_) {
        break;
      }
      completed_batches_.push_back(std::move(encoded_files));
      target_notify = notify_hwnd_;
    }
    if (target_notify != nullptr) {
      ::PostMessageW(target_notify, kMsgDropInspectReady, 0, 0);
    }
  }

  if (com_init) {
    ::CoUninitialize();
  }
}

}  // namespace tamalock
