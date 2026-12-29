import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';
import 'effects.dart' show fxText, slam;

const wheelColors = ['red', 'yellow', 'green', 'blue'];

/// Where each colour's quarter starts, clockwise from the right.
const _start = {
  'red': math.pi,
  'yellow': -math.pi / 2,
  'green': 0.0,
  'blue': math.pi / 2,
};

/// The four-colour wheel. With [chosen], that colour floods the other quarters
/// one by one: [filled] counts from 0 to 4.
class WheelPainter extends CustomPainter {
  final Palette p;
  final String? chosen;
  final double filled;
  const WheelPainter(this.p, {this.chosen, this.filled = 0});

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    canvas.drawCircle(
      r.center,
      size.width / 2 + 5,
      Paint()..color = Colors.white,
    );
    final first = wheelColors.indexOf(chosen ?? '');
    for (var i = 0; i < 4; i++) {
      final name = wheelColors[i];
      canvas.drawArc(
        r,
        _start[name]!,
        math.pi / 2,
        true,
        Paint()..color = p.unoColor(name),
      );
      if (first < 0) continue;
      // how far round from the chosen quarter this one is
      final u = (filled - (i - first) % 4).clamp(0.0, 1.0);
      if (u > 0) {
        canvas.drawArc(
          r,
          _start[name]!,
          math.pi / 2 * u,
          true,
          Paint()..color = p.unoColor(chosen!),
        );
      }
    }
    final line = Paint()
      ..color = Colors.white
      ..strokeWidth = 4;
    canvas.drawLine(r.centerLeft, r.centerRight, line);
    canvas.drawLine(r.topCenter, r.bottomCenter, line);
  }

  @override
  bool shouldRepaint(WheelPainter old) =>
      old.chosen != chosen || old.filled != filled;
}

/// Asks for a colour on the wheel, then fills that same wheel with it. It cannot
/// be dismissed.
class ColorPicker extends StatefulWidget {
  final double speed; // of animations, 0 for none
  final ValueChanged<String> onPicked;
  final VoidCallback onFilled;
  final ValueChanged<Color>? onFlood; // the wheel is all one colour
  const ColorPicker({
    super.key,
    required this.speed,
    required this.onPicked,
    required this.onFilled,
    this.onFlood,
  });

  @override
  State<ColorPicker> createState() => _ColorPickerState();
}

class _ColorPickerState extends State<ColorPicker>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fill = AnimationController(
    vsync: this,
    duration: Duration(
      milliseconds: widget.speed > 0 ? (1400 / widget.speed).round() : 1,
    ),
  );
  String? _chosen;
  bool _flooded = false;

  @override
  void dispose() {
    _fill.dispose();
    super.dispose();
  }

  void _pick(String color) {
    if (_chosen != null) return;
    setState(() => _chosen = color);
    widget.onPicked(color);
    if (widget.speed <= 0) return widget.onFilled();
    final full = Palette.of(context).unoColor(color);
    _fill
      ..addListener(() {
        if (_flooded || _fill.value < .5) return;
        _flooded = true;
        widget.onFlood?.call(full);
      })
      ..forward().whenComplete(widget.onFilled);
  }

  static double _part(double t, double a, double b) =>
      ((t - a) / (b - a)).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final size = math.min(MediaQuery.sizeOf(context).shortestSide * .62, 250.0);
    final half = size / 2;
    const corner = {
      'red': Alignment.topLeft,
      'yellow': Alignment.topRight,
      'green': Alignment.bottomRight,
      'blue': Alignment.bottomLeft,
    };
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 250),
      builder: (_, pop, _) => AnimatedBuilder(
        animation: _fill,
        builder: (context, _) {
          final t = _fill.value;
          final name = _part(t, .5, .72);
          return Opacity(
            opacity: 1 - _part(t, .86, 1),
            child: GestureDetector(
              // nothing behind can be touched
              behavior: HitTestBehavior.opaque,
              onTap: () {},
              child: ColoredBox(
                color: Colors.black.withValues(alpha: .54 * pop),
                child: Center(
                  child: Transform.scale(
                    scale: Curves.easeOutBack.transform(pop),
                    child: Material(
                      type: MaterialType.transparency,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Opacity(
                            opacity: _chosen == null ? 1 : 0,
                            child: Text(
                              'Choose a color',
                              style: displayStyle(
                                context,
                                size: 32,
                              ).copyWith(color: Colors.white),
                            ),
                          ),
                          const SizedBox(height: 16),
                          SizedBox.square(
                            dimension: size,
                            child: Stack(
                              fit: StackFit.expand,
                              alignment: Alignment.center,
                              children: [
                                CustomPaint(
                                  painter: WheelPainter(
                                    p,
                                    chosen: _chosen,
                                    filled: _part(t, 0, .5) * 4,
                                  ),
                                ),
                                if (_chosen == null)
                                  for (final col in wheelColors)
                                    Align(
                                      alignment: corner[col]!,
                                      child: Semantics(
                                        button: true,
                                        label: 'Choose $col',
                                        excludeSemantics: true,
                                        onTap: () => _pick(col),
                                        child: GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTap: () => _pick(col),
                                          child: SizedBox.square(
                                            dimension: half,
                                          ),
                                        ),
                                      ),
                                    ),
                                if (name > 0)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                    ),
                                    child: Transform.scale(
                                      scale: slam(name, 630),
                                      // shrunk to fit: never on two lines
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: fxText(
                                          _chosen!.toUpperCase(),
                                          size * .27,
                                          p.unoColor(_chosen!),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
