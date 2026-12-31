import 'dart:math' as math;
import 'dart:ui';

/// The most cards of a hand that are drawn.
const fanSpread = 5;

/// How much of a depth on the felt shows: the fans are seen from 45 degrees.
const _tip = .7;

/// Where the cards of a hand of [n] stand, [width] wide, when the hand is held
/// out toward [facing] (0 is right, a quarter turn is down): one row, evenly
/// spaced on a curve that bows out that way. Sides stay vertical. A hand held
/// from the [side] of the table is nearly straight, and faces the middle more
/// squarely.
///
/// Each card is its corners (TL TR BR BL), seen from the middle of the fan.
List<List<Offset>> fanCards(
  int n, {
  required double width,
  required double facing,
  bool side = false,
}) {
  // Turned only partly from the viewer, so that a fan held out to the side is
  // seen at three quarters rather than edge on.
  final aside = math.atan2(
    math.sin(facing - math.pi / 2),
    math.cos(facing - math.pi / 2),
  );
  final yaw = math.pi / 2 + aside * (side ? .7 : .55);
  final bow = side ? .05 : .2;
  // on screen: along the felt across the fan, and out the way it faces
  Offset across(double a) => Offset(math.sin(a), -math.cos(a) * _tip);
  final out = Offset(math.cos(yaw), math.sin(yaw) * _tip);
  final height = width * 1.35;

  // [s] is the place across the fan: -1 and 1 are the ends of a full hand
  List<Offset> card(double s) {
    final foot =
        across(yaw) * (s * width * .8) -
        out * (s * s * width * bow) +
        Offset(0, height / 2);
    final half = across(yaw - s * .2) * (width / 2);
    final up = Offset(0, height);
    return [foot - half - up, foot + half - up, foot + half, foot - half];
  }

  final shown = math.min(n, fanSpread);
  return [for (var i = 0; i < shown; i++) card((i - (shown - 1) / 2) / 2)];
}

/// The box round every corner of [cards].
Rect fanBounds(List<List<Offset>> cards) => [
  for (final quad in cards)
    for (final p in quad) Rect.fromPoints(p, p),
].reduce((a, b) => a.expandToInclude(b));

/// How far out along [facing] the middle of [cards] has to be for none of them
/// to reach into the square of half-side [half] about their owner.
double fanClearance(List<List<Offset>> cards, double facing, double half) {
  final d = Offset.fromDirection(facing);
  double dot(Offset a, Offset b) => a.dx * b.dx + a.dy * b.dy;
  var need = 0.0;
  for (final quad in cards) {
    // a card is clear as soon as any one side of it or of the square parts them
    var least = double.infinity;
    for (final side in [
      const Offset(1, 0),
      const Offset(0, 1),
      for (final e in [quad[1] - quad[0], quad[3] - quad[0]])
        Offset(-e.dy, e.dx) / e.distance,
    ]) {
      final n = dot(side, d) < 0 ? -side : side;
      if (dot(n, d) < 1e-6) continue;
      final low = quad.map((p) => dot(p, n)).reduce(math.min);
      final reach = half * (n.dx.abs() + n.dy.abs());
      least = math.min(least, (reach - low) / dot(n, d));
    }
    need = math.max(need, least);
  }
  return need;
}
