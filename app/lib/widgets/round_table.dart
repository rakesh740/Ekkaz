import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../fx/director.dart';
import '../fx/events.dart';
import '../net/client.dart';
import '../net/models.dart';
import '../theme.dart';
import '../screens/results_screen.dart' show ordinal;
import 'avatar.dart';
import 'opponent_seat.dart';
import 'quad_transform.dart';
import 'table_background.dart';
import 'table_layout.dart';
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

/// A card under the top of the discard pile, with the tilt it was dropped with.
class _Played {
  final int id;
  final UnoCard card;
  final double angle;
  final Offset shift; // design px
  const _Played(this.id, this.card, this.angle, this.shift);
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
  late final List<_Played> _pile = [_land(g.top, 0)]; // newest last
  int _landed = 1;

  /// The card on top plus up to seven earlier ones.
  static const _pileMax = 8;

  _Played _land(UnoCard c, double turn) {
    final n = _landed++;
    double r(int k) =>
        ((n * k) % 97) / 97 - .5; // stable pseudo-random in -.5..+.5
    return _Played(n, c, turn + r(41) * .5, Offset(r(53) * 12, r(29) * 10));
  }

  GameState get g => widget.g;
  TableLayout get t => widget.layout;

  /// Seat number -> where that opponent sits.
  Map<int, SeatSpec> get _seats {
    final n = g.players.length;
    final specs = SeatSpec.forOpponents(n - 1);
    return {for (var i = 1; i < n; i++) (g.you + i) % n: specs[i - 1]};
  }

  /// Screen position of every player's avatar, mine included.
  Map<int, Offset> get _avatars => {
    for (final e in _seats.entries)
      e.key: t.map(e.value.avatar, e.value.anchor),
    g.you: t.myAvatar,
  };

  @override
  void didUpdateWidget(covariant RoundTable old) {
    super.didUpdateWidget(old);
    final prev = old.g;
    // the draw pile suddenly refilled: the discards were shuffled back in
    final reshuffled = g.drawCount > prev.drawCount + 5;
    if (prev.phase == 'game_over' || reshuffled) _pile.clear();
    final top = g.top, pt = prev.top;
    // a card like the one under it still has to land
    if (_pile.isEmpty ||
        top.color != pt.color ||
        top.kind != pt.kind ||
        top.num != pt.num ||
        eventsBetween(prev, g).any((e) => e.type == FxType.play)) {
      _pile.add(_land(top, widget.director.landAngle));
      if (_pile.length > _pileMax) _pile.removeAt(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final k = t.k;
    // the arrows are the color to be matched right now
    final inPlay = g.color == 'none' ? Colors.white : p.unoColor(g.color);
    final seats = _seats;
    final avatars = _avatars;
    final center = t.map(TableLayout.tableCenter, Anchor.center);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(child: TableBackground(dark: p.dark)),
        Positioned(
          left: center.dx - 130 * k,
          top: center.dy - 130 * k,
          width: 260 * k,
          height: 260 * k,
          child: Opacity(
            opacity: .85,
            child: RepaintBoundary(
              child: _DirRing(clockwise: g.dir == 1, color: inPlay),
            ),
          ),
        ),
        Positioned.fill(
          child: _Discard(
            layout: t,
            g: g,
            pile: _pile,
            flying: widget.director.flying,
            fxKey: widget.director.fx.key('pile'),
          ),
        ),
        Positioned.fill(
          child: _DrawPile(
            client: widget.client,
            g: g,
            layout: t,
            fxKey: widget.director.fx.key('draw'),
          ),
        ),
        for (final e in seats.entries)
          Positioned.fill(
            key: ValueKey('seat${e.key}'),
            child: _opponent(g.players[e.key], e.value),
          ),
        // a small white triangle beside whoever's turn it is, pointing at them
        if (g.phase != 'game_over' && !g.players[g.current].finished)
          () {
            final target = avatars[g.current]!;
            final mine = g.current == g.you;
            final spec = seats[g.current];
            // on the side their hand leaves free: above a side seat, otherwise
            // to the left
            final unit = mine || spec!.facing == math.pi / 2
                ? const Offset(-1, 0)
                : const Offset(0, -1);
            final size = t.avatar * (spec?.scale ?? 1);
            final at = target + unit * (size / 2 + (mine ? 22 * k : 16));
            return AnimatedPositioned(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOut,
              left: at.dx - 13,
              top: at.dy - 13,
              width: 26,
              height: 26,
              child: IgnorePointer(
                child: _TurnPointer(
                  color: inPlay,
                  angle: math.atan2(-unit.dy, -unit.dx) + math.pi / 2,
                ),
              ),
            );
          }(),
      ],
    );
  }

  Widget _opponent(Player pl, SeatSpec spec) {
    final d = widget.director;
    return OpponentSeat(
      spec: spec,
      t: t,
      cards: pl.finished ? 0 : math.max(0, pl.cards - d.hidden(pl.seat)),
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
        seq: widget.client.stateSeq,
        paused: d.busy,
        called: d.calledLast.contains(pl.seat),
        annoyed: d.annoyed.containsKey(pl.seat),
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
  final List<_Played> pile;
  final int flying; // newest cards still in the air
  final Key fxKey;
  const _Discard({
    required this.layout,
    required this.g,
    required this.pile,
    required this.flying,
    required this.fxKey,
  });

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final k = layout.k;
    final q = layout.quad(_discardQuad, Anchor.center);
    final size = _cardSize(q);

    Matrix4 scattered(_Played o, double drift) {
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

    final badge = layout.map(const Offset(420, 140), Anchor.center);
    final shown = pile.sublist(0, math.max(1, pile.length - flying));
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
        for (final o in shown)
          Positioned(
            key: ValueKey(o.id),
            left: 0,
            top: 0,
            width: size.width,
            height: size.height,
            child: Transform(
              // the top card sits squarely on its spot, turned as it landed
              transform: scattered(o, o == shown.last ? 0 : 1),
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
  final Key fxKey;
  const _DrawPile({
    required this.client,
    required this.g,
    required this.layout,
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
        for (var i = 13; i >= 1; i--)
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
  final Color color;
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
  }

  @override
  void dispose() {
    _c.dispose();
    _flip.dispose();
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
              animation: Listenable.merge([_c, _flip]),
              // mirrored at the start of a flip, it looks like the old way round
              builder: (_, _) => Transform.scale(
                scaleX: -1 + 2 * Curves.easeInOut.transform(_flip.value),
                child: CustomPaint(
                  size: box.biggest,
                  painter: _DirRingPainter(
                    turn: _c.value,
                    clockwise: widget.clockwise,
                    color: widget.color,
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

/// The side of a yellow arrow: mixing in black would turn it olive.
const _yellowSide = Color(0xFFF2B900);

/// A glassy arrow with some thickness: a soft glow, a darker side and a top face.
/// [fill] colors a paint for one layer; [drop] is how far down the side reaches.
void _solidArrow(
  Canvas canvas,
  Path arrow,
  Color color,
  double drop,
  Paint Function(Color) fill,
) {
  canvas.drawPath(
    arrow,
    fill(color.withValues(alpha: .7))
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, drop),
  );
  // compare without the alpha
  final yellow = color.withValues(alpha: 1) == Palette.lightYellow;
  final side = fill(
    yellow ? _yellowSide : Color.lerp(color, Colors.black, .35)!,
  );
  for (var d = drop; d >= 1; d -= 1) {
    canvas.drawPath(arrow.shift(Offset(0, d)), side);
  }
  canvas.drawPath(arrow, fill(Color.lerp(color, Colors.white, .12)!));
}

class _DirRingPainter extends CustomPainter {
  final double turn; // 0..1 around the loop
  final bool clockwise;
  final Color color;
  const _DirRingPainter({
    required this.turn,
    required this.clockwise,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // the box is 260 design px around a circle of radius 116
    final u = size.width / 260;
    final c = size.center(Offset.zero);
    final sign = clockwise ? 1.0 : -1.0;
    const sweep = 2.2; // radians of arc in each tail
    const headSweep = .26; // and in each head
    const steps = 28;

    Offset at(double a, double r) => c + Offset(math.cos(a), math.sin(a)) * r;

    for (final half in [0.0, math.pi]) {
      final start = sign * turn * math.pi * 2 + half;
      final neck = start + sign * sweep;
      // the tail widens from a point to the neck of the head
      double r(int i, double side) =>
          (_ringR + side * (.5 + 4 * i / steps)) * u;
      double a(int i) => start + sign * sweep * i / steps;
      final arrow = Path()
        ..addPolygon([
          for (var i = 0; i <= steps; i++) at(a(i), r(i, 1)),
          at(neck, (_ringR + 13) * u), // outer barb
          at(neck + sign * headSweep, _ringR * u), // tip
          at(neck, (_ringR - 13) * u), // inner barb
          for (var i = steps; i >= 0; i--) at(a(i), r(i, -1)),
        ], true);

      // fade in along the tail, whichever way round it runs
      const span = sweep + headSweep;
      final from = clockwise ? start : start - span;
      Paint fill(Color col) {
        final fade = [
          col.withValues(alpha: 0),
          col.withValues(alpha: col.a * .6),
          col.withValues(alpha: col.a * .92),
        ];
        return Paint()
          ..shader = SweepGradient(
            endAngle: span + .1,
            colors: clockwise ? fade : fade.reversed.toList(),
            stops: clockwise ? const [0, .45, 1] : const [0, .55, 1],
            transform: GradientRotation(from - .05),
          ).createShader(Rect.fromCircle(center: c, radius: (_ringR + 13) * u));
      }

      _solidArrow(canvas, arrow, color, 4 * u, fill);
    }
  }

  @override
  bool shouldRepaint(_DirRingPainter old) =>
      old.turn != turn || old.clockwise != clockwise || old.color != color;
}

/// My own seat, drawn at the left of the bottom bar.
class MySeat extends StatelessWidget {
  final GameClient client;
  final GameState g;
  final double size; // of the avatar
  final Director director;
  const MySeat({
    super.key,
    required this.client,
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
    seq: client.stateSeq,
    paused: director.busy,
    called: director.calledLast.contains(g.you),
    annoyed: director.annoyed.containsKey(g.you),
    avatarKey: director.fx.key('avatar${g.you}'),
  );
}

// ---------------- a seat at the table ----------------

/// Avatar with the name under it (and the countdown, place or "No ENO!").
class _Seat extends StatelessWidget {
  final Player pl;
  final double size;
  final bool you, active, catchable;
  final int turnLeft, turnLimit, seq;
  final bool paused; // animations playing: the clock is stopped
  final bool called, annoyed;
  final Key avatarKey;
  const _Seat({
    required this.pl,
    required this.size,
    required this.you,
    required this.active,
    required this.catchable,
    required this.turnLeft,
    required this.turnLimit,
    required this.seq,
    required this.paused,
    required this.called,
    required this.annoyed,
    required this.avatarKey,
  });

  /// Room around the avatar for the countdown ring.
  static const ringGap = 5.0;

  /// The ring draining from yellow through orange to red.
  Widget _countdown(Palette p, double v) => CustomPaint(
    painter: _RingPainter(
      fraction: v,
      radius: size * .18 + ringGap,
      color: v > .5
          ? Color.lerp(_orange, Palette.lightYellow, (v - .5) * 2)!
          : Color.lerp(Palette.cardRed, _orange, v * 2)!,
      track: Colors.white.withValues(alpha: .35),
    ),
  );

  static const _orange = Color(0xFFFF8A1F);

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

    return Opacity(
      opacity: pl.finished ? .8 : 1,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: size + 2 * ringGap,
            height: size + 2 * ringGap,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // 45-second countdown, draining around whoever must act
                if (turnLeft > 0 && active)
                  Positioned.fill(
                    child: RepaintBoundary(
                      child: paused
                          ? _countdown(p, turnLeft / turnLimit)
                          : TweenAnimationBuilder<double>(
                              key: ValueKey('turn-$seq'),
                              tween: Tween(begin: turnLeft / turnLimit, end: 0),
                              duration: Duration(seconds: turnLeft),
                              builder: (_, v, _) => _countdown(p, v),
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
                if (annoyed)
                  Positioned(
                    right: 0,
                    top: 0,
                    child: _sticker(
                      Colors.white,
                      const Text(
                        '😤',
                        style: TextStyle(fontSize: 14, height: 1.2),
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
                if (pl.finished)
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

/// The "whose turn" marker: a small solid arrow in the color in play, tipped onto
/// the table like the ring, that keeps nudging toward the player.
class _TurnPointer extends StatefulWidget {
  final Color color;
  final double angle; // 0 = apex up
  const _TurnPointer({required this.color, required this.angle});

  @override
  State<_TurnPointer> createState() => _TurnPointerState();
}

class _TurnPointerState extends State<_TurnPointer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 550),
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
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) => Transform(
      alignment: Alignment.center,
      transform: _onTable(box.maxWidth, .6),
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) => CustomPaint(
          size: box.biggest,
          painter: _TurnArrow(
            widget.color,
            widget.angle,
            5 * Curves.easeInOut.transform(_c.value),
          ),
        ),
      ),
    ),
  );
}

class _TurnArrow extends CustomPainter {
  final Color color;
  final double angle, nudge;
  const _TurnArrow(this.color, this.angle, this.nudge);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final flat = Path()
      ..moveTo(0, -h * .45 - nudge)
      ..lineTo(w * .46, h * .34 - nudge)
      ..lineTo(0, h * .14 - nudge)
      ..lineTo(-w * .46, h * .34 - nudge)
      ..close();
    // turned before the side is added, so the thickness always shows below
    final turned = flat
        .transform(Matrix4.rotationZ(angle).storage)
        .shift(size.center(Offset.zero));
    _solidArrow(canvas, turned, color, 6, (c) => Paint()..color = c);
  }

  @override
  bool shouldRepaint(_TurnArrow old) =>
      old.color != color || old.angle != angle || old.nudge != nudge;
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
