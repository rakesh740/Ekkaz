import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Whose turn it is: an off-white wedge lying on the table just outside the
/// ring, pointing at that player's hand. It slides round the ring, the way play
/// goes, to each new player. Fills the table.
class TurnMarker extends StatefulWidget {
  final bool visible;

  /// From the middle of the ring toward the hand, on screen: 0 is right, a
  /// quarter turn is down.
  final double angle;
  final bool clockwise; // the way play goes
  final Offset center; // of the ring
  final double k; // screen px per design px
  final double maxY; // lower than this the hand would cover it
  final Duration slide;
  const TurnMarker({
    super.key,
    required this.visible,
    required this.angle,
    required this.clockwise,
    required this.center,
    required this.k,
    required this.maxY,
    required this.slide,
  });

  /// How far from the middle of the ring it lies, in design px: sideways, and
  /// below and above (the table is tipped, so those differ).
  static const sideways = 134.0, below = 88.6, above = 71.4;

  /// Across its base, from base to point, and how thick it is.
  static const width = 32.75, depth = 14.74, side = 1.64;
  static const flatten = .92;

  /// How far it leans toward the hand while it waits.
  static const nudge = 2.73;

  /// Where it lies for a hand in the direction [angle].
  static Offset spot(double angle, Offset center, double k, double maxY) {
    final dx = math.cos(angle), dy = math.sin(angle);
    final x = dx / sideways, y = dy / (dy > 0 ? below : above);
    final reach = k / math.sqrt(x * x + y * y);
    final at = center + Offset(dx, dy) * reach;
    return Offset(at.dx, math.min(at.dy, maxY));
  }

  @override
  State<TurnMarker> createState() => _TurnMarkerState();
}

class _TurnMarkerState extends State<TurnMarker> with TickerProviderStateMixin {
  late final AnimationController _slide = AnimationController(
    vsync: this,
    value: 1,
  );
  late final AnimationController _wait = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );
  late double _from = widget.angle, _to = widget.angle;

  double get _now =>
      _from + (_to - _from) * Curves.easeInOut.transform(_slide.value);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.disableAnimationsOf(context) ? _wait.stop() : _wait.repeat();
  }

  @override
  void didUpdateWidget(covariant TurnMarker old) {
    super.didUpdateWidget(old);
    if (!widget.visible || !old.visible || widget.slide == Duration.zero) {
      // nothing to slide from: it appears where it belongs
      _from = _to = widget.angle;
      _slide.value = 1;
      return;
    }
    if (old.angle == widget.angle) return;
    final at = _now;
    final way = widget.clockwise ? 1 : -1;
    var turn = ((widget.angle - at) * way) % (2 * math.pi);
    if (turn > 2 * math.pi - .01) turn = 0;
    _from = at;
    _to = at + way * turn;
    _slide
      ..duration = widget.slide
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _slide.dispose();
    _wait.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible) return const SizedBox.shrink();
    final box = (TurnMarker.width + 12) * widget.k;
    return AnimatedBuilder(
      animation: Listenable.merge([_slide, _wait]),
      builder: (_, _) {
        final angle = _now;
        final lean = _wait.value < .45
            ? math.sin(_wait.value / .45 * math.pi)
            : 0.0;
        final at =
            TurnMarker.spot(angle, widget.center, widget.k, widget.maxY) +
            Offset(math.cos(angle), math.sin(angle)) *
                (TurnMarker.nudge * widget.k * lean);
        return Stack(
          children: [
            Positioned(
              left: at.dx - box / 2,
              top: at.dy - box / 2,
              width: box,
              height: box,
              // no label: one that moved every frame would keep screen readers
              // from ever seeing the screen settle
              child: IgnorePointer(
                child: CustomPaint(painter: _Wedge(angle, widget.k)),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Wedge extends CustomPainter {
  final double angle, k;
  const _Wedge(this.angle, this.k);

  /// A triangle pointing down, with rounded corners.
  static Path _triangle(double w, double h, double round) {
    final corners = [
      Offset(-w / 2, -h / 2),
      Offset(w / 2, -h / 2),
      Offset(0, h / 2),
    ];
    final path = Path();
    for (var i = 0; i < 3; i++) {
      final c = corners[i];
      Offset toward(Offset o) => c + (o - c) / (o - c).distance * round;
      final a = toward(corners[(i + 2) % 3]), b = toward(corners[(i + 1) % 3]);
      i == 0 ? path.moveTo(a.dx, a.dy) : path.lineTo(a.dx, a.dy);
      path.quadraticBezierTo(c.dx, c.dy, b.dx, b.dy);
    }
    return path..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.center(Offset.zero);
    // turned to point at the hand, then flattened onto the table
    final face = _triangle(TurnMarker.width * k, TurnMarker.depth * k, 3 * k)
        .transform(
          (Matrix4.translationValues(mid.dx, mid.dy, 0)
                ..multiply(Matrix4.diagonal3Values(1, TurnMarker.flatten, 1))
                ..multiply(Matrix4.rotationZ(angle - math.pi / 2)))
              .storage,
        );
    final thick = Offset(0, TurnMarker.side * k);
    canvas.drawPath(
      face.shift(thick * 2.2),
      Paint()
        ..color = const Color(0x660E1705)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 2 * k),
    );
    final under = Paint()..color = const Color(0xFF96A08C);
    canvas.drawPath(face.shift(thick), under);
    canvas.drawPath(face.shift(thick / 2), under);
    canvas.drawPath(face, Paint()..color = const Color(0xFFE2E8DC));
    canvas.drawPath(
      face,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1 * k
        ..color = const Color(0xFFFFFFFF),
    );
  }

  @override
  bool shouldRepaint(_Wedge old) => old.angle != angle || old.k != k;
}
