import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../fx/director.dart';
import '../net/client.dart';
import '../net/models.dart';
import 'game_screen.dart';

/// The real game table with made-up cards, to watch the throws with no server.
class AnimationTestScreen extends StatefulWidget {
  const AnimationTestScreen({super.key});

  @override
  State<AnimationTestScreen> createState() => _AnimationTestScreenState();
}

class _AnimationTestScreenState extends State<AnimationTestScreen> {
  late final _table = _FakeTable(() => Navigator.of(context).pop());
  Director? _director;
  bool _slow = false;
  int _opponent = 0;

  @override
  void dispose() {
    timeDilation = 1;
    _table.dispose();
    super.dispose();
  }

  void _myThrow() {
    final idx = _table.game!.hand.indexWhere((c) => !c.isWild);
    _table.turnTo(0);
    _director!
      ..myPlayIdx = idx
      ..myPlayFrom = null;
    _table.play(idx);
  }

  void _theirThrow() {
    _opponent = _opponent % 3 + 1;
    _table.turnTo(_opponent);
    _table.throwFrom(_opponent);
  }

  void _wild() {
    _table.turnTo(0);
    // once the turn has arrived
    void go() {
      final d = _director!;
      if (d.busy) return;
      d.removeListener(go);
      final idx = _table.game!.hand.indexWhere((c) => c.isWild);
      d.playWild(idx, null, (color) => _table.play(idx, color: color));
    }

    _director!.addListener(go);
    go();
  }

  void _toggleSlow() {
    setState(() => _slow = !_slow);
    timeDilation = _slow ? 5 : 1;
  }

  Widget _button(String label, VoidCallback onTap) => FilledButton.tonal(
    style: FilledButton.styleFrom(
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 12),
    ),
    onPressed: onTap,
    child: Text(label),
  );

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.viewPaddingOf(context);
    return Stack(
      children: [
        GameScreen(client: _table, onDirector: (d) => _director = d),
        Positioned(
          top: safe.top + 4,
          right: safe.right + 8,
          width: 250,
          child: Material(
            type: MaterialType.transparency,
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 6,
              children: [
                _button('My throw', _myThrow),
                _button('Their throw', _theirThrow),
                _button('Wild', _wild),
                _button(_slow ? 'Normal speed' : 'Slow motion', _toggleSlow),
                _button('Clear pile', () => _director?.clearPile()),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

const _colors = ['red', 'yellow', 'green', 'blue'];
const _wildCard = UnoCard('none', 'wild', 0);

UnoCard _number(int i) => UnoCard(_colors[i % 4], 'number', i % 10);

/// Stands in for the server: it only moves cards from hands to the pile, and
/// gives more to whoever runs low.
class _FakeTable extends GameClient {
  _FakeTable(this.onLeave) {
    conn = Conn.online;
    // not seven cards each, or the table would deal them out first
    game = _state(
      current: 0,
      cards: [10, 10, 10, 10],
      hand: [for (var i = 0; i < 9; i++) _number(i), _wildCard],
      top: _number(6),
      color: _colors[6 % 4],
    );
  }

  final VoidCallback onLeave;
  int _dealt = 10;

  GameState _state({
    required int current,
    required List<int> cards,
    required List<UnoCard> hand,
    required UnoCard top,
    required String color,
  }) => GameState(
    phase: 'play',
    you: 0,
    current: current,
    dir: 1,
    drawCount: 60,
    catchable: -1,
    turnLeft: 45,
    turnLimit: 45,
    hand: hand,
    playable: [
      if (current == 0)
        for (var i = 0; i < hand.length; i++) i,
    ],
    players: [
      for (var i = 0; i < cards.length; i++)
        Player(
          i,
          'id$i',
          ['You', 'Asha', 'Ben', 'Chi'][i],
          cards[i],
          0,
          i > 0,
          true,
        ),
    ],
    finished: const [],
    ranking: const [],
    top: top,
    color: color,
  );

  void _push({
    int? current,
    List<int>? cards,
    List<UnoCard>? hand,
    UnoCard? top,
    String? color,
  }) {
    final g = game!;
    game = _state(
      current: current ?? g.current,
      cards: cards ?? [for (final p in g.players) p.cards],
      hand: hand ?? g.hand,
      top: top ?? g.top,
      color: color ?? g.color,
    );
    notifyListeners();
  }

  void turnTo(int seat) {
    if (game!.current != seat) _push(current: seat);
  }

  List<int> _cardsWith(int seat, int more) => [
    for (final p in game!.players) p.seat == seat ? p.cards + more : p.cards,
  ];

  void throwFrom(int seat) {
    final card = _number(_dealt++);
    _push(cards: _cardsWith(seat, -1), top: card, color: card.color);
    if (game!.players[seat].cards < 4) _push(cards: _cardsWith(seat, 5));
  }

  @override
  void play(int idx, {String color = '', bool uno = false}) {
    final hand = [...game!.hand];
    final card = hand.removeAt(idx);
    _push(
      cards: _cardsWith(0, -1),
      hand: hand,
      top: card,
      color: card.isWild ? color : card.color,
    );
    // the Wild comes straight back, and more cards when few are left
    final more = [
      if (card.isWild) _wildCard,
      if (hand.length < 4)
        for (var i = 0; i < 5; i++) _number(_dealt++),
    ];
    if (more.isNotEmpty) {
      _push(cards: _cardsWith(0, more.length), hand: [...hand, ...more]);
    }
  }

  @override
  void fxDone(int seq) {}

  @override
  void leave() => onLeave();
}
