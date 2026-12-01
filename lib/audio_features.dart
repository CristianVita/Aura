import 'replay_gain.dart';

class AudioFeatures {
  const AudioFeatures({
    this.crossfadeSeconds = 0,
    this.fadeMilliseconds = 0,
    this.equalizerEnabled = false,
    this.bandGains = const [],
    this.seekButtons = false,
    this.headsetSeek = false,
    this.showStop = true,
    this.keepPausedOnSkip = true,
    this.pauseWhenDucked = false,
    this.wifiBitrate = 0,
    this.mobileBitrate = 0,
    this.replayGainMode = ReplayGainMode.off,
  });
  final int crossfadeSeconds, fadeMilliseconds;
  final int wifiBitrate, mobileBitrate;
  final ReplayGainMode replayGainMode;
  final bool equalizerEnabled,
      seekButtons,
      headsetSeek,
      showStop,
      keepPausedOnSkip,
      pauseWhenDucked;
  final List<double> bandGains;
  AudioFeatures copy({
    int? crossfadeSeconds,
    int? fadeMilliseconds,
    bool? equalizerEnabled,
    List<double>? bandGains,
    bool? seekButtons,
    bool? headsetSeek,
    bool? showStop,
    bool? keepPausedOnSkip,
    bool? pauseWhenDucked,
    int? wifiBitrate,
    int? mobileBitrate,
    ReplayGainMode? replayGainMode,
  }) => AudioFeatures(
    crossfadeSeconds: crossfadeSeconds ?? this.crossfadeSeconds,
    fadeMilliseconds: fadeMilliseconds ?? this.fadeMilliseconds,
    equalizerEnabled: equalizerEnabled ?? this.equalizerEnabled,
    bandGains: List.unmodifiable(bandGains ?? this.bandGains),
    seekButtons: seekButtons ?? this.seekButtons,
    headsetSeek: headsetSeek ?? this.headsetSeek,
    showStop: showStop ?? this.showStop,
    keepPausedOnSkip: keepPausedOnSkip ?? this.keepPausedOnSkip,
    pauseWhenDucked: pauseWhenDucked ?? this.pauseWhenDucked,
    wifiBitrate: wifiBitrate ?? this.wifiBitrate,
    mobileBitrate: mobileBitrate ?? this.mobileBitrate,
    replayGainMode: replayGainMode ?? this.replayGainMode,
  );
  Map<String, Object> toJson() => {
    'crossfadeSeconds': crossfadeSeconds,
    'fadeMilliseconds': fadeMilliseconds,
    'equalizerEnabled': equalizerEnabled,
    'bandGains': bandGains,
    'seekButtons': seekButtons,
    'headsetSeek': headsetSeek,
    'showStop': showStop,
    'keepPausedOnSkip': keepPausedOnSkip,
    'pauseWhenDucked': pauseWhenDucked,
    'wifiBitrate': wifiBitrate,
    'mobileBitrate': mobileBitrate,
    'replayGainMode': replayGainMode.name,
  };
  factory AudioFeatures.fromJson(Map<String, dynamic> value) {
    final seconds = value['crossfadeSeconds'] ?? 0,
        fade = value['fadeMilliseconds'] ?? 0;
    final gains = (value['bandGains'] as List? ?? [])
        .map((v) => (v as num).toDouble())
        .toList();
    final wifi = value['wifiBitrate'] ?? 0;
    final mobile = value['mobileBitrate'] ?? 0;
    final replayGain = value['replayGainMode'] ?? ReplayGainMode.off.name;
    const allowedBitrates = [0, 64, 96, 128, 192, 256, 320];
    if (seconds is! int ||
        seconds < 0 ||
        seconds > 10 ||
        fade is! int ||
        fade < 0 ||
        fade > 2000 ||
        gains.length > 32 ||
        wifi is! int ||
        mobile is! int ||
        !allowedBitrates.contains(wifi) ||
        !allowedBitrates.contains(mobile) ||
        !ReplayGainMode.values.any((mode) => mode.name == replayGain) ||
        gains.any((g) => !g.isFinite || g.abs() > 15)) {
      throw const FormatException('Invalid audio features');
    }
    return AudioFeatures(
      crossfadeSeconds: seconds,
      fadeMilliseconds: fade,
      equalizerEnabled: value['equalizerEnabled'] as bool? ?? false,
      bandGains: List.unmodifiable(gains),
      seekButtons: value['seekButtons'] as bool? ?? false,
      headsetSeek: value['headsetSeek'] as bool? ?? false,
      showStop: value['showStop'] as bool? ?? true,
      keepPausedOnSkip: value['keepPausedOnSkip'] as bool? ?? true,
      pauseWhenDucked: value['pauseWhenDucked'] as bool? ?? false,
      wifiBitrate: wifi,
      mobileBitrate: mobile,
      replayGainMode: ReplayGainMode.values.byName(replayGain as String),
    );
  }
}
