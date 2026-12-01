import 'dart:convert';
import 'dart:io';

import 'package:aura/search_history.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'recent searches persist only when enabled and are erased on disable',
    () async {
      final root = await Directory.systemTemp.createTemp('aura-query-test-');
      final first = SearchHistoryStore(directory: () async => root);
      final second = SearchHistoryStore(directory: () async => root);
      final third = SearchHistoryStore(directory: () async => root);
      addTearDown(() async {
        first.dispose();
        second.dispose();
        third.dispose();
        await root.delete(recursive: true);
      });
      final file = File('${root.path}/search_history_v1.json');
      await first.remember('  Session only  ');
      expect(first.queries, ['Session only']);
      expect(await file.exists(), isFalse);

      await first.setPersistent(true);
      await Future.wait([
        for (var index = 0; index < 14; index++) first.remember('Query $index'),
        first.remember('query 10'),
      ]);
      await second.load();
      expect(second.persistent, isTrue);
      expect(second.queries.length, 12);
      expect(second.queries.first, 'query 10');
      expect(
        second.queries.where((query) => query.toLowerCase() == 'query 10'),
        hasLength(1),
      );
      expect(second.queries, isNot(contains('Session only')));

      await second.remove('query 10');
      expect(
        (jsonDecode(await file.readAsString()) as Map)['queries'],
        isNot(contains('query 10')),
      );
      await second.setPersistent(false);
      await third.load();
      expect(third.persistent, isFalse);
      expect(third.queries, isEmpty);
      expect(
        (jsonDecode(await file.readAsString()) as Map)['queries'],
        isEmpty,
      );
    },
  );
}
