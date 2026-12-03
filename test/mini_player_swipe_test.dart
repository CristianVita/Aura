import 'package:aura/mini_player_swipe.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('mini-player swipes follow direction and preserve taps', (
    tester,
  ) async {
    final skips = <bool>[];
    var taps = 0;
    const surface = ValueKey('track-surface');
    final track = find.byKey(surface);

    Future<void> show(TextDirection direction, {bool enabled = true}) =>
        tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: direction,
              child: Material(
                child: Center(
                  child: MiniPlayerSwipe(
                    onSkip: enabled ? skips.add : null,
                    child: InkWell(
                      key: surface,
                      onTap: () => taps++,
                      child: const SizedBox(width: 260, height: 80),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

    await show(TextDirection.ltr, enabled: false);
    await tester.drag(track, const Offset(-85, 0));
    expect(skips, isEmpty);

    await show(TextDirection.ltr);
    await tester.tap(track);
    await tester.drag(track, const Offset(-30, 0));
    await tester.drag(track, const Offset(0, 60));
    expect(skips, isEmpty);
    expect(taps, 1);
    await tester.drag(track, const Offset(-85, 0));
    await tester.drag(track, const Offset(85, 0));
    expect(skips, [true, false]);
    expect(taps, 1);

    await show(TextDirection.rtl);
    await tester.drag(track, const Offset(85, 0));
    await tester.drag(track, const Offset(-85, 0));
    expect(skips, [true, false, true, false]);
  });
}
