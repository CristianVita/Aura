import 'package:aura/audio_features.dart';
import 'package:aura/stream_quality_policy.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const settings = AudioFeatures(wifiBitrate: 0, mobileBitrate: 128);
  test('defaults use original quality without querying connectivity', () async {
    final policy = StreamQualityPolicy(
      connection: () => throw StateError('unused'),
    );
    expect((await policy.select(const AudioFeatures())).maxBitRateKbps, isNull);
  });
  test('selects Wi-Fi and mobile settings independently', () async {
    final wifi = StreamQualityPolicy(
      connection: () async => [ConnectivityResult.wifi],
    );
    final mobile = StreamQualityPolicy(
      connection: () async => [ConnectivityResult.mobile],
    );
    expect((await wifi.select(settings)).maxBitRateKbps, isNull);
    expect((await mobile.select(settings)).maxBitRateKbps, 128);
  });
  test(
    'mixed, VPN and unknown networks use the more restrictive value',
    () async {
      for (final states in [
        [ConnectivityResult.wifi, ConnectivityResult.mobile],
        [ConnectivityResult.wifi, ConnectivityResult.vpn],
        [ConnectivityResult.none],
        <ConnectivityResult>[],
      ]) {
        final policy = StreamQualityPolicy(connection: () async => states);
        expect((await policy.select(settings)).maxBitRateKbps, 128);
      }
      final failed = StreamQualityPolicy(
        connection: () => throw StateError('offline'),
      );
      expect((await failed.select(settings)).maxBitRateKbps, 128);
      expect(
        (await failed.select(
          const AudioFeatures(wifiBitrate: 96, mobileBitrate: 256),
        )).maxBitRateKbps,
        96,
      );
    },
  );
  test('quality settings serialize and reject invalid values', () {
    final restored = AudioFeatures.fromJson(settings.toJson());
    expect(restored.wifiBitrate, 0);
    expect(restored.mobileBitrate, 128);
    expect(AudioFeatures.fromJson({}).mobileBitrate, 0);
    expect(
      () => AudioFeatures.fromJson({'wifiBitrate': 1}),
      throwsFormatException,
    );
    expect(
      () => AudioFeatures.fromJson({'mobileBitrate': '128'}),
      throwsFormatException,
    );
  });
}
