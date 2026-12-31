import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../fx/director.dart';
import '../fx/fx.dart';
import '../fx/wheel.dart';
import '../net/client.dart';
import '../net/models.dart';
import '../theme.dart';
import '../widgets/round_table.dart';
import '../widgets/table_background.dart';
import '../widgets/table_layout.dart';
import '../widgets/uno_card_view.dart';
import 'results_screen.dart';

class GameScreen extends StatefulWidget {
  final GameClient client;

  /// Hands the table's director to the animation test screen.
  final void Function(Director director)? onDirector;
  const GameScreen({super.key, required this.client, this.onDirector});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with TickerProviderStateMixin {
  late final Fx _fx = Fx(this);
  late final Director _director = Director(widget.client, _fx);
  Timer? _settle; // runs while the phone turns
  bool _turned = false; // the screen is wide
  bool _ready = false; // and has stopped turning: show the table
  bool _unoArmed = false; // "I will call UNO with my next play"

  GameClient get c => widget.client;

  /// What the table shows, which is behind the server while animations play.
  GameState get g => _director.view ?? c.game!;

  @override
  void initState() {
    super.initState();
    widget.onDirector?.call(_director);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _director.reducedMotion = MediaQuery.disableAnimationsOf(context);
    _awaitRotation(MediaQuery.orientationOf(context) == Orientation.landscape);
  }

  /// The table is not shown, or anything on it moved, until the screen has
  /// finished turning. A window that cannot turn gets it after a while anyway.
  void _awaitRotation(bool wide) {
    if (_ready || (_settle != null && (_turned || !wide))) return;
    _turned = wide;
    _settle?.cancel();
    _settle = Timer(Duration(milliseconds: wide ? 450 : 1500), () {
      _director.start();
      setState(() => _ready = true);
    });
  }

  @override
  void dispose() {
    _settle?.cancel();
    _director.dispose();
    _fx.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    super.dispose();
  }

  void _onPlay(int idx, Rect? from) {
    final card = g.hand[idx];
    final uno = _unoArmed;
    if (card.isWild) {
      _director.playWild(
        idx,
        from,
        (color) => c.play(idx, color: color, uno: uno),
      );
    } else {
      _director
        ..myPlayFrom = from
        ..myPlayIdx = idx;
      c.play(idx, uno: uno);
    }
    setState(() => _unoArmed = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return Scaffold(
        backgroundColor: TableBackground.night,
        body: TableBackground(dark: Palette.of(context).dark, table: false),
      );
    }
    return ListenableBuilder(
      listenable: _director,
      builder: (_, _) => _table(),
    );
  }

  Widget _table() {
    final me = g.players[g.you];
    final over = g.over && !_director.busy;

    // Prompts that need an answer from this player, shown once per state change.
    if (g.myTurn && g.phase == 'start_color' && !_director.busy) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _director.askStartColor(c.chooseColor);
      });
    }

    // display cutouts; the system bars are hidden
    final safe = MediaQuery.viewPaddingOf(context);
    const barH = 48.0;
    return Scaffold(
      backgroundColor: TableBackground.night,
      body: LayoutBuilder(
        builder: (context, box) {
          final t = TableLayout(box.biggest, safe);
          _director
            ..layout = t
            ..palette = Palette.of(context);
          return TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 250),
            builder: (_, v, child) => Opacity(opacity: v, child: child),
            onEnd: _director.tableShown,
            child: Stack(
              children: [
                // the table and the hand: no input while a major effect plays
                Positioned.fill(
                  child: AbsorbPointer(
                    absorbing: _director.busy,
                    // the results are read over a blurred table
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: over ? 1 : 0),
                      duration: _resultsFade,
                      builder: (_, v, child) => ImageFiltered(
                        enabled: v > 0,
                        imageFilter: ImageFilter.blur(
                          sigmaX: 7 * v,
                          sigmaY: 7 * v,
                        ),
                        child: child,
                      ),
                      child: _camera(
                        Stack(
                          children: [
                            // the table fills the whole screen
                            Positioned.fill(
                              child: RoundTable(
                                client: c,
                                g: g,
                                layout: t,
                                director: _director,
                              ),
                            ),
                            Positioned(
                              bottom: safe.bottom,
                              left: safe.left,
                              right: safe.right,
                              height: TableLayout.barH,
                              child: _bottomBar(t, me, safe),
                            ),
                            // above the Ekkaa button, clear of the table's rim
                            if (g.phase == 'drawn' && g.myTurn && !me.finished)
                              Positioned(
                                right:
                                    safe.right +
                                    _Actions.margin +
                                    (t.unoSize - _PassButton.width) / 2,
                                bottom:
                                    safe.bottom +
                                    _Actions.bottom +
                                    t.unoSize +
                                    4,
                                child: _PassButton(onTap: c.pass),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: safe.top,
                  left: safe.left,
                  right: safe.right,
                  height: barH,
                  child: _TopBar(client: c, g: g),
                ),
                if (_director.asking case final ask?)
                  Positioned.fill(
                    child: ColorPicker(
                      key: ObjectKey(ask),
                      speed: _fx.speed,
                      onPicked: ask.pick,
                      onFilled: ask.done,
                      onFlood: (color) => _fx.particles.burst(
                        box.biggest.center(Offset.zero),
                        color,
                      ),
                    ),
                  ),
                Positioned.fill(child: FxLayer(_fx)),
                if (over)
                  Positioned.fill(
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: _resultsFade,
                      builder: (_, v, child) =>
                          Opacity(opacity: v, child: child),
                      child: ResultsScreen(client: c),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// How long the results take to come up over the table.
  Duration get _resultsFade => _fx.off
      ? Duration.zero
      : Duration(milliseconds: (400 / _fx.speed).round());

  /// Pushes in toward the winner.
  Widget _camera(Widget child) => ValueListenableBuilder(
    valueListenable: _fx.camera,
    child: child,
    builder: (_, v, child) => Transform.scale(
      scale: 1 + .22 * v,
      alignment: Alignment.topLeft,
      origin: _fx.cameraAt,
      child: child,
    ),
  );

  Widget _bottomBar(TableLayout t, Player me, EdgeInsets safe) => Row(
    children: [
      SizedBox(width: t.myLeft),
      SizedBox(
        width: t.mySeatW,
        child: MySeat(g: g, size: t.avatar, director: _director),
      ),
      Expanded(
        child: SizedBox.expand(
          key: _fx.key('hand'),
          child: _Hand(
            g: g,
            me: me,
            director: _director,
            onPlay: _onPlay,
            // the table centre, measured from the hand's left edge
            center:
                t.map(TableLayout.tableCenter, Anchor.center).dx -
                safe.left -
                t.myLeft -
                t.mySeatW,
            safeBottom: safe.bottom,
          ),
        ),
      ),
      _Actions(
        client: c,
        g: g,
        unoSize: t.unoSize,
        unoArmed: _unoArmed,
        onUno: () {
          if (g.catchable == g.you) {
            c.callUno();
          } else {
            setState(() => _unoArmed = !_unoArmed);
          }
        },
      ),
    ],
  );
}

// ---------------- top bar ----------------

class _TopBar extends StatelessWidget {
  final GameClient client;
  final GameState g;
  const _TopBar({required this.client, required this.g});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 14, 0),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(
              Icons.arrow_back_rounded,
              color: Colors.white,
              shadows: [Shadow(blurRadius: 5, color: Colors.black87)],
            ),
            tooltip: 'Leave game',
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  backgroundColor: p.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(22),
                  ),
                  title: Text(
                    'Leave the game?',
                    style: displayStyle(ctx, size: 30),
                  ),
                  content: Text(
                    'A bot will take over your seat.',
                    style: GoogleFonts.dmSans(),
                  ),
                  actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  actions: [
                    SizedBox(
                      width: 130,
                      child: Pill(
                        'Stay',
                        primary: false,
                        height: 46,
                        onTap: () => Navigator.pop(ctx, false),
                      ),
                    ),
                    SizedBox(
                      width: 130,
                      child: Pill(
                        'Leave',
                        height: 46,
                        onTap: () => Navigator.pop(ctx, true),
                      ),
                    ),
                  ],
                ),
              );
              if (ok == true) client.leave();
            },
          ),
          const Spacer(),
          if (client.conn != Conn.online)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.black87,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                'reconnecting…',
                style: GoogleFonts.dmSans(
                  color: p.accent,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------- action buttons ----------------

class _Actions extends StatelessWidget {
  final GameClient client;
  final GameState g;
  final double unoSize;
  final bool unoArmed;
  final VoidCallback onUno;
  const _Actions({
    required this.client,
    required this.g,
    required this.unoSize,
    required this.unoArmed,
    required this.onUno,
  });

  static const margin = 10.0, bottom = 8.0; // from the corner of the screen

  @override
  Widget build(BuildContext context) {
    // Once you are out of cards there is nothing left to do but watch.
    if (g.me.finished) return const SizedBox(width: 8);
    final unoLit = unoArmed || g.catchable == g.you;
    final canKaat = g.catchable != -1 && g.catchable != g.you;
    final kaat = unoSize * .4; // of the circle
    final tap = math.max(40.0, kaat);

    return Padding(
      padding: const EdgeInsets.only(right: margin, bottom: bottom),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          // kept when empty, so the hand does not move when the button comes
          SizedBox(
            width: tap,
            height: tap,
            child: canKaat
                ? _KaatButton(size: kaat, onTap: client.catchUno)
                : null,
          ),
          const SizedBox(width: 6),
          GestureDetector(
            onTap: onUno,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: unoSize,
              height: unoSize,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xFFE81C16),
                    Color(0xFFEE3B12),
                    Color(0xFFFF9A1F),
                  ],
                ),
                border: Border.all(
                  color: unoLit
                      ? const Color(0xFFFFE23F)
                      : const Color(0xFFB3150E),
                  width: unoLit ? 5 : 2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: unoLit
                        ? const Color(0xFFFFE23F)
                        : Colors.black.withValues(alpha: .4),
                    blurRadius: unoLit ? 20 : 8,
                    offset: unoLit ? Offset.zero : const Offset(0, 4),
                  ),
                ],
              ),
              child: Stack(
                fit: StackFit.expand,
                alignment: Alignment.center,
                children: [
                  // the gloss
                  Positioned(
                    top: unoSize * .02,
                    left: unoSize * .14,
                    right: unoSize * .14,
                    height: unoSize * .32,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.all(
                          Radius.elliptical(unoSize * .34, unoSize * .17),
                        ),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.white.withValues(alpha: .65),
                            Colors.white.withValues(alpha: .02),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: unoSize * .08),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Transform.rotate(
                        angle: -.14,
                        child: Text(
                          'Ekkaa!',
                          style: GoogleFonts.dmSans(
                            fontSize: unoSize * .27,
                            fontWeight: FontWeight.w900,
                            fontStyle: FontStyle.italic,
                            color: const Color(0xFFFFE23F),
                            height: 1,
                            shadows: const [
                              Shadow(blurRadius: 3, color: Color(0xFF5A0A06)),
                              Shadow(
                                offset: Offset(2, 2),
                                color: Color(0xFF5A0A06),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Catches the player who forgot to call: "No Ekkaa!" is on their avatar.
class _KaatButton extends StatelessWidget {
  final double size; // of the circle; the area around it takes taps too
  final VoidCallback onTap;
  const _KaatButton({required this.size, required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Center(
        child: Container(
          key: const ValueKey('kaat'),
          width: size,
          height: size,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFE81C16), Color(0xFFEE3B12)],
            ),
            border: Border.all(color: const Color(0xFFFFE23F), width: 2),
            boxShadow: const [BoxShadow(blurRadius: 6, color: Colors.black54)],
          ),
          child: FittedBox(
            child: Text(
              'Kaat!',
              style: GoogleFonts.dmSans(
                fontWeight: FontWeight.w900,
                fontStyle: FontStyle.italic,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Ends my turn after drawing.
class _PassButton extends StatelessWidget {
  final VoidCallback onTap;
  const _PassButton({required this.onTap});

  static const width = 96.0;
  static const _ink = Color(0xFF3A2414);

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Pass',
    excludeSemantics: true,
    onTap: onTap,
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        width: width,
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFFFFF6E0),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _ink, width: 2.5),
          boxShadow: const [
            BoxShadow(
              blurRadius: 6,
              offset: Offset(0, 3),
              color: Colors.black54,
            ),
          ],
        ),
        child: Text(
          'Pass',
          style: GoogleFonts.dmSans(
            fontSize: 16,
            height: 1,
            fontWeight: FontWeight.w800,
            color: _ink,
          ),
        ),
      ),
    ),
  );
}

// ---------------- hand ----------------

class _Hand extends StatefulWidget {
  final GameState g;
  final Player me;
  final Director director;
  final void Function(int idx, Rect? from) onPlay;
  final double center, safeBottom;
  const _Hand({
    required this.g,
    required this.me,
    required this.director,
    required this.onPlay,
    required this.center,
    required this.safeBottom,
  });

  @override
  State<_Hand> createState() => _HandState();
}

class _HandState extends State<_Hand> {
  static const w = TableLayout.handCard;

  /// My cards hang off the bottom of the screen: only the top 80% shows.
  static const sink = TableLayout.handSink;

  /// Cards close up, or make room, over this long.
  static const slide = Duration(milliseconds: 240);

  // cards are remembered by id: their places change as the hand does
  int? _sel; // tapped card: it rises, its left/right neighbours rise a little
  int? _open; // the cards around this one are spread; still while dragging
  int? _drag; // card currently being dragged
  Offset _dragOff =
      Offset.zero; // how far the finger has dragged the card (x right, y down)

  @override
  void didUpdateWidget(covariant _Hand old) {
    super.didUpdateWidget(old);
    if (widget.g.hand.length != old.g.hand.length) _sel = _open = null;
    if (_drag != null && !widget.director.handIds.contains(_drag)) {
      _drag = null;
      _dragOff = Offset.zero;
    }
  }

  /// Pull a card this far toward the table to play it.
  static const playDistance = 70.0;

  void _tap(int id) => setState(() => _sel = _open = _sel == id ? null : id);

  /// Hand positions in display order: cards of the same color sit together
  /// (numbers first, then actions), wilds at the end. Values are indices into g.hand.
  List<int> _display(GameState g) {
    const colors = ['red', 'yellow', 'green', 'blue'];
    const kinds = ['number', 'skip', 'reverse', 'draw2', 'wild', 'wild4'];
    int key(int i) {
      final c = g.hand[i];
      final col = colors.indexOf(c.color);
      return (col < 0 ? 9 : col) * 1000 +
          kinds.indexOf(c.kind) * 20 +
          (c.kind == 'number' ? c.num : 0);
    }

    final order = [for (var i = 0; i < g.hand.length; i++) i];
    order.sort((a, b) {
      final d = key(a).compareTo(key(b));
      return d != 0 ? d : a.compareTo(b);
    });
    return order;
  }

  void _dragEnd(int id, bool ok, Velocity v) {
    // Any direction toward the table counts: pulled far enough, and not downward.
    final towardTable = _dragOff.dy < -20;
    final flung = v.pixelsPerSecond.dy < -900;
    final play =
        ok && ((towardTable && _dragOff.distance >= playDistance) || flung);
    setState(() {
      _drag = null;
      _dragOff = Offset.zero;
      // a card that was not played stays highlighted
      _sel = _open = play ? null : id;
    });
    final idx = widget.director.handIds.indexOf(id);
    if (play && idx >= 0) {
      widget.onPlay(idx, widget.director.fx.rect('card$id'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.g;
    final ids = widget.director.handIds;
    final shownOrder = _display(g);
    final n = shownOrder.length;
    final sel = _sel == null
        ? -1
        : shownOrder.indexWhere((i) => ids[i] == _sel);
    final open = _open == null
        ? -1
        : shownOrder.indexWhere((i) => ids[i] == _open);

    return LayoutBuilder(
      builder: (context, box) {
        // a gentle fan: the ends lean no further than in a hand of four
        final perCard = n <= 1 ? 0.0 : math.min(.075, 3 * .075 / (n - 1));
        // the fan leans the end cards outward; keep that much free each side
        final lean = math.min((n - 1) / 2 * perCard, .5);
        final pad = math.max(
          16.0,
          w / 2 * math.cos(lean) + w * 2.4 * math.sin(lean) - w / 2 + 4,
        );
        // Never wider than four cards side by side: more than that squeeze
        // into the same width. Centred under the table if there is room there.
        const widest = 4 * w;
        // however few, each card lies over the one before it
        const apart = .75; // of a card's width, at most
        final mid0 = widget.center;
        final centred = 2 * math.min(mid0, box.maxWidth - mid0) - 2 * pad;
        final fits = centred >= math.min(widest, w + (n - 1) * 28.0);
        final room = math.min(widest, fits ? centred : box.maxWidth - 2 * pad);
        final step = n <= 1
            ? 0.0
            : math.max(0.0, math.min(w * apart, (room - w) / (n - 1)));
        // A playable card, and a tapped one with two either side, open up
        // enough to be read, beyond that width if need be; only the screen
        // holds them back.
        final extra = [
          for (var i = 0; i < n - 1; i++)
            widget.director.glow.contains(ids[shownOrder[i]]) ||
                    (open >= 0 && (i - open).abs() <= 2)
                ? math.max(0.0, w * .5 - step)
                : 0.0,
        ];
        final packed = w + (n - 1) * step;
        final wanted = extra.fold(0.0, (a, b) => a + b);
        final spare = math.max(0.0, box.maxWidth - 2 * pad - packed);
        final share = wanted > spare ? spare / wanted : 1.0;
        final lefts = [0.0];
        for (var i = 0; i < n - 1; i++) {
          lefts.add(lefts[i] + step + extra[i] * share);
        }
        final total = w + (n <= 1 ? 0.0 : lefts.last);
        final left0 = fits
            ? (mid0 - total / 2).clamp(
                pad,
                math.max(pad, box.maxWidth - pad - total),
              )
            : (box.maxWidth - total) / 2;

        Widget cardAt(int i) {
          final idx = shownOrder[i];
          final id = ids[idx];
          final ok = widget.director.glow.contains(id);
          final card = g.hand[idx];
          final chosen = sel == i;
          final near = sel >= 0 && (i - sel).abs() == 1;
          final mid = (n - 1) / 2;
          // a fan: every card tilts about a point below the hand, so the
          // cards spread outward and point up like cards held in a hand
          final tilt = (i - mid) * perCard;
          final dragging = _drag == id;
          final lift = dragging
              ? 44 - _dragOff.dy
              : chosen
              ? 44.0
              : ok
              ? TableLayout.playableLift
              : near
              ? 10.0
              : 0.0;
          return AnimatedPositioned(
            key: ValueKey(id),
            duration: dragging ? Duration.zero : slide,
            curve: Curves.easeOut,
            left: left0 + lefts[i] + (dragging ? _dragOff.dx : 0),
            bottom: lift - sink - widget.safeBottom,
            width: w,
            child: Semantics(
              button: true,
              enabled: ok,
              label:
                  '${ok ? 'Playable' : 'Card'} ${card.color} ${card.kind} ${card.kind == 'number' ? card.num : ''}',
              excludeSemantics: true,
              onTap: () => _tap(id),
              child: GestureDetector(
                onTap: () => _tap(id),
                onPanStart: (_) => setState(() {
                  _drag = id;
                  _sel = id;
                  _dragOff = Offset.zero;
                }),
                onPanUpdate: (d) => setState(() => _dragOff += d.delta),
                onPanEnd: (d) => _dragEnd(id, ok, d.velocity),
                onPanCancel: () => setState(() {
                  _drag = null;
                  _dragOff = Offset.zero;
                }),
                child: AnimatedRotation(
                  turns: chosen ? 0 : tilt / (2 * math.pi),
                  duration: slide,
                  curve: Curves.easeOut,
                  alignment: const Alignment(0, 2.2),
                  child: _Flip(
                    dealing: widget.director.dealing,
                    child: KeyedSubtree(
                      key: widget.director.fx.key('card$id'),
                      // the warm glow marks what can be played; selecting a
                      // card adds no light
                      child: UnoCardView(card: card, width: w, glow: ok),
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        // cards keep their natural stacking order: a raised card is only lifted,
        // it never covers (or slides under) the cards next to it
        return Stack(
          clipBehavior: Clip.none,
          children: [for (var i = 0; i < n; i++) cardAt(i)],
        );
      },
    );
  }
}

/// A card dealt to me lands face down and turns over.
class _Flip extends StatefulWidget {
  final bool dealing;
  final Widget child;
  const _Flip({required this.dealing, required this.child});

  @override
  State<_Flip> createState() => _FlipState();
}

class _FlipState extends State<_Flip> {
  late final bool _flip = widget.dealing;

  @override
  Widget build(BuildContext context) => !_flip
      ? widget.child
      : TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 220),
          child: widget.child,
          // narrowed by clipping, not scaling: squeezing the numbers flat
          // leaves smears on them afterwards
          builder: (_, v, child) => ClipRect(
            clipper: _Turn(v == 1 ? null : (1 - 2 * v).abs()),
            clipBehavior: v == 1 ? Clip.none : Clip.hardEdge,
            child: v < .5
                ? const UnoCardView(back: true, width: _HandState.w)
                : child,
          ),
        );
}

/// The middle [share] of a card's width, as it turns over.
class _Turn extends CustomClipper<Rect> {
  final double? share;
  const _Turn(this.share);

  @override
  Rect getClip(Size size) => Rect.fromCenter(
    center: size.center(Offset.zero),
    width: size.width * (share ?? 1),
    height: size.height,
  );

  @override
  bool shouldReclip(_Turn old) => old.share != share;
}
