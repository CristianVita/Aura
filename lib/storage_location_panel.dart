import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'app_strings.dart';

class StorageLocationPanel extends StatefulWidget {
  const StorageLocationPanel({
    super.key,
    required this.title,
    required this.path,
    required this.move,
    this.onBusy,
    this.enabled = true,
  });

  static bool get available =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.android);

  final String title;
  final Future<String> Function() path;
  final Future<bool> Function(String?) move;
  final ValueChanged<bool>? onBusy;
  final bool enabled;

  @override
  State<StorageLocationPanel> createState() => _StorageLocationPanelState();
}

class _StorageLocationPanelState extends State<StorageLocationPanel> {
  late Future<String> _path = widget.path();
  bool _busy = false;

  Future<void> _choose() async {
    setState(() => _busy = true);
    try {
      final strings = context.appStrings;
      final android = Theme.of(context).platform == TargetPlatform.android;
      final roots = android
          ? await getExternalStorageDirectories(type: StorageDirectory.music) ??
                []
          : const [];
      if (!mounted) return;
      final selection = await showDialog<({String? path, bool browse})>(
        context: context,
        builder: (context) => SimpleDialog(
          title: Text(widget.title),
          children: [
            SimpleDialogOption(
              onPressed: () =>
                  Navigator.pop(context, (path: null, browse: false)),
              child: Text(strings.storageDefault),
            ),
            for (final root in roots)
              SimpleDialogOption(
                onPressed: () =>
                    Navigator.pop(context, (path: root.path, browse: false)),
                child: Text(root.path, textDirection: TextDirection.ltr),
              ),
            if (!android)
              SimpleDialogOption(
                onPressed: () =>
                    Navigator.pop(context, (path: null, browse: true)),
                child: Text(strings.uiChooseFolders),
              ),
          ],
        ),
      );
      if (selection == null || !mounted) return;
      final path = selection.browse
          ? await FilePicker.getDirectoryPath(dialogTitle: widget.title)
          : selection.path;
      if ((selection.browse && path == null) || !mounted) return;
      final confirm = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(strings.storageMove),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(path ?? strings.storageDefault),
              const SizedBox(height: 8),
              Text(strings.storageMoveNotice),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(strings.uiCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(strings.storageMove),
            ),
          ],
        ),
      );
      if (confirm != true || !mounted) return;
      widget.onBusy?.call(true);
      try {
        final cleaned = await widget.move(path);
        if (mounted) {
          setState(() => _path = widget.path());
          if (!cleaned) _message(strings.storageMoveCleanup);
        }
      } finally {
        if (mounted) widget.onBusy?.call(false);
      }
    } catch (_) {
      if (mounted) _message(context.appStrings.storageMoveFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
    future: _path,
    builder: (context, snapshot) => ListTile(
      leading: const Icon(Icons.folder_outlined),
      title: Text(widget.title),
      subtitle: snapshot.hasData
          ? Text(
              snapshot.data!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textDirection: TextDirection.ltr,
            )
          : snapshot.hasError
          ? Text(context.appStrings.storageMoveFailed)
          : null,
      trailing: _busy
          ? const SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.chevron_right),
      onTap: widget.enabled && !_busy ? _choose : null,
    ),
  );
}
