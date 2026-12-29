import 'dart:math' as math;
import 'dart:ui';

/// This many cards spread round the arc; the rest stack on the last of them.
const fanSpread = 7;

/// How much of a circle's depth shows: the table is seen at an angle.
const _tip = .6;
const fanMaxSlope = .7;

/// How far the top and bottom edges of a card standing at [at] on its owner's
/// circle drop per pixel to the right. Its side edges stay vertical.
double fanSlope(Offset at) =>
    (-_tip * at.dx / at.dy).clamp(-fanMaxSlope, fanMaxSlope);

/// Where the middle of each card of a hand of [n] goes, seen from the middle of
/// its owner's avatar: on a circle of [radius] around it, spread about the angle
/// [facing] (0 is right, a quarter turn is down), [sweep] to either side for a
/// hand of seven.
List<Offset> fanCards(
  int n, {
  required double radius,
  required double facing,
  required double sweep,
  required double cardWidth,
}) {
  // top to bottom beside a side seat, left to right under a top one
  final turn = math.cos(facing) > .5 ? 1.0 : -1.0;
  final step = sweep * 2 / (fanSpread - 1);
  final spread = math.min(n, fanSpread);
  double angle(int i) => facing + turn * (i - (spread - 1) / 2) * step;
  final stackStep = n > fanSpread
      ? math.min(cardWidth * .02, cardWidth * .15 / (n - fanSpread))
      : 0.0;
  Offset at(int i) {
    if (i < fanSpread) return Offset.fromDirection(angle(i), radius);
    // carry straight on from the seventh, along the circle
    final last = angle(fanSpread - 1);
    return Offset.fromDirection(last, radius) +
        Offset.fromDirection(
          last + turn * math.pi / 2,
          stackStep * (i - fanSpread + 1),
        );
  }

  return [for (var i = 0; i < n; i++) at(i)];
}
