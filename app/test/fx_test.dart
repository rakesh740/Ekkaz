import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:uno_app/fx/director.dart';
import 'package:uno_app/net/client.dart';
import 'package:uno_app/net/models.dart';
import 'package:uno_app/screens/game_screen.dart';
import 'package:uno_app/screens/results_screen.dart';
import 'package:uno_app/widgets/uno_card_view.dart';

/// Records what would be sent to the server.
class Spy extends GameClient {
  final acks = <int>[];
  @override
  void fxDone(int seq) => acks.add(seq);
}

GameState state({
  int seq = 1,
  String phase = 'play',
  List<int> cards = const [7, 7, 7, 7],
  List<int> places = const [0, 0, 0, 0],
  int current = 0,
  int dir = 1,
  int pending = 0,
  UnoCard top = const UnoCard('blue', 'number', 7),
  String color = 'blue',
  List<int> ranking = const [],
}) => GameState(
  seq: seq,
  phase: phase,
  you: 0,
  current: current,
  dir: dir,
  drawCount: 50,
  pending: pending,
  catchable: -1,
  turnLeft: 45,
  turnLimit: 45,
  hand: [for (var i = 0; i < cards[0]; i++) UnoCard('red', 'number', i % 10)],
  playable: [if (current == 0 && cards[0] > 0) 0],
  players: [
    for (var i = 0; i < cards.length; i++)
      Player(i, 'id$i', 'P$i', cards[i], places[i], i != 0, true),
  ],
  finished: const [],
  ranking: ranking,
  top: top,
  color: color,
);

bool locked(WidgetTester t) => t
    .widgetList<AbsorbPointer>(find.byType(AbsorbPointer))
    .any((a) => a.absorbing);

/// Cards in my hand (the only ones 84 px wide).
int inHand() => find
    .byWidgetPredicate((w) => w is UnoCardView && w.width == 84)
    .evaluate()
    .length;

/// Time passes in small steps: the table has looping animations.
Future<void> run(WidgetTester t, [int ms = 9000]) async {
  for (var i = 0; i < ms; i += 50) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

Future<Spy> table(WidgetTester t, GameState g, {bool reduced = false}) async {
  t.view.physicalSize = const Size(914.3, 411.4);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final c = Spy()
    ..conn = Conn.online
    ..game = g;
  await t.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
        child: child!,
      ),
      home: ListenableBuilder(
        listenable: c,
        builder: (_, _) => GameScreen(client: c),
      ),
    ),
  );
  return c;
}

void next(Spy c, GameState g) {
  c.game = g;
  c.refresh();
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  // a failed effect is swallowed by design, so count them here
  setUp(() => Director.dropped = 0);
  tearDown(() => expect(Director.dropped, 0));

  testWidgets('the deal locks the table, then reports done', (t) async {
    final c = await table(t, state());
    await t.pump();
    expect(locked(t), isTrue);
    expect(inHand(), 0, reason: 'nothing has been dealt yet');
    expect(c.acks, isEmpty);
    await run(t);
    expect(locked(t), isFalse);
    expect(inHand(), 7);
    expect(c.acks, [1]);
    expect(t.takeException(), isNull);
  });

  testWidgets('off and reduced motion report at once', (t) async {
    for (final reduced in [false, true]) {
      final c = await table(t, state(), reduced: reduced);
      if (!reduced) {
        await t.pumpWidget(const SizedBox());
        c.fxSpeed = 0;
        await t.pumpWidget(MaterialApp(home: GameScreen(client: c)));
      }
      await t.pump();
      expect(locked(t), isFalse);
      expect(inHand(), 7);
      expect(c.acks.last, 1);
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets('every kind of turn plays out and unlocks', (t) async {
    final c = await table(t, state(cards: [7, 5, 2, 9]));
    var seq = 1;
    Future<void> step(GameState g, String what) async {
      next(c, g);
      await t.pump();
      await run(t);
      expect(locked(t), isFalse, reason: what);
      expect(c.acks.last, g.seq, reason: what);
      expect(t.takeException(), isNull, reason: what);
    }

    await step(
      state(
        seq: ++seq,
        cards: [6, 5, 2, 9],
        current: 2,
        top: const UnoCard('red', 'skip', 0),
        color: 'red',
      ),
      'skip',
    );
    await step(
      state(
        seq: ++seq,
        cards: [6, 5, 1, 9],
        current: 1,
        dir: -1,
        top: const UnoCard('green', 'reverse', 0),
        color: 'green',
      ),
      'reverse and last card',
    );
    await step(
      state(
        seq: ++seq,
        cards: [6, 4, 1, 9],
        current: 0,
        dir: -1,
        pending: 4,
        top: const UnoCard('none', 'wild4', 0),
        color: 'yellow',
      ),
      '+4',
    );
    await step(
      state(seq: ++seq, cards: [10, 4, 1, 9], current: 3, dir: -1),
      'drawing the stack',
    );
    expect(inHand(), 10);
    await step(
      state(
        seq: ++seq,
        cards: [10, 4, 0, 9],
        places: [0, 0, 1, 0],
        current: 1,
        dir: -1,
      ),
      'turn change',
    );
  });

  testWidgets('the debug panel runs every effect', (t) async {
    await table(t, state(cards: [7, 5, 1, 9]));
    await run(t);
    await t.tap(find.byTooltip('Effects (debug)'));
    await t.pump();
    final buttons = find.byType(FilledButton);
    expect(buttons, findsNWidgets(14));
    for (var i = 0; i < 14; i++) {
      await t.tap(buttons.at(i));
      await t.pump();
      await run(t, 5000);
      expect(locked(t), isFalse, reason: 'button $i');
      expect(t.takeException(), isNull, reason: 'button $i');
    }
    expect(inHand(), 7);
  });

  testWidgets('leaving in the middle of an effect is safe', (t) async {
    await table(t, state());
    await run(t, 1200);
    expect(locked(t), isTrue);
    await t.pumpWidget(const SizedBox());
    await run(t, 500);
    expect(t.takeException(), isNull);
  });

  testWidgets('the table is held until the winning card is shown', (t) async {
    final c = await table(t, state(cards: [7, 1, 5, 5]));
    await run(t);
    next(
      c,
      state(
        seq: 2,
        phase: 'game_over',
        cards: [7, 0, 5, 5],
        places: [2, 1, 3, 4],
        ranking: [1, 0, 2, 3],
      ),
    );
    expect(c.tableBusy, isTrue);
    await run(t);
    expect(c.tableBusy, isFalse);
    await t.pumpWidget(MaterialApp(home: ResultsScreen(client: c)));
    await run(t);
    expect(t.takeException(), isNull);
  });
}
