#include "windows_audio_focus.h"

#include <audiopolicy.h>
#include <flutter/event_channel.h>
#include <flutter/event_stream_handler_functions.h>
#include <flutter/standard_method_codec.h>
#include <mmdeviceapi.h>
#include <wrl.h>

#include <algorithm>
#include <mutex>
#include <string>
#include <unordered_set>

namespace {
using Microsoft::WRL::ClassicCom;
using Microsoft::WRL::ComPtr;
using Microsoft::WRL::Make;
using Microsoft::WRL::RuntimeClass;
using Microsoft::WRL::RuntimeClassFlags;
using Value = flutter::EncodableValue;
using Sink = flutter::EventSink<Value>;
using StreamError = flutter::StreamHandlerError<Value>;
constexpr UINT kCommunicationChanged = WM_APP + 20;
constexpr UINT kCommunicationEndpointChanged = WM_APP + 21;

class DuckListener
    : public RuntimeClass<RuntimeClassFlags<ClassicCom>,
                          IAudioVolumeDuckNotification, Microsoft::WRL::FtmBase> {
 public:
  DuckListener(HWND window, WPARAM generation)
      : window_(window), generation_(generation) {}

  IFACEMETHODIMP OnVolumeDuckNotification(LPCWSTR session, UINT32 count) override {
    std::lock_guard lock(mutex_);
    const bool was_active = active_count_ != 0;
    if (session) sessions_.insert(session);
    active_count_ = std::max<size_t>(count, sessions_.size());
    if (was_active != (active_count_ != 0)) {
      PostMessage(window_, kCommunicationChanged, generation_, active_count_ != 0);
    }
    return S_OK;
  }

  IFACEMETHODIMP OnVolumeUnduckNotification(LPCWSTR session) override {
    std::lock_guard lock(mutex_);
    const bool had_unknown_sessions = active_count_ > sessions_.size();
    const bool removed = session && sessions_.erase(session) != 0;
    if ((removed || had_unknown_sessions) && --active_count_ == 0) {
      PostMessage(window_, kCommunicationChanged, generation_, false);
    }
    return S_OK;
  }

 private:
  const HWND window_;
  const WPARAM generation_;
  std::mutex mutex_;
  std::unordered_set<std::wstring> sessions_;
  size_t active_count_ = 0;
};

class EndpointListener
    : public RuntimeClass<RuntimeClassFlags<ClassicCom>, IMMNotificationClient,
                          Microsoft::WRL::FtmBase> {
 public:
  EndpointListener(HWND window, WPARAM generation)
      : window_(window), generation_(generation) {}

  IFACEMETHODIMP OnDefaultDeviceChanged(EDataFlow flow, ERole role,
                                       LPCWSTR) override {
    if (flow == eRender && role == eCommunications) {
      PostMessage(window_, kCommunicationEndpointChanged, generation_, 0);
    }
    return S_OK;
  }

  IFACEMETHODIMP OnDeviceStateChanged(LPCWSTR, DWORD) override { return S_OK; }
  IFACEMETHODIMP OnDeviceAdded(LPCWSTR) override { return S_OK; }
  IFACEMETHODIMP OnDeviceRemoved(LPCWSTR) override { return S_OK; }
  IFACEMETHODIMP OnPropertyValueChanged(LPCWSTR, const PROPERTYKEY) override {
    return S_OK;
  }

 private:
  const HWND window_;
  const WPARAM generation_;
};
}  // namespace

class WindowsAudioFocus::State {
 public:
  State(HWND window, flutter::BinaryMessenger* messenger)
      : window_(window),
        channel_(messenger, "com.example.symphonium_clone/windows_audio_focus",
                 &flutter::StandardMethodCodec::GetInstance()) {
    channel_.SetStreamHandler(
        std::make_unique<flutter::StreamHandlerFunctions<Value>>(
            [this](const Value*, std::unique_ptr<Sink>&& sink) {
              return Start(std::move(sink));
            },
            [this](const Value*) -> std::unique_ptr<StreamError> {
              Stop();
              return nullptr;
            }));
  }

  ~State() {
    Stop();
    channel_.SetStreamHandler(nullptr);
  }

  std::unique_ptr<StreamError> Start(std::unique_ptr<Sink> sink) {
    Stop();
    sink_ = std::move(sink);
    const auto created = CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr,
                                          CLSCTX_ALL, IID_PPV_ARGS(&devices_));
    if (SUCCEEDED(created)) {
      endpoint_ = Make<EndpointListener>(window_, listener_generation_);
      if (endpoint_ && FAILED(devices_->RegisterEndpointNotificationCallback(endpoint_.Get()))) {
        endpoint_.Reset();
      }
      if (Bind()) return nullptr;
      if (endpoint_) return nullptr;  // A default device can appear later.
    }
    Stop();
    return std::make_unique<StreamError>("audio_focus_unavailable",
                                         "Core Audio monitor unavailable",
                                         nullptr);
  }

  bool HandleMessage(UINT message, WPARAM generation, LPARAM active) {
    if (message == kCommunicationChanged) {
      if (sink_ && generation == duck_generation_) {
        sink_->Success(Value(active != 0));
      }
      return true;
    }
    if (message == kCommunicationEndpointChanged) {
      if (sink_ && generation == listener_generation_) {
        sink_->Success();  // Invalidate pending resume on an endpoint change.
        Bind();
      }
      return true;
    }
    return false;
  }

 private:
  bool Bind() {
    Unbind();
    ComPtr<IMMDevice> device;
    if (FAILED(devices_->GetDefaultAudioEndpoint(eRender, eCommunications, &device)) ||
        FAILED(device->Activate(__uuidof(IAudioSessionManager2), CLSCTX_ALL,
                                nullptr, reinterpret_cast<void**>(manager_.GetAddressOf())))) {
      return false;
    }
    duck_ = Make<DuckListener>(window_, duck_generation_);
    if (!duck_ || FAILED(manager_->RegisterDuckNotification(nullptr, duck_.Get()))) {
      duck_.Reset();
      manager_.Reset();
      return false;
    }
    return true;
  }

  void Unbind() {
    ++duck_generation_;
    if (duck_) manager_->UnregisterDuckNotification(duck_.Get());
    duck_.Reset();
    manager_.Reset();
  }

  void Stop() {
    ++listener_generation_;
    Unbind();
    if (endpoint_) devices_->UnregisterEndpointNotificationCallback(endpoint_.Get());
    endpoint_.Reset();
    devices_.Reset();
    sink_.reset();
  }

  const HWND window_;
  flutter::EventChannel<Value> channel_;
  std::unique_ptr<Sink> sink_;
  ComPtr<IMMDeviceEnumerator> devices_;
  ComPtr<IAudioSessionManager2> manager_;
  ComPtr<EndpointListener> endpoint_;
  ComPtr<DuckListener> duck_;
  WPARAM listener_generation_ = 0;
  WPARAM duck_generation_ = 0;
};

WindowsAudioFocus::WindowsAudioFocus(HWND window, flutter::BinaryMessenger* messenger)
    : state_(std::make_unique<State>(window, messenger)) {}

WindowsAudioFocus::~WindowsAudioFocus() = default;

bool WindowsAudioFocus::HandleMessage(UINT message, WPARAM wparam, LPARAM lparam) {
  return state_->HandleMessage(message, wparam, lparam);
}
