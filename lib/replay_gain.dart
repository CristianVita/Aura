import 'dart:math' as math;

enum ReplayGainMode { off, track, album }

class ReplayGain {
  const ReplayGain._(
    this.trackGain,
    this.albumGain,
    this.trackPeak,
    this.albumPeak,
  );

  static const absent = ReplayGain._(null, null, null, null);
  static final _db = RegExp(r'\s*dB$', caseSensitive: false);

  final double? trackGain, albumGain, trackPeak, albumPeak;

  static ReplayGain? parse(Object? values) {
    if (values is! Map) return null;
    final track = _number(values['trackGain'], decibels: true);
    final album = _number(values['albumGain'], decibels: true);
    if (track == null && album == null) return null;
    return ReplayGain._(
      track,
      album,
      _number(values['trackPeak']),
      _number(values['albumPeak']),
    );
  }

  static double? _number(Object? raw, {bool decibels = false}) {
    final value = switch (raw) {
      num n => n.toDouble(),
      String s => double.tryParse(
        decibels ? s.trim().replaceFirst(_db, '') : s,
      ),
      _ => null,
    };
    if (value == null || !value.isFinite) return null;
    return (decibels ? value.abs() <= 60 : value > 0) ? value : null;
  }

  Map<String, double> toJson() => {
    'trackGain': ?trackGain,
    'albumGain': ?albumGain,
    'trackPeak': ?trackPeak,
    'albumPeak': ?albumPeak,
  };

  double multiplier(ReplayGainMode mode) {
    if (mode == ReplayGainMode.off) return 1;
    final useAlbum = mode == ReplayGainMode.album && albumGain != null;
    final gain = useAlbum ? albumGain : trackGain;
    if (gain == null) return 1;
    final peak = useAlbum
        ? math.max(albumPeak ?? 1, trackPeak ?? 0)
        : trackPeak ?? 1;
    final amplification = math.pow(10, gain / 20).toDouble();
    return math.min(amplification, 1 / peak);
  }
}
