import 'package:aura/audio_features.dart';
import 'package:aura/audio_runtime.dart';
import 'package:aura/audio_track.dart';
import 'package:aura/l10n/app_localizations.dart';
import 'package:aura/lyrics_screen.dart';
import 'package:aura/replay_gain.dart';
import 'package:aura/saved_music.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../test/support/memory_saved_music_storage.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const uri = String.fromEnvironment('AURA_SYNTHETIC_MEDIA_URI');
  if (!uri.startsWith('content://media/external/audio/media/')) {
    throw StateError('A synthetic MediaStore track is required');
  }
  final saved = SavedMusicStore(MemorySavedMusicStorage());
  await saved.load();
  final runtime = AuraAudioRuntime(saved);
  final supported = AppLocalizations.supportedLocales;
  final delegates = AppLocalizations.localizationsDelegates;
  Widget app(Widget home) => MaterialApp(
    locale: const Locale('ro'),
    supportedLocales: supported,
    localizationsDelegates: delegates,
    home: home,
  );
  runApp(app(const Scaffold(body: Center(child: Text('Aura test')))));
  try {
    const channel = MethodChannel('com.example.symphonium_clone/audio_library');
    if (await channel.invokeMethod<bool>('requestSyntheticReadPermission') !=
        true) {
      throw StateError('The test app needs audio permission');
    }
    await runtime.initializeService();
    final player = runtime.player;
    await saved.setPlaybackPreferences(volume: .8);
    await runtime.changeFeatures(
      const AudioFeatures(replayGainMode: ReplayGainMode.track),
    );
    const track = AudioTrack(
      id: 'synthetic',
      uri: uri,
      title: 'Aura synthetic track',
      artist: '',
      album: '',
      durationMs: 1000,
    );
    await player.setAudioSources(await runtime.sourcesForQueue([track]));
    final volume = await player.volumeStream
        .firstWhere((value) => (value - .40095).abs() < .001)
        .timeout(const Duration(seconds: 10));
    await runtime.changeFeatures(
      const AudioFeatures(replayGainMode: ReplayGainMode.album),
    );
    final albumVolume = await player.volumeStream
        .firstWhere((value) => (value - .28385).abs() < .001)
        .timeout(const Duration(seconds: 5));
    debugPrint('AURA_PLAYER_PROBE replaygain track=$volume album=$albumVolume');
    await player.seek(const Duration(milliseconds: 700));
    runApp(app(LyricsScreen(player: player)));
  } catch (error, stack) {
    debugPrint('AURA_PLAYER_PROBE ERROR $error\n$stack');
    runApp(app(const Scaffold(body: Center(child: Text('Aura test failed')))));
  }
}
