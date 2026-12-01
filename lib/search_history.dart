import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Recent searches are session-only until the user enables local persistence.
class SearchHistoryStore extends ChangeNotifier {
  SearchHistoryStore({Future<Directory> Function()? directory})
    : _directory = directory ?? getApplicationSupportDirectory;

  static const maxQueries = 12;
  static const _maxQueryLength = 256;
  final Future<Directory> Function() _directory;
  List<String> _queries = const [];
  List<String> get queries => _queries;
  bool _persistent = false;
  bool get persistent => _persistent;
  bool _ready = false;
  bool get ready => _ready;
  bool _disposed = false;
  Future<void>? _loading;
  Future<void> _pending = Future.value();

  Future<File> _file() async =>
      File(p.join((await _directory()).path, 'search_history_v1.json'));

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final file = await _file();
      if (await file.exists()) {
        final data = jsonDecode(await file.readAsString());
        if (data is Map && data['version'] == 1 && data['enabled'] == true) {
          final values = data['queries'];
          if (values is List) {
            _queries = List.unmodifiable(
              values.whereType<String>().where(_valid).take(maxQueries),
            );
            _persistent = true;
          }
        }
      }
    } catch (_) {
      // An unavailable or damaged file leaves recent searches session-only.
    }
    _ready = true;
    if (!_disposed) notifyListeners();
  }

  static bool _valid(String query) =>
      query.isNotEmpty && query.length <= _maxQueryLength;

  Future<void> remember(String value) {
    final query = value.trim();
    if (!_valid(query)) return Future.value();
    final lower = query.toLowerCase();
    return _update(
      (previous) => [
        query,
        ...previous.where((item) => item.toLowerCase() != lower),
      ].take(maxQueries),
    );
  }

  Future<void> remove(String query) =>
      _update((previous) => previous.where((item) => item != query));

  Future<void> setPersistent(bool value) =>
      _update((previous) => value ? previous : const [], persist: value);

  Future<void> _update(
    Iterable<String> Function(List<String>) change, {
    bool? persist,
  }) {
    final operation = _pending.then((_) async {
      await load();
      final nextPersistent = persist ?? _persistent;
      final next = List<String>.unmodifiable(change(_queries));
      if (nextPersistent == _persistent && listEquals(next, _queries)) return;

      if (nextPersistent || _persistent) {
        final file = await _file();
        await file.parent.create(recursive: true);
        final temp = File('${file.path}.$pid.${identityHashCode(this)}.tmp');
        try {
          await temp.writeAsString(
            jsonEncode({
              'version': 1,
              'enabled': nextPersistent,
              'queries': next,
            }),
            flush: true,
          );
          await temp.rename(file.path);
        } finally {
          if (await temp.exists()) await temp.delete();
        }
      }
      _persistent = nextPersistent;
      _queries = next;
      if (!_disposed) notifyListeners();
    });
    _pending = operation.catchError((Object _) {});
    return operation;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
