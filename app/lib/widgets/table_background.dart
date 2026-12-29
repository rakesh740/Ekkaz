import 'package:flutter/material.dart';

/// The table itself: assets/table_bg.png if there is one, otherwise plain green
/// felt.
class TableBackground extends StatelessWidget {
  final bool dark;
  const TableBackground({super.key, required this.dark});

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: Stack(
      fit: StackFit.expand,
      children: [
        Image.asset(
          'assets/table_bg.png',
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) =>
              const CustomPaint(painter: _FeltPainter(), size: Size.infinite),
        ),
        if (dark) const ColoredBox(color: Color(0x73041024)),
      ],
    ),
  );
}

/// One green felt covering the whole screen, a little darker towards the edges.
class _FeltPainter extends CustomPainter {
  const _FeltPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    canvas.drawRect(
      r,
      Paint()
        ..shader = const RadialGradient(
          radius: .9,
          colors: [Color(0xFF23804A), Color(0xFF155C33)],
        ).createShader(r),
    );
  }

  @override
  bool shouldRepaint(_FeltPainter old) => false;
}
