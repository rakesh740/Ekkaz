import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// The animation engine: runs one effect at a time on a [FxLayer] and finds
/// real widgets on screen. The effects themselves are in effects.dart.
///
/// Nothing here may stop the game: an effect that fails or stalls is dropped.
class Fx {
  Fx(this.vsync) {
    particles = Particles(vsync);
    behind = Particles(vsync);
  }

  final TickerProvider vsync;

  /// 1, 1.5, or 0 for no animation at all.
  double speed = 1;

  /// What is being drawn right now.
  final sprites = ValueNotifier<List<Widget>>(const []);
  late final Particles particles; // over the sprites
  late final Particles behind; // under them

  /// 0..1: how far the view has pushed in toward [cameraAt].
  final camera = ValueNotifier<double>(0);
  Offset cameraAt = Offset.zero;

  final layerKey = GlobalKey();
  final _keys = <String, GlobalKey>{};
  final _running = <AnimationController>{};
  bool _disposed = false;

  bool get off => speed <= 0 || _disposed;

  /// Put on a widget so effects can find it with [rect].
  GlobalKey key(String id) => _keys.putIfAbsent(id, GlobalKey.new);

  /// Where the widget marked [id] is, in the layer's coordinates.
  Rect? rect(String id) {
    final box = _keys[id]?.currentContext?.findRenderObject();
    final layer = layerKey.currentContext?.findRenderObject();
    if (box is! RenderBox || layer is! RenderBox) return null;
    if (!box.attached || !box.hasSize || !layer.attached) return null;
    return MatrixUtils.transformRect(
      box.getTransformTo(layer),
      Offset.zero & box.size,
    );
  }

  /// Draws [build] for [ms] (at speed 1) with t going 0 to 1, then removes it.
  Future<void> run(
    int ms,
    Widget Function(double t) build, {
    void Function(double t)? onTick,
  }) async {
    if (off) return;
    final c = AnimationController(
      vsync: vsync,
      duration: Duration(microseconds: (ms * 1000 / speed).round()),
    );
    _running.add(c);
    var failed = false;
    if (onTick != null) {
      c.addListener(() {
        if (!failed) onTick(c.value);
      });
    }
    final sprite = AnimatedBuilder(
      key: UniqueKey(),
      animation: c,
      builder: (_, _) => build(c.value),
    );
    sprites.value = [...sprites.value, sprite];
    try {
      // slowed-down animations (to watch them) must not count as stalled
      await c.forward().orCancel.timeout(
        c.duration! * (2 * timeDilation) + const Duration(seconds: 1),
      );
    } on TickerCanceled {
      failed = true;
    } on TimeoutException {
      failed = true;
    } finally {
      if (_running.remove(c)) {
        sprites.value = [
          for (final w in sprites.value)
            if (w != sprite) w,
        ];
        c.dispose();
      }
    }
  }

  void dispose() {
    _disposed = true;
    for (final c in _running.toList()) {
      _running.remove(c);
      c.dispose();
    }
    particles.dispose();
    behind.dispose();
  }
}

/// Everything effects draw, above the table. Never takes a touch.
class FxLayer extends StatelessWidget {
  final Fx fx;
  const FxLayer(this.fx, {super.key});

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: RepaintBoundary(
        key: fx.layerKey,
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(painter: _ParticlePainter(fx.behind)),
            ValueListenableBuilder(
              valueListenable: fx.sprites,
              builder: (_, list, _) =>
                  Stack(clipBehavior: Clip.none, children: list),
            ),
            CustomPaint(painter: _ParticlePainter(fx.particles)),
          ],
        ),
      ),
    ),
  );
}

class _Particle {
  double x = 0, y = 0, vx = 0, vy = 0, life = 0, age = 0, size = 0;
  Color color = Colors.white;
  bool round = true;
}

/// A fixed pool of sparks and coins, drawn on one canvas. It only ticks while
/// something is alive.
class Particles extends ChangeNotifier {
  Particles(TickerProvider vsync) {
    _ticker = vsync.createTicker(_tick);
  }

  static const size = 220;
  final _pool = List.generate(size, (_) => _Particle());
  final _random = math.Random();
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  int _next = 0;

  int get alive => _pool.where((p) => p.age < p.life).length;

  /// [count] sparks (or coins, if not [round]) thrown out from [at].
  void burst(
    Offset at,
    Color color, {
    int count = 30,
    double speed = 260,
    bool round = true,
  }) {
    for (var i = 0; i < count; i++) {
      final p = _pool[_next++ % size];
      final a = _random.nextDouble() * math.pi * 2;
      final v = speed * (.35 + _random.nextDouble() * .65);
      p
        ..x = at.dx
        ..y = at.dy
        ..vx = math.cos(a) * v
        ..vy = math.sin(a) * v - speed * .4
        ..life = .5 + _random.nextDouble() * .5
        ..age = 0
        ..size = 2 + _random.nextDouble() * 3
        ..color = color
        ..round = round;
    }
    if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
    notifyListeners();
  }

  void _tick(Duration now) {
    final dt = math.min((now - _last).inMicroseconds / 1e6, .05);
    _last = now;
    var any = false;
    for (final p in _pool) {
      if (p.age >= p.life) continue;
      p
        ..age += dt
        ..vy += 520 * dt
        ..x += p.vx * dt
        ..y += p.vy * dt;
      any = true;
    }
    if (!any) _ticker.stop();
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

class _ParticlePainter extends CustomPainter {
  final Particles particles;
  _ParticlePainter(this.particles) : super(repaint: particles);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (final p in particles._pool) {
      if (p.age >= p.life) continue;
      paint.color = p.color.withValues(alpha: 1 - p.age / p.life);
      final at = Offset(p.x, p.y);
      if (p.round) {
        canvas.drawCircle(at, p.size, paint);
      } else {
        // a coin: a disc that spins as it flies
        canvas.drawOval(
          Rect.fromCenter(
            center: at,
            width: p.size * 4 * math.cos(p.age * 14).abs() + 1,
            height: p.size * 4,
          ),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_ParticlePainter old) => old.particles != particles;
}
