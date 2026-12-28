#include "windows_drop_target.h"

#include <flutter/method_result_functions.h>
#include <flutter/standard_method_codec.h>

#pragma warning(push)
#pragma warning(disable : 4201)
#include <objidl.h>
#include <ole2.h>
#include <shellapi.h>
#include <shlobj.h>
#pragma warning(pop)

#include <algorithm>
#include <atomic>
#include <cctype>
#include <cmath>
#include <cstring>
#include <cwctype>
#include <set>
#include <utility>

#include "../utils.h"
#include "windows_file_dialogs.h"
#include "windows_media_metadata.h"

namespace tamalock {
namespace {

constexpr size_t kMaxDroppedFiles = 512;
constexpr size_t kMaxOutgoingDragItems = 64;
constexpr UINT kDragGraceCleanupMs = 15000U;

std::string ToLowerAscii(const std::string& value) {
  std::string out = value;
  for (char& ch : out) {
    ch = static_cast<char>(std::tolower(static_cast<unsigned char>(ch)));
  }
  return out;
}

std::wstring JoinWinPath(const std::wstring& dir, const std::wstring& leaf) {
  if (dir.empty()) {
    return leaf;
  }
  std::wstring out = dir;
  if (out.back() != L'\\' && out.back() != L'/') {
    out.push_back(L'\\');
  }
  out.append(leaf);
  return out;
}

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

bool IsDirectChildNonReparse(const std::wstring& parent_dir,
                             const std::wstring& child_path) {
  if (parent_dir.empty() || child_path.empty()) {
    return false;
  }
  const DWORD parent_attrs = ::GetFileAttributesW(parent_dir.c_str());
  const DWORD child_attrs = ::GetFileAttributesW(child_path.c_str());
  if (parent_attrs == INVALID_FILE_ATTRIBUTES ||
      child_attrs == INVALID_FILE_ATTRIBUTES ||
      (parent_attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0 ||
      (child_attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0) {
    return false;
  }
  std::wstring norm_parent = parent_dir;
  while (norm_parent.size() > 3 &&
         (norm_parent.back() == L'\\' || norm_parent.back() == L'/')) {
    norm_parent.pop_back();
  }
  if (child_path.size() <= norm_parent.size()) {
    return false;
  }
  for (size_t i = 0; i < norm_parent.size(); ++i) {
    wchar_t a = static_cast<wchar_t>(std::towlower(child_path[i]));
    wchar_t b = static_cast<wchar_t>(std::towlower(norm_parent[i]));
    if (a == L'/') a = L'\\';
    if (b == L'/') b = L'\\';
    if (a != b) {
      return false;
    }
  }
  const wchar_t sep = child_path[norm_parent.size()];
  if (sep != L'\\' && sep != L'/') {
    return false;
  }
  const std::wstring tail = child_path.substr(norm_parent.size() + 1);
  return !tail.empty() && tail.find_first_of(L"\\/") == std::wstring::npos &&
         tail != L"." && tail != L"..";
}

FORMATETC MakeHdropFormatEtc() {
  FORMATETC fmt{};
  fmt.cfFormat = CF_HDROP;
  fmt.ptd = nullptr;
  fmt.dwAspect = DVASPECT_CONTENT;
  fmt.lindex = -1;
  fmt.tymed = TYMED_HGLOBAL;
  return fmt;
}

class OleFormatEtcEnum final : public IEnumFORMATETC {
 public:
  explicit OleFormatEtcEnum(ULONG index = 0) : index_(index) {}

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid,
                                           void** ppv_object) override {
    if (ppv_object == nullptr) {
      return E_POINTER;
    }
    if (riid == IID_IUnknown || riid == IID_IEnumFORMATETC) {
      *ppv_object = static_cast<IEnumFORMATETC*>(this);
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

  HRESULT STDMETHODCALLTYPE Next(ULONG celt,
                                 FORMATETC* rgelt,
                                 ULONG* pcelt_fetched) override {
    if (rgelt == nullptr) {
      return E_POINTER;
    }
    ULONG fetched = 0;
    while (fetched < celt && index_ == 0) {
      rgelt[fetched] = MakeHdropFormatEtc();
      ++fetched;
      ++index_;
    }
    if (pcelt_fetched != nullptr) {
      *pcelt_fetched = fetched;
    }
    return fetched == celt ? S_OK : S_FALSE;
  }

  HRESULT STDMETHODCALLTYPE Skip(ULONG celt) override {
    index_ = (celt > 0) ? 1U : index_;
    return index_ == 0 ? S_OK : S_FALSE;
  }

  HRESULT STDMETHODCALLTYPE Reset() override {
    index_ = 0;
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE Clone(IEnumFORMATETC** ppenum) override {
    if (ppenum == nullptr) {
      return E_POINTER;
    }
    *ppenum = new OleFormatEtcEnum(index_);
    return S_OK;
  }

 private:
  std::atomic<LONG> ref_count_{1};
  ULONG index_ = 0;
};

class OleFileDataObject final : public IDataObject {
 public:
  explicit OleFileDataObject(std::vector<std::wstring> paths)
      : paths_(std::move(paths)) {}

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid,
                                           void** ppv_object) override {
    if (ppv_object == nullptr) {
      return E_POINTER;
    }
    if (riid == IID_IUnknown || riid == IID_IDataObject) {
      *ppv_object = static_cast<IDataObject*>(this);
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

  HRESULT STDMETHODCALLTYPE GetData(FORMATETC* pformatetc_in,
                                    STGMEDIUM* pmedium) override {
    if (pformatetc_in == nullptr || pmedium == nullptr) {
      return E_INVALIDARG;
    }
    if (pformatetc_in->cfFormat != CF_HDROP ||
        (pformatetc_in->tymed & TYMED_HGLOBAL) == 0 ||
        pformatetc_in->dwAspect != DVASPECT_CONTENT || paths_.empty()) {
      return DV_E_FORMATETC;
    }

    size_t chars = 1;  // Double-null terminator.
    for (const auto& p : paths_) {
      chars += p.size() + 1;
    }
    const size_t total_bytes = sizeof(DROPFILES) + chars * sizeof(wchar_t);
    HGLOBAL hglobal = ::GlobalAlloc(GMEM_MOVEABLE | GMEM_ZEROINIT, total_bytes);
    if (hglobal == nullptr) {
      return E_OUTOFMEMORY;
    }
    auto* raw = static_cast<uint8_t*>(::GlobalLock(hglobal));
    if (raw == nullptr) {
      ::GlobalFree(hglobal);
      return E_OUTOFMEMORY;
    }
    auto* df = reinterpret_cast<DROPFILES*>(raw);
    df->pFiles = sizeof(DROPFILES);
    df->fWide = TRUE;

    auto* dst = reinterpret_cast<wchar_t*>(raw + sizeof(DROPFILES));
    for (const auto& p : paths_) {
      std::memcpy(dst, p.c_str(), p.size() * sizeof(wchar_t));
      dst += p.size();
      *dst++ = L'\0';
    }
    *dst = L'\0';
    ::GlobalUnlock(hglobal);

    pmedium->tymed = TYMED_HGLOBAL;
    pmedium->hGlobal = hglobal;
    pmedium->pUnkForRelease = nullptr;
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE GetDataHere(FORMATETC*, STGMEDIUM*) override {
    return E_NOTIMPL;
  }

  HRESULT STDMETHODCALLTYPE QueryGetData(FORMATETC* pformatetc) override {
    if (pformatetc == nullptr) {
      return E_INVALIDARG;
    }
    if (pformatetc->cfFormat == CF_HDROP &&
        (pformatetc->tymed & TYMED_HGLOBAL) != 0 &&
        pformatetc->dwAspect == DVASPECT_CONTENT && !paths_.empty()) {
      return S_OK;
    }
    return DV_E_FORMATETC;
  }

  HRESULT STDMETHODCALLTYPE GetCanonicalFormatEtc(FORMATETC*,
                                                  FORMATETC* out) override {
    if (out != nullptr) {
      out->ptd = nullptr;
    }
    return DATA_S_SAMEFORMATETC;
  }

  HRESULT STDMETHODCALLTYPE SetData(FORMATETC*, STGMEDIUM*, BOOL) override {
    return E_NOTIMPL;
  }

  HRESULT STDMETHODCALLTYPE EnumFormatEtc(DWORD dw_direction,
                                          IEnumFORMATETC** ppenum) override {
    if (ppenum == nullptr) {
      return E_POINTER;
    }
    if (dw_direction == DATADIR_GET) {
      *ppenum = new OleFormatEtcEnum();
      return S_OK;
    }
    *ppenum = nullptr;
    return E_NOTIMPL;
  }

  HRESULT STDMETHODCALLTYPE DAdvise(FORMATETC*,
                                    DWORD,
                                    IAdviseSink*,
                                    DWORD*) override {
    return OLE_E_ADVISENOTSUPPORTED;
  }

  HRESULT STDMETHODCALLTYPE DUnadvise(DWORD) override {
    return OLE_E_ADVISENOTSUPPORTED;
  }

  HRESULT STDMETHODCALLTYPE EnumDAdvise(IEnumSTATDATA**) override {
    return OLE_E_ADVISENOTSUPPORTED;
  }

 private:
  std::atomic<LONG> ref_count_{1};
  std::vector<std::wstring> paths_;
};

class OleDropSourceImpl final : public IDropSource {
 public:
  explicit OleDropSourceImpl(std::shared_ptr<std::atomic<bool>> revoked)
      : revoked_(std::move(revoked)) {}

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid,
                                           void** ppv_object) override {
    if (ppv_object == nullptr) {
      return E_POINTER;
    }
    if (riid == IID_IUnknown || riid == IID_IDropSource) {
      *ppv_object = static_cast<IDropSource*>(this);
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

  HRESULT STDMETHODCALLTYPE QueryContinueDrag(BOOL f_escape_pressed,
                                              DWORD grf_key_state) override {
    if (f_escape_pressed != FALSE ||
        (revoked_ && revoked_->load(std::memory_order_acquire))) {
      return DRAGDROP_S_CANCEL;
    }
    if ((grf_key_state & MK_LBUTTON) == 0) {
      return DRAGDROP_S_DROP;
    }
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE GiveFeedback(DWORD) override {
    return DRAGDROP_S_USEDEFAULTCURSORS;
  }

 private:
  std::atomic<LONG> ref_count_{1};
  std::shared_ptr<std::atomic<bool>> revoked_;
};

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

struct WindowsDropTarget::ActiveExternalDrag {
  struct ItemSpec {
    std::string id;
    std::wstring dest_path;
  };

  std::string drag_id;
  std::string box_id;
  std::wstring staging_dir;
  std::vector<ItemSpec> items;
  std::vector<std::wstring> staged_paths;
  size_t next_index = 0;
  std::shared_ptr<std::atomic<bool>> revoked =
      std::make_shared<std::atomic<bool>>(false);
  bool cancel_emitted = false;
  std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
      pending_result;
};

struct WindowsDropTarget::GraceCleanupEntry {
  std::string drag_id;
  std::string box_id;
  std::wstring staging_dir;
  ULONGLONG expire_tick = 0;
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
                                      DWORD grf_key_state,
                                      POINTL pt,
                                      DWORD* pdw_effect) override {
    (void)grf_key_state;
    if (pdw_effect == nullptr) {
      return E_INVALIDARG;
    }
    const DWORD allowed_copy = (*pdw_effect & DROPEFFECT_COPY);
    accepting_ = false;
    if (owner_ != nullptr &&
        owner_->local_drag_active_.load(std::memory_order_acquire)) {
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

  HRESULT STDMETHODCALLTYPE DragOver(DWORD grf_key_state,
                                     POINTL pt,
                                     DWORD* pdw_effect) override {
    (void)grf_key_state;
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
                                 DWORD grf_key_state,
                                 POINTL pt,
                                 DWORD* pdw_effect) override {
    (void)grf_key_state;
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
    : notify_hwnd_(notify_hwnd) {
  if (messenger != nullptr) {
    channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
        messenger, "com.aokazenozomi.tamalock/desktop_drop",
        &flutter::StandardMethodCodec::GetInstance());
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
  alive_ = std::make_shared<std::atomic<bool>>(true);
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
  if (alive_) {
    alive_->store(false, std::memory_order_release);
  }
  CancelAllActiveExternalDrags();
  if (notify_hwnd_ != nullptr) {
    ::KillTimer(notify_hwnd_, kTimerDragCleanup);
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
                                            LPARAM lparam) {
  (void)lparam;
  if (message == WM_TIMER && wparam == kTimerDragCleanup) {
    ProcessGraceCleanupTimer();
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

void WindowsDropTarget::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  if (call.method_name() != "startExternalDrag") {
    result->NotImplemented();
    return;
  }
  const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
  HandleStartExternalDrag(args, std::move(result));
}

void WindowsDropTarget::HandleStartExternalDrag(
    const flutter::EncodableMap* args,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  // Zeroize previewPng bytes immediately since OLE uses default file icons.
  if (args != nullptr) {
    const auto preview_it = args->find(flutter::EncodableValue("previewPng"));
    if (preview_it != args->end()) {
      if (const auto* vec =
              std::get_if<std::vector<uint8_t>>(&preview_it->second)) {
        if (!vec->empty()) {
          ::SecureZeroMemory(const_cast<uint8_t*>(vec->data()), vec->size());
        }
      }
    }
  }

  if (args == nullptr || !channel_ || active_drag_ ||
      local_drag_active_.load(std::memory_order_acquire) ||
      (::GetAsyncKeyState(VK_LBUTTON) & 0x8000) == 0) {
    result->Success(flutter::EncodableValue(false));
    return;
  }

  auto lookup_str = [args](const char* key) -> std::string {
    const auto it = args->find(flutter::EncodableValue(key));
    if (it == args->end()) return std::string();
    const auto* s = std::get_if<std::string>(&it->second);
    return s != nullptr ? *s : std::string();
  };

  const std::string drag_id = lookup_str("dragId");
  const std::string box_id = ToLowerAscii(lookup_str("boxId"));
  const auto items_it = args->find(flutter::EncodableValue("items"));
  if (drag_id.empty() || box_id.empty() || items_it == args->end()) {
    result->Success(flutter::EncodableValue(false));
    return;
  }
  const auto* raw_items = std::get_if<flutter::EncodableList>(&items_it->second);
  if (raw_items == nullptr || raw_items->empty() ||
      raw_items->size() > kMaxOutgoingDragItems) {
    result->Success(flutter::EncodableValue(false));
    return;
  }

  const std::wstring staging_dir =
      WindowsFileDialogs::CreatePrivateDragStagingDir();
  if (staging_dir.empty()) {
    result->Success(flutter::EncodableValue(false));
    return;
  }

  auto drag = std::make_shared<ActiveExternalDrag>();
  drag->drag_id = drag_id;
  drag->box_id = box_id;
  drag->staging_dir = staging_dir;
  drag->pending_result = std::move(result);

  std::set<std::wstring> used_names;
  for (const auto& entry : *raw_items) {
    const auto* map = std::get_if<flutter::EncodableMap>(&entry);
    if (map == nullptr) continue;
    const auto id_it = map->find(flutter::EncodableValue("id"));
    const auto name_it = map->find(flutter::EncodableValue("name"));
    if (id_it == map->end() || name_it == map->end()) continue;
    const auto* id_str = std::get_if<std::string>(&id_it->second);
    const auto* name_str = std::get_if<std::string>(&name_it->second);
    if (id_str == nullptr || id_str->empty() || name_str == nullptr) continue;

    const std::wstring sanitized =
        WindowsFileDialogs::SanitizeExportFileName(Utf16FromUtf8(*name_str));
    const std::wstring unique =
        WindowsFileDialogs::DeduplicateExportFileName(sanitized, &used_names);
    ActiveExternalDrag::ItemSpec spec;
    spec.id = *id_str;
    spec.dest_path = JoinWinPath(staging_dir, unique);
    drag->items.push_back(std::move(spec));
  }

  if (drag->items.empty()) {
    WindowsFileDialogs::CleanupDragTempDir(staging_dir);
    drag->pending_result->Success(flutter::EncodableValue(false));
    return;
  }

  active_drag_ = drag;
  FulfillNextDragItem(drag);
}

void WindowsDropTarget::FulfillNextDragItem(
    std::shared_ptr<ActiveExternalDrag> drag) {
  if (!drag) {
    return;
  }
  if (!alive_ || !alive_->load(std::memory_order_acquire) ||
      drag->revoked->load(std::memory_order_acquire) || !channel_ ||
      (::GetAsyncKeyState(VK_LBUTTON) & 0x8000) == 0) {
    AbortActiveDrag(drag, /*rollback=*/true);
    return;
  }

  if (drag->next_index >= drag->items.size()) {
    RunOleDoDragDrop(drag);
    return;
  }

  const auto& spec = drag->items[drag->next_index];
  flutter::EncodableMap args;
  args[flutter::EncodableValue("dragId")] =
      flutter::EncodableValue(drag->drag_id);
  args[flutter::EncodableValue("itemId")] = flutter::EncodableValue(spec.id);
  args[flutter::EncodableValue("destinationPath")] =
      flutter::EncodableValue(Utf8FromUtf16(spec.dest_path.c_str()));

  const auto alive = alive_;
  auto handler = std::make_unique<
      flutter::MethodResultFunctions<flutter::EncodableValue>>(
      [this, alive, drag](const flutter::EncodableValue* value) {
        if (!alive->load(std::memory_order_acquire) || active_drag_ != drag) {
          return;
        }
        const bool ok =
            (value != nullptr && std::get_if<bool>(value) != nullptr &&
             *std::get_if<bool>(value));
        if (!ok || drag->revoked->load(std::memory_order_acquire) ||
            (::GetAsyncKeyState(VK_LBUTTON) & 0x8000) == 0) {
          AbortActiveDrag(drag, /*rollback=*/true);
          return;
        }
        const std::wstring dest_path = drag->items[drag->next_index].dest_path;
        if (!IsDirectChildNonReparse(drag->staging_dir, dest_path)) {
          AbortActiveDrag(drag, /*rollback=*/true);
          return;
        }
        drag->staged_paths.push_back(dest_path);
        drag->next_index++;
        FulfillNextDragItem(drag);
      },
      [this, alive, drag](const std::string&, const std::string&,
                          const flutter::EncodableValue*) {
        if (!alive->load(std::memory_order_acquire) || active_drag_ != drag) {
          return;
        }
        AbortActiveDrag(drag, /*rollback=*/true);
      },
      [this, alive, drag]() {
        if (!alive->load(std::memory_order_acquire) || active_drag_ != drag) {
          return;
        }
        AbortActiveDrag(drag, /*rollback=*/true);
      });

  channel_->InvokeMethod("fulfillExternalDragItem",
                         std::make_unique<flutter::EncodableValue>(args),
                         std::move(handler));
}

void WindowsDropTarget::AbortActiveDrag(
    std::shared_ptr<ActiveExternalDrag> drag,
    bool rollback) {
  if (!drag) {
    return;
  }
  drag->revoked->store(true, std::memory_order_release);
  if (active_drag_ == drag) {
    active_drag_.reset();
  }
  WindowsFileDialogs::CleanupDragTempDir(drag->staging_dir);
  if (drag->pending_result) {
    auto res = std::move(drag->pending_result);
    res->Success(flutter::EncodableValue(false));
  }
  if (!drag->cancel_emitted) {
    drag->cancel_emitted = true;
    EmitCancelExternalDrag(drag->drag_id, rollback);
  }
}

void WindowsDropTarget::RunOleDoDragDrop(
    std::shared_ptr<ActiveExternalDrag> drag) {
  if (!drag) {
    return;
  }
  for (const auto& path : drag->staged_paths) {
    if (!IsDirectChildNonReparse(drag->staging_dir, path)) {
      AbortActiveDrag(drag, /*rollback=*/true);
      return;
    }
  }
  if (drag->staged_paths.empty() ||
      drag->revoked->load(std::memory_order_acquire) ||
      (::GetAsyncKeyState(VK_LBUTTON) & 0x8000) == 0) {
    AbortActiveDrag(drag, /*rollback=*/true);
    return;
  }

  // Reply true BEFORE entering the modal OLE message loop so Dart never hangs.
  if (drag->pending_result) {
    auto res = std::move(drag->pending_result);
    res->Success(flutter::EncodableValue(true));
  }

  auto* data_obj = new OleFileDataObject(drag->staged_paths);
  auto* drop_source = new OleDropSourceImpl(drag->revoked);
  const auto alive = alive_;

  local_drag_active_.store(true, std::memory_order_release);
  DWORD effect = DROPEFFECT_NONE;
  const HRESULT hr =
      ::DoDragDrop(data_obj, drop_source, DROPEFFECT_COPY, &effect);

  drop_source->Release();
  data_obj->Release();

  // Check |alive| before touching any member of |this| because DoDragDrop runs
  // a modal message loop that may destroy WindowsDropTarget via WM_DESTROY.
  if (!alive->load(std::memory_order_acquire)) {
    WindowsFileDialogs::CleanupDragTempDir(drag->staging_dir);
    return;
  }

  local_drag_active_.store(false, std::memory_order_release);

  if (active_drag_ == drag) {
    active_drag_.reset();
  }

  const bool dropped = (hr == DRAGDROP_S_DROP && effect != DROPEFFECT_NONE &&
                        !drag->revoked->load(std::memory_order_acquire));
  if (!dropped) {
    WindowsFileDialogs::CleanupDragTempDir(drag->staging_dir);
    if (!drag->cancel_emitted) {
      drag->cancel_emitted = true;
      EmitCancelExternalDrag(drag->drag_id, /*rollback=*/true);
    }
    return;
  }

  for (size_t i = 0; i < drag->staged_paths.size() && i < drag->items.size();
       ++i) {
    EmitCommitExternalDrag(drag->drag_id, drag->items[i].id,
                           drag->staged_paths[i]);
  }

  GraceCleanupEntry cleanup;
  cleanup.drag_id = drag->drag_id;
  cleanup.box_id = drag->box_id;
  cleanup.staging_dir = drag->staging_dir;
  cleanup.expire_tick = ::GetTickCount64() + kDragGraceCleanupMs;
  pending_grace_cleanups_.push_back(std::move(cleanup));
  RearmGraceCleanupTimer();
}

void WindowsDropTarget::RearmGraceCleanupTimer() {
  if (notify_hwnd_ == nullptr) {
    return;
  }
  if (pending_grace_cleanups_.empty()) {
    ::KillTimer(notify_hwnd_, kTimerDragCleanup);
    return;
  }
  const ULONGLONG now = ::GetTickCount64();
  ULONGLONG min_remaining = kDragGraceCleanupMs;
  for (const auto& entry : pending_grace_cleanups_) {
    const ULONGLONG remaining =
        (now >= entry.expire_tick) ? 0ULL : (entry.expire_tick - now);
    if (remaining < min_remaining) {
      min_remaining = remaining;
    }
  }
  const UINT clamped = static_cast<UINT>(
      std::max<ULONGLONG>(100ULL, std::min<ULONGLONG>(min_remaining, 60000ULL)));
  ::SetTimer(notify_hwnd_, kTimerDragCleanup, clamped, nullptr);
}

void WindowsDropTarget::ProcessGraceCleanupTimer() {
  const ULONGLONG now = ::GetTickCount64();
  std::vector<GraceCleanupEntry> expired;

  auto it = pending_grace_cleanups_.begin();
  while (it != pending_grace_cleanups_.end()) {
    if (now >= it->expire_tick) {
      expired.push_back(std::move(*it));
      it = pending_grace_cleanups_.erase(it);
    } else {
      ++it;
    }
  }

  RearmGraceCleanupTimer();

  for (const auto& entry : expired) {
    WindowsFileDialogs::CleanupDragTempDir(entry.staging_dir);
    EmitCancelExternalDrag(entry.drag_id, /*rollback=*/false);
  }
}

void WindowsDropTarget::CancelExternalDragsForBox(const std::string& box_id) {
  const std::string lower_box = ToLowerAscii(box_id);
  if (lower_box.empty()) {
    return;
  }
  if (active_drag_ && active_drag_->box_id == lower_box) {
    AbortActiveDrag(active_drag_, /*rollback=*/true);
  }
  auto it = pending_grace_cleanups_.begin();
  bool removed_any = false;
  while (it != pending_grace_cleanups_.end()) {
    if (it->box_id == lower_box) {
      const std::string drag_id = it->drag_id;
      const std::wstring dir = it->staging_dir;
      it = pending_grace_cleanups_.erase(it);
      removed_any = true;
      WindowsFileDialogs::CleanupDragTempDir(dir);
      EmitCancelExternalDrag(drag_id, /*rollback=*/false);
    } else {
      ++it;
    }
  }
  if (removed_any) {
    RearmGraceCleanupTimer();
  }
}

void WindowsDropTarget::CancelAllActiveExternalDrags() {
  if (active_drag_) {
    AbortActiveDrag(active_drag_, /*rollback=*/true);
  }
  auto cleanups = std::move(pending_grace_cleanups_);
  pending_grace_cleanups_.clear();
  RearmGraceCleanupTimer();
  for (const auto& entry : cleanups) {
    WindowsFileDialogs::CleanupDragTempDir(entry.staging_dir);
    EmitCancelExternalDrag(entry.drag_id, /*rollback=*/false);
  }
}

void WindowsDropTarget::EmitCancelExternalDrag(const std::string& drag_id,
                                               bool rollback) {
  if (!channel_ || drag_id.empty()) {
    return;
  }
  flutter::EncodableMap args;
  args[flutter::EncodableValue("dragId")] = flutter::EncodableValue(drag_id);
  if (rollback) {
    args[flutter::EncodableValue("rollback")] = flutter::EncodableValue(true);
  }
  channel_->InvokeMethod("cancelExternalDragSession",
                         std::make_unique<flutter::EncodableValue>(args));
}

void WindowsDropTarget::EmitCommitExternalDrag(
    const std::string& drag_id,
    const std::string& item_id,
    const std::wstring& destination_path) {
  if (!channel_ || drag_id.empty() || item_id.empty()) {
    return;
  }
  flutter::EncodableMap args;
  args[flutter::EncodableValue("dragId")] = flutter::EncodableValue(drag_id);
  args[flutter::EncodableValue("itemId")] = flutter::EncodableValue(item_id);
  args[flutter::EncodableValue("destinationPath")] =
      flutter::EncodableValue(Utf8FromUtf16(destination_path.c_str()));
  channel_->InvokeMethod("commitExternalDragItem",
                         std::make_unique<flutter::EncodableValue>(args));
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
  const HRESULT com_hr = ::CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  const bool com_init = SUCCEEDED(com_hr);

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

    HWND target_notify = nullptr;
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
