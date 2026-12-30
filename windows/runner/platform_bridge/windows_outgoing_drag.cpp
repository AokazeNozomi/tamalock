#include "windows_outgoing_drag.h"

#include <flutter/method_result_functions.h>

#pragma warning(push)
#pragma warning(disable : 4201)
#include <ole2.h>
#include <shlobj.h>
#pragma warning(pop)

#include <algorithm>
#include <cstdint>
#include <cstring>
#include <set>
#include <utility>
#include <variant>

#include "../utils.h"
#include "windows_path_guard.h"

namespace tamalock {
namespace {

constexpr size_t kMaxOutgoingDragItems = 64;
constexpr UINT kDragGraceCleanupMs = 15000U;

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

}  // namespace

FORMATETC MakeHdropFormatEtc() {
  FORMATETC fmt{};
  fmt.cfFormat = CF_HDROP;
  fmt.ptd = nullptr;
  fmt.dwAspect = DVASPECT_CONTENT;
  fmt.lindex = -1;
  fmt.tymed = TYMED_HGLOBAL;
  return fmt;
}

struct WindowsOutgoingDrag::ActiveExternalDrag {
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

struct WindowsOutgoingDrag::GraceCleanupEntry {
  std::string drag_id;
  std::string box_id;
  std::wstring staging_dir;
  ULONGLONG expire_tick = 0;
};

WindowsOutgoingDrag::WindowsOutgoingDrag(HWND notify_hwnd,
                                         UINT_PTR cleanup_timer_id)
    : notify_hwnd_(notify_hwnd), cleanup_timer_id_(cleanup_timer_id) {}

WindowsOutgoingDrag::~WindowsOutgoingDrag() {
  Detach();
}

void WindowsOutgoingDrag::SetChannel(
    flutter::MethodChannel<flutter::EncodableValue>* channel) {
  channel_ = channel;
}

void WindowsOutgoingDrag::ResetAlive() {
  if (alive_) {
    alive_->store(false, std::memory_order_release);
  }
  alive_ = std::make_shared<std::atomic<bool>>(true);
}

void WindowsOutgoingDrag::Detach() {
  if (alive_) {
    alive_->store(false, std::memory_order_release);
  }
  CancelAll();
  if (notify_hwnd_ != nullptr && cleanup_timer_id_ != 0) {
    ::KillTimer(notify_hwnd_, cleanup_timer_id_);
  }
  channel_ = nullptr;
}

bool WindowsOutgoingDrag::IsLocalDragActive() const {
  return local_drag_active_.load(std::memory_order_acquire);
}

void WindowsOutgoingDrag::HandleStartExternalDrag(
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

  if (args == nullptr || channel_ == nullptr || active_drag_ ||
      local_drag_active_.load(std::memory_order_acquire) ||
      (::GetAsyncKeyState(VK_LBUTTON) & 0x8000) == 0) {
    result->Success(flutter::EncodableValue(false));
    return;
  }

  auto lookup_str = [args](const char* key) -> std::string {
    const auto it = args->find(flutter::EncodableValue(key));
    if (it == args->end()) {
      return std::string();
    }
    const auto* s = std::get_if<std::string>(&it->second);
    return s != nullptr ? *s : std::string();
  };

  const std::string drag_id = lookup_str("dragId");
  const std::string box_id =
      WindowsPathGuard::ToLowerAscii(lookup_str("boxId"));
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
      WindowsPathGuard::CreatePrivateDragStagingDir();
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
    if (map == nullptr) {
      continue;
    }
    const auto id_it = map->find(flutter::EncodableValue("id"));
    const auto name_it = map->find(flutter::EncodableValue("name"));
    if (id_it == map->end() || name_it == map->end()) {
      continue;
    }
    const auto* id_str = std::get_if<std::string>(&id_it->second);
    const auto* name_str = std::get_if<std::string>(&name_it->second);
    if (id_str == nullptr || id_str->empty() || name_str == nullptr) {
      continue;
    }

    const std::wstring sanitized =
        WindowsPathGuard::SanitizeExportFileName(Utf16FromUtf8(*name_str));
    const std::wstring unique =
        WindowsPathGuard::DeduplicateExportFileName(sanitized, &used_names);
    ActiveExternalDrag::ItemSpec spec;
    spec.id = *id_str;
    spec.dest_path = WindowsPathGuard::JoinPath(staging_dir, unique);
    drag->items.push_back(std::move(spec));
  }

  if (drag->items.empty()) {
    WindowsPathGuard::CleanupDragTempDir(staging_dir);
    drag->pending_result->Success(flutter::EncodableValue(false));
    return;
  }

  active_drag_ = drag;
  FulfillNextDragItem(drag);
}

void WindowsOutgoingDrag::FulfillNextDragItem(
    std::shared_ptr<ActiveExternalDrag> drag) {
  if (!drag) {
    return;
  }
  if (!alive_ || !alive_->load(std::memory_order_acquire) ||
      drag->revoked->load(std::memory_order_acquire) || channel_ == nullptr ||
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
        if (!WindowsPathGuard::IsDirectChildNonReparse(drag->staging_dir,
                                                       dest_path)) {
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

void WindowsOutgoingDrag::AbortActiveDrag(
    std::shared_ptr<ActiveExternalDrag> drag,
    bool rollback) {
  if (!drag) {
    return;
  }
  drag->revoked->store(true, std::memory_order_release);
  if (active_drag_ == drag) {
    active_drag_.reset();
  }
  WindowsPathGuard::CleanupDragTempDir(drag->staging_dir);
  if (drag->pending_result) {
    auto res = std::move(drag->pending_result);
    res->Success(flutter::EncodableValue(false));
  }
  if (!drag->cancel_emitted) {
    drag->cancel_emitted = true;
    EmitCancelExternalDrag(drag->drag_id, rollback);
  }
}

void WindowsOutgoingDrag::RunOleDoDragDrop(
    std::shared_ptr<ActiveExternalDrag> drag) {
  if (!drag) {
    return;
  }
  for (const auto& path : drag->staged_paths) {
    if (!WindowsPathGuard::IsDirectChildNonReparse(drag->staging_dir, path)) {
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
  // a modal message loop that may destroy WindowsOutgoingDrag via WM_DESTROY.
  if (!alive->load(std::memory_order_acquire)) {
    WindowsPathGuard::CleanupDragTempDir(drag->staging_dir);
    return;
  }

  local_drag_active_.store(false, std::memory_order_release);

  if (active_drag_ == drag) {
    active_drag_.reset();
  }

  const bool dropped = (hr == DRAGDROP_S_DROP && effect != DROPEFFECT_NONE &&
                        !drag->revoked->load(std::memory_order_acquire));
  if (!dropped) {
    WindowsPathGuard::CleanupDragTempDir(drag->staging_dir);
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

void WindowsOutgoingDrag::RearmGraceCleanupTimer() {
  if (notify_hwnd_ == nullptr || cleanup_timer_id_ == 0) {
    return;
  }
  if (pending_grace_cleanups_.empty()) {
    ::KillTimer(notify_hwnd_, cleanup_timer_id_);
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
  ::SetTimer(notify_hwnd_, cleanup_timer_id_, clamped, nullptr);
}

void WindowsOutgoingDrag::ProcessGraceCleanupTimer() {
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
    WindowsPathGuard::CleanupDragTempDir(entry.staging_dir);
    EmitCancelExternalDrag(entry.drag_id, /*rollback=*/false);
  }
}

void WindowsOutgoingDrag::CancelForBox(const std::string& box_id) {
  const std::string lower_box = WindowsPathGuard::ToLowerAscii(box_id);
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
      WindowsPathGuard::CleanupDragTempDir(dir);
      EmitCancelExternalDrag(drag_id, /*rollback=*/false);
    } else {
      ++it;
    }
  }
  if (removed_any) {
    RearmGraceCleanupTimer();
  }
}

void WindowsOutgoingDrag::CancelAll() {
  if (active_drag_) {
    AbortActiveDrag(active_drag_, /*rollback=*/true);
  }
  auto cleanups = std::move(pending_grace_cleanups_);
  pending_grace_cleanups_.clear();
  RearmGraceCleanupTimer();
  for (const auto& entry : cleanups) {
    WindowsPathGuard::CleanupDragTempDir(entry.staging_dir);
    EmitCancelExternalDrag(entry.drag_id, /*rollback=*/false);
  }
}

void WindowsOutgoingDrag::EmitCancelExternalDrag(const std::string& drag_id,
                                                 bool rollback) {
  if (channel_ == nullptr || drag_id.empty()) {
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

void WindowsOutgoingDrag::EmitCommitExternalDrag(
    const std::string& drag_id,
    const std::string& item_id,
    const std::wstring& destination_path) {
  if (channel_ == nullptr || drag_id.empty() || item_id.empty()) {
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

}  // namespace tamalock
