import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:uno_app/fx/director.dart';
import 'package:uno_app/net/client.dart';
import 'package:uno_app/net/models.dart';
import 'package:uno_app/screens/game_screen.dart';
import 'package:uno_app/screens/results_screen.dart';
import 'package:uno_app/widgets/round_table.dart';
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
  await turned(t);
  return c;
}

/// The table holds back until the screen has finished turning.
Future<void> turned(WidgetTester t) async {
  await t.pump(const Duration(milliseconds: 500));
  await t.pump();
}

/// What the table is drawing right now.
RoundTable shown(WidgetTester t) =>
    t.widget<RoundTable>(find.byType(RoundTable));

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
        await turned(t);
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
      state(seq: ++seq, cards: [11, 4, 1, 9], current: 3, dir: -1),
      'drawing the stack',
    );
    expect(inHand(), 11);
    await step(
      state(
        seq: ++seq,
        cards: [11, 4, 0, 9],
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
    await t.pump();
    expect(shown(t).director.busy, isTrue);
    expect(find.byType(ResultsScreen), findsNothing);
    await run(t);
    expect(shown(t).director.busy, isFalse);
    expect(find.byType(ResultsScreen), findsOneWidget);
    await run(t);
    expect(find.text('WIN!'), findsWidgets);
    expect(t.takeException(), isNull);
  });

  testWidgets('nothing is on the table until it has been dealt', (t) async {
    await table(t, state());
    final d = shown(t).director;
    var sawPile = false, sawDiscard = false;
    while (d.busy) {
      final v = shown(t).g;
      if (!d.showDraw) expect(d.showDiscard, isFalse);
      if (!d.showDiscard) {
        expect(v.current, -1, reason: 'no turn before the first discard');
        expect(d.pile, isEmpty);
        expect(find.bySemanticsLabel('Clockwise'), findsNothing);
      } else {
        sawDiscard = true;
        expect(d.pile, hasLength(1));
      }
      if (!d.showDraw) expect(find.bySemanticsLabel('Draw pile'), findsNothing);
      sawPile = sawPile || d.showDraw && !d.showDiscard;
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(sawPile && sawDiscard, isTrue);
    expect(shown(t).g.current, 0);
  });

  testWidgets('nothing changes before its card lands', (t) async {
    final c = await table(t, state(cards: [7, 5, 2, 9]));
    await run(t);
    final d = shown(t).director;

    /// Plays out [g], noting the order in which things on the table change.
    Future<List<String>> order(GameState g) async {
      var was = shown(t).g;
      var top = d.pile.last.id;
      var glow = d.glow.length;
      final seen = <String>[];
      next(c, g);
      for (var i = 0; i < 200; i++) {
        await t.pump(const Duration(milliseconds: 50));
        final now = shown(t).g;
        if (d.pile.last.id != top) seen.add('land');
        if (now.pending != was.pending) seen.add('badge');
        if (now.color != was.color || now.dir != was.dir) seen.add('ring');
        if (now.current != was.current) seen.add('highlight');
        // the glow goes out as my card lands, or moves with the highlight
        if (d.glow.length != glow &&
            !seen.contains('land') &&
            !seen.contains('highlight')) {
          seen.add('glow');
        }
        was = now;
        top = d.pile.last.id;
        glow = d.glow.length;
        // never two big effects at once
        final wheel = find.byWidgetPredicate(
          (w) =>
              w is CustomPaint && '${w.painter.runtimeType}' == 'WheelPainter',
        );
        final burst = find.byWidgetPredicate(
          (w) => w is CustomPaint && '${w.painter.runtimeType}' == '_Rays',
        );
        expect(
          wheel.evaluate().isNotEmpty && burst.evaluate().isNotEmpty,
          isFalse,
        );
        if (wheel.evaluate().isNotEmpty) {
          expect(seen, isNot(contains('ring')), reason: 'old colour meanwhile');
          seen.add('wheel');
        }
        if (burst.evaluate().isNotEmpty) seen.add('eno');
      }
      expect(d.busy, isFalse);
      // each thing once, in the order it first happened
      return seen.toSet().toList();
    }

    expect(
      await order(
        state(
          seq: 2,
          cards: [6, 5, 2, 9],
          current: 2,
          top: const UnoCard('red', 'skip', 0),
          color: 'red',
        ),
      ),
      ['land', 'ring', 'highlight'],
      reason: 'skip',
    );
    expect(
      await order(
        state(
          seq: 3,
          cards: [6, 5, 1, 9],
          current: 1,
          dir: -1,
          top: const UnoCard('none', 'wild4', 0),
          color: 'yellow',
          pending: 4,
        ),
      ),
      ['land', 'badge', 'wheel', 'ring', 'eno', 'highlight'],
      reason: 'a wild +4 as the second to last card',
    );
    // two penalties in a row: seat 1 stacks, then seat 0 takes the lot
    expect(
      await order(
        state(
          seq: 4,
          cards: [6, 4, 1, 9],
          current: 0,
          dir: -1,
          top: const UnoCard('none', 'wild4', 0),
          color: 'green',
          pending: 8,
        ),
      ),
      ['land', 'badge', 'wheel', 'ring', 'highlight'],
      reason: 'stacked +4',
    );
    expect(
      await order(
        state(
          seq: 5,
          cards: [14, 4, 1, 9],
          current: 3,
          dir: -1,
          color: 'green',
          top: const UnoCard('none', 'wild4', 0),
        ),
      ),
      ['badge', 'highlight'],
      reason: 'taking eight',
    );
    expect(inHand(), 14);
    expect(c.acks.last, 5);
    expect(t.takeException(), isNull);
  });

  testWidgets('the hand slides together after a play', (t) async {
    final c = await table(t, state());
    await run(t);
    // my cards only: the opponents' fans are keyed by number too
    final mine = find.byWidgetPredicate(
      (w) => w is UnoCardView && w.width == 84,
    );
    Map<Key?, double> places() => {
      for (final e in find.byType(AnimatedPositioned).evaluate())
        if (find
                .descendant(of: find.byWidget(e.widget), matching: mine)
                .evaluate()
                .length ==
            1)
          e.widget.key: t
              .getCenter(
                find.descendant(of: find.byWidget(e.widget), matching: mine),
              )
              .dx,
    };
    var was = places();
    final before = was.length;
    next(c, state(seq: 2, cards: [6, 7, 7, 7], current: 1));
    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 16));
      final now = places();
      for (final key in now.keys) {
        if (was.containsKey(key)) {
          expect((now[key]! - was[key]!).abs(), lessThan(14), reason: '$key');
        }
      }
      was = now;
    }
    expect((before, was.length), (7, 6));
    await run(t);
  });

  testWidgets('any hand fits between my seat and the ENO button', (t) async {
    for (final size in const [Size(914.3, 411.4), Size(640, 360)]) {
      for (final n in [20, 40]) {
        await table(t, state(cards: [n, 5, 5, 5]));
        t.view.physicalSize = size;
        await run(t, 2000);
        final cards = find.byWidgetPredicate(
          (w) => w is UnoCardView && w.width == 84,
        );
        expect(cards, findsNWidgets(n));
        final left = t.getRect(find.byType(MySeat)).right;
        final right = t.getRect(find.text('ENO!').first).left;
        for (var i = 0; i < n; i++) {
          final centre = t.getCenter(cards.at(i)).dx;
          expect(centre - 42, greaterThan(left - 12), reason: '$n at $size');
          expect(centre + 42, lessThan(right + 12), reason: '$n at $size');
        }
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      }
    }
  });
}
