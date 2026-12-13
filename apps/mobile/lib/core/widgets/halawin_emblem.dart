import 'package:flutter/material.dart';

/// Compact HALAWIN emblem: geometric H, reward sparkle and teal accent.
class HalawinEmblem extends StatelessWidget {
  const HalawinEmblem({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _HalawinEmblemPainter()),
      );
}

class _HalawinEmblemPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 128, size.height / 128);

    final tile = Paint()..color = const Color(0xFF17152F);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(5, 5, 118, 118),
        const Radius.circular(31),
      ),
      tile,
    );

    final hPaint = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFFA58AFF), Color(0xFF7548E8)],
      ).createShader(const Rect.fromLTWH(20, 20, 90, 90))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 13
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final h = Path()
      ..moveTo(34, 34)
      ..lineTo(34, 94)
      ..moveTo(94, 34)
      ..lineTo(94, 94)
      ..moveTo(34, 64)
      ..lineTo(94, 64);
    canvas.drawPath(h, hPaint);

    final sparkle = Path()
      ..moveTo(91, 18)
      ..lineTo(95.8, 30.2)
      ..lineTo(108, 35)
      ..lineTo(95.8, 39.8)
      ..lineTo(91, 52)
      ..lineTo(86.2, 39.8)
      ..lineTo(74, 35)
      ..lineTo(86.2, 30.2)
      ..close();
    canvas.drawPath(sparkle, Paint()..color = const Color(0xFFFFB547));
    canvas.drawCircle(
      const Offset(34, 94),
      6,
      Paint()..color = const Color(0xFF21D4C2),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
