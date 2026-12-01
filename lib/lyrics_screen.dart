import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show Bidi;
import 'package:just_audio/just_audio.dart';

import 'app_strings.dart';
import 'audio_track.dart';
import 'lyrics_lookup.dart';
import 'track_lyrics.dart';

class LyricsScreen extends StatelessWidget {
  const LyricsScreen({super.key, required this.player});

  final AudioPlayer player;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.appStrings.lyricsTitle)),
    body: SafeArea(
      child: StreamBuilder<SequenceState>(
        stream: player.sequenceStateStream,
        initialData: player.sequenceState,
        builder: (context, snapshot) {
          final track = audioTrackOf(snapshot.data?.currentSource);
          if (track == null) {
            return Center(child: Text(context.appStrings.uiTheQueueIsEmpty));
          }
          return _TrackLyricsPanel(
            key: ValueKey(track.uri),
            track: track,
            player: player,
          );
        },
      ),
    ),
  );
}

enum _LyricsMessage { noMatch, failure, rateLimited }

class _TrackLyricsPanel extends StatefulWidget {
  const _TrackLyricsPanel({
    super.key,
    required this.track,
    required this.player,
  });

  final AudioTrack track;
  final AudioPlayer player;

  @override
  State<_TrackLyricsPanel> createState() => _TrackLyricsPanelState();
}

class _TrackLyricsPanelState extends State<_TrackLyricsPanel> {
  static const _store = TrackLyricsStore();
  TrackLyrics? _shown;
  _LyricsMessage? _message;
  bool _busy = false;
  bool _preview = false;

  @override
  void initState() {
    super.initState();
    unawaited(
      _run(() async {
        _show(await _store.load(widget.track.uri));
      }),
    );
  }

  void _show(TrackLyrics? document, {bool preview = false}) {
    if (!mounted) return;
    setState(() {
      _shown = document;
      _preview = preview;
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
    } on LyricsRateLimit {
      if (mounted) setState(() => _message = _LyricsMessage.rateLimited);
    } catch (_) {
      if (mounted) setState(() => _message = _LyricsMessage.failure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() => _run(() async {
    // Android's MIME type filter can hide .lrc files.
    final isAndroid = defaultTargetPlatform == TargetPlatform.android;
    final files = await FilePicker.pickFiles(
      type: isAndroid ? FileType.any : FileType.custom,
      allowedExtensions: isAndroid ? null : const ['lrc', 'txt'],
      dialogTitle: context.appStrings.lyricsImport,
    );
    if (!mounted || files.isEmpty) return;
    final file = files.single;
    final name = file.name.toLowerCase();
    if (!name.endsWith('.lrc') && !name.endsWith('.txt')) {
      throw const FormatException('Unsupported lyrics file');
    }
    final length = await file.length();
    if (length != null && length > TrackLyrics.maxBytes) {
      throw const FormatException('Lyrics file too large');
    }
    final document = TrackLyrics.parse(
      await readLyricsText(file.readAsByteStream()),
    );
    if (!mounted) return;
    await _store.save(widget.track.uri, document);
    _show(document);
  });

  Future<void> _search() => _run(() async {
    final result = await lyricsLookup.search(widget.track);
    if (!mounted) return;
    if (result == null) {
      setState(() => _message = _LyricsMessage.noMatch);
    } else {
      _show(result, preview: true);
    }
  });

  Future<void> _remove() async {
    final strings = context.appStrings;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.lyricsRemove),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(strings.uiCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(strings.uiDelete),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await _run(() async {
      await _store.remove(widget.track.uri);
      _show(null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.appStrings;
    final document = _shown;
    final canSearch = LyricsLookup.canSearch(widget.track);
    final message = switch (_message) {
      _LyricsMessage.noMatch => s.lyricsNoMatch,
      _LyricsMessage.failure => s.lyricsError,
      _LyricsMessage.rateLimited => s.lyricsRateLimited,
      null => null,
    };
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          widget.track.displayTitle,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        Text(widget.track.displayArtist),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            OutlinedButton.icon(
              onPressed: _busy ? null : _import,
              icon: const Icon(Icons.file_open_outlined),
              label: Text(s.lyricsImport),
            ),
            if (canSearch)
              OutlinedButton.icon(
                onPressed: _busy ? null : _search,
                icon: const Icon(Icons.search),
                label: Text(s.lyricsOnline),
              ),
            if (_preview && document != null)
              FilledButton.icon(
                onPressed: _busy
                    ? null
                    : () => _run(() async {
                        await _store.save(widget.track.uri, document);
                        _show(document);
                      }),
                icon: const Icon(Icons.save_outlined),
                label: Text(s.uiSave),
              )
            else if (document != null)
              TextButton(
                onPressed: _busy ? null : _remove,
                child: Text(s.lyricsRemove),
              ),
            if (_preview)
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _run(() async {
                        _show(await _store.load(widget.track.uri));
                      }),
                child: Text(s.uiCancel),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(canSearch ? s.lyricsOnlineNotice : s.lyricsNeedsMetadata),
        const SizedBox(height: 16),
        if (_busy) const LinearProgressIndicator(),
        if (message != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(message),
          ),
        if (document == null && !_busy && message == null) Text(s.lyricsEmpty),
        if (document != null) ...[
          if (_preview) const Text('LRCLIB'),
          if (document.cues.isNotEmpty)
            StreamBuilder<Duration>(
              stream: widget.player.positionStream,
              initialData: widget.player.position,
              builder: (context, snapshot) {
                final line = document.lineAt(snapshot.data ?? Duration.zero);
                if (line.isEmpty) return const SizedBox.shrink();
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      line,
                      textDirection: Bidi.detectRtlDirectionality(line)
                          ? TextDirection.rtl
                          : TextDirection.ltr,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                );
              },
            ),
          const SizedBox(height: 12),
          Directionality(
            textDirection: Bidi.detectRtlDirectionality(document.text)
                ? TextDirection.rtl
                : TextDirection.ltr,
            child: SelectableText(document.text),
          ),
        ],
      ],
    );
  }
}
