import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_strings.dart';
import 'app_theme.dart';
import 'audio_identification.dart';
import 'audio_track.dart';
import 'metadata_lookup.dart';
import 'saved_music.dart';
import 'saved_music_ui.dart';

class MetadataLookupScreen extends StatefulWidget {
  const MetadataLookupScreen({
    super.key,
    required this.track,
    this.lookup,
    this.identification,
  });
  final AudioTrack track;
  final MusicBrainzLookup? lookup;
  final AudioIdentification? identification;
  @override
  State<MetadataLookupScreen> createState() => _MetadataLookupScreenState();
}

class _MetadataLookupScreenState extends State<MetadataLookupScreen> {
  late final TextEditingController title = TextEditingController(
    text: widget.track.displayTitle,
  );
  late final TextEditingController artist = TextEditingController(
    text: _knownArtist(widget.track.artist),
  );
  bool busy = false, searched = false;
  bool bySound = false;
  List<MetadataCandidate> results = const [];
  MetadataLookupFailure? failure;
  AudioIdentificationFailure? audioFailure;

  static String _knownArtist(String value) {
    final trimmed = value.trim();
    return const {
          '<unknown>',
          '[unknown artist]',
          'unknown artist',
        }.contains(trimmed.toLowerCase())
        ? ''
        : trimmed;
  }

  @override
  void dispose() {
    title.dispose();
    artist.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    if (busy || title.text.trim().isEmpty) return;
    await _lookup(false);
  }

  Future<void> _identify() async {
    if (busy) return;
    final service = widget.identification ?? audioIdentification;
    if (service.isConfigured) {
      final strings = context.appStrings;
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(strings.metadataIdentifyTrack),
          content: Text(strings.metadataIdentifyNotice),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(strings.uiCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(strings.metadataIdentifyTrack),
            ),
          ],
        ),
      );
      if (!mounted || proceed != true) return;
    }
    await _lookup(true);
  }

  Future<void> _lookup(bool identify) async {
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      searched = true;
      bySound = identify;
      results = const [];
      failure = null;
      audioFailure = null;
    });
    try {
      final found = identify
          ? await (widget.identification ?? audioIdentification).identify(
              widget.track,
            )
          : await (widget.lookup ?? musicBrainzLookup).search(
              title: title.text,
              artist: artist.text,
            );
      if (mounted) setState(() => results = found);
    } on MetadataLookupException catch (error) {
      if (mounted) setState(() => failure = error.reason);
    } on AudioIdentificationException catch (error) {
      if (mounted) setState(() => audioFailure = error.reason);
    } catch (_) {
      if (mounted) setState(() => failure = MetadataLookupFailure.unavailable);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _confirm(
    MetadataCandidate candidate,
    SavedMusicStore saved,
  ) async {
    final selection = await showDialog<_MetadataSelection>(
      context: context,
      builder: (context) => _ConfirmMetadataDialog(candidate: candidate),
    );
    if (!mounted || selection == null) return;
    final success = await saveMusicAction(
      context,
      () => saved.setTrackMetadata(
        widget.track.uri,
        title: selection.title,
        artist: selection.artist,
        album: selection.album,
      ),
    );
    if (mounted && success) Navigator.pop(context);
  }

  Future<void> _connectAcoustId() async {
    final service = widget.identification ?? audioIdentification;
    final key = await showDialog<String>(
      context: context,
      builder: (context) => const _AcoustIdKeyDialog(),
    );
    if (!mounted || key == null) return;
    await saveMusicAction(context, () => service.setUserKey(key));
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.appStrings;
    final saved = SavedMusicScope.maybeOf(context);
    final error = switch (failure) {
      MetadataLookupFailure.rateLimited => strings.metadataRateLimit,
      MetadataLookupFailure.invalidQuery => strings.metadataInvalidQuery,
      _ => strings.metadataNetworkError,
    };
    final lookupStatus = <Widget>[
      if (busy)
        const Padding(
          padding: EdgeInsets.all(20),
          child: Center(child: CircularProgressIndicator()),
        ),
      if (!busy && failure != null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Text(error, key: const ValueKey('metadata-error')),
        ),
      if (!busy && audioFailure == AudioIdentificationFailure.accountRequired)
        TextButton(
          onPressed: _connectAcoustId,
          child: Text(strings.metadataConnectAcoustId),
        )
      else if (!busy && audioFailure != null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Text(strings.metadataIdentifyUnavailable),
        ),
      if (!busy &&
          failure == null &&
          audioFailure == null &&
          searched &&
          results.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Text(
            bySound
                ? strings.metadataIdentifyNoMatch
                : strings.metadataNoResults,
          ),
        ),
      if (!busy && results.isNotEmpty) ...[
        const SizedBox(height: 20),
        Text(
          strings.metadataPossibleMatches,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        Text(
          strings.metadataUncertain,
          style: TextStyle(color: context.auraMuted),
        ),
        const SizedBox(height: 12),
        for (final result in results)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    result.title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (result.artist.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(result.artist),
                  ],
                  if (result.disambiguation.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      result.disambiguation,
                      style: TextStyle(color: context.auraMuted),
                    ),
                  ],
                  if (result.firstReleaseDate.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      '${strings.metadataFirstRelease}: ${result.firstReleaseDate}',
                    ),
                  ],
                  for (final release in result.releases) ...[
                    const SizedBox(height: 6),
                    Text(
                      '${strings.uiAlbum}: ${release.title}${release.date.isEmpty ? '' : ' · ${release.date}'}',
                    ),
                  ],
                  if (saved != null && saved.ready)
                    TextButton(
                      onPressed: () => _confirm(result, saved),
                      child: Text(strings.metadataReviewMatch),
                    ),
                ],
              ),
            ),
          ),
      ],
    ];
    return Scaffold(
      appBar: AppBar(title: Text(strings.metadataFindInformation)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if ((widget.identification ?? audioIdentification).supports(
            widget.track,
          )) ...[
            FilledButton.icon(
              key: const ValueKey('metadata-identify'),
              onPressed: busy ? null : _identify,
              icon: const Icon(Icons.graphic_eq_rounded),
              label: Text(strings.metadataIdentifyTrack),
            ),
            const SizedBox(height: 16),
          ],
          if (bySound) ...lookupStatus,
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(strings.metadataPrivacy),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('metadata-title'),
            controller: title,
            maxLength: MusicBrainzLookup.maxQueryLength,
            enabled: !busy,
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: strings.uiTitle,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('metadata-artist'),
            controller: artist,
            maxLength: MusicBrainzLookup.maxQueryLength,
            enabled: !busy,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              labelText: strings.metadataArtistOptional,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            key: const ValueKey('metadata-search'),
            onPressed: busy || title.text.trim().isEmpty ? null : _search,
            icon: const Icon(Icons.search_rounded),
            label: Text(strings.navigationSearch),
          ),
          if (!bySound) ...lookupStatus,
        ],
      ),
    );
  }
}

class _AcoustIdKeyDialog extends StatefulWidget {
  const _AcoustIdKeyDialog();

  @override
  State<_AcoustIdKeyDialog> createState() => _AcoustIdKeyDialogState();
}

class _AcoustIdKeyDialogState extends State<_AcoustIdKeyDialog> {
  String keyText = '';

  @override
  Widget build(BuildContext context) {
    final strings = context.appStrings;
    return AlertDialog(
      title: Text(strings.metadataConnectAcoustId),
      scrollable: true,
      content: TextField(
        decoration: InputDecoration(labelText: strings.metadataAcoustIdKey),
        obscureText: true,
        autocorrect: false,
        enableSuggestions: false,
        onChanged: (value) => setState(() => keyText = value.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            await launchUrl(
              Uri.https('acoustid.org', '/api-key'),
              mode: LaunchMode.externalApplication,
            );
          },
          child: const Text('AcoustID'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.uiCancel),
        ),
        FilledButton(
          onPressed: keyText.isEmpty
              ? null
              : () => Navigator.pop(context, keyText),
          child: Text(strings.uiSave),
        ),
      ],
    );
  }
}

typedef _MetadataSelection = ({String? title, String? artist, String? album});

class _ConfirmMetadataDialog extends StatefulWidget {
  const _ConfirmMetadataDialog({required this.candidate});

  final MetadataCandidate candidate;

  @override
  State<_ConfirmMetadataDialog> createState() => _ConfirmMetadataDialogState();
}

class _ConfirmMetadataDialogState extends State<_ConfirmMetadataDialog> {
  bool useTitle = true;
  bool useArtist = true;
  String album = '';

  @override
  Widget build(BuildContext context) {
    final strings = context.appStrings;
    final candidate = widget.candidate;
    final hasArtist = candidate.artist.trim().isNotEmpty;
    final albums = {
      for (final release in candidate.releases)
        if (release.title.trim().isNotEmpty) release.title.trim(),
    };
    return AlertDialog(
      title: Text(strings.metadataReviewMatch),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(candidate.title),
            subtitle: Text(strings.uiTitle),
            value: useTitle,
            onChanged: (value) => setState(() => useTitle = value ?? false),
          ),
          if (hasArtist)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(candidate.artist),
              subtitle: Text(strings.uiArtist),
              value: useArtist,
              onChanged: (value) => setState(() => useArtist = value ?? false),
            ),
          if (albums.isNotEmpty)
            DropdownButtonFormField<String>(
              initialValue: album,
              isExpanded: true,
              decoration: InputDecoration(labelText: strings.uiAlbum),
              items: [
                DropdownMenuItem(
                  value: '',
                  child: Text(strings.metadataSkipAlbum),
                ),
                for (final name in albums)
                  DropdownMenuItem(
                    value: name,
                    child: Text(name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (value) => setState(() => album = value ?? ''),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.uiCancel),
        ),
        FilledButton(
          onPressed: useTitle || (hasArtist && useArtist) || album.isNotEmpty
              ? () => Navigator.pop<_MetadataSelection>(context, (
                  title: useTitle ? candidate.title : null,
                  artist: hasArtist && useArtist ? candidate.artist : null,
                  album: album.isEmpty ? null : album,
                ))
              : null,
          child: Text(strings.metadataSaveInAura),
        ),
      ],
    );
  }
}
