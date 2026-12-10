import 'package:flutter/material.dart';

import 'app_theme.dart';

class AuraLogo extends StatelessWidget {
  const AuraLogo({super.key, this.size = 42});

  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Aura',
    image: true,
    child: SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.auraSurface,
          borderRadius: BorderRadius.circular(size / 3),
        ),
        child: CustomPaint(painter: _AuraMark(context.auraAccent)),
      ),
    ),
  );
}

class _AuraMark extends CustomPainter {
  const _AuraMark(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 72, size.height / 72);
    canvas.translate(-18, -18);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    final wave = Path()
      ..moveTo(28, 54)
      ..lineTo(32, 54)
      ..cubicTo(39, 54, 40, 40, 47, 40)
      ..cubicTo(56, 40, 52, 68, 61, 68)
      ..cubicTo(68, 68, 69, 54, 76, 54)
      ..lineTo(80, 54);
    canvas.drawPath(wave, stroke);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_AuraMark oldDelegate) => color != oldDelegate.color;
}
