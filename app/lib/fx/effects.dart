import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../net/models.dart';
import '../theme.dart';
import '../widgets/uno_card_view.dart';
import 'fx.dart';
import 'wheel.dart';

const gold = Color(0xFFFFC53D);
const orange = Color(0xFFFF8A1F);

/// The part of t that runs from [a] to [b], as 0..1.
double _part(double t, double a, double b) =>
    ((t - a) / (b - a)).clamp(0.0, 1.0);

/// What sits behind a shape of colour [c]: white, but dark behind yellow,
/// which hardly shows on white.
Color _backing(Color c) =>
    c == Palette.lightYellow ? const Color(0xFF1A1410) : Colors.white;

/// An impact: from 200% down to 100% in the first [ms] milliseconds, dipping
/// past it before it settles.
double slam(double t, int total, [int ms = 250]) =>
    2 - Curves.easeOutBack.transform(_part(t, 0, ms / total));

/// From [a] to [b] along a curve that bows [lift] px upward.
Offset arc(Offset a, Offset b, double t, [double lift = 60]) {
  final top = Offset((a.dx + b.dx) / 2, math.min(a.dy, b.dy) - lift);
  return a * ((1 - t) * (1 - t)) + top * (2 * t * (1 - t)) + b * (t * t);
}

/// [child] centred on [at].
Widget _at(
  Offset at,
  Widget child, {
  double scale = 1,
  double angle = 0,
  double opacity = 1,
}) => Positioned(
  left: at.dx,
  top: at.dy,
  child: FractionalTranslation(
    translation: const Offset(-.5, -.5),
    child: Opacity(
      opacity: opacity.clamp(0.0, 1.0),
      child: Transform.rotate(
        angle: angle,
        child: Transform.scale(scale: math.max(0, scale), child: child),
      ),
    ),
  ),
);

Widget _layers(List<Widget> children) => Positioned.fill(
  child: Stack(clipBehavior: Clip.none, children: children),
);

/// Heavy text with a dark outline, readable on any card or felt.
Widget fxText(String text, double size, Color color, {Color? edge}) {
  TextStyle style(Paint? stroke, Color? fill) => GoogleFonts.dmSans(
    fontSize: size,
    height: 1,
    fontWeight: FontWeight.w900,
    fontStyle: FontStyle.italic,
    color: fill,
    foreground: stroke,
    decoration: TextDecoration.none,
  );
  return Stack(
    children: [
      Text(
        text,
        style: style(
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = size * .2
            ..color = edge ?? _backing(color),
          null,
        ),
      ),
      Text(text, style: style(null, color)),
    ],
  );
}

Widget _disc(double size, Color color) => Container(
  width: size,
  height: size,
  decoration: BoxDecoration(
    shape: BoxShape.circle,
    gradient: RadialGradient(
      colors: [color, color.withValues(alpha: 0)],
      stops: const [.45, 1],
    ),
  ),
);

extension Effects on Fx {
  /// The deck splits, riffles, bridges, squares up and goes to the draw pile.
  Future<void> shuffle(Offset center, Offset pile, double width) {
    var sparkled = false;
    const n = 14;
    return run(
      2000,
      (t) {
        final split = Curves.easeOut.transform(_part(t, 0, .15));
        final merge = _part(t, .15, .45);
        final bridge = math.sin(_part(t, .45, .65) * math.pi);
        final go = Curves.easeInOut.transform(_part(t, .8, 1));
        return _layers([
          for (var i = 0; i < n; i++)
            () {
              final side = i.isEven ? -1.0 : 1.0;
              final m = Curves.easeInOut.transform(
                _part(merge, i * .04, i * .04 + .45),
              );
              final spread = split * (1 - m);
              final x = side * width * 1.15 * spread;
              // the bridge: the middle of the deck bows up
              final y =
                  -i * 1.2 -
                  math.sin(m * math.pi) * 24 -
                  bridge * 34 * math.sin((i + .5) / n * math.pi);
              final at = center + Offset(x + bridge * (i - n / 2) * 2.5, y);
              return _at(
                Offset.lerp(at, pile, go)!,
                UnoCardView(back: true, width: width, shadow: i == 0),
                angle: side * .2 * spread + bridge * (i - n / 2) * .03,
                scale: 1 - .35 * go,
                opacity: 1 - _part(t, .95, 1),
              );
            }(),
        ]);
      },
      onTick: (t) {
        if (t >= .72 && !sparkled) {
          sparkled = true;
          particles.burst(center, gold, count: 46);
        }
      },
    );
  }

  /// Cards spin out of [from] 70 ms apart. [onLand] gets each index on arrival.
  Future<void> deal(
    Offset from,
    List<Offset> targets,
    double width,
    void Function(int i) onLand,
  ) {
    const gap = 70, flight = 350;
    if (targets.isEmpty) return Future.value();
    final total = gap * (targets.length - 1) + flight;
    var landed = 0;
    return run(
      total,
      (t) => _layers([
        for (var i = 0; i < targets.length; i++)
          if (_part(t * total, i * gap * 1.0, i * gap + flight * 1.0)
              case final u when u > 0 && u < 1)
            _at(
              arc(from, targets[i], Curves.easeOut.transform(u), 30),
              UnoCardView(back: true, width: width),
              angle: (1 - u) * math.pi * 2,
              scale: 1 - .2 * u,
            ),
      ]),
      onTick: (t) {
        while (landed < targets.length && t * total >= landed * gap + flight) {
          onLand(landed++);
        }
      },
    );
  }

  /// Lift, grow, and arc onto the pile, landing turned by [angle].
  Future<void> playCard(
    UnoCard card,
    Rect from,
    Rect to, {
    required double width,
    required double toWidth,
    double angle = 0,
  }) {
    final lifted = from.center - const Offset(0, 22);
    return run(400, (t) {
      final up = Curves.easeOut.transform(_part(t, 0, .25));
      final fly = Curves.easeInOutCubic.transform(_part(t, .25, 1));
      final at = fly == 0
          ? Offset.lerp(from.center, lifted, up)!
          : arc(lifted, to.center, fly);
      final end = toWidth / width;
      return _at(
        at,
        UnoCardView(card: card, width: width),
        scale: (1 + .35 * up) * (1 - fly) + end * fly,
        angle: angle * fly + math.sin(fly * math.pi) * .3,
      );
    });
  }

  /// [n] cards arc from the draw pile to [to], one by one.
  Future<void> drawCards(
    int n,
    Offset from,
    Offset to,
    double width,
    void Function() onLand,
  ) {
    const flight = 350;
    final gap = n <= 1 ? 0 : math.min(200, 1000 ~/ (n - 1));
    final total = flight + gap * (n - 1);
    var landed = 0;
    return run(
      total,
      (t) => _layers([
        for (var i = 0; i < n; i++)
          if (_part(t * total, i * gap * 1.0, i * gap + flight * 1.0)
              case final u when u > 0 && u < 1)
            _at(
              arc(from, to, Curves.easeInOutCubic.transform(u)),
              UnoCardView(back: true, width: width),
              angle: (i.isEven ? -1 : 1) * .6 * math.sin(u * math.pi),
              scale: 1.15 - .25 * u,
            ),
      ]),
      onTick: (t) {
        while (landed < n && t * total >= landed * gap + flight) {
          landed++;
          onLand();
        }
      },
    );
  }

  /// A gold light sweeps to the next player, whose avatar glows.
  Future<void> turnTrail(Offset from, Rect to) => run(500, (t) {
    final head = Curves.easeInOut.transform(_part(t, 0, .65));
    final pop = _part(t, .6, 1);
    return _layers([
      for (var i = 0; i < 12; i++)
        if (head - i * .035 >= 0 && pop < 1)
          _at(
            arc(from, to.center, head - i * .035, 40),
            _disc(26.0 - i * 1.6, gold),
            opacity: (1 - i / 12) * (1 - pop),
          ),
      if (pop > 0)
        _at(
          to.center,
          Container(
            width: to.width,
            height: to.height,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(to.width * .2),
              border: Border.all(color: gold, width: 4),
              boxShadow: const [BoxShadow(color: gold, blurRadius: 18)],
            ),
          ),
          scale: 1 + .5 * Curves.easeOut.transform(pop),
          opacity: 1 - pop,
        ),
    ]);
  });

  /// A giant "blocked" slams onto the pile, then a badge stamps the victim.
  Future<void> skip(Color color, Offset pile, Offset victim, double k) {
    var hit = false, stamped = false;
    Widget icon(double size) => Container(
      decoration: BoxDecoration(
        color: _backing(color),
        shape: BoxShape.circle,
        boxShadow: const [BoxShadow(blurRadius: 12, color: Colors.black45)],
      ),
      child: Icon(Icons.block_rounded, size: size, color: color),
    );
    return run(
      1300,
      (t) {
        final second = _part(t, .55, 1);
        return _layers([
          if (t < .7)
            _at(
              pile,
              icon(130 * k),
              scale: slam(t, 1300),
              opacity: 1 - _part(t, .5, .7),
            ),
          if (second > 0)
            _at(
              victim,
              icon(56 * k),
              scale: slam(second, 585),
              angle: math.sin(second * 26) * .25 * (1 - second),
              opacity: 1 - _part(second, .8, 1),
            ),
        ]);
      },
      onTick: (t) {
        if (t >= .15 && !hit) {
          hit = true;
          particles.burst(pile, color, count: 26);
        }
        if (t >= .7 && !stamped) {
          stamped = true;
          particles.burst(victim, color, count: 16, speed: 160);
        }
      },
    );
  }

  /// A pulse of swapping arrows while the ring turns round.
  Future<void> reverse(Color color, Offset pile, double k) => run(
    600,
    (t) => _layers([
      _at(
        pile,
        Container(
          decoration: BoxDecoration(
            color: _backing(color),
            shape: BoxShape.circle,
            boxShadow: const [BoxShadow(blurRadius: 12, color: Colors.black45)],
          ),
          child: Icon(Icons.swap_horiz_rounded, size: 96 * k, color: color),
        ),
        scale: slam(t, 600),
        angle: Curves.easeInOut.transform(t) * math.pi,
        opacity: 1 - _part(t, .75, 1),
      ),
    ]),
  );

  /// The wheel pops, the chosen colour floods it piece by piece, then its name.
  Future<void> wild(Palette p, String color, Offset center, double k) {
    var burst = false;
    return run(
      1800,
      (t) {
        final flood = _part(t, .2, .65) * 4;
        final name = _part(t, .65, 1);
        return _layers([
          _at(
            center,
            SizedBox.square(
              dimension: 170 * k,
              child: CustomPaint(
                painter: WheelPainter(p, chosen: color, filled: flood),
              ),
            ),
            scale: Curves.easeOutBack.transform(_part(t, 0, .2)),
            angle: (1 - _part(t, 0, .3)) * -1.6,
            opacity: 1 - _part(t, .92, 1),
          ),
          if (name > 0)
            _at(
              center,
              fxText(color.toUpperCase(), 46 * k, p.unoColor(color)),
              scale: slam(name, 630),
              opacity: 1 - _part(t, .92, 1),
            ),
        ]);
      },
      onTick: (t) {
        if (t >= .65 && !burst) {
          burst = true;
          particles.burst(center, p.unoColor(color));
        }
      },
    );
  }

  /// "+2" / "+4" punching in over an orange orb, with chevrons rising.
  Future<void> penalty(int n, Color color, Offset at, double k) {
    var burst = false;
    return run(
      1400,
      (t) {
        final fade = 1 - _part(t, .85, 1);
        return _layers([
          _at(
            at,
            _disc(120 * k, orange),
            scale: slam(t, 1400) * (1 + .08 * math.sin(t * 22)),
            opacity: fade,
          ),
          for (var i = 0; i < 3; i++)
            () {
              final u = (t * 2 + i / 3) % 1;
              return _at(
                at + Offset(0, (30 - 70 * u) * k),
                Icon(
                  Icons.keyboard_double_arrow_up_rounded,
                  size: 34 * k,
                  color: Colors.white,
                ),
                opacity: (1 - u) * fade,
              );
            }(),
          _at(
            at,
            fxText('+$n', 50 * k, color),
            scale: slam(t, 1400),
            opacity: fade,
          ),
        ]);
      },
      onTick: (t) {
        if (t >= .12 && !burst) {
          burst = true;
          particles.burst(at, orange, count: 24);
        }
      },
    );
  }

  /// A starburst behind "ENO!", which shrinks and sticks to the avatar.
  Future<void> lastCard(Offset at, Offset avatar, double k) => run(1000, (t) {
    final go = Curves.easeInCubic.transform(_part(t, .65, 1));
    return _layers([
      _at(
        at,
        SizedBox.square(
          dimension: 150 * k,
          child: const CustomPaint(painter: _Starburst()),
        ),
        scale: Curves.easeOutBack.transform(_part(t, 0, .25)),
        angle: t * .9,
        opacity: 1 - _part(t, .6, .75),
      ),
      _at(
        arc(at, avatar, go, 30),
        fxText('ENO!', 44 * k, const Color(0xFFE81C16)),
        scale: slam(t, 1000) * (1 - .65 * go),
        angle: -.12,
      ),
    ]);
  });

  /// "Caught!" stamped on the player who forgot.
  Future<void> caught(Offset at, double k) => run(
    800,
    (t) => _layers([
      _at(
        at,
        fxText('Caught!', 36 * k, const Color(0xFFD51A12)),
        scale: slam(t, 800),
        angle: -.22,
        opacity: 1 - _part(t, .85, 1),
      ),
    ]),
  );

  /// The table tips and pushes in for the winning card, then eases back.
  Future<void> winningCard() async {
    try {
      await run(
        800,
        (_) => const SizedBox.shrink(),
        onTick: (t) => camera.value = math.sin(t * math.pi),
      );
    } finally {
      camera.value = 0;
    }
  }

  /// A word across a gold band.
  Future<void> banner(String text, Offset at) => run(
    1100,
    (t) => _layers([
      _at(
        at,
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 10),
          decoration: BoxDecoration(
            color: gold,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: const [BoxShadow(blurRadius: 16, color: Colors.black38)],
          ),
          child: fxText(text, 38, const Color(0xFF8A3B00)),
        ),
        scale: slam(t, 1100),
        opacity: 1 - _part(t, .8, 1),
      ),
    ]),
  );

  /// A medal flies to its winner.
  Future<void> medal(int place, Offset from, Offset to) => run(
    700,
    (t) => _layers([
      _at(
        arc(from, to, Curves.easeInOutCubic.transform(t), 90),
        Icon(
          Icons.workspace_premium_rounded,
          size: 46,
          color: switch (place) {
            1 => const Color(0xFFE6B52A),
            2 => const Color(0xFFA9ADB3),
            _ => const Color(0xFFB87942),
          },
          shadows: const [Shadow(blurRadius: 8, color: Colors.black54)],
        ),
        angle: (1 - t) * math.pi * 3,
        scale: 1.6 - .6 * t,
      ),
    ]),
  );

  /// Coins stream from [from] into [to], then burst.
  Future<void> coins(Offset from, Offset to) async {
    await run(
      900,
      (t) => _layers([
        for (var i = 0; i < 14; i++)
          if (_part(t, i * .04, i * .04 + .45) case final u when u > 0 && u < 1)
            _at(
              arc(from + Offset((i % 5 - 2) * 26.0, 0), to, u, 80),
              const Icon(Icons.paid_rounded, size: 24, color: gold),
              angle: u * 6,
            ),
      ]),
    );
    if (!off) particles.burst(to, gold, count: 60, round: false);
  }
}

class _Starburst extends CustomPainter {
  const _Starburst();

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    const points = 14;
    final path = Path();
    for (var i = 0; i <= points * 2; i++) {
      final r = size.width / 2 * (i.isEven ? 1 : .62);
      final a = i * math.pi / points;
      final p = c + Offset(math.cos(a), math.sin(a)) * r;
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path, Paint()..color = const Color(0xFFFFE23F));
  }

  @override
  bool shouldRepaint(_Starburst old) => false;
}
