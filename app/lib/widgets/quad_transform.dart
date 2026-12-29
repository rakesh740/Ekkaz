import 'package:flutter/widgets.dart';

/// The perspective transform that maps a box of size [s] (with its top-left at
/// the origin) onto the quad [q] = top-left, top-right, bottom-right,
/// bottom-left. Use it in a [Transform] with no alignment, on a child laid out
/// at (0, 0).
Matrix4 quadMatrix(Size s, List<Offset> q) {
  final d1 = q[1] - q[2], d2 = q[3] - q[2];
  final d3 = q[0] - q[1] + q[2] - q[3];
  final det = d1.dx * d2.dy - d2.dx * d1.dy;
  final g = (d3.dx * d2.dy - d2.dx * d3.dy) / det;
  final h = (d1.dx * d3.dy - d3.dx * d1.dy) / det;
  final u = q[1] - q[0] + q[1] * g;
  final v = q[3] - q[0] + q[3] * h;
  return Matrix4(
    u.dx / s.width,
    u.dy / s.width,
    0,
    g / s.width, //
    v.dx / s.height,
    v.dy / s.height,
    0,
    h / s.height, //
    0,
    0,
    1,
    0, //
    q[0].dx,
    q[0].dy,
    0,
    1,
  );
}
