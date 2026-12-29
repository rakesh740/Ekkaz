import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'table_layout.dart';

/// What the game is played on: assets/table_bg.png if there is one, otherwise
/// an oval felt table in a dim, out-of-focus room.
class TableBackground extends StatelessWidget {
  final bool dark;

  /// False for the room on its own, shown while the phone is still turning.
  final bool table;
  const TableBackground({super.key, required this.dark, this.table = true});

  /// What is seen until the room has been drawn.
  static const night = Color(0xFF140E0B);

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: night),
        Image.asset(
          'assets/table_bg.png',
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _Scene(table: table),
        ),
        if (dark) const ColoredBox(color: Color(0x73041024)),
      ],
    ),
  );
}

/// The room and table, drawn once for a screen size and kept as a picture: the
/// blur is too dear to paint every frame.
class _Scene extends StatefulWidget {
  final bool table;
  const _Scene({required this.table});

  @override
  State<_Scene> createState() => _SceneState();
}

class _SceneState extends State<_Scene> {
  ui.Image? _image;
  (Size, double, bool)? _drawn;

  ui.Image _draw(Size size, double ratio) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(ratio);
    final k = TableLayout(size, EdgeInsets.zero).k;
    _room(canvas, size, k);
    if (widget.table) _table(canvas, size, k);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(
      (size.width * ratio).ceil(),
      (size.height * ratio).ceil(),
    );
    picture.dispose();
    return image;
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final size = box.biggest;
      if (size.isEmpty || !size.isFinite) return const SizedBox.shrink();
      final ratio = MediaQuery.devicePixelRatioOf(context);
      final wanted = (size, ratio, widget.table);
      if (_drawn != wanted) {
        _image?.dispose();
        _image = _draw(size, ratio);
        _drawn = wanted;
      }
      return RawImage(image: _image, fit: BoxFit.fill);
    },
  );
}

/// A cosy room at night, well out of focus: a window, a lamp, shelves, a plant.
void _room(Canvas canvas, Size size, double k) {
  final all = Offset.zero & size;
  final w = size.width, h = size.height;
  canvas.drawRect(
    all,
    Paint()
      ..shader = ui.Gradient.linear(Offset.zero, Offset(0, h), const [
        Color(0xFF2E1F18),
        Color(0xFF140E0B),
      ]),
  );
  canvas.saveLayer(
    all,
    Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: 7 * k, sigmaY: 7 * k),
  );
  Paint fill(Color c) => Paint()..color = c;
  void box(double x, double y, double bw, double bh, Color c) =>
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, bw, bh),
          Radius.circular(3 * k),
        ),
        fill(c),
      );
  void glow(Offset at, double r, Color c) => canvas.drawCircle(
    at,
    r,
    Paint()..shader = ui.Gradient.radial(at, r, [c, c.withValues(alpha: 0)]),
  );

  // floorboards' edge
  box(0, h * .8, w, h * .2, const Color(0xFF24170F));

  // the window: a blue night behind four panes
  box(w * .015, h * .02, w * .17, h * .42, const Color(0xFF6B4A33));
  for (var i = 0; i < 4; i++) {
    box(
      w * .025 + (i % 2) * w * .078,
      h * .04 + (i ~/ 2) * h * .192,
      w * .068,
      h * .175,
      const Color(0xFF2F4A73),
    );
  }
  glow(Offset(w * .055, h * .1), 16 * k, const Color(0xFFE8F0FF));

  // shelves of books down the right wall
  const spines = [
    Color(0xFF8C3B33),
    Color(0xFF3F6A52),
    Color(0xFFB98A3C),
    Color(0xFF3D5578),
    Color(0xFF9A6A4B),
  ];
  for (var shelf = 0; shelf < 3; shelf++) {
    final y = h * (.36 + shelf * .2);
    box(w * .86, y, w * .14, 6 * k, const Color(0xFF5A3D29));
    var x = w * .87;
    for (var i = shelf * 3; x < w - 8 * k; i++) {
      final bw = (7 + (i * 5) % 8) * k;
      final bh = h * (.09 + (i % 3) * .018);
      box(x, y - bh, bw, bh, spines[i % spines.length]);
      x += bw + 2 * k;
    }
  }

  // the lamp, and the warm pool it throws
  final lamp = Offset(w * .9, h * .1);
  glow(lamp, 150 * k, const Color(0x99FFB75A));
  canvas.drawPath(
    Path()
      ..moveTo(lamp.dx - 18 * k, lamp.dy - 16 * k)
      ..lineTo(lamp.dx + 18 * k, lamp.dy - 16 * k)
      ..lineTo(lamp.dx + 32 * k, lamp.dy + 18 * k)
      ..lineTo(lamp.dx - 32 * k, lamp.dy + 18 * k)
      ..close(),
    fill(const Color(0xFFFFD79A)),
  );

  // a potted plant in the near left corner
  final pot = Offset(w * .04, h * .93);
  for (var i = 0; i < 7; i++) {
    canvas.save();
    canvas.translate(pot.dx, pot.dy - 14 * k);
    canvas.rotate(-1.2 + i * .4);
    canvas.drawOval(
      Rect.fromLTWH(-9 * k, -64 * k, 18 * k, 62 * k),
      fill(i.isEven ? const Color(0xFF2C6043) : const Color(0xFF3B7A50)),
    );
    canvas.restore();
  }
  box(
    pot.dx - 20 * k,
    pot.dy - 16 * k,
    40 * k,
    34 * k,
    const Color(0xFF9B5A3A),
  );

  // fairy lights
  for (var i = 0; i < 9; i++) {
    glow(
      Offset(w * (.24 + i * .065), h * (.012 + .018 * math.sin(i * 1.7).abs())),
      9 * k,
      const Color(0xCCFFD27A),
    );
  }
  canvas.restore();

  // darker toward the corners
  canvas.drawRect(
    all,
    Paint()
      ..shader = ui.Gradient.radial(
        all.center,
        w * .62,
        const [Color(0x00000000), Color(0x80000000)],
        const [.55, 1],
      ),
  );
}

/// A rounded oval: fuller than an ellipse, so the seats sit on the felt.
Path _oval(Offset c, double a, double b) {
  const n = 2.6, steps = 160;
  double bend(double v) => v.sign * math.pow(v.abs(), 2 / n);
  return Path()..addPolygon([
    for (var i = 0; i < steps; i++)
      c +
          Offset(
            a * bend(math.cos(i * 2 * math.pi / steps)),
            b * bend(math.sin(i * 2 * math.pi / steps)),
          ),
  ], true);
}

/// Shadow, a raised wooden rim, the felt and a thin line round it.
void _table(Canvas canvas, Size size, double k) {
  final c = Offset(size.width / 2, size.height / 2);
  final a = size.width / 2 - 20 * k, b = size.height / 2 - 9 * k;
  final top = Offset(c.dx, c.dy - b), bottom = Offset(c.dx, c.dy + b);
  final outer = _oval(c, a, b);

  canvas.drawPath(
    outer.shift(Offset(0, 9 * k)),
    Paint()
      ..color = const Color(0xB3000000)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 12 * k),
  );
  canvas.drawPath(
    outer,
    Paint()
      ..shader = ui.Gradient.linear(
        top,
        bottom,
        const [Color(0xFF9C6A41), Color(0xFF6B4226), Color(0xFF3E2414)],
        const [0, .45, 1],
      ),
  );
  // the light catching the top of the rim
  canvas.drawPath(
    _oval(c, a - 3 * k, b - 3 * k),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3 * k
      ..shader = ui.Gradient.linear(top, bottom, const [
        Color(0x80FFE2B8),
        Color(0x14FFE2B8),
      ]),
  );

  const rim = 15.0;
  final felt = _oval(c, a - rim * k, b - rim * k);
  // the light on the felt is an oval too, so every edge of it is the edge color
  final squash = (b - rim * k) / (a - rim * k);
  canvas.drawPath(
    felt,
    Paint()
      ..shader = ui.Gradient.radial(
        c,
        a - rim * k,
        const [
          Color(0xFF739D30),
          Color(0xFF69912E),
          Color(0xFF587826),
          Color(0xFF4A661C),
        ],
        const [0, .45, .8, 1],
        TileMode.clamp,
        (Matrix4.translationValues(
          0,
          c.dy * (1 - squash),
          0,
        )..multiply(Matrix4.diagonal3Values(1, squash, 1))).storage,
      ),
  );
  // the felt lies below the rim, which shades its edge
  canvas.save();
  canvas.clipPath(felt);
  canvas.drawPath(
    felt,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9 * k
      ..color = const Color(0xFF2F4212)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 4 * k),
  );
  canvas.restore();
  canvas.drawPath(
    _oval(c, a - (rim + 11) * k, b - (rim + 11) * k),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 * k
      ..color = const Color(0x73A9C46A),
  );
}
