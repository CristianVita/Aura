# Audio focus

**Playback → Audio focus → Pause for short interruptions** is available on Android and Windows. It is off by default. Restart Aura after changing it. On Android, it requests a pause for a temporary audio focus interruption that would otherwise allow ducking. On Windows, it pauses playback when Core Audio reports a communications session.

The preference is stored with the other audio settings and participates in backups that include settings. Legacy data leaves it off. Unit and widget tests cover the default, serialization, session configuration and platform-specific controls. An isolated APK on a OnePlus 8T used two silent WAV tracks and a synthetic `AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK` request during crossfade. With the option enabled, the main player paused, the overlap was cancelled, and playback resumed after focus returned.

On 1 December 2026, an Android 14 OnePlus 8T received an audible Android notification from a separate test APK while both Aura players were active. The [Aura probe](../integration_test/android_audio_focus_probe.dart) recorded the interruption, pause of the main player and cancellation of the incoming player. It resumed the first track at the same position after about 2.2 seconds and started a new overlap. Both test packages were removed and the normal Aura installation was verified.

A separate test used the Android Emulator's incoming-call simulation during crossfade. The main player paused and the incoming player stopped on interruption. Playback stayed paused while the simulated call rang and was answered, then resumed at the same position after the call ended. [Android Emulator telephony controls](https://developer.android.com/studio/run/emulator-console#telephony)

On 3 December 2026, the OnePlus 8T received and answered a real incoming call. The isolated APK reported the same track paused at 6,111 ms for at least 10 seconds. At call end, the audio session reported a pause interruption ending and playback resumed automatically at about 6.1 seconds. The next crossfade started normally. The captured samples establish the pause during the call and the recovery. The isolated APK was removed and the installed Aura 1.1.1 was verified.

## Backend capabilities

- **Android.** The pinned `audio_session` uses Android audio focus and keeps the native request until focus is abandoned. This explains the restart requirement for changing the request's ducking behavior. The main decoder handles transient interruptions through `just_audio`. The secondary decoder relies on Aura cancelling the crossfade when the main player pauses. [Android audio focus](https://developer.android.com/media/optimize/audio-focus)
- **Windows.** The runner subscribes to Core Audio notifications on the default communications output. Aura pauses the main player, cancels the in-progress crossfade and waits until all observed communications sessions have ended. It resumes automatically if it paused an active track and the user has not issued a playback command that cancels resumption. A change of Windows communications output also cancels pending resumption. Calling apps that handle their own audio mixing can run without emitting these system notifications. [Core Audio ducking notifications](https://learn.microsoft.com/en-us/windows/win32/coreaudio/getting-ducking-events-from-a-communication-device)

## Windows probe

From an x64 Visual Studio Developer PowerShell at the repo root, build and run the probe with two independent players and a silent communications stream in a second process:

```powershell
New-Item -ItemType Directory -Force build/audio-focus-probe | Out-Null
cl.exe /nologo /std:c++20 /EHsc /W4 /Fo:build/audio-focus-probe/ /Fe:build/audio-focus-probe/windows_audio_focus_probe.exe tool/windows_audio_focus_probe.cpp windowsapp.lib ole32.lib
$probe = (Resolve-Path build/audio-focus-probe/windows_audio_focus_probe.exe).Path
$monitor = Start-Process -FilePath $probe -PassThru -WindowStyle Hidden -RedirectStandardOutput build/audio-focus-probe/monitor.log
Start-Sleep -Seconds 3
& $probe --communications
$monitor.WaitForExit()
Get-Content build/audio-focus-probe/monitor.log
```

On 18 November 2026, both monitored players started at `Full` and neither emitted a level-change event during a silent WinRT or WASAPI communications stream.

On 3 December 2026, the probe also subscribed to Core Audio notifications on the default render endpoints. Both a quiet WinRT tone (`--communications-tone`) and a silent WASAPI communications stream triggered start and end notifications while both players still reported `Full`. In `--pause-on-communications` mode, the silent WASAPI stream paused both players within about 40 ms of the start notification and resumed them within about 50 ms of the end notification.

The [Windows integration test](../integration_test/windows_audio_focus_manual.dart) uses Aura's real runner and player with in-memory settings. It verifies interruption during crossfade, the held position while two synthetic sessions overlap, resumption after both sessions and cancellation of automatic resumption by a manual pause. Run it with the native probe compiled above and set `$silentWav` to the absolute path of a 20-second silent PCM WAV.

```powershell
flutter test integration_test/windows_audio_focus_manual.dart -d windows `
  --dart-define="AURA_WINDOWS_FOCUS_PROBE=$probe" `
  --dart-define="AURA_WINDOWS_FOCUS_WAV=$silentWav"
```
