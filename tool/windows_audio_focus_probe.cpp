#include <array>
#include <chrono>
#include <iostream>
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

// A one-second, 16 kHz, 16-bit mono PCM WAV with silent samples.
winrt::Windows::Media::Core::MediaSource SilentSource() {
  constexpr std::array<uint8_t, 44> header{
      'R', 'I', 'F', 'F', 0x24, 0x7d, 0, 0, 'W', 'A', 'V', 'E',
      'f', 'm', 't', ' ', 16, 0, 0, 0, 1, 0, 1, 0,
      0x80, 0x3e, 0, 0, 0x00, 0x7d, 0, 0, 2, 0, 16, 0,
      'd', 'a', 't', 'a', 0x00, 0x7d, 0, 0,
  };
  InMemoryRandomAccessStream stream;
  DataWriter writer(stream);
  writer.WriteBytes(header);
  writer.WriteBytes(std::vector<uint8_t>(32000));
  writer.StoreAsync().get();
  writer.DetachStream();
  stream.Seek(0);
  return winrt::Windows::Media::Core::MediaSource::CreateFromStream(
      stream, L"audio/wav");
}

int MonitorPlayers(bool communications) {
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
    player.Source(SilentSource());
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

  std::this_thread::sleep_for(communications ? 4s : 12s);
  for (size_t i = 0; i < count; ++i) {
    players[i].Pause();
    Report(names[i], "paused");
  }
  return 0;
}

int main(int argc, char** argv) {
  const bool communications =
      argc == 2 && std::string_view(argv[1]) == "--communications";
  if (argc != 1 && !communications) {
    std::cerr << "Usage: windows_audio_focus_probe [--communications]\n";
    return 1;
  }
  winrt::init_apartment();
  try {
    return MonitorPlayers(communications);
  } catch (const winrt::hresult_error& error) {
    std::cerr << winrt::to_string(error.message()) << '\n';
    return 2;
  }
}
