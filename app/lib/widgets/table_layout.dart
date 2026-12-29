import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Where a point goes when the screen is not exactly 700 x 393: the share of the
/// spare width ([x]) and height ([y]) it moves by.
class Anchor {
  final double x, y;
  const Anchor(this.x, this.y);

  static const drawPile = Anchor(0, 0);
  static const center = Anchor(.5, .5); // discard pile and ring
  static const leftSeat = Anchor(0, .5);
  static const topSeat = Anchor(.5, 0);
  static const rightSeat = Anchor(1, .5);
}

/// One opponent's place, in design coordinates. The hand is arched around the
/// avatar, on the side toward the middle of the table.
class SeatSpec {
  final Offset avatar; // centre
  final Anchor anchor;
  final double cardWidth, scale;

  /// How far above its arc the hand is held, leaving room under it.
  final double fanLift;

  /// The side of the avatar the hand is on (0 is right, a quarter turn is
  /// down) and how far round it seven cards go to either side.
  final double facing, sweep;
  const SeatSpec(
    this.avatar,
    this.anchor, {
    required this.facing,
    required this.sweep,
    this.cardWidth = 32,
    this.scale = 1,
    this.fanLift = 0,
  });

  /// From the edge of the avatar to the middle of each card.
  static const fanGap = 30.0;

  // the side seats share the table centre's height; their hands stand round the
  // lower, inner side of the avatar
  static const _side = 30 * math.pi / 180;
  static const left = SeatSpec(
    Offset(63, TableLayout.seatY),
    Anchor.leftSeat,
    facing: 32 * math.pi / 180,
    sweep: _side,
  );
  static const right = SeatSpec(
    Offset(637, TableLayout.seatY),
    Anchor.rightSeat,
    facing: 148 * math.pi / 180,
    sweep: _side,
  );

  // smaller, so the hand fits between them and the discard pile
  static SeatSpec _top(double x) => SeatSpec(
    Offset(x, 38),
    Anchor.topSeat,
    facing: math.pi / 2,
    sweep: 55 * math.pi / 180,
    cardWidth: 28,
    scale: .75,
    fanLift: 5.5,
  );

  /// Seats for [m] opponents, in turn order (from my left, clockwise).
  static List<SeatSpec> forOpponents(int m) => switch (m) {
    <= 0 => const [],
    1 => [_top(350)],
    2 => const [left, right],
    3 => [left, _top(350), right],
    4 => [left, _top(235), _top(465), right],
    _ => [left, _top(200), _top(350), _top(500), right],
  };
}

/// Converts the 700 x 393 design space to screen pixels inside the safe area.
class TableLayout {
  static const design = Size(700, 393);
  static const barH = 146.0; // the bar under the table: my seat + hand
  /// The one table centre: discard pile, arrows, side seats and my hand.
  static const centerX = 350.0, centerY = 183.3;

  /// The side seats' height: a little above the pile's.
  static const seatY = 180.0;
  static const tableCenter = Offset(centerX, centerY);

  /// The "+4" owed, beside the discard pile.
  static const badge = Offset(420, 143.3);

  final Size screen;
  final EdgeInsets safe;
  const TableLayout(this.screen, this.safe);

  double get _w => screen.width - safe.horizontal;
  double get _h => screen.height - safe.vertical;
  double get k => math.min(_w / design.width, _h / design.height);
  double get extraX => _w / k - design.width;
  double get extraY => _h / k - design.height;

  Offset map(Offset p, Anchor a) => Offset(
    safe.left + (p.dx + a.x * extraX) * k,
    safe.top + (p.dy + a.y * extraY) * k,
  );

  List<Offset> quad(List<Offset> q, Anchor a) => [for (final p in q) map(p, a)];

  /// A spot for something [r] px in radius, next to an avatar [half] px from
  /// its middle to its edge, on the side toward the table and wholly on it.
  Offset onFelt(Offset avatar, double half, double r) {
    final mid = screen.center(Offset.zero);
    // inside the rim of the oval that table_background.dart draws
    final a = screen.width / 2 - 37 * k, b = screen.height / 2 - 26 * k;
    bool on(Offset p) {
      double out(double v) => math.pow(v.abs(), 2.6).toDouble();
      return [Offset(r, 0), Offset(-r, 0), Offset(0, r), Offset(0, -r)].every((
        d,
      ) {
        final q = p + d - mid;
        return out(q.dx / a) + out(q.dy / b) <= 1;
      });
    }

    final to = map(tableCenter, Anchor.center) - avatar;
    final step = to / to.distance;
    var at = avatar + step * (half + r + 6 * k);
    for (var i = 0; i < 100 && !on(at); i++) {
      at += step * 4;
    }
    return at;
  }

  // ---- my own seat and the UNO button, both in the bottom bar ----
  double get avatar => 71 * .7 * k; // 30% under the first design
  double get myLeft => 36 * k;
  double get mySeatW => avatar + 16;
  double get unoSize => math.min(94 * k, barH - 8);
  Offset get myAvatar => Offset(
    safe.left + myLeft + mySeatW / 2,
    screen.height - safe.bottom - barH / 2 - 9,
  );
}
