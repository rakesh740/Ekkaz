import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../fx/director.dart';
import '../fx/effects.dart' show medalBadge;
import '../net/client.dart';
import '../net/models.dart';
import '../theme.dart';
import '../screens/results_screen.dart' show ordinal;
import 'avatar.dart';
import 'opponent_seat.dart';
import 'quad_transform.dart';
import 'table_background.dart';
import 'table_layout.dart';
import 'turn_marker.dart';
import 'uno_card_view.dart';

/// Seat colors, same order as the lobby so a player keeps their color.
const _seatColors = ['red', 'green', 'yellow', 'blue', 'red', 'green'];

/// The table: every opponent around it with a fan of cards, and the piles in the
/// middle. Opponents are placed clockwise starting from the seat after you, so
/// turn order reads naturally. Positions come from [TableLayout].
class RoundTable extends StatefulWidget {
  final GameClient client;
  final GameState g;
  final TableLayout layout;
  final Director director;
  const RoundTable({
    super.key,
    required this.client,
    required this.g,
    required this.layout,
    required this.director,
  });

  @override
  State<RoundTable> createState() => _RoundTableState();
}

// Card quads in design coordinates (TL TR BR BL).
const _drawQuad = [
  Offset(28, 60),
  Offset(68, 53),
  Offset(102, 82),
  Offset(62, 100),
];

/// The discard pile's card, this much bigger than its base shape.
const _discardScale = 1.35;
const _discardShape = [
  Offset(1.75, -42.25),
  Offset(45.75, -16.25),
  Offset(-13.25, 41.75),
  Offset(-54.25, 11.75),
];
final _discardQuad = [
  for (final p in _discardShape) TableLayout.tableCenter + p * _discardScale,
];

Offset _middle(List<Offset> q) => (q[0] + q[1] + q[2] + q[3]) / 4;

/// [child], [size] px big, bent onto the screen quad [q]. Must sit in a Stack.
Widget _onQuad(List<Offset> q, Size size, Widget child, {Key? key}) =>
    Positioned(
      key: key,
      left: 0,
      top: 0,
      width: size.width,
      height: size.height,
      child: Transform(transform: quadMatrix(size, q), child: child),
    );

/// The natural size of a card laid onto [q]: as wide as the quad's top edge.
Size _cardSize(List<Offset> q) {
  final w = (q[1] - q[0]).distance;
  return Size(w, w * 1.5);
}

class _RoundTableState extends State<RoundTable> {
  GameState get g => widget.g;
  TableLayout get t => widget.layout;

  /// Seat number -> where that opponent sits.
  Map<int, SeatSpec> get _seats {
    final n = g.players.length;
    final specs = SeatSpec.forOpponents(n - 1);
    return {for (var i = 1; i < n; i++) (g.you + i) % n: specs[i - 1]};
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final k = t.k;
    final seats = _seats;
    final center = t.map(TableLayout.tableCenter, Anchor.center);
    final d = widget.director;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(child: TableBackground(dark: p.dark)),
        if (d.showDiscard && !g.over)
          Positioned(
            left: center.dx - 130 * k,
            top: center.dy - 130 * k,
            width: 260 * k,
            height: 260 * k,
            child: RepaintBoundary(
              child: _DirRing(clockwise: g.dir == 1, color: g.color),
            ),
          ),
        Positioned.fill(
          child: TurnMarker(
            visible: d.marker >= 0,
            angle: _toward(d.marker >= 0 ? d.marker : g.you),
            clockwise: g.dir == 1,
            center: center,
            k: k,
            // a playable card stands 116 px up from the bottom of the screen
            maxY: t.screen.height - 116 - (TurnMarker.depth / 2 + 3) * k,
            slide: d.fx.speed <= 0
                ? Duration.zero
                : Duration(milliseconds: (350 / d.fx.speed).round()),
          ),
        ),
        Positioned.fill(
          child: _Discard(
            layout: t,
            g: g,
            pile: d.showDiscard ? d.pile : const [],
            fxKey: d.fx.key('pile'),
          ),
        ),
        Positioned.fill(
          child: _DrawPile(
            client: widget.client,
            g: g,
            layout: t,
            visible: d.showDraw,
            fxKey: d.fx.key('draw'),
          ),
        ),
        for (final e in seats.entries)
          Positioned.fill(
            key: ValueKey('seat${e.key}'),
            child: _opponent(g.players[e.key], e.value),
          ),
      ],
    );
  }

  /// From the middle of the table toward [seat]'s hand.
  double _toward(int seat) {
    final spec = _seats[seat];
    if (spec == null) return math.pi / 2; // mine
    if (spec.avatar.dy == TableLayout.seatY) {
      return spec.avatar.dx < TableLayout.centerX ? math.pi : 0;
    }
    final to =
        t.map(spec.avatar, spec.anchor) -
        t.map(TableLayout.tableCenter, Anchor.center);
    return math.atan2(to.dy, to.dx);
  }

  Widget _opponent(Player pl, SeatSpec spec) {
    final d = widget.director;
    return OpponentSeat(
      spec: spec,
      t: t,
      cards: pl.finished ? 0 : pl.cards,
      ringGap: _Seat.ringGap,
      fanKey: d.fx.key('fan${pl.seat}'),
      seat: _Seat(
        pl: pl,
        size: t.avatar * spec.scale,
        you: false,
        active: g.current == pl.seat,
        catchable: g.catchable == pl.seat,
        turnLeft: g.current == pl.seat ? g.turnLeft : 0,
        turnLimit: g.turnLimit,
        serial: d.turnSerial,
        paused: d.busy,
        called: d.calledLast.contains(pl.seat),
        sulk: d.sulking[pl.seat],
        speed: d.fx.speed,
        avatarKey: d.fx.key('avatar${pl.seat}'),
      ),
    );
  }
}

// ---------------- center: piles and direction ----------------

/// The discard pile: the card on top with the earlier ones scattered under it.
class _Discard extends StatelessWidget {
  final TableLayout layout;
  final GameState g;
  final List<Landed> pile;
  final Key fxKey;
  const _Discard({
    required this.layout,
    required this.g,
    required this.pile,
    required this.fxKey,
  });

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final k = layout.k;
    final q = layout.quad(_discardQuad, Anchor.center);
    final size = _cardSize(q);

    Matrix4 scattered(Landed o, double drift) {
      final c = Offset(size.width / 2, size.height / 2);
      return Matrix4.translationValues(
          o.shift.dx * k * drift,
          o.shift.dy * k * drift,
          0,
        )
        ..multiply(quadMatrix(size, q))
        ..multiply(Matrix4.translationValues(c.dx, c.dy, 0))
        ..multiply(Matrix4.rotationZ(o.angle))
        ..multiply(Matrix4.translationValues(-c.dx, -c.dy, 0));
    }

    final badge = layout.map(TableLayout.badge, Anchor.center);
    final at = _middle(q);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // where played cards fly to
        Positioned(
          left: at.dx - size.width / 2,
          top: at.dy - size.height / 2,
          width: size.width,
          height: size.height,
          child: SizedBox(key: fxKey),
        ),
        for (final o in pile)
          Positioned(
            key: ValueKey(o.id),
            left: 0,
            top: 0,
            width: size.width,
            height: size.height,
            child: Transform(
              // the top card sits squarely on its spot, turned as it landed
              transform: scattered(o, o == pile.last ? 0 : 1),
              child: UnoCardView(card: o.card, width: size.width),
            ),
          ),
        if (g.pending > 0)
          Positioned(
            left: badge.dx - 16,
            top: badge.dy - 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                color: p.accent,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white, width: 2),
              ),
              child: Text(
                '+${g.pending}',
                style: GoogleFonts.dmSans(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The face-down draw pile (top-left of the table). Tap it to draw on your turn.
class _DrawPile extends StatelessWidget {
  final GameClient client;
  final GameState g;
  final TableLayout layout;
  final bool visible; // not before the shuffled deck lands on it
  final Key fxKey;
  const _DrawPile({
    required this.client,
    required this.g,
    required this.layout,
    required this.visible,
    required this.fxKey,
  });

  @override
  Widget build(BuildContext context) {
    final canDraw = g.myTurn && g.phase == 'play';
    final k = layout.k;
    final q = layout.quad(_drawQuad, Anchor.drawPile);
    final size = _cardSize(q);
    final hint = layout.map(const Offset(63, 40), Anchor.drawPile);
    final at = _middle(q);

    Widget tappable(Widget child) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: canDraw ? client.draw : null,
      child: child,
    );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // thickness: pale edges of the cards underneath
        for (var i = visible ? 13 : 0; i >= 1; i--)
          _onQuad(
            [for (final c in q) c.translate(0, i * k)],
            size,
            tappable(
              DecoratedBox(
                decoration: BoxDecoration(
                  color: i.isEven
                      ? const Color(0xFFF4F1EA)
                      : const Color(0xFFCFCBC2),
                  borderRadius: BorderRadius.circular(size.width * .17),
                ),
              ),
            ),
          ),
        Positioned(
          left: at.dx - size.width / 2,
          top: at.dy - size.height / 2,
          width: size.width,
          height: size.height,
          child: SizedBox(key: fxKey),
        ),
        if (visible)
          _onQuad(
            q,
            size,
            Semantics(
              button: canDraw,
              label: 'Draw pile',
              excludeSemantics: true,
              onTap: canDraw ? client.draw : null,
              child: tappable(UnoCardView(back: true, width: size.width)),
            ),
          ),
        if (canDraw)
          Positioned(
            left: hint.dx - 18 * k,
            top: hint.dy - 22 * k,
            child: IgnorePointer(child: _Bounce(size: 36 * k)),
          ),
      ],
    );
  }
}

/// An arrow hopping over the draw pile.
class _Bounce extends StatefulWidget {
  final double size;
  const _Bounce({required this.size});

  @override
  State<_Bounce> createState() => _BounceState();
}

class _BounceState extends State<_Bounce> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.disableAnimationsOf(context)
        ? _c.stop()
        : _c.repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: AnimatedBuilder(
      animation: _c,
      builder: (_, child) => Transform.translate(
        offset: Offset(0, -8 * Curves.easeOut.transform(_c.value)),
        child: child,
      ),
      child: Icon(
        Icons.arrow_downward_rounded,
        size: widget.size,
        color: const Color(0xFFFFC53D),
        shadows: const [Shadow(blurRadius: 6, color: Colors.black87)],
      ),
    ),
  );
}

/// Two arrows slowly circling the discard pile, in the direction of play.
class _DirRing extends StatefulWidget {
  final bool clockwise;
  final String color; // the one to be matched
  const _DirRing({required this.clockwise, required this.color});

  @override
  State<_DirRing> createState() => _DirRingState();
}

class _DirRingState extends State<_DirRing> with TickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 9),
  );
  late final AnimationController _flip = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
    value: 1,
  );
  late final AnimationController _blend = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
    value: 1,
  );
  late _Shades _from = _shades(widget.color), _to = _from;

  _Shades get _now => (
    Color.lerp(_from.$1, _to.$1, _blend.value)!,
    Color.lerp(_from.$2, _to.$2, _blend.value)!,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.disableAnimationsOf(context) ? _c.stop() : _c.repeat();
  }

  @override
  void didUpdateWidget(covariant _DirRing old) {
    super.didUpdateWidget(old);
    if (old.clockwise != widget.clockwise &&
        !MediaQuery.disableAnimationsOf(context)) {
      _flip.forward(from: 0);
    }
    if (old.color != widget.color) {
      _from = _now;
      _to = _shades(widget.color);
      _blend.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    _flip.dispose();
    _blend.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Semantics(
        label: widget.clockwise ? 'Clockwise' : 'Anticlockwise',
        child: LayoutBuilder(
          builder: (_, box) => Transform(
            alignment: Alignment.center,
            transform: _onTable(box.maxWidth, _ringTilt),
            child: AnimatedBuilder(
              animation: Listenable.merge([_c, _flip, _blend]),
              // mirrored at the start of a flip, it looks like the old way round
              builder: (_, _) => Transform.scale(
                scaleX: -1 + 2 * Curves.easeInOut.transform(_flip.value),
                child: CustomPaint(
                  size: box.biggest,
                  painter: _DirRingPainter(
                    turn: _c.value,
                    clockwise: widget.clockwise,
                    shades: _now,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Tips a flat drawing [width] px wide back onto the table, in perspective.
Matrix4 _onTable(double width, double tilt) => Matrix4.identity()
  ..setEntry(3, 2, .35 / width)
  ..rotateX(-tilt);

/// The ring's radius in design px.
const _ringR = 106.0;

/// Flattens the ring's circle to the 116 x 73 ellipse of the table.
const _ringTilt = .89;

/// An arrow's colour at its tail and at its tip.
typedef _Shades = (Color, Color);

_Shades _shades(String color) => switch (color) {
  'red' => (const Color(0xFFFF2E1A), const Color(0xFFFF9A3D)),
  'yellow' => (const Color(0xFFFFB300), const Color(0xFFFFF56B)),
  'green' => (const Color(0xFF35E81C), const Color(0xFFD6FF4A)),
  'blue' => (const Color(0xFF169CF0), const Color(0xFF6FF7EE)),
  _ => (const Color(0xFFD9D9D9), const Color(0xFFFFFFFF)),
};

/// The underside of an arrow. Mixing black into yellow turns it olive, so
/// warm colours darken toward brown.
Color _under(Color c) =>
    Color.lerp(c, c.r > .7 ? const Color(0xFF8A3A00) : Colors.black, .34)!;

/// A glossy arrow with some thickness, lightest at its tip: a soft shadow and
/// glow, a darker underside, a top face and a few sparkles.
class _DirRingPainter extends CustomPainter {
  final double turn; // 0..1 around the loop
  final bool clockwise;
  final _Shades shades;
  const _DirRingPainter({
    required this.turn,
    required this.clockwise,
    required this.shades,
  });

  static const _sweep = 2.2; // radians of arc in each tail
  static const _headSweep = .26; // and in each head
  static const _span = _sweep + _headSweep;
  static const _twinkles = 18; // half-second twinkles in one turn of 9 s

  @override
  void paint(Canvas canvas, Size size) {
    // the box is 260 design px around a circle of radius 116
    final u = size.width / 260;
    final c = size.center(Offset.zero);
    final sign = clockwise ? 1.0 : -1.0;
    const steps = 28;
    final (tail, tip) = shades;

    Offset at(double a, double r) => c + Offset(math.cos(a), math.sin(a)) * r;

    for (var half = 0; half < 2; half++) {
      final start = sign * turn * math.pi * 2 + half * math.pi;
      final neck = start + sign * _sweep;
      // the tail widens from a point to the neck of the head
      double r(int i, double side) =>
          (_ringR + side * (.5 + 4 * i / steps)) * u;
      double a(int i) => start + sign * _sweep * i / steps;
      final arrow = Path()
        ..addPolygon([
          for (var i = 0; i <= steps; i++) at(a(i), r(i, 1)),
          at(neck, (_ringR + 13) * u), // outer barb
          at(neck + sign * _headSweep, _ringR * u), // tip
          at(neck, (_ringR - 13) * u), // inner barb
          for (var i = steps; i >= 0; i--) at(a(i), r(i, -1)),
        ], true);

      // the colour runs from tail to tip, whichever way round that is, and
      // only the thin end of the tail fades away
      const margin = .2;
      final from = (clockwise ? start : start - _span) - margin;
      Paint fill(Color Function(Color) of, [double opacity = 1]) {
        final colors = [
          of(tail).withValues(alpha: 0),
          of(Color.lerp(tail, tip, .3)!).withValues(alpha: opacity),
          of(tip).withValues(alpha: opacity),
        ];
        double stop(double s) => (margin + s * _span) / (_span + 2 * margin);
        return Paint()
          ..shader = SweepGradient(
            endAngle: _span + 2 * margin,
            colors: clockwise ? colors : colors.reversed.toList(),
            stops: clockwise
                ? [stop(0), stop(.3), stop(1)]
                : [stop(0), stop(.7), stop(1)],
            transform: GradientRotation(from),
          ).createShader(Rect.fromCircle(center: c, radius: (_ringR + 13) * u));
      }

      final drop = 4 * u;
      // the shadow lands further down than it looks: the table is tipped
      canvas.drawPath(
        arrow.shift(Offset(0, drop + 3.5 * u)),
        fill((_) => const Color(0xFF0E1705), .35)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 2 * u),
      );
      canvas.drawPath(
        arrow,
        fill((col) => col, .5)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 3 * u),
      );
      final side = fill(_under);
      for (var d = drop; d >= 1; d -= 1) {
        canvas.drawPath(arrow.shift(Offset(0, d)), side);
      }
      canvas.drawPath(arrow, fill((col) => col));
      _sparkle(canvas, at, start, sign, half, u);
    }
  }

  /// Six tiny stars along the front half of an arrow, each there for half a
  /// second and then somewhere else.
  void _sparkle(
    Canvas canvas,
    Offset Function(double, double) at,
    double start,
    double sign,
    int half,
    double u,
  ) {
    final paint = Paint()..color = const Color(0xFFFFFFE1);
    for (var i = 0; i < 6; i++) {
      final time = turn * _twinkles + i * .37;
      final n = time.floor() % _twinkles;
      final along = .5 + .5 * ((n * 31 + i * 17 + half * 7) % 29) / 29;
      final across = ((n * 13 + i * 29 + half * 5) % 11 - 5) * 1.2;
      final p = at(start + sign * _span * along, (_ringR + across) * u);
      final r = 3.4 * u * math.sin((time - time.floor()) * math.pi);
      canvas.drawPath(
        Path()
          ..moveTo(p.dx, p.dy - r)
          ..quadraticBezierTo(p.dx, p.dy, p.dx + r, p.dy)
          ..quadraticBezierTo(p.dx, p.dy, p.dx, p.dy + r)
          ..quadraticBezierTo(p.dx, p.dy, p.dx - r, p.dy)
          ..quadraticBezierTo(p.dx, p.dy, p.dx, p.dy - r),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DirRingPainter old) =>
      old.turn != turn || old.clockwise != clockwise || old.shades != shades;
}

/// My own seat, drawn at the left of the bottom bar.
class MySeat extends StatelessWidget {
  final GameState g;
  final double size; // of the avatar
  final Director director;
  const MySeat({
    super.key,
    required this.g,
    required this.size,
    required this.director,
  });

  @override
  Widget build(BuildContext context) => _Seat(
    pl: g.players[g.you],
    size: size,
    you: true,
    active: g.current == g.you,
    catchable: g.catchable == g.you,
    turnLeft: g.current == g.you ? g.turnLeft : 0,
    turnLimit: g.turnLimit,
    serial: director.turnSerial,
    paused: director.busy,
    called: director.calledLast.contains(g.you),
    sulk: director.sulking[g.you],
    speed: director.fx.speed,
    avatarKey: director.fx.key('avatar${g.you}'),
  );
}

// ---------------- a seat at the table ----------------

/// Avatar with the name under it (and the countdown, place or "No ENO!").
class _Seat extends StatelessWidget {
  final Player pl;
  final double size;
  final bool you, active, catchable;
  final int turnLeft, turnLimit, serial;
  final bool paused; // animations playing: the clock is stopped
  final bool called;
  final int? sulk; // skipped or penalised; a new number each time
  final double speed; // of animations, 0 for none
  final Key avatarKey;
  const _Seat({
    required this.pl,
    required this.size,
    required this.you,
    required this.active,
    required this.catchable,
    required this.turnLeft,
    required this.turnLimit,
    required this.serial,
    required this.paused,
    required this.called,
    required this.sulk,
    required this.speed,
    required this.avatarKey,
  });

  /// Room around the avatar for the countdown ring.
  static const ringGap = 5.0;

  Widget _sticker(Color color, Widget child) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(8),
      boxShadow: const [BoxShadow(blurRadius: 3, color: Colors.black45)],
    ),
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final color = p.unoColor(_seatColors[pl.seat % _seatColors.length]);
    final ring = active ? p.youBorder : Colors.white.withValues(alpha: .9);
    final medal = switch (pl.place) {
      1 => const Color(0xFFE6B52A),
      2 => const Color(0xFFA9ADB3),
      _ => const Color(0xFFB87942),
    };
    const textShadow = [
      Shadow(blurRadius: 3, color: Colors.black87),
      Shadow(offset: Offset(0, 1), color: Colors.black54),
    ];
    final fontSize = math.max(11.0, size * .18);
    final name = Text(
      you ? 'You' : pl.name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: GoogleFonts.dmSans(
        fontSize: fontSize,
        height: 1.2,
        fontWeight: FontWeight.w700,
        color: pl.connected
            ? Colors.white
            : Colors.white.withValues(alpha: .45),
        shadows: textShadow,
      ),
    );

    final winner = pl.place == 1;
    return Opacity(
      opacity: pl.finished && !winner ? .8 : 1,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: size + 2 * ringGap,
            height: size + 2 * ringGap,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // 30-second countdown, draining around whoever must act
                if (turnLeft > 0 && active)
                  Positioned.fill(
                    child: RepaintBoundary(
                      child: _Countdown(
                        left: turnLeft,
                        limit: turnLimit,
                        serial: serial,
                        paused: paused,
                        radius: size * .18 + ringGap,
                      ),
                    ),
                  ),
                // pops when the turn arrives
                TweenAnimationBuilder<double>(
                  key: ValueKey(active),
                  tween: Tween(begin: active ? 1.25 : 1, end: 1),
                  duration: const Duration(milliseconds: 500),
                  curve: Curves.elasticOut,
                  builder: (_, v, child) =>
                      Transform.scale(scale: v, child: child),
                  child: Semantics(
                    key: avatarKey,
                    label: '${pl.cards} cards',
                    child: Avatar(
                      pl: pl,
                      size: size,
                      face: you ? Alignment.center : const Alignment(0, -.85),
                      color: color,
                      border: pl.finished ? medal : ring,
                      borderWidth: active || pl.finished ? 3.5 : 2.5,
                      shadows: [
                        if (active && turnLeft == 0)
                          BoxShadow(
                            color: p.youBorder.withValues(alpha: .8),
                            blurRadius: 16,
                            spreadRadius: 3,
                          ),
                        BoxShadow(
                          color: p.shadow.withValues(alpha: .25),
                          blurRadius: 6,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                  ),
                ),
                if (called)
                  Positioned(
                    left: 0,
                    top: 0,
                    child: _sticker(
                      const Color(0xFFFFE23F),
                      const Text(
                        'ENO!',
                        style: TextStyle(
                          fontSize: 9,
                          height: 1,
                          fontWeight: FontWeight.w900,
                          fontStyle: FontStyle.italic,
                          color: Color(0xFFB3150E),
                        ),
                      ),
                    ),
                  ),
                // an opponent's name sits on the avatar: their hand is around it
                if (!you)
                  Positioned(
                    left: ringGap + 2,
                    right: ringGap + 2,
                    bottom: ringGap + 2,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: name,
                      ),
                    ),
                  ),
                if (catchable)
                  Positioned(
                    top: you ? null : ringGap + 3,
                    bottom: you ? ringGap + 3 : null,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      decoration: BoxDecoration(
                        color: Colors.black87,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'No ENO!',
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                if (sulk != null)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: _Sulk(
                        key: ValueKey(sulk),
                        size: size,
                        speed: speed,
                      ),
                    ),
                  ),
                if (winner)
                  Positioned(
                    top: you ? null : ringGap,
                    bottom: you ? ringGap : null,
                    child: medalBadge(size * .46),
                  ),
                if (pl.finished && !winner)
                  Positioned(
                    top: you ? null : ringGap + 3,
                    bottom: you ? ringGap + 3 : null,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: medal,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        ordinal(pl.place),
                        style: GoogleFonts.dmSans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (you) name,
        ],
      ),
    );
  }
}

/// The ring round whoever must act, draining from yellow through orange to
/// red. It stops where it is while animations play.
class _Countdown extends StatefulWidget {
  final int left, limit, serial;
  final bool paused;
  final double radius;
  const _Countdown({
    required this.left,
    required this.limit,
    required this.serial,
    required this.paused,
    required this.radius,
  });

  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown>
    with SingleTickerProviderStateMixin {
  // a clock, not a flourish: it keeps its pace with animations switched off
  late final AnimationController _c = AnimationController(
    vsync: this,
    animationBehavior: AnimationBehavior.preserve,
  );

  @override
  void initState() {
    super.initState();
    _wind();
  }

  void _wind() {
    _c.value = widget.left / widget.limit;
    _run();
  }

  void _run() {
    if (widget.paused) return _c.stop();
    _c.animateTo(
      0,
      duration: Duration(
        milliseconds: (_c.value * widget.limit * 1000).round(),
      ),
    );
  }

  @override
  void didUpdateWidget(covariant _Countdown old) {
    super.didUpdateWidget(old);
    if (old.serial != widget.serial || old.left != widget.left) {
      _wind();
    } else if (old.paused != widget.paused) {
      _run();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  static const _orange = Color(0xFFFF8A1F);

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, _) {
      final v = _c.value;
      return CustomPaint(
        painter: _RingPainter(
          fraction: v,
          radius: widget.radius,
          color: v > .5
              ? Color.lerp(_orange, Palette.lightYellow, (v - .5) * 2)!
              : Color.lerp(Palette.cardRed, _orange, v * 2)!,
          track: Colors.white.withValues(alpha: .35),
        ),
      );
    },
  );
}

/// The sulking face: over the whole avatar for 1.2 s, then a corner badge for
/// a second.
class _Sulk extends StatefulWidget {
  final double size, speed;
  const _Sulk({super.key, required this.size, required this.speed});

  @override
  State<_Sulk> createState() => _SulkState();
}

class _SulkState extends State<_Sulk> with SingleTickerProviderStateMixin {
  static const _ms = 2200, _cover = 1200, _shrink = 250, _badge = 22.0;

  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(
      milliseconds: widget.speed > 0 ? (_ms / widget.speed).round() : 1,
    ),
  )..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, _) {
      final at = widget.speed > 0 ? _c.value * _ms : _ms.toDouble();
      final u = Curves.easeInOut.transform(
        ((at - _cover) / _shrink).clamp(0.0, 1.0),
      );
      final side = widget.size + (_badge - widget.size) * u;
      final pop = Curves.easeOutBack.transform((at / 180).clamp(0.0, 1.0));
      return Align(
        alignment: Alignment.lerp(Alignment.center, Alignment.topRight, u)!,
        child: Transform.scale(
          scale: 1.35 - .35 * pop,
          child: Container(
            width: side,
            height: side,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(side * (.18 + .32 * u)),
              boxShadow: const [
                BoxShadow(blurRadius: 4, color: Colors.black45),
              ],
            ),
            child: Text(
              '😤',
              textScaler: TextScaler.noScaling,
              style: TextStyle(fontSize: side * .66, height: 1.1),
            ),
          ),
        ),
      );
    },
  );
}

/// A circular countdown: the colored arc shrinks as time runs out.
class _RingPainter extends CustomPainter {
  final double fraction; // 1 = full, 0 = empty
  final double radius;
  final Color color, track;
  const _RingPainter({
    required this.fraction,
    required this.radius,
    required this.color,
    required this.track,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 4.0;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(path, paint..color = track);
    for (final m in path.computeMetrics()) {
      canvas.drawPath(
        m.extractPath(0, m.length * fraction),
        paint..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.fraction != fraction || old.color != color;
}
