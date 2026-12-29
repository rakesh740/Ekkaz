// Temporary: a button for every effect. Shown in debug builds only.
import 'package:flutter/material.dart';

import '../net/models.dart';
import 'director.dart';
import 'events.dart';

class DebugPanel extends StatelessWidget {
  final Director director;
  final GameState g;
  final void Function(GameState preview) onResults;
  const DebugPanel({
    super.key,
    required this.director,
    required this.g,
    required this.onResults,
  });

  @override
  Widget build(BuildContext context) {
    // act on the first opponent, and on me where the effect is about me
    final other = (g.you + 1) % g.players.length;
    final next = (g.you + 2) % g.players.length;

    Widget button(String label, void Function() run) => FilledButton.tonal(
      onPressed: run,
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        minimumSize: const Size(0, 30),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(label),
    );
    Widget event(String label, List<FxEvent> events) =>
        button(label, () => director.play(events));

    FxEvent e(
      FxType type, {
      int n = 0,
      String color = 'red',
      bool isPenalty = false,
    }) => FxEvent(
      type,
      seat: other,
      isPenalty: isPenalty,
      to: next,
      n: n,
      color: color,
      card: UnoCard(color, 'number', 5),
    );

    // the results as they would look with everyone placed in seat order
    void results() => onResults(
      GameState(
        phase: 'game_over',
        you: g.you,
        current: g.current,
        dir: g.dir,
        drawCount: g.drawCount,
        catchable: -1,
        turnLeft: 0,
        turnLimit: g.turnLimit,
        hand: const [],
        playable: const [],
        players: g.players,
        finished: const [],
        ranking: [for (var i = 0; i < g.players.length; i++) i],
        top: g.top,
        color: g.color,
        hands: [for (final p in g.players) g.hand.take(p.seat).toList()],
      ),
    );

    return SizedBox(
      width: 250,
      child: Material(
        color: Colors.black87,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              event('Shuffle', [e(FxType.shuffle)]),
              event('Deal', [e(FxType.deal)]),
              event('Play', [e(FxType.play)]),
              event('Draw', [e(FxType.draw, n: 1)]),
              event('Turn', [e(FxType.turn)]),
              event('Skip', [e(FxType.skip)]),
              event('Reverse', [e(FxType.reverse, color: 'green')]),
              event('Wild', [e(FxType.color, color: 'blue')]),
              event('+2', [e(FxType.penalty, n: 2, color: 'yellow')]),
              event('+4 draw', [
                e(FxType.draw, n: 4, color: 'red', isPenalty: true),
              ]),
              event('Last card', [e(FxType.lastCard)]),
              event('Caught', [e(FxType.caught)]),
              event('Winning', [e(FxType.finished, n: 1)]),
              button('Results', results),
            ],
          ),
        ),
      ),
    );
  }
}
