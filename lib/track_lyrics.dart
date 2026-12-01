import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class TrackLyrics {
  TrackLyrics._(this.source, this.text, this.cues);

  static const maxBytes = 128 * 1024;
  static final _timestamp = RegExp(
    r'\[(\d{1,3}):([0-5]\d)(?:[.:](\d{1,3}))?\]',
  );
  static final _wordTimestamp = RegExp(r'<\d{1,3}:[0-5]\d(?:[.:]\d{1,3})?>');
  static final _offsetTag = RegExp(
    r'^\s*\[offset:([+-]?\d+)\]',
    multiLine: true,
  );

  final String source;
  final String text;
  final List<({Duration time, String line})> cues;

  factory TrackLyrics.parse(String source) {
    final raw = source.replaceFirst('\ufeff', '').trim();
    if (raw.isEmpty ||
        utf8.encode(raw).length > maxBytes ||
        raw.contains(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f]'))) {
      throw const FormatException('Invalid lyrics text');
    }
    final offset = (int.tryParse(_offsetTag.firstMatch(raw)?[1] ?? '') ?? 0)
        .clamp(-3600000, 3600000);
    final lines = <({Duration time, String line})>[];
    for (final value in const LineSplitter().convert(raw)) {
      final line = value.trimLeft();
      final times = <Duration>[];
      var cursor = 0;
      while (true) {
        final time = _timestamp.matchAsPrefix(line, cursor);
        if (time == null) break;
        cursor = time.end;
        final millis = int.parse((time[3] ?? '').padRight(3, '0'));
        final duration = Duration(
          minutes: int.parse(time[1]!),
          seconds: int.parse(time[2]!),
          milliseconds: millis - offset,
        );
        times.add(duration.isNegative ? Duration.zero : duration);
      }
      if (times.isEmpty) continue;
      final lyric = line
          .substring(cursor)
          .replaceAll(_wordTimestamp, '')
          .trim();
      for (final time in times) {
        lines.add((time: time, line: lyric));
      }
    }
    if (lines.isEmpty) return TrackLyrics._(raw, raw, const []);
    if (lines.every((cue) => cue.line.isEmpty)) {
      throw const FormatException('Empty synchronized lyrics');
    }
    final indexed = lines.indexed.toList()
      ..sort((a, b) {
        final time = a.$2.time.compareTo(b.$2.time);
        return time != 0 ? time : a.$1.compareTo(b.$1);
      });
    final cues = List<({Duration time, String line})>.unmodifiable(
      indexed.map((entry) => entry.$2),
    );
    return TrackLyrics._(raw, cues.map((cue) => cue.line).join('\n'), cues);
  }

  String lineAt(Duration position) {
    var start = 0, end = cues.length;
    while (start < end) {
      final middle = (start + end) ~/ 2;
      if (cues[middle].time <= position) {
        start = middle + 1;
      } else {
        end = middle;
      }
    }
    return start == 0 ? '' : cues[start - 1].line;
  }
}

Future<String> readLyricsText(
  Stream<List<int>> stream, {
  int limit = TrackLyrics.maxBytes,
}) async {
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in stream) {
    if (bytes.length + chunk.length > limit) {
      throw const FormatException('Lyrics data too large');
    }
    bytes.add(chunk);
  }
  return utf8.decode(bytes.takeBytes());
}

class TrackLyricsStore {
  const TrackLyricsStore();

  Future<File> _file(String uri) async {
    final root = await getApplicationSupportDirectory();
    final key = sha256.convert(utf8.encode(uri));
    return File(p.join(root.path, 'track_lyrics_v1', '$key.txt'));
  }

  Future<TrackLyrics?> load(String uri) async {
    final file = await _file(uri);
    if (!await file.exists()) return null;
    return TrackLyrics.parse(await readLyricsText(file.openRead()));
  }

  Future<void> save(String uri, TrackLyrics lyrics) async {
    final file = await _file(uri);
    await file.parent.create(recursive: true);
    final temporary = File(
      '${file.path}.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    try {
      await temporary.writeAsString(lyrics.source, flush: true);
      await temporary.rename(file.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }

  Future<void> remove(String uri) async {
    final file = await _file(uri);
    if (await file.exists()) await file.delete();
  }
}
