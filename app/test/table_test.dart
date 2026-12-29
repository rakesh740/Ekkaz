import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uno_app/widgets/fan.dart';
import 'package:uno_app/widgets/quad_transform.dart';
import 'package:uno_app/widgets/table_layout.dart';

const _piles = [
  [Offset(83, 60), Offset(123, 53), Offset(157, 82), Offset(117, 100)],
  [Offset(353, 159), Offset(397, 185), Offset(338, 243), Offset(297, 213)],
];

void main() {
  test('quadMatrix maps the card corners onto every quad', () {
    const s = Size(48, 72);
    final corners = [
      Offset.zero,
      Offset(s.width, 0),
      Offset(s.width, s.height),
      Offset(0, s.height),
    ];
    const quads = _piles;
    for (final q in quads) {
      final matrix = quadMatrix(s, q);
      for (var c = 0; c < 4; c++) {
        final got = MatrixUtils.transformPoint(matrix, corners[c]);
        expect((got - q[c]).distance, lessThan(.01), reason: '$q corner $c');
      }
    }
  });

  test('seats per number of opponents', () {
    for (var m = 0; m <= 5; m++) {
      expect(SeatSpec.forOpponents(m), hasLength(m));
    }
  });

  test('fan maths for 0, 1, 2, 7, 8 and 20 cards', () {
    const fanSweep = math.pi / 4;
    List<Offset> fan(int n, [double facing = 0]) => fanCards(
      n,
      radius: 100,
      facing: facing,
      sweep: fanSweep,
      cardWidth: 40,
    );
    expect(fan(0), isEmpty);
    expect(fan(1).single, const Offset(100, 0));
    for (final p in [...fan(2), ...fan(7)]) {
      expect(p.distance, closeTo(100, 1e-9)); // on the circle
    }

    final seven = fan(7);
    expect(seven.first.direction, closeTo(-fanSweep, 1e-9));
    expect(seven.last.direction, closeTo(fanSweep, 1e-9));
    for (final n in [8, 20]) {
      expect(fan(n), hasLength(n));
      expect(fan(n).sublist(0, 7), seven);
    }
    double past(int n) => (fan(n).last - seven.last).distance;
    expect(past(8), closeTo(.8, 1e-9)); // .02 of the card
    expect(past(20), closeTo(6, 1e-9)); // .15, the cap
    expect(past(60), closeTo(6, 1e-9));

    // top to bottom beside a side seat, left to right under a top one
    expect(fan(7, math.pi).first.dy, lessThan(0));
    expect(fan(7, math.pi).first.dx, lessThan(0));
    expect(fan(7, math.pi / 2).first.dx, lessThan(0));
    expect(fan(7, math.pi / 2).first.dy, greaterThan(0));

    // standing cards: the bottom edge follows the curve
    expect(fanSlope(const Offset(0, 100)), 0); // level under the owner
    expect(fanSlope(const Offset(70, 70)), lessThan(0)); // rises to the right
    expect(fanSlope(const Offset(-70, 70)), greaterThan(0));
    expect(fanSlope(const Offset(100, 1)), -fanMaxSlope);
  });

  test('layout maps the design space into the safe area', () {
    const t = TableLayout(Size(1440, 786), EdgeInsets.only(left: 40));
    expect(t.k, 2);
    expect(t.extraX, 0);
    expect(t.map(const Offset(10, 20), Anchor.center), const Offset(60, 40));
    const wide = TableLayout(Size(900, 393), EdgeInsets.zero);
    expect(wide.map(Offset.zero, Anchor.rightSeat).dx, 200);
    expect(wide.map(Offset.zero, Anchor.topSeat).dx, 100);
  });
}
