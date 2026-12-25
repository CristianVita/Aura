import 'dart:math' as math;

import 'package:flutter/material.dart';

class EveningPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 330, size.height / 166);
    const area = Rect.fromLTWH(0, 0, 330, 166);
    final paint = Paint();
    canvas.drawRect(
      area,
      paint
        ..shader = const RadialGradient(
          center: Alignment(.52, -.2),
          radius: 1.28,
          colors: [
            Color(0xffffdf93),
            Color(0xffe08344),
            Color(0xff894045),
            Color(0xff241e32),
          ],
          stops: [0, .27, .54, 1],
        ).createShader(area),
    );
    paint.shader = null;
    final rand = math.Random(32);
    canvas.drawCircle(
      const Offset(250, 61),
      32,
      paint..color = const Color(0xffffe8ac),
    );
    for (int i = 0; i < 42; i++) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(rand.nextDouble() * 330, rand.nextDouble() * 82),
          width: rand.nextDouble() * 114,
          height: rand.nextDouble() * 3,
        ),
        paint..color = const Color(0x20ffdfac),
      );
    }
    for (int j = 0; j < 3; j++) {
      final path = Path()..moveTo(0, 166);
      for (int x = 0; x <= 330; x += 2) {
        path.lineTo(
          x.toDouble(),
          69 +
              j * 20 +
              15 * math.sin(x / 32 + j * 2) +
              7 * math.sin(x / 12) +
              rand.nextDouble() * 5,
        );
      }
      canvas.drawPath(
        path
          ..lineTo(330, 166)
          ..close(),
        paint
          ..color = const [
            Color(0xff974945),
            Color(0xff603239),
            Color(0xff382331),
          ][j],
      );
    }
    const dark = Color(0xff201a24);
    canvas.drawPath(
      Path()
        ..moveTo(90, 166)
        ..lineTo(185, 102)
        ..lineTo(211, 77)
        ..lineTo(252, 90)
        ..lineTo(330, 125)
        ..lineTo(330, 166)
        ..close(),
      paint..color = dark,
    );
    for (final (x, y, w) in [
      (198.0, 66.0, 10.0),
      (209.0, 52.0, 12.0),
      (222.0, 43.0, 10.0),
      (233.0, 63.0, 13.0),
      (245.0, 70.0, 7.0),
    ]) {
      canvas.drawRect(Rect.fromLTWH(x, y, w, 97 - y), paint..color = dark);
      canvas.drawPath(
        Path()
          ..moveTo(x - 2, y)
          ..lineTo(x + w / 2, y - w * 2.15)
          ..lineTo(x + w + 2, y)
          ..close(),
        paint,
      );
      for (int k = 0; k < 2; k++) {
        canvas.drawRect(
          Rect.fromLTWH(x + 3, y + 4 + k * 8, 1.4, 3),
          paint..color = const Color(0xffffda8b),
        );
      }
    }
    for (int i = 0; i < 80; i++) {
      final x = rand.nextDouble() * 330,
          h = (x < 56 || x > 296 ? 102 : 43) * rand.nextDouble() + 14;
      for (int k = 0; k < 6; k++) {
        final y = 151 - h + k * h * .14, w = h * (.06 + k * .019);
        canvas.drawPath(
          Path()
            ..moveTo(x, y)
            ..lineTo(x - w, y + h * .34)
            ..lineTo(x + w, y + h * .34)
            ..close(),
          paint..color = const Color(0xff13141c),
        );
      }
    }
    canvas.drawRect(
      area,
      paint
        ..shader = const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [Colors.transparent, Color(0x10000000), Color(0xee0d0e13)],
          stops: [0, .34, .86],
        ).createShader(area),
    );
  }

  @override
  bool shouldRepaint(EveningPainter oldDelegate) => false;
}
