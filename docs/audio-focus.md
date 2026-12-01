# Audio focus

Aura retains the audio session's normal music behavior by default. On Android, an optional setting under Playback → Audio focus requests a pause when another app requests a temporary interruption that would otherwise allow ducking. It is disabled by default and requires a complete Aura restart to apply. The existing player handles interruption end and may resume playback automatically; platform and app behavior can vary. Other platforms display the setting as unavailable.

The preference is stored with the other audio settings and participates in backups that include settings. Legacy data leaves it off. Unit and widget tests cover the default, serialization, session configuration and platform-specific controls. An isolated APK on a OnePlus 8T used two silent WAV tracks and a synthetic `AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK` request during crossfade. With the option enabled, the main player paused, the overlap was cancelled, and playback resumed after focus returned.

On 1 December 2026, an Android 14 OnePlus 8T received an audible Android notification from a separate test APK while both Aura players were active. The [Aura probe](../integration_test/android_audio_focus_probe.dart) recorded the interruption, pause of the main player and cancellation of the incoming player. It resumed the first track at the same position after about 2.2 seconds and started a new overlap. Both test packages were removed and the normal Aura installation was verified. An incoming call on the physical phone still needs testing.

A separate test used the Android Emulator's incoming-call simulation during crossfade. The main player paused and the incoming player stopped on interruption. Playback stayed paused while the simulated call rang and was answered, then resumed at the same position after the call ended. [Android Emulator telephony controls](https://developer.android.com/studio/run/emulator-console#telephony)

## Backend capabilities

- **Android.** The pinned `audio_session` uses Android audio focus and keeps the native request until focus is abandoned. This explains the restart requirement for changing the request's ducking behavior. The main decoder handles transient interruptions through `just_audio`. The secondary decoder relies on Aura cancelling the crossfade when the main player pauses. [Android audio focus](https://developer.android.com/media/optimize/audio-focus)
- **Windows.** The pinned `audio_session` provides interruption events through its Android and iOS implementations. `just_audio_windows_plus` 0.5.6 uses WinRT `MediaPlayer`, but its event channel does not expose `AudioStateMonitor.SoundLevelChanged` to Dart. Windows can attenuate audio according to its Communications settings when another app opens a communications stream. Some calling apps handle their own mixing. Adding a Windows pause policy would require forwarding native events to Aura and validating them with a communications stream and both crossfade decoders. [Windows audio state monitoring](https://learn.microsoft.com/en-us/windows/apps/develop/media-authoring-processing/detect-and-respond-to-audio-state-changes)

## Windows probe

From an x64 Visual Studio Developer PowerShell at the repo root, build and run the probe with two independent players and a silent communications stream in a second process:

```powershell
New-Item -ItemType Directory -Force build/audio-focus-probe | Out-Null
cl.exe /nologo /std:c++20 /EHsc /W4 /Fo:build/audio-focus-probe/ /Fe:build/audio-focus-probe/windows_audio_focus_probe.exe tool/windows_audio_focus_probe.cpp windowsapp.lib
$probe = (Resolve-Path build/audio-focus-probe/windows_audio_focus_probe.exe).Path
$monitor = Start-Process -FilePath $probe -PassThru -WindowStyle Hidden -RedirectStandardOutput build/audio-focus-probe/monitor.log
Start-Sleep -Seconds 3
& $probe --communications
$monitor.WaitForExit()
Get-Content build/audio-focus-probe/monitor.log
```

On 18 November 2026, both monitored players started at `Full`. Neither emitted a level-change event with a silent communications stream, first from a third `MediaPlayer` and then from a WASAPI render client on the default communications endpoint. This confirms that the monitor can be created for both players. The next check needs a confirmed system attenuation event and should observe both players through attenuation and recovery before attempting a pause/resume policy.
