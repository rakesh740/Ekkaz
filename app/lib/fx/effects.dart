import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../net/models.dart';
import '../theme.dart';
import '../widgets/uno_card_view.dart';
import '../widgets/pile.dart';
import '../widgets/quad_transform.dart';
import 'fx.dart';
import 'wheel.dart';

const gold = Color(0xFFFFC53D);
const _goldCore = Color(0xFFFFF3B0); // the bright middle of the turn trail
const orange = Color(0xFFFF8A1F);

/// The part of t that runs from [a] to [b], as 0..1.
double _part(double t, double a, double b) =>
    ((t - a) / (b - a)).clamp(0.0, 1.0);

/// What sits behind a shape of colour [c]: white, but dark behind yellow,
/// which hardly shows on white.
Color _backing(Color c) =>
    c == Palette.lightYellow ? const Color(0xFF1A1410) : Colors.white;

/// One bead of the turn trail: a pale core in a gold haze.
Widget _spark(double size) => Container(
  width: size,
  height: size,
  decoration: const BoxDecoration(
    shape: BoxShape.circle,
    gradient: RadialGradient(
      colors: [_goldCore, _goldCore, gold, Color(0x00FFC53D)],
      stops: [0, .3, .62, 1],
    ),
  ),
);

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

/// [child], [size] px big, bent onto the screen quad [q].
Widget _lying(Size size, List<Offset> q, Widget child) => Positioned(
  left: 0,
  top: 0,
  width: size.width,
  height: size.height,
  child: Transform(transform: quadMatrix(size, q), child: child),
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

  /// One throw: off [from] in a single move that slows into [to]'s place on
  /// the pile, spinning flat like a flicked card.
  Future<void> playCard(
    UnoCard card,
    Rect from,
    PileSpot spot,
    Landed to, {
    required double width,
  }) {
    // about one turn, in the direction it ends up turned from the card below
    final spin =
        to.turn * 2 * math.pi +
        math.atan2(math.sin(to.angle), math.cos(to.angle));
    final end = spot.middle(to);
    final face = UnoCardView(card: card, width: spot.size.width);
    return run(550, (t) {
      final u = Curves.easeOutCubic.transform(t);
      return _lying(
        spot.size,
        spot.flying(
          to,
          at: arc(from.center, end, u),
          angle: spin * u,
          // flat early, so that it spins lying down
          lay: Curves.easeInOut.transform(_part(t, 0, .5)),
          width: width,
          scale: 1 + .25 * math.sin(u * math.pi),
        ),
        face,
      );
    });
  }

  /// The first discard: off the draw pile, turning over on its way to [to].
  Future<void> flip(UnoCard card, Offset from, PileSpot spot, Landed to) {
    final end = spot.middle(to);
    return run(450, (t) {
      final u = Curves.easeInOutCubic.transform(t);
      // narrowed by clipping, like the dealt cards
      final share = (1 - 2 * u).abs();
      return _lying(
        spot.size,
        spot.flying(
          to,
          at: arc(from, end, u),
          angle: to.angle * u,
          lay: u,
          width: spot.size.width * .9,
          scale: 1 + .2 * math.sin(u * math.pi),
        ),
        ClipRect(
          clipper: _Middle(share),
          child: u < .5
              ? UnoCardView(back: true, width: spot.size.width)
              : UnoCardView(card: card, width: spot.size.width),
        ),
      );
    });
  }

  /// The "+4" badge on the pile swells and rings: cards are owed, none taken.
  Future<void> pulse(Offset at, String text, Color color) => run(
    450,
    (t) => _layers([
      _at(
        at,
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: color, width: 4),
          ),
        ),
        scale: 1 + 2 * Curves.easeOut.transform(t),
        opacity: 1 - t,
      ),
      _at(
        at,
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white, width: 2),
          ),
          child: fxText(text, 14, Colors.white, edge: color),
        ),
        scale: 1 + math.sin(t * math.pi),
      ),
    ]),
  );

  /// Nothing to draw: just time for a change to be seen.
  Future<void> beat(int ms) => run(ms, (_) => const SizedBox.shrink());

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

  /// A gold light sweeps to the next player, whose avatar glows. [onArrive] is
  /// called as the light gets there.
  Future<void> turnTrail(Offset from, Rect to, VoidCallback onArrive) {
    var arrived = false;
    return run(
      500,
      onTick: (t) {
        if (t >= .7 && !arrived) {
          arrived = true;
          onArrive();
        }
      },
      (t) {
        final head = Curves.easeInOut.transform(_part(t, 0, .7));
        final pop = _part(t, .7, 1);
        return _layers([
          for (var i = 0; i < 12; i++)
            if (head - i * .035 >= 0 && pop < 1)
              _at(
                arc(from, to.center, head - i * .035, 40),
                _spark(26.0 - i * 1.6),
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
      },
    );
  }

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

  /// "+2" / "+4" punching in over an orange orb, with chevrons rising. It sits
  /// over the discard pile while the cards fly to whoever takes them.
  Future<void> penalty(int n, Color color, Offset at, double k) {
    var burst = false;
    return run(
      1400,
      (t) {
        final fade = 1 - _part(t, .85, 1);
        return _layers([
          _at(
            at,
            _disc(250 * k, orange),
            scale: slam(t, 1400) * (1 + .08 * math.sin(t * 22)),
            opacity: fade,
          ),
          for (var i = 0; i < 6; i++)
            () {
              final u = (t * 2 + i / 6) % 1;
              final side = (i.isEven ? -1 : 1) * (i < 2 ? 0.0 : 62.0);
              return _at(
                at + Offset(side * k, (70 - 150 * u) * k),
                Icon(
                  Icons.keyboard_double_arrow_up_rounded,
                  size: 64 * k,
                  color: Colors.white,
                ),
                opacity: (1 - u) * fade,
              );
            }(),
          _at(
            at,
            fxText('+$n', 100 * k, color),
            scale: slam(t, 1400),
            opacity: fade,
          ),
        ]);
      },
      onTick: (t) {
        if (t >= .12 && !burst) {
          burst = true;
          particles.burst(at, orange, count: 60, speed: 380);
        }
      },
    );
  }

  /// A soft glow, light rays and flying shards around "Ekkaa!", which then
  /// shrinks and sticks to the avatar.
  Future<void> lastCard(Offset at, Offset avatar, double k) => run(1100, (t) {
    final go = Curves.easeInCubic.transform(_part(t, .68, 1));
    return _layers([
      _at(
        at,
        _disc(300 * k, _goldCore),
        scale: Curves.easeOut.transform(_part(t, 0, .2)),
        opacity: .9 * (1 - _part(t, .5, .75)),
      ),
      _at(
        at,
        SizedBox.square(
          dimension: 330 * k,
          child: const CustomPaint(painter: _Rays()),
        ),
        scale: Curves.easeOut.transform(_part(t, 0, .3)),
        angle: t * .8,
        opacity: 1 - _part(t, .55, .75),
      ),
      Positioned.fill(
        child: CustomPaint(painter: _Shards(at, _part(t, .05, .7), k)),
      ),
      _at(
        at,
        SizedBox.square(
          dimension: 170 * k,
          child: const CustomPaint(painter: _Starburst()),
        ),
        scale: Curves.easeOutBack.transform(_part(t, 0, .25)),
        angle: -t * .9,
        opacity: 1 - _part(t, .62, .76),
      ),
      _at(
        arc(at, avatar, go, 30),
        fxText('Ekkaa!', 54 * k, const Color(0xFFE81C16)),
        scale: slam(t, 1100) * (1 - .7 * go),
        angle: -.12,
      ),
    ]);
  });

  /// "Kaat!" stamped on the player who forgot.
  Future<void> caught(Offset at, double k) => run(
    800,
    (t) => _layers([
      _at(
        at,
        fxText('Kaat!', 36 * k, const Color(0xFFD51A12)),
        scale: slam(t, 800),
        angle: -.22,
        opacity: 1 - _part(t, .85, 1),
      ),
    ]),
  );

  /// Sparks of every colour and coins' worth of paper, behind what is drawn.
  void confetti(Offset at) {
    for (final c in const [
      gold,
      Color(0xFFE81C16),
      Color(0xFF2F80ED),
      Color(0xFF2FA84F),
      Colors.white,
    ]) {
      behind.burst(at, c, count: 30, speed: 420, round: false);
    }
  }

  /// The view pushes in toward the winner's [avatar] while their medal, [size]
  /// across, slams down at [medal] with confetti flying behind it.
  Future<void> winner(
    Offset avatar,
    Offset medal,
    double size,
    int place,
  ) async {
    cameraAt = avatar;
    var thrown = false;
    try {
      await run(
        1200,
        (t) {
          final drop = _part(t, .12, .45);
          final fade = 1 - _part(t, .9, 1);
          return _layers([
            if (drop > 0) ...[
              _at(medal, _disc(size * 2.2, gold), opacity: .8 * fade),
              _at(
                medal,
                medalBadge(size, place),
                scale: slam(drop, 400),
                opacity: fade,
              ),
            ],
          ]);
        },
        onTick: (t) {
          camera.value = math.sin(t * math.pi);
          if (t >= .15 && !thrown) {
            thrown = true;
            confetti(medal);
          }
        },
      );
    } finally {
      camera.value = 0;
    }
  }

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

/// The medal for [place]: gold, then silver, then bronze.
Widget medalBadge(double size, [int place = 1]) {
  final (colors, edge) = switch (place) {
    1 => (
      const [Color(0xFFFFE9A0), Color(0xFFE6B52A), Color(0xFFB8860B)],
      const Color(0xFF8A5A00),
    ),
    2 => (
      const [Color(0xFFF2F4F7), Color(0xFFB9BEC6), Color(0xFF80868E)],
      const Color(0xFF4A4F57),
    ),
    _ => (
      const [Color(0xFFE9B98A), Color(0xFFC07C45), Color(0xFF8A5526)],
      const Color(0xFF5A3414),
    ),
  };
  return Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: colors,
      ),
      border: Border.all(color: Colors.white, width: size * .06),
      boxShadow: const [BoxShadow(blurRadius: 8, color: Colors.black54)],
    ),
    child: fxText(
      switch (place) {
        1 => '1st',
        2 => '2nd',
        _ => '${place}rd',
      },
      size * .34,
      Colors.white,
      edge: edge,
    ),
  );
}

/// The middle [share] of a card's width, as it turns over.
class _Middle extends CustomClipper<Rect> {
  final double share;
  const _Middle(this.share);

  @override
  Rect getClip(Size size) => Rect.fromCenter(
    center: size.center(Offset.zero),
    width: size.width * share,
    height: size.height,
  );

  @override
  bool shouldReclip(_Middle old) => old.share != share;
}

/// Thin wedges of light fanning out from the middle.
class _Rays extends CustomPainter {
  const _Rays();

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    const rays = 16;
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xFFFFF6B0).withValues(alpha: .95),
          const Color(0xFFFFE23F).withValues(alpha: 0),
        ],
      ).createShader(Rect.fromCircle(center: c, radius: r));
    for (var i = 0; i < rays; i++) {
      final a = i * math.pi * 2 / rays;
      final half = (i.isEven ? .11 : .06);
      canvas.drawPath(
        Path()
          ..moveTo(c.dx, c.dy)
          ..lineTo(c.dx + math.cos(a - half) * r, c.dy + math.sin(a - half) * r)
          ..lineTo(c.dx + math.cos(a + half) * r, c.dy + math.sin(a + half) * r)
          ..close(),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Rays old) => false;
}

/// Splinters thrown out from [at] as [t] goes from 0 to 1.
class _Shards extends CustomPainter {
  final Offset at;
  final double t, k;
  const _Shards(this.at, this.t, this.k);

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;
    const colors = [Color(0xFFFFE23F), Colors.white, orange, Color(0xFFE81C16)];
    final out = Curves.easeOutCubic.transform(t);
    for (var i = 0; i < 22; i++) {
      // the same splinters every frame: angle, reach and size come from i
      final a = i * 2.4;
      final reach = (90 + (i * 37) % 110) * k * out;
      final long = (10 + (i * 13) % 14) * k * (1 - .5 * t);
      canvas.save();
      canvas.translate(
        at.dx + math.cos(a) * reach,
        at.dy + math.sin(a) * reach,
      );
      canvas.rotate(a + t * (i.isEven ? 6 : -6));
      canvas.drawPath(
        Path()
          ..moveTo(long, 0)
          ..lineTo(-long * .5, long * .35)
          ..lineTo(-long * .2, -long * .4)
          ..close(),
        Paint()..color = colors[i % 4].withValues(alpha: 1 - t),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_Shards old) => old.t != t;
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
