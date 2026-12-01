import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audio_session/audio_session.dart';
import 'package:aura/audio_features.dart';
import 'package:aura/audio_runtime.dart';
import 'package:aura/audio_track.dart';
import 'package:aura/saved_music.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import '../test/support/memory_saved_music_storage.dart';

const _pauseWhenDucked = bool.fromEnvironment(
  'AURA_PAUSE_WHEN_DUCKED',
  defaultValue: true,
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final status = ValueNotifier('Se pregătește redarea de probă…');
  runApp(
    MaterialApp(
      home: Scaffold(
        appBar: AppBar(title: const Text('Aura – probă Audio Focus')),
        body: Center(
          child: ValueListenableBuilder(
            valueListenable: status,
            builder: (_, value, _) => Text(value, textAlign: TextAlign.center),
          ),
        ),
      ),
    ),
  );
  try {
    await _run(status);
  } catch (error, stack) {
    status.value = 'Proba s-a oprit. Verifică jurnalul ADB.';
    debugPrint('AURA_FOCUS_ERROR $error\n$stack');
  }
}

Future<void> _run(ValueNotifier<String> status) async {
  final store = SavedMusicStore(MemorySavedMusicStorage());
  await store.load();
  await store.setAudioFeatures(
    const AudioFeatures(pauseWhenDucked: _pauseWhenDucked, crossfadeSeconds: 5),
  );
  final folder = await (await getTemporaryDirectory()).createTemp(
    'aura-focus-',
  );
  final runtime = AuraAudioRuntime(store);
  Timer? timer;
  StreamSubscription<AudioInterruptionEvent>? focus;
  StreamSubscription<PlayerState>? player;
  final clock = Stopwatch()..start();
  void record(String event) {
    debugPrint(
      'AURA_FOCUS $event t=${clock.elapsedMilliseconds} '
      'playing=${runtime.player.playing} '
      'index=${runtime.player.currentIndex} pos=${runtime.player.position.inMilliseconds} '
      'overlap=${runtime.transitioning} incoming=${runtime.incomingPlaying}',
    );
  }

  try {
    await runtime.initializeService();
    final tracks = <AudioTrack>[];
    final bytes = _silentWave();
    for (final name in ['First', 'Second']) {
      final file = await File('${folder.path}/$name.wav').writeAsBytes(bytes);
      tracks.add(
        AudioTrack(
          id: name,
          title: '$name synthetic track',
          artist: 'Aura Audio Focus',
          album: '',
          uri: file.uri.toString(),
          durationMs: 18000,
        ),
      );
    }
    await runtime.player.setAudioSources(await runtime.sourcesForQueue(tracks));
    await runtime.player.setLoopMode(LoopMode.all);
    final session = await AudioSession.instance;
    focus = session.interruptionEventStream.listen((event) {
      record('event begin=${event.begin} type=${event.type.name}');
    });
    player = runtime.player.playerStateStream.listen((state) {
      record('state processing=${state.processingState.name}');
      status.value = runtime.player.playing
          ? 'Redare de probă activă\nPoate fi declanșată o întrerupere.'
          : 'Redare de probă în pauză';
    });
    await WidgetsBinding.instance.endOfFrame;
    await runtime.play();
    record('ready pauseWhenDucked=$_pauseWhenDucked');
    timer = Timer.periodic(
      const Duration(milliseconds: 300),
      (_) => record('sample'),
    );
    await Future<void>.delayed(const Duration(minutes: 3));
  } finally {
    timer?.cancel();
    await focus?.cancel();
    await player?.cancel();
    await runtime.dispose();
    store.dispose();
    for (final name in ['First', 'Second']) {
      final file = File('${folder.path}/$name.wav');
      if (await file.exists()) await file.delete();
    }
    await folder.delete();
    await SystemNavigator.pop();
  }
}

Uint8List _silentWave() {
  const rate = 8000, samples = rate * 18;
  final bytes = Uint8List(44 + samples * 2);
  final data = ByteData.sublistView(bytes);
  bytes.setAll(0, 'RIFF'.codeUnits);
  data.setUint32(4, bytes.length - 8, Endian.little);
  bytes.setAll(8, 'WAVEfmt '.codeUnits);
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 1, Endian.little);
  data.setUint32(24, rate, Endian.little);
  data.setUint32(28, rate * 2, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  bytes.setAll(36, 'data'.codeUnits);
  data.setUint32(40, samples * 2, Endian.little);
  return bytes;
}
