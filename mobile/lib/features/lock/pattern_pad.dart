import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// 3×3 «графический ключ»: draw through the dots without lifting the finger.
class PatternPad extends StatefulWidget {
  const PatternPad({super.key, required this.onComplete, this.error = false, this.size = 280});

  /// Dots in the order they were joined (0…8, row by row).
  final void Function(List<int> dots) onComplete;

  /// Paints the last pattern red (wrong key).
  final bool error;
  final double size;

  @override
  State<PatternPad> createState() => _PatternPadState();
}

class _PatternPadState extends State<PatternPad> {
  final List<int> _dots = [];
  Offset? _finger;

  Offset _center(int i) {
    final cell = widget.size / 3;
    return Offset(cell * (i % 3) + cell / 2, cell * (i ~/ 3) + cell / 2);
  }

  void _hit(Offset p) {
    final radius = widget.size / 9;
    for (var i = 0; i < 9; i++) {
      if (!_dots.contains(i) && (p - _center(i)).distance <= radius) {
        // Passing straight over a middle dot joins it too, as on Android.
        if (_dots.isNotEmpty) {
          final a = _dots.last;
          final mid = (a + i) ~/ 2;
          final rowA = a ~/ 3, colA = a % 3, rowB = i ~/ 3, colB = i % 3;
          if ((rowA + rowB).isEven && (colA + colB).isEven && !_dots.contains(mid) && mid != a) {
            _dots.add(mid);
          }
        }
        _dots.add(i);
        break;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = widget.error ? c.danger : c.acc;
    return Semantics(
      label: 'Графический ключ: проведите пальцем по точкам',
      child: GestureDetector(
        onPanStart: (d) => setState(() {
          _dots.clear();
          _finger = d.localPosition;
          _hit(d.localPosition);
        }),
        onPanUpdate: (d) => setState(() {
          _finger = d.localPosition;
          _hit(d.localPosition);
        }),
        onPanEnd: (_) {
          final dots = List<int>.of(_dots);
          setState(() {
            _finger = null;
            _dots.clear();
          });
          if (dots.isNotEmpty) widget.onComplete(dots);
        },
        child: CustomPaint(
          size: Size.square(widget.size),
          painter: _PatternPainter(
            dots: List.of(_dots),
            finger: _finger,
            center: _center,
            line: color,
            dot: c.muted,
            active: color,
          ),
        ),
      ),
    );
  }
}

class _PatternPainter extends CustomPainter {
  _PatternPainter({
    required this.dots,
    required this.finger,
    required this.center,
    required this.line,
    required this.dot,
    required this.active,
  });

  final List<int> dots;
  final Offset? finger;
  final Offset Function(int) center;
  final Color line;
  final Color dot;
  final Color active;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = line.withValues(alpha: .7)
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (var i = 1; i < dots.length; i++) {
      canvas.drawLine(center(dots[i - 1]), center(dots[i]), stroke);
    }
    if (dots.isNotEmpty && finger != null) canvas.drawLine(center(dots.last), finger!, stroke);
    for (var i = 0; i < 9; i++) {
      final on = dots.contains(i);
      if (on) canvas.drawCircle(center(i), 22, Paint()..color = active.withValues(alpha: .18));
      canvas.drawCircle(center(i), on ? 9 : 7, Paint()..color = on ? active : dot);
    }
  }

  @override
  bool shouldRepaint(_PatternPainter old) => true;
}
