import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../fx/debug_panel.dart';
import '../fx/director.dart';
import '../fx/fx.dart';
import '../fx/wheel.dart';
import '../net/client.dart';
import '../net/models.dart';
import '../theme.dart';
import '../widgets/round_table.dart';
import '../widgets/table_layout.dart';
import '../widgets/uno_card_view.dart';

class GameScreen extends StatefulWidget {
  final GameClient client;
  const GameScreen({super.key, required this.client});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with TickerProviderStateMixin {
  late final Fx _fx = Fx(this);
  late final Director _director = Director(widget.client, _fx);
  bool _started = false;
  bool _debug = false; // the temporary effects panel
  bool _unoArmed = false; // "I will call UNO with my next play"
  bool _askingColor = false;

  GameClient get c => widget.client;
  GameState get g => c.game!;

  @override
  void initState() {
    super.initState();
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
    if (!_started) {
      _started = true;
      _director.start();
    }
  }

  @override
  void dispose() {
    _director.dispose();
    _fx.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    super.dispose();
  }

  Future<void> _onPlay(int idx, Rect? from) async {
    final card = g.hand[idx];
    String color = '';
    if (card.isWild) {
      if (_askingColor) return;
      _askingColor = true;
      final picked = await pickColor(context);
      _askingColor = false;
      if (picked == null || !mounted) return;
      color = picked;
    }
    _director.myPlayFrom = from;
    c.play(
      idx,
      color: color,
      uno: _unoArmed || g.hand.length == 2 && _unoArmed,
    );
    setState(() => _unoArmed = false);
  }

  Future<void> _startColor() async {
    if (_askingColor) return;
    _askingColor = true;
    final picked = await pickColor(context);
    _askingColor = false;
    if (picked != null) c.chooseColor(picked);
  }

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: _director, builder: (_, _) => _table());

  Widget _table() {
    final me = g.players[g.you];

    // Prompts that need an answer from this player, shown once per state change.
    if (g.myTurn && g.phase == 'start_color' && !_director.busy) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _startColor();
      });
    }

    // display cutouts; the system bars are hidden
    final safe = MediaQuery.viewPaddingOf(context);
    const barH = 48.0;
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, box) {
          final t = TableLayout(box.biggest, safe);
          _director
            ..layout = t
            ..palette = Palette.of(context);
          return Stack(
            children: [
              // the table and the hand: no input while a major effect plays
              Positioned.fill(
                child: AbsorbPointer(
                  absorbing: _director.busy,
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
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                top: safe.top,
                left: safe.left,
                right: safe.right,
                height: barH,
                child: _TopBar(
                  client: c,
                  g: g,
                  onDebug: kDebugMode
                      ? () => setState(() => _debug = !_debug)
                      : null,
                ),
              ),
              Positioned.fill(child: FxLayer(_fx)),
              if (_debug)
                Positioned(
                  top: safe.top + barH,
                  right: safe.right + 8,
                  child: DebugPanel(director: _director, g: g),
                ),
            ],
          );
        },
      ),
    );
  }

  /// Tips the table toward the viewer for the winning card.
  Widget _camera(Widget child) => ValueListenableBuilder(
    valueListenable: _fx.camera,
    child: child,
    builder: (_, v, child) => Transform(
      alignment: Alignment.center,
      transform: v == 0
          ? Matrix4.identity()
          : (Matrix4.identity()
              ..setEntry(3, 2, .0012)
              ..rotateX(-.22 * v)
              ..scaleByDouble(1 + .12 * v, 1 + .12 * v, 1, 1)),
      child: child,
    ),
  );

  Widget _bottomBar(TableLayout t, Player me, EdgeInsets safe) => Row(
    children: [
      SizedBox(width: t.myLeft),
      SizedBox(
        width: t.mySeatW,
        child: MySeat(client: c, g: g, size: t.avatar, director: _director),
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
  final VoidCallback? onDebug; // debug builds only
  const _TopBar({required this.client, required this.g, this.onDebug});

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
          if (onDebug != null)
            IconButton(
              icon: const Icon(
                Icons.bug_report_outlined,
                color: Colors.white54,
              ),
              tooltip: 'Effects (debug)',
              onPressed: onDebug,
            ),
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

  /// Kept even when empty, so the hand does not jump when a pill appears.
  static const pillW = 84.0;

  @override
  Widget build(BuildContext context) {
    // Once you are out of cards there is nothing left to do but watch.
    if (g.me.finished) return const SizedBox(width: 8);
    final canCatch = g.catchable != -1 && g.catchable != g.you;
    final iAmCatchable = g.catchable == g.you;
    final unoLit = unoArmed || iAmCatchable;
    final light = Theme.of(context).copyWith(brightness: Brightness.light);

    // the pills sit on bright scenery, so they are always the light-theme ones
    Widget pill(String label, VoidCallback onTap, {IconData? icon}) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: SizedBox(
        height: 32,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Theme(
            data: light,
            child: Pill(label, height: 32, icon: icon, onTap: onTap),
          ),
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(right: 10, bottom: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          SizedBox(
            width: pillW,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (g.phase == 'drawn' && g.myTurn) pill('Pass', client.pass),
                if (canCatch)
                  pill(
                    'Catch ${g.players[g.catchable].name}!',
                    client.catchUno,
                    icon: Icons.flag_rounded,
                  ),
              ],
            ),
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
                  Center(
                    child: Transform.rotate(
                      angle: -.14,
                      child: Text(
                        'ENO!',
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
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- hand ----------------

class _Hand extends StatefulWidget {
  final GameState g;
  final Player me;
  final Director director;
  final Future<void> Function(int idx, Rect? from) onPlay;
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
  static const w = 84.0;

  /// My cards hang off the bottom of the screen: only the top 80% shows.
  static const sink = w * 1.5 * .2;
  int? _sel; // tapped card: it rises, its left/right neighbours rise a little

  @override
  void didUpdateWidget(covariant _Hand old) {
    super.didUpdateWidget(old);
    if (widget.g.hand.length != old.g.hand.length) _sel = null;
  }

  int? _drag; // card currently being dragged
  Offset _dragOff =
      Offset.zero; // how far the finger has dragged the card (x right, y down)

  /// Pull a card this far toward the table to play it.
  static const playDistance = 70.0;

  void _tap(int i) => setState(() => _sel = _sel == i ? null : i);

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

    // cards still on their way are not in the hand yet (the newest come last)
    final landed = g.hand.length - widget.director.hidden(g.you);
    final order = [for (var i = 0; i < landed; i++) i];
    order.sort((a, b) {
      final d = key(a).compareTo(key(b));
      return d != 0 ? d : a.compareTo(b);
    });
    return order;
  }

  void _dragEnd(int i, bool ok, Velocity v) {
    // Any direction toward the table counts: pulled far enough, and not downward.
    final towardTable = _dragOff.dy < -20;
    final flung = v.pixelsPerSecond.dy < -900;
    final play =
        ok && ((towardTable && _dragOff.distance >= playDistance) || flung);
    setState(() {
      _drag = null;
      _dragOff = Offset.zero;
      _sel = play ? null : i; // a card that was not played stays highlighted
    });
    if (play) {
      final idx = _display(widget.g)[i]; // i is a display position
      widget.onPlay(idx, widget.director.fx.rect('card$idx'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.g;
    final shownOrder = _display(g);
    final n = shownOrder.length;
    final active = g.myTurn && (g.phase == 'play' || g.phase == 'drawn');
    final sel = _sel != null && _sel! < n ? _sel : null;

    return SizedBox(
      child: LayoutBuilder(
        builder: (context, box) {
          // Spread the cards like a hand: overlapped, but wide enough that the
          // corner (number / symbol and color) of every card stays readable.
          // a gentle fan: at most .2 rad at the ends, however big the hand
          final perCard = n <= 1 ? 0.0 : (.4 / (n - 1)).clamp(.02, .075);
          // the fan leans the end cards outward; keep that much free each side
          final lean = math.min((n - 1) / 2 * perCard, .5);
          final pad = math.max(
            16.0,
            w / 2 * math.cos(lean) + w * 2.4 * math.sin(lean) - w / 2 + 4,
          );
          // Centred under the table: overlap the cards more before giving up on
          // the centre, and only scroll when even the whole width is too little.
          final mid0 = widget.center;
          final centred = 2 * math.min(mid0, box.maxWidth - mid0) - 2 * pad - w;
          final fits = n <= 1 || centred >= (n - 1) * 28.0;
          final room = fits ? centred : box.maxWidth - 2 * pad - w;
          final step = n <= 1 ? 0.0 : (room / (n - 1)).clamp(28.0, w * .6);
          final total = w + (n - 1) * step;
          final left0 = math.max(
            pad,
            fits ? mid0 - total / 2 : (box.maxWidth - total) / 2,
          );
          final contentW = left0 + total + pad;

          Widget cardAt(int i) {
            final ok = active && g.playable.contains(shownOrder[i]);
            final card = g.hand[shownOrder[i]];
            final chosen = sel == i;
            final near = sel != null && (i - sel).abs() == 1;
            final mid = (n - 1) / 2;
            // a fan: every card tilts about a point below the hand, so the
            // cards spread outward and point up like cards held in a hand
            final tilt = (i - mid) * perCard;
            final dragging = _drag == i;
            final lift = dragging
                ? 30 - _dragOff.dy
                : chosen
                ? 30.0
                : near
                ? (ok ? 15.0 : 10.0)
                : ok
                ? 15.0
                : 0.0;
            return AnimatedPositioned(
              key: ValueKey('h${shownOrder[i]}'),
              duration: Duration(milliseconds: dragging ? 0 : 160),
              curve: Curves.easeOut,
              left: left0 + i * step + (dragging ? _dragOff.dx : 0),
              bottom: lift - sink - widget.safeBottom,
              width: w,
              child: Semantics(
                button: true,
                enabled: ok,
                label:
                    '${ok ? 'Playable' : 'Card'} ${card.color} ${card.kind} ${card.kind == 'number' ? card.num : ''}',
                excludeSemantics: true,
                onTap: () => _tap(i),
                child: GestureDetector(
                  onTap: () => _tap(i),
                  onPanStart: (_) => setState(() {
                    _drag = i;
                    _sel = i;
                    _dragOff = Offset.zero;
                  }),
                  onPanUpdate: (d) => setState(() => _dragOff += d.delta),
                  onPanEnd: (d) => _dragEnd(i, ok, d.velocity),
                  onPanCancel: () => setState(() {
                    _drag = null;
                    _dragOff = Offset.zero;
                  }),
                  child: Transform.rotate(
                    angle: chosen ? 0 : tilt,
                    alignment: const Alignment(0, 2.2),
                    child: _Flip(
                      dealing: widget.director.dealing,
                      child: KeyedSubtree(
                        key: widget.director.fx.key('card${shownOrder[i]}'),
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
          final order = [for (var i = 0; i < n; i++) i];
          final scrolls = contentW > box.maxWidth;
          return ClipRect(
            // a scrolled hand must not paint over my seat or the buttons, but
            // lifted cards still rise out of the bar
            clipper: const _SidesClipper(),
            clipBehavior: scrolls && _drag == null ? Clip.hardEdge : Clip.none,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              // only scrolls for very big hands, so card drags are not stolen
              physics: scrolls ? null : const NeverScrollableScrollPhysics(),
              clipBehavior: Clip.none,
              child: SizedBox(
                width: scrolls ? contentW : box.maxWidth,
                height: box.maxHeight,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [for (final i in order) cardAt(i)],
                ),
              ),
            ),
          );
        },
      ),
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

/// Clips left and right only.
class _SidesClipper extends CustomClipper<Rect> {
  const _SidesClipper();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(0, -1000, size.width, size.height + 100);

  @override
  bool shouldReclip(_SidesClipper old) => false;
}
