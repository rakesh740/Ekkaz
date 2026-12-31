// Developer-only screen gallery: every screen with fake data, no server needed.
//   flutter run -t lib/gallery_main.dart
// Open a screen, then step through them with the arrows in the top right corner.
// The APK is built from main.dart, so none of this is in it.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'net/client.dart';
import 'net/models.dart';
import 'screens/animation_test_screen.dart';
import 'screens/game_screen.dart';
import 'screens/home_screen.dart';
import 'screens/lobby_screen.dart';
import 'screens/results_screen.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // portrait everywhere; the game table turns itself to landscape
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const GalleryApp());
}

class GalleryApp extends StatelessWidget {
  const GalleryApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Ekkaz screens',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      home: const _Index(),
    );
  }
}

// ---------- fake data ----------

UnoCard _n(String c, int n) => UnoCard(c, 'number', n);
UnoCard _a(String c, String k) => UnoCard(c, k, 0);
const _wild = UnoCard('none', 'wild', 0);
const _wild4 = UnoCard('none', 'wild4', 0);

List<Player> _players(int n, {List<int>? cards, List<int>? places}) {
  const names = ['Rakesh', 'Robo', 'Pixel', 'Turbo', 'Nova', 'Byte'];
  final c = cards ?? [7, 5, 1, 9, 3, 6];
  final pl = places ?? [0, 0, 0, 0, 0, 0];
  return [
    for (var i = 0; i < n; i++)
      Player(i, 'id$i', names[i], c[i], pl[i], i != 0, true),
  ];
}

final _hand = [
  _n('red', 3),
  _a('yellow', 'skip'),
  _n('blue', 7),
  _a('green', 'draw2'),
  _wild,
  _a('red', 'reverse'),
  _wild4,
];

GameState _state({
  String phase = 'play',
  int players = 5,
  int current = 0,
  UnoCard top = const UnoCard('blue', 'number', 7),
  String color = 'blue',
  List<UnoCard>? hand,
  List<int> playable = const [2, 4, 6],
  int catchable = -1,
  List<int>? cards,
  List<int>? places, // place per seat, 0 = still playing
  List<int> ranking = const [],
  int turnLeft = 31,
  int pending = 0,
  int dir = 1,
}) {
  final finished = <int>[];
  if (places != null) {
    final order = [
      for (var i = 0; i < places.length; i++)
        if (places[i] > 0) i,
    ]..sort((a, b) => places[a].compareTo(places[b]));
    finished.addAll(order);
  }
  return GameState(
    phase: phase,
    you: 0,
    current: current,
    dir: dir,
    drawCount: 52,
    pending: pending,
    catchable: catchable,
    turnLeft: turnLeft,
    turnLimit: 30,
    hand: hand ?? _hand,
    playable: playable,
    players: _players(players, cards: cards, places: places),
    finished: finished,
    ranking: ranking,
    top: top,
    color: color,
  );
}

GameClient _client({GameState? game, int members = 5, bool lobby = false}) {
  final c = GameClient()
    ..name = 'Rakesh'
    ..code = 'WGL8'
    ..token = 't'
    ..youId = 'id0'
    ..conn = Conn.online
    ..game = game;
  const names = ['Rakesh', 'Robo', 'Pixel', 'Turbo', 'Nova', 'Byte'];
  c.room = RoomInfo('WGL8', [
    for (var i = 0; i < members; i++)
      Member('id$i', names[i], i != 0, i == 0, true),
  ], !lobby);
  return c;
}

class _Entry {
  final String title;
  final Widget Function() build;
  const _Entry(this.title, this.build);
}

/// A table with [m] opponents and [n] cards in my hand.
_Entry _table(int m, int n, int dir, List<int> cards, {int current = 0}) =>
    _Entry(
      'T$m: $m opp, $n cards, ${dir == 1 ? 'cw' : 'ccw'}',
      () => GameScreen(
        client: _client(
          members: m + 1,
          game: _state(
            players: m + 1,
            current: current,
            dir: dir,
            cards: [n, ...cards],
            hand: [for (var i = 0; i < n; i++) _hand[i % _hand.length]],
            playable: current == 0 && n > 2 ? const [2] : const [],
          ),
        ),
      ),
    );

/// A player at [seat] of a full table who forgot to call: their Kaat button.
_Entry _forgot(String where, int seat, {int cards = 7}) => _Entry(
  'Kaat: $where player forgot, $cards cards',
  () => GameScreen(
    client: _client(
      members: 6,
      game: _state(
        players: 6,
        catchable: seat,
        cards: [for (var i = 0; i < 6; i++) i == 0 || i == seat ? 1 : cards],
        hand: const [UnoCard('blue', 'number', 3)],
        playable: const [],
        current: 0,
      ),
    ),
  ),
);

final _entries = <_Entry>[
  _forgot('a top', 3),
  _forgot('a top', 3, cards: 20),
  _forgot('a side', 1),
  _forgot('a side', 5, cards: 20),
  _Entry('Test animations', () => const AnimationTestScreen()),
  _Entry(
    'Your hand: 15 cards, some playable',
    () => GameScreen(
      client: _client(
        game: _state(
          cards: const [15, 5, 4, 9, 3],
          hand: [for (var i = 0; i < 15; i++) _hand[i % _hand.length]],
          playable: const [2, 4, 9, 11],
        ),
      ),
    ),
  ),
  _table(4, 7, 1, const [20, 7, 8, 1]),
  _table(1, 1, 1, const [1]),
  _table(2, 2, -1, const [2, 15], current: 1),
  _table(3, 7, -1, const [4, 7, 6]),
  _table(4, 15, 1, const [1, 2, 7, 15], current: 2),
  _table(5, 7, -1, const [12, 7, 2, 15, 1], current: 3),
  _table(5, 15, 1, const [7, 7, 7, 7, 7]),
  _table(5, 7, 1, const [20, 20, 20, 20, 20]),
  _table(4, 1, 1, const [1, 1, 1, 1]),
  _Entry('0 Draw-card animation demo', () => const _DrawDemo()),
  _Entry('1 Home', () => HomeScreen(client: GameClient()..name = '')),
  _Entry(
    '2 Lobby (1 player)',
    () => LobbyScreen(client: _client(members: 1, lobby: true)),
  ),
  _Entry(
    '3 Lobby (5 players)',
    () => LobbyScreen(client: _client(members: 5, lobby: true)),
  ),
  _Entry(
    '4 Table: your turn, timer running (5 players)',
    () => GameScreen(client: _client(game: _state(catchable: 2))),
  ),
  _Entry(
    '5 Table: bot turn (5 players)',
    () => GameScreen(
      client: _client(
        game: _state(current: 3, playable: const [], turnLeft: 0),
      ),
    ),
  ),
  _Entry(
    '6 Table: 2 players',
    () => GameScreen(
      client: _client(
        members: 2,
        game: _state(players: 2, cards: const [7, 4]),
      ),
    ),
  ),
  _Entry(
    '7 Table: 3 players',
    () => GameScreen(
      client: _client(
        members: 3,
        game: _state(players: 3, current: 1, playable: const [], turnLeft: 0),
      ),
    ),
  ),
  _Entry(
    '8 Table: 6 players',
    () => GameScreen(
      client: _client(
        members: 6,
        game: _state(players: 6, current: 4, playable: const [], turnLeft: 0),
      ),
    ),
  ),
  _Entry(
    '9 Table: someone finished 1st',
    () => GameScreen(
      client: _client(
        game: _state(
          current: 2,
          playable: const [],
          cards: const [7, 5, 4, 0, 3],
          places: const [0, 0, 0, 1, 0],
          turnLeft: 0,
        ),
      ),
    ),
  ),
  _Entry(
    '10 You finished 2nd (watching)',
    () => GameScreen(
      client: _client(
        game: _state(
          current: 2,
          hand: const [],
          playable: const [],
          cards: const [0, 5, 4, 0, 3],
          places: const [2, 0, 0, 1, 0],
          turnLeft: 0,
        ),
      ),
    ),
  ),
  _Entry(
    '11 Pick start color',
    () => GameScreen(
      client: _client(
        game: _state(
          phase: 'start_color',
          top: _wild,
          color: 'none',
          playable: const [],
        ),
      ),
    ),
  ),
  _Entry(
    '12 Stacked +4 pending (8 cards)',
    () => GameScreen(
      client: _client(
        game: _state(
          top: _wild4,
          color: 'green',
          pending: 8,
          playable: const [6],
        ),
      ),
    ),
  ),
  _Entry(
    '13 Drew a playable card',
    () => GameScreen(
      client: _client(
        game: _state(phase: 'drawn', playable: const [6]),
      ),
    ),
  ),
  _Entry(
    '14 Results: you won (6 players)',
    () => ResultsScreen(
      client: _client(
        members: 6,
        game: _state(
          phase: 'game_over',
          players: 6,
          hand: const [],
          playable: const [],
          cards: const [0, 3, 0, 5, 2, 8],
          places: const [1, 4, 2, 5, 3, 6],
          ranking: const [0, 2, 4, 1, 3, 5],
          turnLeft: 0,
        ),
      ),
    ),
  ),
  _Entry(
    '15 Results: bot won, you 3rd (5 players)',
    () => ResultsScreen(
      client: _client(
        game: _state(
          phase: 'game_over',
          hand: const [],
          playable: const [],
          cards: const [2, 4, 0, 0, 6],
          places: const [3, 4, 1, 2, 5],
          ranking: const [2, 3, 0, 1, 4],
          turnLeft: 0,
        ),
      ),
    ),
  ),
  _Entry(
    '16 Results: 2 players',
    () => ResultsScreen(
      client: _client(
        members: 2,
        game: _state(
          phase: 'game_over',
          players: 2,
          hand: const [],
          playable: const [],
          cards: const [0, 4],
          places: const [1, 2],
          ranking: const [0, 1],
          turnLeft: 0,
        ),
      ),
    ),
  ),
];

class _Index extends StatelessWidget {
  const _Index();

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Ekkaz screens'), backgroundColor: p.bg),
      body: ListView(
        children: [
          for (final e in _entries)
            ListTile(
              title: Text(e.title),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => _Viewer(_entries.indexOf(e))),
              ),
            ),
        ],
      ),
    );
  }
}

/// One screen of the gallery, with arrows to the ones before and after it.
class _Viewer extends StatefulWidget {
  final int first;
  const _Viewer(this.first);

  @override
  State<_Viewer> createState() => _ViewerState();
}

class _ViewerState extends State<_Viewer> {
  late int _at = widget.first;
  bool _blank = false;

  /// Takes the old screen down a frame before the new one goes up: a table
  /// turns the phone back to portrait as it goes, which would undo the turn the
  /// next table has just asked for.
  void _go(int by) {
    setState(() => _blank = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _at = (_at + by) % _entries.length;
        _blank = false;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    Widget button(IconData icon, String tip, VoidCallback onTap) => IconButton(
      icon: Icon(icon, color: Colors.white, size: 20),
      tooltip: tip,
      visualDensity: VisualDensity.compact,
      onPressed: onTap,
    );
    return Stack(
      children: [
        Positioned.fill(
          child: _blank
              ? const ColoredBox(color: Colors.black)
              : KeyedSubtree(key: ValueKey(_at), child: _entries[_at].build()),
        ),
        Positioned(
          top: 0,
          right: 0,
          child: SafeArea(
            child: Material(
              color: Colors.black54,
              borderRadius: BorderRadius.circular(24),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  button(Icons.chevron_left, 'Previous screen', () => _go(-1)),
                  button(
                    Icons.list,
                    'All screens',
                    () => Navigator.of(context).pop(),
                  ),
                  button(Icons.chevron_right, 'Next screen', () => _go(1)),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Table with buttons that fake someone drawing 1, 2, 4 or 6 cards.
class _DrawDemo extends StatefulWidget {
  const _DrawDemo();

  @override
  State<_DrawDemo> createState() => _DrawDemoState();
}

class _DrawDemoState extends State<_DrawDemo> {
  final cards = [7, 5, 4, 9, 3];
  late final GameClient client = _client(game: _state(cards: List.of(cards)));

  void _draw(int seat, int n) {
    cards[seat] += n;
    client.game = _state(
      cards: List.of(cards),
      playable: const [],
      turnLeft: 0,
    );
    client.refresh();
  }

  @override
  Widget build(BuildContext context) {
    Widget b(String label, int seat, int n) => FilledButton.tonal(
      onPressed: () => _draw(seat, n),
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        visualDensity: VisualDensity.compact,
      ),
      child: Text(label),
    );
    return Stack(
      children: [
        ListenableBuilder(
          listenable: client,
          builder: (_, _) => GameScreen(client: client),
        ),
        SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: const EdgeInsets.only(top: 52),
              child: Wrap(
                spacing: 6,
                children: [
                  b('Turbo +1', 3, 1),
                  b('Turbo +2', 3, 2),
                  b('Turbo +4', 3, 4),
                  b('Me +1', 0, 1),
                  b('Me +2', 0, 2),
                  b('Me +6', 0, 6),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
