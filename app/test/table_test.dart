import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ekkaz_app/widgets/fan.dart';
import 'package:ekkaz_app/widgets/quad_transform.dart';
import 'package:ekkaz_app/widgets/table_layout.dart';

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

  test('fan maths: upright cards in one row', () {
    List<List<Offset>> fan(int n, [double facing = math.pi / 2]) =>
        fanCards(n, width: 40, facing: facing);
    for (var n = 0; n <= 20; n++) {
      expect(fan(n), hasLength(math.min(n, 5)), reason: '$n');
    }
    for (final facing in [0.0, math.pi / 4, math.pi / 2, math.pi]) {
      for (final q in fan(5, facing)) {
        expect(q[0].dx, closeTo(q[3].dx, 1e-9)); // sides vertical
        expect(q[1].dx, closeTo(q[2].dx, 1e-9));
        expect(q[1].dx, greaterThan(q[0].dx)); // never edge on
      }
    }
    // one row: toward the viewer the feet follow a single shallow curve
    final feet = [for (final q in fan(5)) (q[2].dy + q[3].dy) / 2];
    expect(feet[2] - feet[0], inInclusiveRange(1, 8));
    expect(feet[0], closeTo(feet[4], 1e-9));
    // from the side of the table it is nearly straight
    double bend(bool side) {
      final q = fanCards(5, width: 40, facing: 0, side: side);
      Offset foot(int i) => (q[i][3] + q[i][2]) / 2;
      final a = foot(0), b = foot(4), m = foot(2);
      final line = b - a;
      final to = m - a;
      return (line.dx * to.dy - line.dy * to.dx).abs() / line.distance;
    }

    expect(bend(true), lessThan(bend(false) / 2));
    // held to the side it is narrower across than held toward the viewer
    double across(double facing) =>
        fan(1, facing).single[1].dx - fan(1, facing).single[0].dx;
    expect(across(0), lessThan(across(math.pi / 2) * .75));
    // the left hand's feet rise to the right, the right hand's fall
    double rise(double facing) =>
        fan(1, facing).single[2].dy - fan(1, facing).single[3].dy;
    expect(rise(0), lessThan(0));
    expect(rise(math.pi), greaterThan(0));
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
