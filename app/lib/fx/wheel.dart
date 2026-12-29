import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

const wheelColors = ['red', 'yellow', 'green', 'blue'];

/// Where each colour's quarter starts, clockwise from the right.
const _start = {
  'red': math.pi,
  'yellow': -math.pi / 2,
  'green': 0.0,
  'blue': math.pi / 2,
};

/// The four-colour wheel. With [chosen], that colour floods the other quarters
/// one by one: [filled] counts from 0 to 4.
class WheelPainter extends CustomPainter {
  final Palette p;
  final String? chosen;
  final double filled;
  const WheelPainter(this.p, {this.chosen, this.filled = 0});

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    canvas.drawCircle(
      r.center,
      size.width / 2 + 5,
      Paint()..color = Colors.white,
    );
    final first = wheelColors.indexOf(chosen ?? '');
    for (var i = 0; i < 4; i++) {
      final name = wheelColors[i];
      canvas.drawArc(
        r,
        _start[name]!,
        math.pi / 2,
        true,
        Paint()..color = p.unoColor(name),
      );
      if (first < 0) continue;
      // how far round from the chosen quarter this one is
      final u = (filled - (i - first) % 4).clamp(0.0, 1.0);
      if (u > 0) {
        canvas.drawArc(
          r,
          _start[name]!,
          math.pi / 2 * u,
          true,
          Paint()..color = p.unoColor(chosen!),
        );
      }
    }
    final line = Paint()
      ..color = Colors.white
      ..strokeWidth = 4;
    canvas.drawLine(r.centerLeft, r.centerRight, line);
    canvas.drawLine(r.topCenter, r.bottomCenter, line);
  }

  @override
  bool shouldRepaint(WheelPainter old) =>
      old.chosen != chosen || old.filled != filled;
}

/// Asks for a colour on the wheel. It cannot be dismissed.
Future<String?> pickColor(BuildContext context) => showGeneralDialog<String>(
  context: context,
  barrierDismissible: false,
  barrierColor: Colors.black54,
  transitionDuration: const Duration(milliseconds: 250),
  transitionBuilder: (_, a, _, child) => ScaleTransition(
    scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack),
    child: child,
  ),
  pageBuilder: (ctx, _, _) {
    final p = Palette.of(ctx);
    final size = math.min(MediaQuery.sizeOf(ctx).shortestSide * .62, 250.0);
    final half = size / 2;
    const corner = {
      'red': Alignment.topLeft,
      'yellow': Alignment.topRight,
      'green': Alignment.bottomRight,
      'blue': Alignment.bottomLeft,
    };
    return Center(
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Choose a color',
              style: displayStyle(ctx, size: 32).copyWith(color: Colors.white),
            ),
            const SizedBox(height: 16),
            SizedBox.square(
              dimension: size,
              child: CustomPaint(
                painter: WheelPainter(p),
                child: Stack(
                  children: [
                    for (final col in wheelColors)
                      Align(
                        alignment: corner[col]!,
                        child: Semantics(
                          button: true,
                          label: 'Choose $col',
                          excludeSemantics: true,
                          onTap: () => Navigator.pop(ctx, col),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => Navigator.pop(ctx, col),
                            child: SizedBox.square(dimension: half),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  },
);
