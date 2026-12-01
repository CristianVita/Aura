import 'package:connectivity_plus/connectivity_plus.dart';

import 'audio_features.dart';
import 'navidrome.dart';

/// Selects a quality when a playback queue is built, without changing it later.
class StreamQualityPolicy {
  StreamQualityPolicy({Future<List<ConnectivityResult>> Function()? connection})
    : _connection = connection ?? Connectivity().checkConnectivity;

  final Future<List<ConnectivityResult>> Function() _connection;

  Future<NavidromeStreamQuality> select(AudioFeatures settings) async {
    final wifi = settings.wifiBitrate;
    final mobile = settings.mobileBitrate;
    if (wifi == 0 && mobile == 0) {
      return const NavidromeStreamQuality.original();
    }
    var bitrate = _conservative(wifi, mobile);
    try {
      final state = await _connection().timeout(const Duration(seconds: 2));
      if (state.isNotEmpty &&
          state.every((v) => v == ConnectivityResult.wifi)) {
        bitrate = wifi;
      } else if (state.isNotEmpty &&
          state.every((v) => v == ConnectivityResult.mobile)) {
        bitrate = mobile;
      }
    } catch (_) {
      // Unknown connections use the more restrictive setting.
    }
    return bitrate == 0
        ? const NavidromeStreamQuality.original()
        : NavidromeStreamQuality.limited(bitrate);
  }

  static int _conservative(int a, int b) {
    if (a == 0) return b;
    if (b == 0) return a;
    return a < b ? a : b;
  }
}
