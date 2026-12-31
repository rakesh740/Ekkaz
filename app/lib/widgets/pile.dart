import 'dart:math' as math;

import 'package:flutter/rendering.dart';

import '../net/models.dart';
import 'quad_transform.dart';
import 'table_layout.dart';

/// A card on the discard pile, with how it lies there.
class Landed {
  final int id;
  final UnoCard card;
  final double angle; // in the plane of the table
  final Offset shift; // design px
  final int turn; // from the card under it: 1 right, -1 left, 0 none under it
  const Landed(this.id, this.card, this.angle, this.shift, this.turn);
}

/// The discard pile's card, this much bigger than its base shape.
const _scale = 1.35;
const _shape = [
  Offset(1.75, -42.25),
  Offset(45.75, -16.25),
  Offset(-13.25, 41.75),
  Offset(-54.25, 11.75),
];
final _quad = [for (final p in _shape) TableLayout.tableCenter + p * _scale];

/// The discard pile on the screen: where cards rest and how they get there.
/// The resting card and the flying one both take their shape from here, so the
/// last frame of a throw is the card as it lies.
class PileSpot {
  PileSpot(TableLayout t) : _k = t.k, quad = t.quad(_quad, Anchor.center);
  final double _k;

  /// The shape of an unturned card here.
  final List<Offset> quad;

  /// The natural size of that card: as wide as the quad's top edge.
  late final Size size = () {
    final w = (quad[1] - quad[0]).distance;
    return Size(w, w * 1.5);
  }();

  /// Takes a card of [size], laid out at (0, 0), to where [o] lies when turned
  /// to [angle].
  Matrix4 matrix(Landed o, [double? angle]) {
    final c = size.center(Offset.zero);
    return Matrix4.translationValues(o.shift.dx * _k, o.shift.dy * _k, 0)
      ..multiply(quadMatrix(size, quad))
      ..multiply(Matrix4.translationValues(c.dx, c.dy, 0))
      ..multiply(Matrix4.rotationZ(angle ?? o.angle))
      ..multiply(Matrix4.translationValues(-c.dx, -c.dy, 0));
  }

  /// The middle of [o] as it lies.
  Offset middle(Landed o) =>
      MatrixUtils.transformPoint(matrix(o), size.center(Offset.zero));

  /// The corners of [o] on its way here, its middle at [at], turned to [angle].
  /// With [lay] 0 it faces the screen, [width] wide; with 1 it lies flat on the
  /// table as it will rest.
  List<Offset> flying(
    Landed o, {
    required Offset at,
    required double angle,
    required double lay,
    required double width,
    double scale = 1,
  }) {
    final turned = matrix(o, angle);
    final mid = middle(o);
    final cos = math.cos(angle), sin = math.sin(angle);
    Offset corner(double x, double y) {
      final dx = x * width / 2, dy = y * width * .75;
      final upright = Offset(dx * cos - dy * sin, dx * sin + dy * cos);
      final flat =
          MatrixUtils.transformPoint(
            turned,
            Offset((x + 1) * size.width / 2, (y + 1) * size.height / 2),
          ) -
          mid;
      return at + Offset.lerp(upright, flat, lay)! * scale;
    }

    return [corner(-1, -1), corner(1, -1), corner(1, 1), corner(-1, 1)];
  }
}
