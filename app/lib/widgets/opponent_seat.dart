import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'fan.dart';
import 'opponent_fan.dart';
import 'table_layout.dart';

/// One opponent: their [seat] (avatar and name), placed by [spec], with the hand
/// beside it: toward the middle for a side seat, to the left or right across
/// the table.
/// Fills the whole table.
class OpponentSeat extends StatelessWidget {
  final SeatSpec spec;
  final TableLayout t;
  final int cards;
  final Widget seat;
  final double ringGap;
  final Key fanKey; // marks the middle of the hand, for effects

  const OpponentSeat({
    super.key,
    required this.spec,
    required this.t,
    required this.cards,
    required this.seat,
    required this.ringGap,
    required this.fanKey,
  });

  /// Where the seat of [spec] is on screen: the middle of its avatar and of its
  /// hand, and the way the cards are held out. [ringGap] is the room round the
  /// avatar.
  static ({Offset avatar, Offset hand, double facing, bool side}) place(
    SeatSpec spec,
    TableLayout t,
    double ringGap,
  ) {
    final at = t.map(spec.avatar, spec.anchor);
    final size = t.avatar;
    // every hand is held out toward the middle of the table
    final facing =
        (t.map(TableLayout.tableCenter, Anchor.center) - at).direction;
    final side = spec.anchor != Anchor.topSeat;
    final full = fanCards(
      fanSpread,
      width: SeatSpec.cardWidth * t.k,
      facing: facing,
      side: side,
    );
    if (side) {
      // further out where a full hand would reach under the avatar
      final clear = fanClearance(full, facing, size / 2 - 1.5 * t.k);
      final far = math.max(size / 2 + SeatSpec.fanGap * t.k, clear);
      final hand = at + Offset.fromDirection(facing, far);
      return (avatar: at, hand: hand, facing: facing, side: side);
    }
    // across the table the hand stands beside the avatar, which leaves the felt
    // in front of it to the turn marker
    final box = fanBounds(full);
    final beside = size / 2 + ringGap + t.k;
    final hand = at + Offset(beside - box.left, -box.center.dy);
    if (!spec.swapped) {
      return (avatar: at, hand: hand, facing: facing, side: side);
    }
    final avatar = Offset(hand.dx + box.right + beside, at.dy);
    // a narrow screen has no room past the cards: both move in from the edge
    final edge = t.screen.width - t.safe.right - size / 2 - ringGap;
    final over = Offset(math.max(0.0, avatar.dx - edge), 0);
    return (
      avatar: avatar - over,
      hand: hand - over,
      facing: facing,
      side: side,
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = t.avatar;
    final seatWidth = size + 2 * ringGap;
    final w = SeatSpec.cardWidth * t.k;
    final (avatar: at, hand: middle, :facing, :side) = place(spec, t, ringGap);
    final fan = OpponentFan(
      count: cards,
      cardWidth: w,
      middle: middle - at,
      facing: facing,
      side: side,
    );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: middle.dx - w / 2,
          top: middle.dy - w * .75,
          width: w,
          height: w * 1.5,
          child: SizedBox(key: fanKey),
        ),
        Positioned(
          left: at.dx - fan.anchor.dx,
          top: at.dy - fan.anchor.dy,
          child: IgnorePointer(child: fan),
        ),
        Positioned(
          left: at.dx - seatWidth / 2,
          top: at.dy - size / 2 - ringGap,
          width: seatWidth,
          child: seat,
        ),
      ],
    );
  }
}
