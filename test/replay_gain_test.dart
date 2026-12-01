import 'package:aura/replay_gain.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('track and album choose the corresponding gain in decibels', () {
    final gain = ReplayGain.parse({'trackGain': ' -6.0 dB ', 'albumGain': -9})!;
    expect(gain.multiplier(ReplayGainMode.off), 1);
    expect(gain.multiplier(ReplayGainMode.track), closeTo(0.501187, .000001));
    expect(gain.multiplier(ReplayGainMode.album), closeTo(0.354813, .000001));
    expect(ReplayGain.parse(gain.toJson())!.toJson(), gain.toJson());
  });

  test('album mode falls back to the track and respects the measured peak', () {
    final gain = ReplayGain.parse({'trackGain': '+9 dB', 'trackPeak': '0.8'})!;
    expect(gain.multiplier(ReplayGainMode.track), closeTo(1.25, .000001));
    expect(gain.multiplier(ReplayGainMode.album), closeTo(1.25, .000001));
    final album = ReplayGain.parse({'albumGain': 9, 'albumPeak': 1.25})!;
    expect(album.multiplier(ReplayGainMode.track), 1);
    expect(album.multiplier(ReplayGainMode.album), closeTo(.8, .000001));
  });

  test('invalid and missing tags do not cause uncontrolled amplification', () {
    expect(
      ReplayGain.parse({'trackGain': 'NaN', 'albumGain': double.infinity}),
      isNull,
    );
    expect(ReplayGain.parse({'trackPeak': 0.1}), isNull);
    final gain = ReplayGain.parse({'trackGain': 15, 'trackPeak': 0})!;
    expect(gain.multiplier(ReplayGainMode.track), 1);
  });
}
