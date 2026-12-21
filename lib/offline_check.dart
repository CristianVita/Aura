import 'package:flutter/material.dart';

import 'app_strings.dart';
import 'audio_track.dart';
import 'offline_storage.dart';
import 'offline_check_report.dart';

/// Share revision matching between the preview and the actual check.
Iterable<({Map<String, Object?> row, String revision, bool? known})> _entries(
  List<Map<String, Object?>> rows,
  Map<String, bool>? previous,
) sync* {
  for (final row in rows) {
    final revision = offlineFileRevision(row);
    yield (row: row, revision: revision, known: previous?[revision]);
  }
}

class QuickCheckPreview {
  QuickCheckPreview(List<Map<String, Object?>> rows, Map<String, bool> previous)
    : _sizes = {
        for (final entry in _entries(rows, previous))
          if (entry.known == null)
            entry.row['uri'] as String:
                (entry.row['fileBytes'] ?? entry.row['length']) as int?,
      };

  final Map<String, int?> _sizes;

  ({int count, int? bytes}) excluding(Set<String> pendingRemoval) {
    var count = 0;
    int? bytes = 0;
    for (final entry in _sizes.entries) {
      if (pendingRemoval.contains(entry.key)) continue;
      count++;
      final size = entry.value;
      bytes = bytes == null || size == null || size < 0 ? null : bytes + size;
    }
    return (count: count, bytes: bytes);
  }
}

/// Snapshot the download index, independently of the visible search results.
Future<({List<AudioTrack> missing, OfflineCheckReport report})?>
checkOfflineDownloads({
  required OfflineStorage store,
  OfflineCheckReport? baseline,
  required bool Function(String) pendingRemoval,
  required bool Function() cancelled,
  required void Function(int done, int total, AudioTrack? track) progress,
}) async {
  final index = await store.checkIndex();
  if (cancelled()) return null;
  final rows = index
      .where((row) => !pendingRemoval(row['uri'] as String))
      .toList();
  final previous = baseline?.revisions;
  if (baseline != null && previous == null) {
    throw StateError('Full check required');
  }
  final revisions = <String, bool>{};
  final missing = <AudioTrack>[];
  final pending = <(String, AudioTrack)>[];
  for (final (:row, :revision, :known) in _entries(rows, previous)) {
    if (known == null) {
      pending.add((revision, AudioTrack.fromMap(row)));
    } else {
      revisions[revision] = known;
      if (!known) missing.add(AudioTrack.fromMap(row));
    }
  }
  final knownMissing = missing.length;
  for (final (index, (revision, track)) in pending.indexed) {
    if (cancelled()) return null;
    progress(index, pending.length, track);
    final local = await store.localUri(track.uri);
    if (cancelled()) return null;
    final valid = local != null && local.isScheme('file');
    revisions[revision] = valid;
    if (!valid) missing.add(track);
  }
  progress(pending.length, pending.length, null);
  final now = DateTime.now();
  return (
    missing: missing,
    report: OfflineCheckReport(
      completed: baseline?.completed ?? now,
      total: baseline?.total ?? rows.length,
      unavailable: baseline?.unavailable ?? missing.length,
      signature: offlineIndexSignature(rows),
      revisions: revisions,
      quick: baseline == null
          ? null
          : (
              completed: now,
              checked: pending.length,
              unavailable: missing.length - knownMissing,
            ),
    ),
  );
}

class OfflineCheckDialog extends StatefulWidget {
  const OfflineCheckDialog({
    super.key,
    required this.store,
    this.baseline,
    required this.pendingRemoval,
    required this.displayTrack,
  });
  final OfflineStorage store;
  final OfflineCheckReport? baseline;
  final bool Function(String) pendingRemoval;
  final AudioTrack Function(AudioTrack) displayTrack;

  @override
  State<OfflineCheckDialog> createState() => _OfflineCheckDialogState();
}

class _OfflineCheckDialogState extends State<OfflineCheckDialog> {
  int _done = 0, _total = 0;
  bool _finished = false, _failed = false;
  String? _title;

  @override
  void initState() {
    super.initState();
    _check();
  }

  bool get _cancelled => !mounted || ModalRoute.of(context)?.isCurrent != true;

  Future<void> _check() async {
    try {
      final result = await checkOfflineDownloads(
        store: widget.store,
        baseline: widget.baseline,
        pendingRemoval: widget.pendingRemoval,
        cancelled: () => _cancelled,
        progress: (done, total, track) => setState(() {
          _done = done;
          _total = total;
          _title = track == null
              ? null
              : widget.displayTrack(track).displayTitle;
        }),
      );
      if (!mounted || result == null || _cancelled) return;
      try {
        await widget.store.saveCheck(result.report);
      } catch (_) {
        if (mounted && !_cancelled) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(context.appStrings.uiCouldNotSaveTheChangeTryAgain),
            ),
          );
        }
      }
      if (!mounted || _cancelled) return;
      if (result.missing.isNotEmpty) {
        Navigator.pop(
          context,
          result.missing.map(widget.displayTrack).toList(),
        );
      } else {
        setState(() => _finished = true);
      }
    } catch (_) {
      if (!_cancelled) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.appStrings;
    return AlertDialog(
      title: Text(
        widget.baseline == null ? s.offlineCheckAll : s.offlineQuickCheck,
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_failed)
              Text(s.uiCouldNotReadTheFolderCheckThat)
            else if (_finished)
              Text(
                _total == 0
                    ? (widget.baseline == null
                          ? s.offlineEmpty
                          : s.offlineNoChanges)
                    : '${s.offlineCheckOk} · ${s.groupTracks(_total)}',
              )
            else ...[
              LinearProgressIndicator(
                value: _total == 0 ? null : _done / _total,
              ),
              if (_title != null) ...[
                const SizedBox(height: 12),
                Text('$_done / $_total'),
                Text(_title!, maxLines: 2, overflow: TextOverflow.ellipsis),
              ],
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () =>
              Navigator.pop(context, _finished ? <AudioTrack>[] : null),
          child: Text(_finished || _failed ? s.uiClose : s.uiCancel228),
        ),
      ],
    );
  }
}
