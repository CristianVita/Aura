import 'dart:convert';

import 'package:crypto/crypto.dart';

String offlineFileRevision(Map<String, Object?> row) => sha256
    .convert(
      utf8.encode(jsonEncode([row['uri'], row['length'], row['revision']])),
    )
    .toString();

typedef QuickCheckResult = ({DateTime completed, int checked, int unavailable});

/// Compare file revisions without reading the audio again or storing track names.
String offlineIndexSignature(Iterable<Map<String, Object?>> rows) {
  final entries = [
    for (final row in rows)
      jsonEncode([row['uri'], row['length'], row['revision']]),
  ]..sort();
  return sha256.convert(utf8.encode(entries.join('\n'))).toString();
}

class OfflineCheckReport {
  const OfflineCheckReport({
    required this.completed,
    required this.total,
    required this.unavailable,
    required this.signature,
    this.revisions,
    this.quick,
  });
  final DateTime completed;
  final int total;
  final int unavailable;
  final String signature;
  // A missing map denotes a legacy report without a per-file baseline.
  final Map<String, bool>? revisions;
  final QuickCheckResult? quick;

  String encode() => jsonEncode({
    'version': 1,
    'completed': completed.toUtc().toIso8601String(),
    'total': total,
    'unavailable': unavailable,
    'signature': signature,
    'revisions': ?revisions,
    if (quick case final result?)
      'quick': {
        'completed': result.completed.toUtc().toIso8601String(),
        'checked': result.checked,
        'unavailable': result.unavailable,
      },
  });

  static OfflineCheckReport? decode(String raw) {
    try {
      final data = jsonDecode(raw);
      if (data case {
        'version': 1,
        'completed': String date,
        'total': int total,
        'unavailable': int unavailable,
        'signature': String signature,
      }) {
        final completed = DateTime.tryParse(date);
        if (completed != null &&
            total >= 0 &&
            unavailable >= 0 &&
            unavailable <= total &&
            RegExp(r'^[a-f0-9]{64}$').hasMatch(signature)) {
          final states = data['revisions'];
          final revisions =
              states is Map<String, dynamic> &&
                  states.values.every((v) => v is bool)
              ? states.cast<String, bool>()
              : null;
          QuickCheckResult? quick;
          if (data['quick'] case {
            'completed': String stamp,
            'checked': int checked,
            'unavailable': int skipped,
          }) {
            final time = DateTime.tryParse(stamp);
            if (time != null &&
                checked >= 0 &&
                skipped >= 0 &&
                skipped <= checked) {
              quick = (
                completed: time.toLocal(),
                checked: checked,
                unavailable: skipped,
              );
            }
          }
          return OfflineCheckReport(
            revisions: revisions,
            quick: quick,
            completed: completed.toLocal(),
            total: total,
            unavailable: unavailable,
            signature: signature,
          );
        }
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}
