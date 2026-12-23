#include "windows_smtc_bridge.h"

#pragma warning(push)
#pragma warning(disable : 4201 4265 4458 4996)
#include <asyncinfo.h>
#include <objbase.h>
#include <objidl.h>
#include <roapi.h>
#include <systemmediatransportcontrolsinterop.h>
#include <windows.foundation.h>
#include <windows.media.h>
#include <windows.storage.streams.h>
#include <winstring.h>
#pragma warning(pop)

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cwchar>
#include <mutex>
#include <utility>

#include "../utils.h"

namespace tamalock {

struct SmtcSharedQueueState {
  static constexpr size_t kMaxQueuedCommands = 128;

  std::atomic<bool> alive{true};
  std::mutex queue_mutex;
  HWND hwnd = nullptr;
  std::vector<SmtcRemoteCommand> pending_commands;

  void Enqueue(SmtcRemoteCommand cmd) {
    HWND target_hwnd = nullptr;
    {
      std::lock_guard<std::mutex> lock(queue_mutex);
      if (!alive.load(std::memory_order_acquire) || hwnd == nullptr) {
        return;
      }
      if (pending_commands.size() >= kMaxQueuedCommands) {
        pending_commands.erase(pending_commands.begin());
      }
      pending_commands.push_back(std::move(cmd));
      target_hwnd = hwnd;
    }
    ::PostMessageW(target_hwnd, WindowsSmtcBridge::kMsgRemoteCommand, 0, 0);
  }
};

namespace {

constexpr boolean kWinRtTrue = 1;
constexpr boolean kWinRtFalse = 0;
constexpr double kMaxTimelineSeconds = 365.0 * 24.0 * 3600.0;

template <typename T>
class ComPtr {
 public:
  ComPtr() = default;
  ~ComPtr() { Reset(); }

  ComPtr(const ComPtr&) = delete;
  ComPtr& operator=(const ComPtr&) = delete;

  void Reset() {
    if (ptr_ != nullptr) {
      ptr_->Release();
      ptr_ = nullptr;
    }
  }

  T* Get() const { return ptr_; }
  T** Put() {
    Reset();
    return &ptr_;
  }
  T* operator->() const { return ptr_; }
  explicit operator bool() const { return ptr_ != nullptr; }

 private:
  T* ptr_ = nullptr;
};

class ScopedEventHandle {
 public:
  explicit ScopedEventHandle(HANDLE handle) : handle_(handle) {}
  ~ScopedEventHandle() {
    if (handle_ != nullptr) {
      ::CloseHandle(handle_);
      handle_ = nullptr;
    }
  }

  ScopedEventHandle(const ScopedEventHandle&) = delete;
  ScopedEventHandle& operator=(const ScopedEventHandle&) = delete;

  HANDLE get() const { return handle_; }

 private:
  HANDLE handle_ = nullptr;
};

using ButtonPressedHandlerInterface =
    ABI::Windows::Foundation::ITypedEventHandler<
        ABI::Windows::Media::SystemMediaTransportControls*,
        ABI::Windows::Media::SystemMediaTransportControlsButtonPressedEventArgs*>;

using PositionChangeHandlerInterface =
    ABI::Windows::Foundation::ITypedEventHandler<
        ABI::Windows::Media::SystemMediaTransportControls*,
        ABI::Windows::Media::PlaybackPositionChangeRequestedEventArgs*>;

class SmtcButtonPressedHandler final : public ButtonPressedHandlerInterface,
                                       public IAgileObject {
 public:
  explicit SmtcButtonPressedHandler(
      std::shared_ptr<SmtcSharedQueueState> queue_state)
      : queue_state_(std::move(queue_state)) {}

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid,
                                           void** ppv_object) override {
    if (ppv_object == nullptr) {
      return E_POINTER;
    }
    if (riid == IID_IUnknown ||
        riid == __uuidof(ButtonPressedHandlerInterface)) {
      *ppv_object = static_cast<ButtonPressedHandlerInterface*>(this);
      AddRef();
      return S_OK;
    }
    if (riid == __uuidof(IAgileObject)) {
      *ppv_object = static_cast<IAgileObject*>(this);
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

  HRESULT STDMETHODCALLTYPE Invoke(
      ABI::Windows::Media::ISystemMediaTransportControls* sender,
      ABI::Windows::Media::ISystemMediaTransportControlsButtonPressedEventArgs*
          args) override {
    (void)sender;
    if (!queue_state_ ||
        !queue_state_->alive.load(std::memory_order_acquire) ||
        args == nullptr) {
      return S_OK;
    }

    ABI::Windows::Media::SystemMediaTransportControlsButton button =
        ABI::Windows::Media::SystemMediaTransportControlsButton_Play;
    if (FAILED(args->get_Button(&button))) {
      return S_OK;
    }

    SmtcRemoteCommand cmd;
    switch (button) {
      case ABI::Windows::Media::SystemMediaTransportControlsButton_Play:
        cmd.command = "play";
        break;
      case ABI::Windows::Media::SystemMediaTransportControlsButton_Pause:
      case ABI::Windows::Media::SystemMediaTransportControlsButton_Stop:
        cmd.command = "pause";
        break;
      case ABI::Windows::Media::SystemMediaTransportControlsButton_Next:
      case ABI::Windows::Media::SystemMediaTransportControlsButton_FastForward:
        cmd.command = "skipForward";
        break;
      case ABI::Windows::Media::SystemMediaTransportControlsButton_Previous:
      case ABI::Windows::Media::SystemMediaTransportControlsButton_Rewind:
        cmd.command = "skipBackward";
        break;
      default:
        return S_OK;
    }

    queue_state_->Enqueue(std::move(cmd));
    return S_OK;
  }

 private:
  std::atomic<LONG> ref_count_{1};
  std::shared_ptr<SmtcSharedQueueState> queue_state_;
};

class SmtcPositionChangeHandler final : public PositionChangeHandlerInterface,
                                        public IAgileObject {
 public:
  explicit SmtcPositionChangeHandler(
      std::shared_ptr<SmtcSharedQueueState> queue_state)
      : queue_state_(std::move(queue_state)) {}

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid,
                                           void** ppv_object) override {
    if (ppv_object == nullptr) {
      return E_POINTER;
    }
    if (riid == IID_IUnknown ||
        riid == __uuidof(PositionChangeHandlerInterface)) {
      *ppv_object = static_cast<PositionChangeHandlerInterface*>(this);
      AddRef();
      return S_OK;
    }
    if (riid == __uuidof(IAgileObject)) {
      *ppv_object = static_cast<IAgileObject*>(this);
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

  HRESULT STDMETHODCALLTYPE Invoke(
      ABI::Windows::Media::ISystemMediaTransportControls* sender,
      ABI::Windows::Media::IPlaybackPositionChangeRequestedEventArgs* args)
      override {
    (void)sender;
    if (!queue_state_ ||
        !queue_state_->alive.load(std::memory_order_acquire) ||
        args == nullptr) {
      return S_OK;
    }

    ABI::Windows::Foundation::TimeSpan requested{};
    if (FAILED(args->get_RequestedPlaybackPosition(&requested))) {
      return S_OK;
    }

    const double seconds =
        requested.Duration > 0
            ? static_cast<double>(requested.Duration) / 10000000.0
            : 0.0;
    if (!std::isfinite(seconds)) {
      return S_OK;
    }

    SmtcRemoteCommand cmd;
    cmd.command = "seek";
    cmd.position_seconds = seconds;
    queue_state_->Enqueue(std::move(cmd));
    return S_OK;
  }

 private:
  std::atomic<LONG> ref_count_{1};
  std::shared_ptr<SmtcSharedQueueState> queue_state_;
};

class StoreCompletedHandler final
    : public ABI::Windows::Foundation::IAsyncOperationCompletedHandler<UINT32>,
      public IAgileObject {
 public:
  explicit StoreCompletedHandler(std::shared_ptr<ScopedEventHandle> done_event)
      : done_event_(std::move(done_event)) {}

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid,
                                           void** ppv_object) override {
    if (ppv_object == nullptr) {
      return E_POINTER;
    }
    if (riid == IID_IUnknown ||
        riid == __uuidof(ABI::Windows::Foundation::
                             IAsyncOperationCompletedHandler<UINT32>)) {
      *ppv_object = static_cast<
          ABI::Windows::Foundation::IAsyncOperationCompletedHandler<UINT32>*>(
          this);
      AddRef();
      return S_OK;
    }
    if (riid == __uuidof(IAgileObject)) {
      *ppv_object = static_cast<IAgileObject*>(this);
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

  HRESULT STDMETHODCALLTYPE Invoke(
      ABI::Windows::Foundation::IAsyncOperation<UINT32>* async_info,
      ABI::Windows::Foundation::AsyncStatus async_status) override {
    (void)async_info;
    status_.store(async_status, std::memory_order_release);
    if (done_event_ && done_event_->get() != nullptr) {
      ::SetEvent(done_event_->get());
    }
    return S_OK;
  }

  ABI::Windows::Foundation::AsyncStatus status() const {
    return status_.load(std::memory_order_acquire);
  }

 private:
  std::atomic<LONG> ref_count_{1};
  std::shared_ptr<ScopedEventHandle> done_event_;
  std::atomic<ABI::Windows::Foundation::AsyncStatus> status_{
      ABI::Windows::Foundation::AsyncStatus::Started};
};

INT64 SecondsToHns(double seconds) {
  if (!std::isfinite(seconds) || seconds <= 0.0) {
    return 0;
  }
  const double clamped =
      seconds > kMaxTimelineSeconds ? kMaxTimelineSeconds : seconds;
  return static_cast<INT64>(clamped * 10000000.0);
}

bool CreateArtworkStreamRef(
    const std::vector<uint8_t>& artwork_bytes,
    ComPtr<ABI::Windows::Storage::Streams::IRandomAccessStreamReference>*
        out_ref) {
  if (artwork_bytes.empty() || artwork_bytes.size() > (8U * 1024U * 1024U) ||
      out_ref == nullptr) {
    return false;
  }

  constexpr wchar_t kStreamClass[] =
      L"Windows.Storage.Streams.InMemoryRandomAccessStream";
  HSTRING_HEADER stream_hdr{};
  HSTRING stream_hstr = nullptr;
  if (FAILED(::WindowsCreateStringReference(
          kStreamClass, static_cast<UINT32>(wcslen(kStreamClass)), &stream_hdr,
          &stream_hstr))) {
    return false;
  }

  ComPtr<IInspectable> stream_insp;
  if (FAILED(::RoActivateInstance(stream_hstr, stream_insp.Put())) ||
      !stream_insp) {
    return false;
  }

  ComPtr<ABI::Windows::Storage::Streams::IRandomAccessStream> ras;
  ComPtr<ABI::Windows::Storage::Streams::IOutputStream> out_stream;
  if (FAILED(stream_insp->QueryInterface(IID_PPV_ARGS(ras.Put()))) ||
      FAILED(stream_insp->QueryInterface(IID_PPV_ARGS(out_stream.Put())))) {
    return false;
  }

  constexpr wchar_t kWriterClass[] = L"Windows.Storage.Streams.DataWriter";
  HSTRING_HEADER writer_hdr{};
  HSTRING writer_hstr = nullptr;
  if (FAILED(::WindowsCreateStringReference(
          kWriterClass, static_cast<UINT32>(wcslen(kWriterClass)), &writer_hdr,
          &writer_hstr))) {
    return false;
  }

  ComPtr<ABI::Windows::Storage::Streams::IDataWriterFactory> writer_factory;
  if (FAILED(::RoGetActivationFactory(
          writer_hstr,
          __uuidof(ABI::Windows::Storage::Streams::IDataWriterFactory),
          reinterpret_cast<void**>(writer_factory.Put())))) {
    return false;
  }

  ComPtr<ABI::Windows::Storage::Streams::IDataWriter> writer;
  if (FAILED(writer_factory->CreateDataWriter(out_stream.Get(), writer.Put())) ||
      !writer) {
    return false;
  }

  if (FAILED(writer->WriteBytes(static_cast<UINT32>(artwork_bytes.size()),
                                const_cast<BYTE*>(artwork_bytes.data())))) {
    return false;
  }

  ComPtr<ABI::Windows::Foundation::IAsyncOperation<UINT32>> store_op;
  if (FAILED(writer->StoreAsync(store_op.Put())) || !store_op) {
    return false;
  }

  // Event-driven wait for in-memory stream store completion (no Sleep busy-wait).
  HANDLE raw_event = ::CreateEventW(nullptr, TRUE, FALSE, nullptr);
  if (raw_event == nullptr) {
    return false;
  }
  auto done_event = std::make_shared<ScopedEventHandle>(raw_event);
  auto* store_handler = new StoreCompletedHandler(done_event);

  bool store_ok = false;
  if (SUCCEEDED(store_op->put_Completed(store_handler)) &&
      ::WaitForSingleObject(done_event->get(), 1000) == WAIT_OBJECT_0 &&
      store_handler->status() ==
          ABI::Windows::Foundation::AsyncStatus::Completed) {
    UINT32 bytes_stored = 0;
    if (SUCCEEDED(store_op->GetResults(&bytes_stored)) &&
        bytes_stored == static_cast<UINT32>(artwork_bytes.size())) {
      store_ok = true;
    }
  } else {
    ComPtr<ABI::Windows::Foundation::IAsyncInfo> async_info;
    if (SUCCEEDED(store_op->QueryInterface(IID_PPV_ARGS(async_info.Put()))) &&
        async_info) {
      async_info->Cancel();
    }
  }
  store_handler->Release();
  if (!store_ok) {
    return false;
  }

  ComPtr<ABI::Windows::Storage::Streams::IOutputStream> detached;
  writer->DetachStream(detached.Put());
  ras->Seek(0);

  constexpr wchar_t kRefClass[] =
      L"Windows.Storage.Streams.RandomAccessStreamReference";
  HSTRING_HEADER ref_hdr{};
  HSTRING ref_hstr = nullptr;
  if (FAILED(::WindowsCreateStringReference(
          kRefClass, static_cast<UINT32>(wcslen(kRefClass)), &ref_hdr,
          &ref_hstr))) {
    return false;
  }

  ComPtr<ABI::Windows::Storage::Streams::IRandomAccessStreamReferenceStatics>
      ref_statics;
  if (FAILED(::RoGetActivationFactory(
          ref_hstr,
          __uuidof(ABI::Windows::Storage::Streams::
                       IRandomAccessStreamReferenceStatics),
          reinterpret_cast<void**>(ref_statics.Put())))) {
    return false;
  }

  return SUCCEEDED(ref_statics->CreateFromStream(ras.Get(), out_ref->Put())) &&
         static_cast<bool>(*out_ref);
}

}  // namespace

struct WindowsSmtcBridge::Impl {
  ComPtr<ABI::Windows::Media::ISystemMediaTransportControls> smtc;
  ComPtr<ABI::Windows::Media::ISystemMediaTransportControls2> smtc2;
  EventRegistrationToken button_token{};
  bool has_button_token = false;
  EventRegistrationToken position_token{};
  bool has_position_token = false;
};

WindowsSmtcBridge::WindowsSmtcBridge() = default;

WindowsSmtcBridge::~WindowsSmtcBridge() {
  Detach();
}

void WindowsSmtcBridge::Attach(HWND hwnd, RemoteCommandCallback callback) {
  Detach();
  callback_ = std::move(callback);
  if (hwnd == nullptr) {
    return;
  }

  queue_state_ = std::make_shared<SmtcSharedQueueState>();
  queue_state_->hwnd = hwnd;
  impl_ = std::make_unique<Impl>();

  // WinRT (RO_INIT_SINGLETHREADED) is initialized for the lifetime of the UI
  // thread in wWinMain so SMTC teardown during WM_DESTROY never uninitializes
  // WinRT while FlutterDesktopViewControllerDestroy is still running.
  constexpr wchar_t kSmtcClass[] =
      L"Windows.Media.SystemMediaTransportControls";
  HSTRING_HEADER class_hdr{};
  HSTRING class_hstr = nullptr;
  if (FAILED(::WindowsCreateStringReference(
          kSmtcClass, static_cast<UINT32>(wcslen(kSmtcClass)), &class_hdr,
          &class_hstr))) {
    return;
  }

  ComPtr<ISystemMediaTransportControlsInterop> interop;
  if (FAILED(::RoGetActivationFactory(
          class_hstr, __uuidof(ISystemMediaTransportControlsInterop),
          reinterpret_cast<void**>(interop.Put())))) {
    return;
  }

  if (FAILED(interop->GetForWindow(
          hwnd, __uuidof(ABI::Windows::Media::ISystemMediaTransportControls),
          reinterpret_cast<void**>(impl_->smtc.Put()))) ||
      !impl_->smtc) {
    return;
  }

  impl_->smtc->QueryInterface(IID_PPV_ARGS(impl_->smtc2.Put()));

  auto* btn_handler = new SmtcButtonPressedHandler(queue_state_);
  if (SUCCEEDED(
          impl_->smtc->add_ButtonPressed(btn_handler, &impl_->button_token))) {
    impl_->has_button_token = true;
  }
  btn_handler->Release();

  if (impl_->smtc2) {
    auto* pos_handler = new SmtcPositionChangeHandler(queue_state_);
    if (SUCCEEDED(impl_->smtc2->add_PlaybackPositionChangeRequested(
            pos_handler, &impl_->position_token))) {
      impl_->has_position_token = true;
    }
    pos_handler->Release();
  }
}

void WindowsSmtcBridge::Detach() {
  if (queue_state_) {
    std::lock_guard<std::mutex> lock(queue_state_->queue_mutex);
    queue_state_->alive.store(false, std::memory_order_release);
    queue_state_->hwnd = nullptr;
    queue_state_->pending_commands.clear();
  }
  if (impl_) {
    if (impl_->smtc) {
      if (impl_->has_button_token) {
        impl_->smtc->remove_ButtonPressed(impl_->button_token);
        impl_->has_button_token = false;
      }
      impl_->smtc->put_IsEnabled(kWinRtFalse);
    }
    if (impl_->smtc2 && impl_->has_position_token) {
      impl_->smtc2->remove_PlaybackPositionChangeRequested(
          impl_->position_token);
      impl_->has_position_token = false;
    }
    impl_->smtc2.Reset();
    impl_->smtc.Reset();
    impl_.reset();
  }
  queue_state_.reset();
  callback_ = nullptr;
}

void WindowsSmtcBridge::UpdateNowPlaying(const NowPlayingInfo& info) {
  if (!impl_ || !impl_->smtc) {
    return;
  }

  impl_->smtc->put_IsEnabled(kWinRtTrue);
  impl_->smtc->put_IsPlayEnabled(kWinRtTrue);
  impl_->smtc->put_IsPauseEnabled(kWinRtTrue);
  impl_->smtc->put_IsStopEnabled(kWinRtTrue);
  impl_->smtc->put_IsNextEnabled(kWinRtTrue);
  impl_->smtc->put_IsPreviousEnabled(kWinRtTrue);
  impl_->smtc->put_PlaybackStatus(
      info.is_playing ? ABI::Windows::Media::MediaPlaybackStatus_Playing
                      : ABI::Windows::Media::MediaPlaybackStatus_Paused);

  if (impl_->smtc2 && std::isfinite(info.playback_rate) &&
      info.playback_rate > 0.0) {
    const double clamped_rate = std::clamp(info.playback_rate, 0.1, 8.0);
    impl_->smtc2->put_PlaybackRate(clamped_rate);
  }

  ComPtr<ABI::Windows::Media::ISystemMediaTransportControlsDisplayUpdater>
      updater;
  if (SUCCEEDED(impl_->smtc->get_DisplayUpdater(updater.Put())) && updater) {
    updater->put_Type(ABI::Windows::Media::MediaPlaybackType_Music);

    ComPtr<ABI::Windows::Media::IMusicDisplayProperties> music;
    if (SUCCEEDED(updater->get_MusicProperties(music.Put())) && music) {
      const std::wstring wtitle = Utf16FromUtf8(info.title);
      HSTRING_HEADER title_hdr{};
      HSTRING title_hstr = nullptr;
      if (SUCCEEDED(::WindowsCreateStringReference(
              wtitle.c_str(), static_cast<UINT32>(wtitle.size()), &title_hdr,
              &title_hstr))) {
        music->put_Title(title_hstr);
      }

      const std::wstring wartist = Utf16FromUtf8(info.artist);
      HSTRING_HEADER artist_hdr{};
      HSTRING artist_hstr = nullptr;
      if (SUCCEEDED(::WindowsCreateStringReference(
              wartist.c_str(), static_cast<UINT32>(wartist.size()), &artist_hdr,
              &artist_hstr))) {
        music->put_Artist(artist_hstr);
      }
    }

    if (!info.artwork_bytes.empty()) {
      ComPtr<ABI::Windows::Storage::Streams::IRandomAccessStreamReference>
          thumb_ref;
      if (CreateArtworkStreamRef(info.artwork_bytes, &thumb_ref)) {
        updater->put_Thumbnail(thumb_ref.Get());
      } else {
        updater->put_Thumbnail(nullptr);
      }
    } else {
      updater->put_Thumbnail(nullptr);
    }

    updater->Update();
  }

  if (impl_->smtc2 && std::isfinite(info.duration_seconds) &&
      info.duration_seconds > 0.0) {
    const double clamped_duration =
        std::min(info.duration_seconds, kMaxTimelineSeconds);
    double clamped_position = 0.0;
    if (std::isfinite(info.position_seconds) && info.position_seconds > 0.0) {
      clamped_position = std::min(info.position_seconds, clamped_duration);
    }

    constexpr wchar_t kTimelineClass[] =
        L"Windows.Media.SystemMediaTransportControlsTimelineProperties";
    HSTRING_HEADER tl_hdr{};
    HSTRING tl_hstr = nullptr;
    if (SUCCEEDED(::WindowsCreateStringReference(
            kTimelineClass, static_cast<UINT32>(wcslen(kTimelineClass)),
            &tl_hdr, &tl_hstr))) {
      ComPtr<IInspectable> tl_insp;
      ComPtr<ABI::Windows::Media::ISystemMediaTransportControlsTimelineProperties>
          tl;
      if (SUCCEEDED(::RoActivateInstance(tl_hstr, tl_insp.Put())) && tl_insp &&
          SUCCEEDED(tl_insp->QueryInterface(IID_PPV_ARGS(tl.Put()))) && tl) {
        const ABI::Windows::Foundation::TimeSpan start_ts{0};
        const ABI::Windows::Foundation::TimeSpan end_ts{
            SecondsToHns(clamped_duration)};
        const ABI::Windows::Foundation::TimeSpan pos_ts{
            SecondsToHns(clamped_position)};
        tl->put_StartTime(start_ts);
        tl->put_MinSeekTime(start_ts);
        tl->put_EndTime(end_ts);
        tl->put_MaxSeekTime(end_ts);
        tl->put_Position(pos_ts);
        impl_->smtc2->UpdateTimelineProperties(tl.Get());
      }
    }
  }
}

void WindowsSmtcBridge::ClearNowPlaying() {
  if (!impl_ || !impl_->smtc) {
    return;
  }

  impl_->smtc->put_PlaybackStatus(
      ABI::Windows::Media::MediaPlaybackStatus_Closed);
  ComPtr<ABI::Windows::Media::ISystemMediaTransportControlsDisplayUpdater>
      updater;
  if (SUCCEEDED(impl_->smtc->get_DisplayUpdater(updater.Put())) && updater) {
    updater->ClearAll();
    updater->put_Thumbnail(nullptr);
    updater->Update();
  }
  impl_->smtc->put_IsEnabled(kWinRtFalse);
}

bool WindowsSmtcBridge::HandleWindowMessage(UINT message,
                                            WPARAM wparam,
                                            LPARAM lparam) {
  (void)wparam;
  (void)lparam;
  if (message != kMsgRemoteCommand || !queue_state_) {
    return false;
  }
  std::vector<SmtcRemoteCommand> batch;
  {
    std::lock_guard<std::mutex> lock(queue_state_->queue_mutex);
    batch.swap(queue_state_->pending_commands);
  }
  if (callback_) {
    for (const auto& cmd : batch) {
      callback_(cmd);
    }
  }
  return true;
}

}  // namespace tamalock
