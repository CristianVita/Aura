import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';

class MiniPlayerSwipe extends StatefulWidget {
  const MiniPlayerSwipe({super.key, required this.child, this.onSkip});

  final Widget child;
  final ValueChanged<bool>? onSkip;

  @override
  State<MiniPlayerSwipe> createState() => _MiniPlayerSwipeState();
}

class _MiniPlayerSwipeState extends State<MiniPlayerSwipe> {
  double? _startX;

  void _skip(DragEndDetails details) {
    final start = _startX;
    _startX = null;
    if (start == null) return;
    final delta = details.globalPosition.dx - start;
    if (delta.abs() < 48) return;
    final leftToRight = Directionality.of(context) == TextDirection.ltr;
    widget.onSkip?.call((delta < 0) == leftToRight);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onSkip != null;
    return GestureDetector(
      dragStartBehavior: DragStartBehavior.down,
      onHorizontalDragStart: enabled
          ? (details) => _startX = details.globalPosition.dx
          : null,
      onHorizontalDragEnd: enabled ? _skip : null,
      onHorizontalDragCancel: enabled ? () => _startX = null : null,
      child: widget.child,
    );
  }
}
