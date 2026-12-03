#include <audiopolicy.h>
#include <mmdeviceapi.h>

#include <array>
#include <atomic>
#include <chrono>
#include <cmath>
#include <iostream>
#include <memory>
#include <string_view>
#include <syncstream>
#include <thread>
#include <vector>

#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Media.Audio.h>
#include <winrt/Windows.Media.Core.h>
#include <winrt/Windows.Media.Playback.h>
#include <winrt/Windows.Storage.Streams.h>

using namespace std::chrono_literals;
using winrt::Windows::Media::SoundLevel;
using namespace winrt::Windows::Media::Playback;
using namespace winrt::Windows::Storage::Streams;

const auto started = std::chrono::steady_clock::now();

void Report(std::string_view player, std::string_view message) {
  const auto elapsed = std::chrono::steady_clock::now() - started;
  std::osyncstream(std::cout)
      << std::chrono::duration_cast<std::chrono::milliseconds>(elapsed).count()
      << " ms " << player << ": " << message << std::endl;
}

std::string_view LevelName(SoundLevel level) {
  switch (level) {
    case SoundLevel::Full: return "Full";
    case SoundLevel::Low: return "Low";
    case SoundLevel::Muted: return "Muted";
  }
  return "Unknown";
}

struct DuckNotifications
    : winrt::implements<DuckNotifications, IAudioVolumeDuckNotification> {
  std::atomic<bool> communications_active{false};

  HRESULT __stdcall OnVolumeDuckNotification(PCWSTR, UINT32) noexcept override {
    communications_active.store(true);
    Report("Core Audio", "communications started");
    return S_OK;
  }

  HRESULT __stdcall OnVolumeUnduckNotification(PCWSTR) noexcept override {
    communications_active.store(false);
    Report("Core Audio", "communications ended");
    return S_OK;
  }
};

class DuckMonitor {
 public:
  void Start() {
    winrt::com_ptr<IMMDeviceEnumerator> devices;
    winrt::check_hresult(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr,
                                         CLSCTX_ALL, IID_PPV_ARGS(devices.put())));
    std::wstring previous;
    managers_.reserve(2);
    for (const auto role : {eMultimedia, eCommunications}) {
      winrt::com_ptr<IMMDevice> endpoint;
      winrt::check_hresult(devices->GetDefaultAudioEndpoint(eRender, role, endpoint.put()));
      LPWSTR id = nullptr;
      winrt::check_hresult(endpoint->GetId(&id));
      const std::unique_ptr<wchar_t, decltype(&CoTaskMemFree)> endpoint_id(id, CoTaskMemFree);
      if (previous == endpoint_id.get()) continue;
      previous = endpoint_id.get();
      winrt::com_ptr<IAudioSessionManager2> manager;
      winrt::check_hresult(endpoint->Activate(__uuidof(IAudioSessionManager2),
                                              CLSCTX_ALL, nullptr, manager.put_void()));
      winrt::check_hresult(manager->RegisterDuckNotification(nullptr, notifications_.get()));
      managers_.push_back(std::move(manager));
    }
    Report("Core Audio", "monitoring default render endpoints");
  }

  bool CommunicationsActive() const {
    return notifications_->communications_active.load();
  }

  ~DuckMonitor() {
    for (const auto& manager : managers_) {
      manager->UnregisterDuckNotification(notifications_.get());
    }
  }

 private:
  winrt::com_ptr<DuckNotifications> notifications_ = winrt::make_self<DuckNotifications>();
  std::vector<winrt::com_ptr<IAudioSessionManager2>> managers_;
};

// A one-second, 16 kHz, 16-bit mono PCM WAV. Only the optional test tone
// contains nonzero samples.
winrt::Windows::Media::Core::MediaSource TestSource(bool tone) {
  constexpr std::array<uint8_t, 44> header{
      'R', 'I', 'F', 'F', 0x24, 0x7d, 0, 0, 'W', 'A', 'V', 'E',
      'f', 'm', 't', ' ', 16, 0, 0, 0, 1, 0, 1, 0,
      0x80, 0x3e, 0, 0, 0x00, 0x7d, 0, 0, 2, 0, 16, 0,
      'd', 'a', 't', 'a', 0x00, 0x7d, 0, 0,
  };
  InMemoryRandomAccessStream stream;
  DataWriter writer(stream);
  writer.WriteBytes(header);
  std::vector<uint8_t> samples(32000);
  if (tone) {
    for (size_t i = 0; i < samples.size() / 2; ++i) {
      const auto sample = static_cast<uint16_t>(static_cast<int16_t>(
          160 * std::sin(6.28318530718 * 440 * i / 16000)));
      samples[2 * i] = sample & 0xff;
      samples[2 * i + 1] = sample >> 8;
    }
  }
  writer.WriteBytes(samples);
  writer.StoreAsync().get();
  writer.DetachStream();
  stream.Seek(0);
  return winrt::Windows::Media::Core::MediaSource::CreateFromStream(
      stream, L"audio/wav");
}

bool VerifyPlaybackState(const std::array<MediaPlayer, 2>& players,
                         MediaPlaybackState expected) {
  const auto deadline = std::chrono::steady_clock::now() + 2s;
  while (std::chrono::steady_clock::now() < deadline) {
    if (players[0].PlaybackSession().PlaybackState() == expected &&
        players[1].PlaybackSession().PlaybackState() == expected) {
      return true;
    }
    std::this_thread::sleep_for(20ms);
  }
  return false;
}

int MonitorPlayers(bool communications, bool tone, bool pause_for_communications) {
  DuckMonitor duck_monitor;
  if (!communications) {
    duck_monitor.Start();
  }
  const std::array<const char*, 2> names{
      communications ? "communications" : "primary", "crossfade"};
  std::array<MediaPlayer, 2> players{nullptr, nullptr};
  std::array<winrt::Windows::Media::Audio::AudioStateMonitor::
                 SoundLevelChanged_revoker, 2> subscriptions;
  const size_t count = communications ? 1 : players.size();
  for (size_t i = 0; i < count; ++i) {
    auto& player = players[i];
    player = MediaPlayer();
    player.CommandManager().IsEnabled(false);
    if (communications) {
      player.AudioCategory(MediaPlayerAudioCategory::Communications);
    }
    const auto monitor = player.AudioStateMonitor();
    subscriptions[i] = monitor.SoundLevelChanged(
        winrt::auto_revoke, [name = names[i]](auto const& sender, auto const&) {
          Report(name, LevelName(sender.SoundLevel()));
        });
    player.IsLoopingEnabled(true);
    player.Source(TestSource(tone));
    player.Play();
  }

  const auto deadline = std::chrono::steady_clock::now() + 5s;
  for (size_t i = 0; i < count; ++i) {
    const auto session = players[i].PlaybackSession();
    while (session.PlaybackState() != MediaPlaybackState::Playing) {
      if (std::chrono::steady_clock::now() >= deadline) {
        Report(names[i], "did not start playback");
        return 2;
      }
      std::this_thread::sleep_for(50ms);
    }
    Report(names[i], "playing");
    Report(names[i], LevelName(players[i].AudioStateMonitor().SoundLevel()));
  }

  if (pause_for_communications) {
    // This diagnostic expects one synthetic communications session at a time.
    bool paused = false;
    bool resumed = false;
    const auto test_deadline = std::chrono::steady_clock::now() + 12s;
    while (std::chrono::steady_clock::now() < test_deadline && !resumed) {
      if (!paused && duck_monitor.CommunicationsActive()) {
        for (const auto& player : players) player.Pause();
        if (!VerifyPlaybackState(players, MediaPlaybackState::Paused)) return 3;
        Report("probe", "both players paused on communications start");
        paused = true;
      } else if (paused && !duck_monitor.CommunicationsActive()) {
        for (const auto& player : players) player.Play();
        if (!VerifyPlaybackState(players, MediaPlaybackState::Playing)) return 3;
        Report("probe", "both players resumed on communications end");
        resumed = true;
      }
      std::this_thread::sleep_for(20ms);
    }
    if (!resumed) {
      Report("probe", "communications cycle not observed");
      return 3;
    }
  } else {
    std::this_thread::sleep_for(communications ? 4s : 12s);
  }
  for (size_t i = 0; i < count; ++i) {
    players[i].Pause();
    Report(names[i], "paused");
  }
  return 0;
}

int main(int argc, char** argv) {
  const std::string_view option = argc == 2 ? argv[1] : "";
  const bool tone = option == "--communications-tone";
  const bool communications = option == "--communications" || tone;
  const bool pause_for_communications = option == "--pause-on-communications";
  if (argc != 1 && !communications && !pause_for_communications) {
    std::cerr << "Usage: windows_audio_focus_probe "
                 "[--communications|--communications-tone|--pause-on-communications]\n";
    return 1;
  }
  winrt::init_apartment();
  try {
    return MonitorPlayers(communications, tone, pause_for_communications);
  } catch (const winrt::hresult_error& error) {
    std::cerr << winrt::to_string(error.message()) << '\n';
    return 2;
  }
}
