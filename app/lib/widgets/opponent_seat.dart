import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'opponent_fan.dart';
import 'table_layout.dart';

/// One opponent: their [seat] (avatar and name) with the hand standing round it,
/// on the side given by [spec]. Fills the whole table.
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

  @override
  Widget build(BuildContext context) {
    final at = t.map(spec.avatar, spec.anchor);
    final size = t.avatar * spec.scale;
    final seatWidth = size + 2 * ringGap;
    final fan = OpponentFan(
      count: cards,
      cardWidth: spec.cardWidth * t.k,
      radius: size / 2 + SeatSpec.fanGap * t.k,
      facing: spec.facing,
      sweep: spec.sweep,
    );

    final w = spec.cardWidth * t.k;
    final held = at - Offset(0, spec.fanLift * t.k); // what the hand arcs round
    final middle =
        held +
        Offset(math.cos(spec.facing), math.sin(spec.facing)) * fan.radius;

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
          left: held.dx - fan.anchor.dx,
          top: held.dy - fan.anchor.dy,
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
