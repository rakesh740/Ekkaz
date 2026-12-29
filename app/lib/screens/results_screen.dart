import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../fx/effects.dart';
import '../fx/fx.dart';
import '../net/client.dart';
import '../net/models.dart';
import '../theme.dart';

/// Seat colors, same order as the lobby and the table.
const _seatColors = ['red', 'green', 'yellow', 'blue', 'red', 'green'];

String ordinal(int n) => switch (n) {
  1 => '1st',
  2 => '2nd',
  3 => '3rd',
  _ => '${n}th',
};

/// Shown when the game is over: 1st, 2nd and 3rd on a podium, everyone else listed below.
class ResultsScreen extends StatefulWidget {
  final GameClient client;
  const ResultsScreen({super.key, required this.client});

  @override
  State<ResultsScreen> createState() => _ResultsScreenState();
}

class _ResultsScreenState extends State<ResultsScreen>
    with TickerProviderStateMixin {
  late final Fx _fx = Fx(this);
  bool _started = false;

  GameClient get client => widget.client;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _fx.speed = MediaQuery.disableAnimationsOf(context) ? 0 : client.fxSpeed;
    if (!_started) {
      _started = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _celebrate());
    }
  }

  @override
  void dispose() {
    _fx.dispose();
    super.dispose();
  }

  /// The banner, the medals to their winners, then coins into the title.
  Future<void> _celebrate() async {
    if (!mounted || _fx.off) return;
    final title = _fx.rect('title');
    final g = client.game;
    if (title == null || g == null) return;
    final top = Offset(title.center.dx, 0);
    final won = g.ranking.take(2).contains(g.you);
    await _fx.banner(won ? 'WIN!' : 'GAME OVER', title.center);
    for (var place = 1; place <= 3; place++) {
      if (!mounted) return;
      final to = _fx.rect('medal$place')?.center;
      if (to != null) await _fx.medal(place, top, to);
      if (to != null && !_fx.off) {
        _fx.particles.burst(to, gold, count: 18, speed: 150);
      }
    }
    if (mounted) await _fx.coins(Offset(title.center.dx, -20), title.center);
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final g = client.game!;
    final ranked = [for (final seat in g.ranking) g.players[seat]];
    final myPlace = ranked.indexWhere((pl) => pl.seat == g.you) + 1;
    final top = ranked.take(3).toList();
    final rest = ranked.skip(3).toList();
    final youWon = myPlace >= 1 && myPlace <= 2;

    final standing = <Widget>[
      Text(
        youWon ? 'You won!' : 'Game over',
        key: _fx.key('title'),
        textAlign: TextAlign.center,
        style: displayStyle(context, size: 40),
      ),
      const SizedBox(height: 6),
      Text(
        myPlace == 0
            ? ''
            : youWon
            ? 'You finished ${ordinal(myPlace)}'
            : 'You ended ${ordinal(myPlace)}',
        textAlign: TextAlign.center,
        style: GoogleFonts.dmSans(
          fontSize: 16,
          color: p.fg.withValues(alpha: .65),
        ),
      ),
      const SizedBox(height: 10),
      _Podium(top: top, you: g.you, fx: _fx),
    ];
    final others = <Widget>[
      if (rest.isNotEmpty)
        Expanded(
          child: ListView.separated(
            itemCount: rest.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (_, i) =>
                _RestRow(place: i + 4, pl: rest[i], you: rest[i].seat == g.you),
          ),
        )
      else
        const Spacer(),
      const SizedBox(height: 12),
      if (client.isHost)
        Pill('Play again', height: 46, onTap: client.start)
      else
        Padding(
          padding: const EdgeInsets.all(14),
          child: Text(
            'Waiting for the host…',
            textAlign: TextAlign.center,
            style: GoogleFonts.dmSans(color: p.fg.withValues(alpha: .55)),
          ),
        ),
      const SizedBox(height: 10),
      Pill('Leave', primary: false, height: 46, onTap: client.leave),
    ];

    final screen = Scaffold(
      body: Ground(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 860),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
                child: LayoutBuilder(
                  builder: (context, box) => box.maxWidth > box.maxHeight
                      ? Row(
                          children: [
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: standing,
                              ),
                            ),
                            const SizedBox(width: 28),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: others,
                              ),
                            ),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SizedBox(height: 24),
                            ...standing,
                            const SizedBox(height: 20),
                            ...others,
                          ],
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Stack(
      children: [
        screen,
        Positioned.fill(child: FxLayer(_fx)),
      ],
    );
  }
}

/// 1st in the middle (tallest), 2nd on the left, 3rd on the right.
class _Podium extends StatelessWidget {
  final List<Player> top;
  final int you;
  final Fx fx;
  const _Podium({required this.top, required this.you, required this.fx});

  @override
  Widget build(BuildContext context) {
    // visual order: 2nd, 1st, 3rd
    final slots = <(int, Player?)>[
      (2, top.length > 1 ? top[1] : null),
      (1, top.isNotEmpty ? top[0] : null),
      (3, top.length > 2 ? top[2] : null),
    ];
    return SizedBox(
      height: 190,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final (place, pl) in slots)
            Expanded(
              child: pl == null
                  ? const SizedBox()
                  : _PodiumStep(
                      place: place,
                      pl: pl,
                      you: pl.seat == you,
                      medalKey: fx.key('medal$place'),
                    ),
            ),
        ],
      ),
    );
  }
}

class _PodiumStep extends StatelessWidget {
  final int place;
  final Player pl;
  final bool you;
  final Key medalKey; // where the medal flies to
  const _PodiumStep({
    required this.place,
    required this.pl,
    required this.you,
    required this.medalKey,
  });

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final height = switch (place) {
      1 => 70.0,
      2 => 52.0,
      _ => 38.0,
    };
    final medal = switch (place) {
      1 => const Color(0xFFE6B52A), // gold
      2 => const Color(0xFFA9ADB3), // silver
      _ => const Color(0xFFB87942), // bronze
    };
    final color = p.unoColor(_seatColors[pl.seat % _seatColors.length]);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (place == 1)
            Icon(Icons.emoji_events_rounded, color: medal, size: 30),
          const SizedBox(height: 4),
          Container(
            key: medalKey,
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
              border: Border.all(color: medal, width: 3.5),
              boxShadow: liftShadow(p, small: true),
            ),
            alignment: Alignment.center,
            child: pl.bot
                ? const Icon(
                    Icons.smart_toy_rounded,
                    size: 28,
                    color: Colors.white,
                  )
                : Text(
                    pl.name.isEmpty ? '?' : pl.name[0].toUpperCase(),
                    style: GoogleFonts.dmSans(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 24,
                    ),
                  ),
          ),
          const SizedBox(height: 6),
          Text(
            you ? '${pl.name} (you)' : pl.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.dmSans(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: p.fg,
            ),
          ),
          const SizedBox(height: 6),
          Container(
            height: height,
            alignment: Alignment.topCenter,
            padding: const EdgeInsets.only(top: 10),
            decoration: BoxDecoration(
              color: you ? p.youFill : p.surface,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(16),
              ),
              border: Border.all(
                color: you ? p.youBorder : p.fg.withValues(alpha: .07),
                width: you ? 2 : 1,
              ),
              boxShadow: liftShadow(p, small: true),
            ),
            child: Text(
              '$place',
              style: GoogleFonts.instrumentSerif(
                fontSize: 44,
                height: 1,
                color: medal,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RestRow extends StatelessWidget {
  final int place;
  final Player pl;
  final bool you;
  const _RestRow({required this.place, required this.pl, required this.you});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final color = p.unoColor(_seatColors[pl.seat % _seatColors.length]);
    return Panel(
      color: you ? p.youFill : p.surface,
      borderColor: you ? p.youBorder : null,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          SizedBox(
            width: 34,
            child: Text(
              '$place',
              style: GoogleFonts.instrumentSerif(
                fontSize: 26,
                height: 1,
                color: p.fg.withValues(alpha: .6),
              ),
            ),
          ),
          CircleAvatar(
            radius: 16,
            backgroundColor: color,
            child: pl.bot
                ? const Icon(
                    Icons.smart_toy_rounded,
                    size: 18,
                    color: Colors.white,
                  )
                : Text(
                    pl.name.isEmpty ? '?' : pl.name[0].toUpperCase(),
                    style: GoogleFonts.dmSans(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              you ? '${pl.name} (you)' : pl.name,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.dmSans(
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
