import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_strings.dart';
import 'audio_track.dart';
import 'saved_music.dart';
import 'saved_music_ui.dart';

String _fieldLabel(BuildContext context, TrackMetadataField field) {
  final strings = context.appStrings;
  return switch (field) {
    TrackMetadataField.title => strings.uiTitle,
    TrackMetadataField.artist => strings.uiArtist,
    TrackMetadataField.album => strings.uiAlbum,
    TrackMetadataField.albumArtist => strings.metadataAlbumArtist,
    TrackMetadataField.genre => strings.trackSortGenre,
    TrackMetadataField.year => strings.trackSortYear,
    TrackMetadataField.trackNumber => strings.metadataTrackNumber,
    TrackMetadataField.discNumber => strings.metadataDiscNumber,
  };
}

String _originalLabel(BuildContext context, String value) =>
    context.appStrings.metadataOriginalValue(
      value.trim().isEmpty ? context.appStrings.metadataMissingValue : value,
    );

class TrackMetadataCorrections extends StatefulWidget {
  const TrackMetadataCorrections({super.key, required this.track});

  final AudioTrack track;

  @override
  State<TrackMetadataCorrections> createState() =>
      _TrackMetadataCorrectionsState();
}

class _TrackMetadataCorrectionsState extends State<TrackMetadataCorrections> {
  bool _restoring = false;
  bool _failed = false;

  Future<void> _restore(SavedMusicStore saved, TrackMetadataField field) async {
    if (_restoring) return;
    setState(() {
      _restoring = true;
      _failed = false;
    });
    try {
      await saved.restoreTrackMetadata(widget.track.uri, field);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final saved = SavedMusicScope.maybeOf(context);
    if (saved == null || !saved.ready) return const SizedBox.shrink();
    final track = widget.track;
    final data = saved.data;
    final strings = context.appStrings;
    final fields = [
      for (final field in TrackMetadataField.values)
        (field, data.trackMetadataOverride(track.uri, field)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (field, value) in fields)
          if (value != null)
            Card(
              key: ValueKey(field),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _fieldLabel(context, field),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _originalLabel(context, track.originalMetadata(field)),
                    ),
                    Text(strings.metadataAuraValue(value)),
                    TextButton.icon(
                      onPressed: _restoring
                          ? null
                          : () => _restore(saved, field),
                      icon: const Icon(Icons.restore_rounded),
                      label: Text(strings.metadataRestoreOriginal),
                    ),
                  ],
                ),
              ),
            ),
        if (_failed)
          Text(
            strings.uiCouldNotSaveTheChangeTryAgain,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }
}

class TrackMetadataEditScreen extends StatefulWidget {
  const TrackMetadataEditScreen({
    super.key,
    required this.track,
    required this.store,
  });

  final AudioTrack track;
  final SavedMusicStore store;

  @override
  State<TrackMetadataEditScreen> createState() =>
      _TrackMetadataEditScreenState();
}

class _TrackMetadataEditScreenState extends State<TrackMetadataEditScreen> {
  static const _basicFields = [
    TrackMetadataField.title,
    TrackMetadataField.artist,
    TrackMetadataField.album,
  ];
  final _form = GlobalKey<FormState>();
  final _reset = <TrackMetadataField>{};
  late final _initialOverrides = {
    for (final field in TrackMetadataField.values)
      field: widget.store.data.trackMetadataOverride(widget.track.uri, field),
  };
  late final _fields = {
    for (final field in TrackMetadataField.values)
      field: TextEditingController(
        text: _initialOverrides[field] ?? widget.track.originalMetadata(field),
      ),
  };
  bool _saving = false;

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  Map<TrackMetadataField, String?> get _changes {
    final changes = <TrackMetadataField, String?>{};
    for (final entry in _fields.entries) {
      final field = entry.key;
      final original = widget.track.originalMetadata(field).trim();
      final value = entry.value.text.trim();
      final initial = _initialOverrides[field] ?? original;
      if ((_reset.contains(field) && _initialOverrides[field] != null) ||
          value != initial) {
        changes[field] = value.isEmpty || value == original ? null : value;
      }
    }
    return changes;
  }

  Future<void> _save() async {
    final changes = _changes;
    if (_saving || changes.isEmpty || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    final saved = await saveMusicAction(
      context,
      () => widget.store.updateTrackMetadata(widget.track.uri, changes),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (saved) Navigator.pop(context);
  }

  Widget _field(BuildContext context, TrackMetadataField field) {
    final strings = context.appStrings;
    final controller = _fields[field]!;
    final original = widget.track.originalMetadata(field);
    final numeric = field.isNumber;
    final canRestore =
        !_reset.contains(field) &&
        (_initialOverrides[field] != null || controller.text != original);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextFormField(
            key: ValueKey('edit-metadata-${field.name}'),
            controller: controller,
            enabled: !_saving,
            decoration: InputDecoration(labelText: _fieldLabel(context, field)),
            keyboardType: numeric ? TextInputType.number : TextInputType.text,
            inputFormatters: [
              if (!numeric) LengthLimitingTextInputFormatter(255),
            ],
            validator: (text) {
              if (!numeric ||
                  text == null ||
                  text.trim().isEmpty ||
                  !_changes.containsKey(field)) {
                return null;
              }
              final candidate = text.trim();
              final number = RegExp(r'^\d{1,4}$').hasMatch(candidate)
                  ? int.tryParse(candidate)
                  : null;
              return number != null && number >= 1 && number <= 9999
                  ? null
                  : strings.metadataNumberRange;
            },
            onChanged: (_) => setState(() => _reset.remove(field)),
          ),
          const SizedBox(height: 4),
          Text(_originalLabel(context, original)),
          if (canRestore)
            TextButton(
              key: ValueKey('reset-metadata-${field.name}'),
              onPressed: _saving
                  ? null
                  : () => setState(() {
                      controller.text = original;
                      _reset.add(field);
                    }),
              child: Text(strings.metadataRestoreOriginal),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.appStrings.metadataEditInformation)),
    body: Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(context.appStrings.metadataLocalEditNotice),
          const SizedBox(height: 16),
          for (final field in _basicFields) _field(context, field),
          ExpansionTile(
            title: Text(context.appStrings.metadataMoreInformation),
            tilePadding: EdgeInsets.zero,
            maintainState: true,
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final field in TrackMetadataField.values)
                if (!_basicFields.contains(field)) _field(context, field),
            ],
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _saving || _changes.isEmpty ? null : _save,
            child: Text(context.appStrings.metadataSaveInAura),
          ),
        ],
      ),
    ),
  );
}
