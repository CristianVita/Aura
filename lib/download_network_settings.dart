import 'package:flutter/material.dart';

import 'app_strings.dart';
import 'download_network_policy.dart';

class DownloadNetworkSettings extends StatefulWidget {
  const DownloadNetworkSettings({super.key, required this.policy});
  final DownloadNetworkPolicy policy;
  @override
  State<DownloadNetworkSettings> createState() =>
      _DownloadNetworkSettingsState();
}

class _DownloadNetworkSettingsState extends State<DownloadNetworkSettings> {
  bool saving = false;
  @override
  void initState() {
    super.initState();
    widget.policy.load();
  }

  Future<void> save(Future<void> Function() change) async {
    setState(() => saving = true);
    try {
      await change();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.appStrings.offlineNetworkSaveError)),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.appStrings.uiGeneral)),
    body: ListenableBuilder(
      listenable: widget.policy,
      builder: (context, _) {
        final s = context.appStrings;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              s.offlineNetworkTitle,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            for (final mode in DownloadNetworkMode.values)
              Card(
                child: ListTile(
                  key: ValueKey('network-${mode.name}'),
                  title: Text(
                    mode == DownloadNetworkMode.wifiOnly
                        ? s.offlineNetworkWifi
                        : s.offlineNetworkAny,
                  ),
                  trailing: widget.policy.ready && widget.policy.mode == mode
                      ? const Icon(Icons.check_circle)
                      : const Icon(Icons.circle_outlined),
                  enabled: widget.policy.ready && !saving,
                  onTap: () => save(() => widget.policy.setMode(mode)),
                ),
              ),
            const SizedBox(height: 16),
            Text(s.offlineNetworkExplanation),
            const SizedBox(height: 16),
            InputDecorator(
              decoration: InputDecoration(labelText: s.offlineDownloadQuality),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<int>(
                  value: widget.policy.downloadBitrate,
                  isExpanded: true,
                  items: [
                    for (final bitrate
                        in DownloadNetworkPolicy.downloadBitrates)
                      DropdownMenuItem(
                        value: bitrate,
                        child: Text(
                          bitrate == 0
                              ? s.streamQualityOriginal
                              : '$bitrate kbps',
                        ),
                      ),
                  ],
                  onChanged: !widget.policy.ready || saving
                      ? null
                      : (value) {
                          if (value != null) {
                            save(() => widget.policy.setDownloadBitrate(value));
                          }
                        },
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(s.offlineDownloadQualityNotice),
            const SizedBox(height: 16),
            SwitchListTile(
              key: const ValueKey('auto-download-favorites'),
              title: Text(s.offlineAutoFavorites),
              subtitle: Text(s.offlineAutoFavoritesDescription),
              value: widget.policy.autoFavorites,
              onChanged: !widget.policy.ready || saving
                  ? null
                  : (value) =>
                        save(() => widget.policy.setAutoFavorites(value)),
            ),
          ],
        );
      },
    ),
  );
}
