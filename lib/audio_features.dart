import 'replay_gain.dart';

enum PlayerControlStyle { circles, bar, singleRow }

enum MiniPlayerStyle { floatingCard, progressRing, quickRating }

class MiniButtons {
  const MiniButtons({
    this.previous = true,
    this.favorite = true,
    this.next = true,
  });
  final bool previous, favorite, next;

  MiniButtons copy({bool? previous, bool? favorite, bool? next}) => MiniButtons(
    previous: previous ?? this.previous,
    favorite: favorite ?? this.favorite,
    next: next ?? this.next,
  );

  Map<String, bool> toJson() => {
    'previous': previous,
    'favorite': favorite,
    'next': next,
  };

  MiniButtons restore(Object? json) {
    if (json is! Map) return this;
    bool? flag(String key) => json[key] is bool ? json[key] as bool : null;
    return copy(
      previous: flag('previous'),
      favorite: flag('favorite'),
      next: flag('next'),
    );
  }
}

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
    this.showPlayerVolume = false,
    this.showPlayerFavorite = true,
    this.showPlayerTrackInfo = true,
    this.showPlayerLyrics = true,
    this.showPlayerRating = true,
    this.playerControlStyle = PlayerControlStyle.circles,
    this.miniPlayerStyle = MiniPlayerStyle.floatingCard,
    this.ringButtons = const MiniButtons(favorite: false),
    this.ratingButtons = const MiniButtons(),
    this.showMiniPrevious = false,
    this.showMiniFavorite = true,
    this.showMiniNext = true,
    this.miniSwipeToSkip = false,
    this.showMiniProgress = true,
    this.restoreQueueOnLaunch = true,
  });
  final int crossfadeSeconds, fadeMilliseconds;
  final int wifiBitrate, mobileBitrate;
  final ReplayGainMode replayGainMode;
  final bool showPlayerVolume;
  final bool showPlayerFavorite;
  final bool showPlayerTrackInfo;
  final bool showPlayerLyrics;
  final bool showPlayerRating;
  final PlayerControlStyle playerControlStyle;
  final MiniPlayerStyle miniPlayerStyle;
  final MiniButtons ringButtons, ratingButtons;

  MiniButtons buttonsFor(MiniPlayerStyle style) => switch (style) {
    MiniPlayerStyle.floatingCard => MiniButtons(
      previous: showMiniPrevious,
      favorite: showMiniFavorite,
      next: showMiniNext,
    ),
    MiniPlayerStyle.progressRing => ringButtons,
    MiniPlayerStyle.quickRating => ratingButtons,
  };
  final bool showMiniPrevious, showMiniFavorite, showMiniNext;
  final bool miniSwipeToSkip;
  final bool showMiniProgress, restoreQueueOnLaunch;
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
    bool? showPlayerVolume,
    bool? showPlayerFavorite,
    bool? showPlayerTrackInfo,
    bool? showPlayerLyrics,
    bool? showPlayerRating,
    PlayerControlStyle? playerControlStyle,
    MiniPlayerStyle? miniPlayerStyle,
    MiniButtons? ringButtons,
    MiniButtons? ratingButtons,
    bool? showMiniPrevious,
    bool? showMiniFavorite,
    bool? showMiniNext,
    bool? miniSwipeToSkip,
    bool? showMiniProgress,
    bool? restoreQueueOnLaunch,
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
    showPlayerVolume: showPlayerVolume ?? this.showPlayerVolume,
    showPlayerFavorite: showPlayerFavorite ?? this.showPlayerFavorite,
    showPlayerTrackInfo: showPlayerTrackInfo ?? this.showPlayerTrackInfo,
    showPlayerLyrics: showPlayerLyrics ?? this.showPlayerLyrics,
    showPlayerRating: showPlayerRating ?? this.showPlayerRating,
    playerControlStyle: playerControlStyle ?? this.playerControlStyle,
    miniPlayerStyle: miniPlayerStyle ?? this.miniPlayerStyle,
    ringButtons: ringButtons ?? this.ringButtons,
    ratingButtons: ratingButtons ?? this.ratingButtons,
    showMiniPrevious: showMiniPrevious ?? this.showMiniPrevious,
    showMiniFavorite: showMiniFavorite ?? this.showMiniFavorite,
    showMiniNext: showMiniNext ?? this.showMiniNext,
    miniSwipeToSkip: miniSwipeToSkip ?? this.miniSwipeToSkip,
    showMiniProgress: showMiniProgress ?? this.showMiniProgress,
    restoreQueueOnLaunch: restoreQueueOnLaunch ?? this.restoreQueueOnLaunch,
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
    'showPlayerVolume': showPlayerVolume,
    'showPlayerFavorite': showPlayerFavorite,
    'showPlayerTrackInfo': showPlayerTrackInfo,
    'showPlayerLyrics': showPlayerLyrics,
    'showPlayerRating': showPlayerRating,
    'playerControlStyle': playerControlStyle.name,
    'miniPlayerStyle': miniPlayerStyle.name,
    'ringButtons': ringButtons.toJson(),
    'ratingButtons': ratingButtons.toJson(),
    'showMiniPrevious': showMiniPrevious,
    'showMiniFavorite': showMiniFavorite,
    'showMiniNext': showMiniNext,
    'miniSwipeToSkip': miniSwipeToSkip,
    'showMiniProgress': showMiniProgress,
    'restoreQueueOnLaunch': restoreQueueOnLaunch,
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
      showPlayerVolume: value['showPlayerVolume'] as bool? ?? false,
      showPlayerFavorite: value['showPlayerFavorite'] as bool? ?? true,
      showPlayerTrackInfo: value['showPlayerTrackInfo'] as bool? ?? true,
      showPlayerLyrics: value['showPlayerLyrics'] as bool? ?? true,
      showPlayerRating: value['showPlayerRating'] as bool? ?? true,
      playerControlStyle: PlayerControlStyle.values.firstWhere(
        (style) => style.name == value['playerControlStyle'],
        orElse: () => PlayerControlStyle.circles,
      ),
      showMiniPrevious: value['showMiniPrevious'] as bool? ?? false,
      miniPlayerStyle: MiniPlayerStyle.values.firstWhere(
        (style) => style.name == value['miniPlayerStyle'],
        orElse: () => MiniPlayerStyle.floatingCard,
      ),
      ringButtons: const AudioFeatures().ringButtons.restore(
        value['ringButtons'],
      ),
      ratingButtons: const AudioFeatures().ratingButtons.restore(
        value['ratingButtons'],
      ),
      showMiniFavorite: value['showMiniFavorite'] as bool? ?? true,
      showMiniNext: value['showMiniNext'] as bool? ?? true,
      miniSwipeToSkip: value['miniSwipeToSkip'] as bool? ?? false,
      showMiniProgress: value['showMiniProgress'] as bool? ?? true,
      restoreQueueOnLaunch: value['restoreQueueOnLaunch'] as bool? ?? true,
    );
  }
}
