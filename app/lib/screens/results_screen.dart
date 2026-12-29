import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../fx/effects.dart';
import '../fx/fx.dart';
import '../net/client.dart';
import '../net/models.dart';
import '../theme.dart';
import '../widgets/avatar.dart';
import '../widgets/uno_card_view.dart';

/// Seat colors, same order as the lobby and the table.
const _seatColors = ['red', 'green', 'yellow', 'blue', 'red', 'green'];

String ordinal(int n) => switch (n) {
  1 => '1st',
  2 => '2nd',
  3 => '3rd',
  _ => '${n}th',
};

/// Shown over the blurred table when the game is over: the remaining hands turn
/// face up, the medals go out, then the banner and "Play again".
class ResultsScreen extends StatefulWidget {
  final GameClient client;

  /// Set from the debug panel, to look at the results without ending a game.
  final GameState? preview;
  final VoidCallback? onClose;
  const ResultsScreen({
    super.key,
    required this.client,
    this.preview,
    this.onClose,
  });

  @override
  State<ResultsScreen> createState() => _ResultsScreenState();
}

/// The part of t that runs from [a] to [b], as 0..1.
double _part(double t, double a, double b) =>
    ((t - a) / (b - a)).clamp(0.0, 1.0);

class _ResultsScreenState extends State<ResultsScreen>
    with TickerProviderStateMixin {
  late final Fx _fx = Fx(this);
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 3),
  );
  bool _started = false, _burst = false;

  /// When in the run the banner lands.
  static const _bannerAt = .72;

  static final _dark = buildTheme(Brightness.dark);

  GameState get g => widget.preview ?? widget.client.game!;

  /// The first two win (with two players, only the first): the game ends there.
  bool get _won {
    final place = g.ranking.indexOf(g.you) + 1;
    return place >= 1 && place <= math.min(2, g.players.length - 1);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _fx.speed = MediaQuery.disableAnimationsOf(context)
        ? 0
        : widget.client.fxSpeed;
    if (_started) return;
    _started = true;
    if (_fx.off) {
      _c.value = 1;
      return;
    }
    _c
      ..duration = Duration(milliseconds: (3000 / _fx.speed).round())
      ..addListener(_celebrate)
      ..forward();
  }

  /// Coins into the banner and confetti, for a win.
  void _celebrate() {
    if (_burst || _c.value < _bannerAt || !_won) return;
    _burst = true;
    final at = _fx.rect('title')?.center;
    if (at == null) return;
    _fx.confetti(at);
    _fx.coins(Offset(at.dx, -20), at);
  }

  @override
  void dispose() {
    _c.dispose();
    _fx.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ranked = [for (final seat in g.ranking) g.players[seat]];
    final myPlace = ranked.indexWhere((pl) => pl.seat == g.you) + 1;

    final board = SizedBox(
      width: 700,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = _c.value;
          final banner = _part(t, _bannerAt, _bannerAt + .1);
          final buttons = _part(t, .86, 1);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 74,
                child: Center(
                  child: Opacity(
                    key: _fx.key('title'),
                    opacity: banner > 0 ? 1 : 0,
                    child: Transform.scale(
                      scale: banner > 0 ? slam(banner, 300) : 1,
                      child: _Banner(
                        _won ? 'WIN!' : '${ordinal(myPlace)} place',
                        won: _won,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < ranked.length; i++)
                    Expanded(
                      child: _Placed(
                        place: i + 1,
                        pl: ranked[i],
                        you: ranked[i].seat == g.you,
                        cards: ranked[i].seat < g.hands.length
                            ? g.hands[ranked[i].seat]
                            : const [],
                        width: 700 / ranked.length - 8,
                        // hands turn over first, then the medals, 1st first
                        flip: _part(t, .04 + i * .02, .3 + i * .02),
                        medal: _part(t, .34 + i * .08, .46 + i * .08),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              IgnorePointer(
                ignoring: buttons < 1,
                // the dark theme's buttons: these sit on a dark scrim
                child: Opacity(
                  opacity: buttons,
                  child: Theme(data: _dark, child: _buttons()),
                ),
              ),
            ],
          );
        },
      ),
    );

    return Material(
      type: MaterialType.transparency,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Color(0x99000000)),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Center(
                child: FittedBox(fit: BoxFit.scaleDown, child: board),
              ),
            ),
          ),
          FxLayer(_fx),
        ],
      ),
    );
  }

  Widget _buttons() => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      SizedBox(
        width: 170,
        child: Pill(
          widget.onClose == null ? 'Leave' : 'Close',
          primary: false,
          height: 46,
          onTap: widget.onClose ?? widget.client.leave,
        ),
      ),
      const SizedBox(width: 14),
      SizedBox(
        width: 230,
        child: widget.client.isHost
            ? Pill('Play again', height: 46, onTap: widget.client.start)
            : Text(
                'Waiting for the host…',
                textAlign: TextAlign.center,
                style: GoogleFonts.dmSans(color: Colors.white70),
              ),
      ),
    ],
  );
}

/// "WIN!" on gold, or the place on a dark band.
class _Banner extends StatelessWidget {
  final String text;
  final bool won;
  const _Banner(this.text, {required this.won});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 10),
    decoration: BoxDecoration(
      color: won ? gold : const Color(0xFF2B2420),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: Colors.white, width: 3),
      boxShadow: const [BoxShadow(blurRadius: 16, color: Colors.black54)],
    ),
    child: fxText(
      text,
      38,
      won ? const Color(0xFF8A3B00) : Colors.white,
      edge: won ? Colors.white : Colors.black,
    ),
  );
}

/// One column of the results: medal, avatar, name and the cards left over.
class _Placed extends StatelessWidget {
  final int place;
  final Player pl;
  final bool you;
  final List<UnoCard> cards;
  final double width, flip, medal;
  const _Placed({
    required this.place,
    required this.pl,
    required this.you,
    required this.cards,
    required this.width,
    required this.flip,
    required this.medal,
  });

  static const _cardW = 32.0;

  Widget _medal() {
    final colors = switch (place) {
      1 => const [Color(0xFFFFE9A0), Color(0xFFB8860B)],
      2 => const [Color(0xFFF2F4F7), Color(0xFF80868E)],
      3 => const [Color(0xFFE9B98A), Color(0xFF8A5526)],
      4 => const [Color(0xFFA9A49C), Color(0xFF4F4A44)],
      _ => const [Color(0x00000000), Color(0x00000000)],
    };
    return Container(
      width: 46,
      height: 46,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
        border: place <= 4 ? Border.all(color: Colors.white, width: 2.5) : null,
      ),
      child: fxText(ordinal(place), 15, Colors.white, edge: Colors.black54),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final color = p.unoColor(_seatColors[pl.seat % _seatColors.length]);
    final n = cards.length;
    final step = n <= 1 ? 0.0 : math.min(19.0, (width - _cardW) / (n - 1));
    final share = (1 - 2 * flip).abs();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Opacity(
          opacity: medal > 0 ? 1 : 0,
          child: Transform.scale(
            scale: medal > 0 ? slam(medal, 300) : 1,
            child: _medal(),
          ),
        ),
        const SizedBox(height: 8),
        Avatar(
          pl: pl,
          size: 54,
          color: color,
          border: you ? p.youBorder : Colors.white,
          borderWidth: you ? 3.5 : 2.5,
        ),
        const SizedBox(height: 4),
        Text(
          you ? '${pl.name} (you)' : pl.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.dmSans(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: n == 0 ? width : _cardW + (n - 1) * step,
          height: _cardW * 1.5,
          child: n == 0
              ? Text(
                  'No cards left',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.visible,
                  style: GoogleFonts.dmSans(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                )
              : Stack(
                  clipBehavior: Clip.none,
                  children: [
                    for (var i = 0; i < n; i++)
                      Positioned(
                        left: i * step,
                        // narrowed by clipping, not scaling, as it turns
                        child: ClipRect(
                          clipper: _Middle(share),
                          clipBehavior: flip == 1 ? Clip.none : Clip.hardEdge,
                          child: flip < .5
                              ? const UnoCardView(back: true, width: _cardW)
                              : UnoCardView(card: cards[i], width: _cardW),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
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
