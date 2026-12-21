import 'package:just_audio/just_audio.dart';

import 'audio_track.dart';
import 'saved_music.dart';

String _fold(String value) => value
    .toLowerCase()
    .replaceAll(RegExp('[ăâáàäãå]'), 'a')
    .replaceAll(RegExp('[îíìï]'), 'i')
    .replaceAll(RegExp('[șş]'), 's')
    .replaceAll(RegExp('[țţ]'), 't')
    .replaceAll(RegExp('[éèêë]'), 'e')
    .replaceAll(RegExp('[óòôöõ]'), 'o')
    .replaceAll(RegExp('[úùûü]'), 'u')
    .replaceAll(RegExp('[\u0300-\u036f]'), '');

/// Keep duplicate entries separate and use the exact order shown in the sheet.
class QueueSearch {
  SavedMusicData? _saved;
  var _labels = Expando<String>();

  List<int> find(
    List<IndexedAudioSource> sources,
    SavedMusicData saved,
    String query,
  ) {
    final text = _fold(query.trim());
    if (text.isEmpty) return const [];
    if (!identical(_saved, saved)) {
      _saved = saved;
      _labels = Expando<String>();
    }
    final words = text.split(RegExp(r'\s+'));
    final rows = <int>[];
    for (var i = 0; i < sources.length; i++) {
      final source = sources[i];
      final label = _labels[source] ??= _label(source, saved);
      if (words.every(label.contains)) rows.add(i);
    }
    return rows;
  }

  String _label(IndexedAudioSource source, SavedMusicData saved) {
    final raw = audioTrackOf(source);
    if (raw == null) return '';
    final track = saved.displayTrack(raw);
    return _fold('${track.displayTitle} ${track.artist}');
  }
}
