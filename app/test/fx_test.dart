import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:ekkaz_app/fx/director.dart';
import 'package:ekkaz_app/fx/events.dart';
import 'package:ekkaz_app/net/client.dart';
import 'package:ekkaz_app/net/models.dart';
import 'package:ekkaz_app/screens/game_screen.dart';
import 'package:ekkaz_app/screens/results_screen.dart';
import 'package:ekkaz_app/widgets/round_table.dart';
import 'package:ekkaz_app/widgets/table_layout.dart';
import 'package:ekkaz_app/widgets/uno_card_view.dart';

/// Records what would be sent to the server.
class Spy extends GameClient {
  final acks = <int>[];
  var kaats = 0;
  @override
  void catchUno() => kaats++;
  final plays = <String>[];
  @override
  void play(int idx, {String color = '', bool uno = false}) =>
      plays.add('$idx $color');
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
  List<UnoCard>? hand,
  int catchable = -1,
}) => GameState(
  seq: seq,
  phase: phase,
  you: 0,
  current: current,
  dir: dir,
  drawCount: 50,
  pending: pending,
  catchable: catchable,
  turnLeft: 45,
  turnLimit: 45,
  hand:
      hand ??
      [for (var i = 0; i < cards[0]; i++) UnoCard('red', 'number', i % 10)],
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

/// Cards in my hand (the only ones that wide).
int inHand() => find
    .byWidgetPredicate(
      (w) => w is UnoCardView && w.width == TableLayout.handCard,
    )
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

  testWidgets('Kaat beside the Ekkaa button catches who forgot', (t) async {
    final c = await table(
      t,
      state(cards: [7, 1, 1, 1], catchable: 2),
      reduced: true,
    );
    await run(t, 1000);
    final kaat = t.getRect(find.byKey(const ValueKey('kaat')));
    final ekkaa = t.getRect(find.text('Ekkaa!'));
    expect(kaat.right, lessThan(ekkaa.left));
    expect(kaat.center.dy, greaterThan(t.view.physicalSize.height * .75));
    // 40% of the big button
    final size = t.view.physicalSize;
    expect(
      kaat.width,
      closeTo(TableLayout(size, EdgeInsets.zero).unoSize * .4, .1),
    );
    await t.tap(find.text('Kaat!'));
    expect(c.kaats, 1);
  });

  testWidgets('no Kaat button when I am the one who forgot', (t) async {
    await table(t, state(cards: [1, 5, 5, 5], catchable: 0), reduced: true);
    await run(t, 1000);
    expect(find.text('Kaat!'), findsNothing);
  });

  testWidgets('reduced motion reports at once', (t) async {
    final c = await table(t, state(), reduced: true);
    await t.pump();
    expect(locked(t), isFalse);
    expect(inHand(), 7);
    expect(c.acks.last, 1);
    await t.pumpWidget(const SizedBox());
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

  testWidgets('every effect runs on its own', (t) async {
    await table(t, state(cards: [7, 5, 1, 9]));
    await run(t);
    for (final type in FxType.values) {
      // on an opponent; a penalty draw and a plain one look different
      for (final penalty in [false, if (type == FxType.draw) true]) {
        shown(t).director.play([
          FxEvent(
            type,
            seat: 1,
            to: 2,
            n: penalty ? 4 : 1,
            color: 'red',
            isPenalty: penalty,
            card: const UnoCard('red', 'number', 5),
          ),
        ]);
        await t.pump();
        await run(t, 5000);
        expect(locked(t), isFalse, reason: '$type');
        expect(t.takeException(), isNull, reason: '$type');
      }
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
        if (burst.evaluate().isNotEmpty) seen.add('ekkaa');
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
      ['land', 'badge', 'wheel', 'ring', 'ekkaa', 'highlight'],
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
      (w) => w is UnoCardView && w.width == TableLayout.handCard,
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

  testWidgets('cards always overlap, within the width of four', (t) async {
    final width = <int, double>{};
    for (final n in [2, 3, 4, 5, 7, 20]) {
      // not my turn: nothing is playable
      await table(t, state(cards: [n, 5, 5, 5], current: 1), reduced: true);
      await run(t, 1000);
      final cards = find.byWidgetPredicate(
        (w) => w is UnoCardView && w.width == TableLayout.handCard,
      );
      // between the middles of the end cards, which tilt
      width[n] = t.getCenter(cards.at(n - 1)).dx - t.getCenter(cards.first).dx;
      expect(width[n]! / (n - 1), lessThan(TableLayout.handCard * .9));
      await t.pumpWidget(const SizedBox());
    }
    expect(width[3], lessThan(width[4]!));
    // the tilt moves the middles by a few pixels
    expect(width[7], closeTo(width[5]!, 12));
    expect(width[20], closeTo(width[5]!, 12));
  });

  testWidgets('a playable card stands higher, with room to read it', (t) async {
    final hand = [
      for (var i = 0; i < 15; i++) const UnoCard('red', 'number', 1),
    ];
    await table(t, state(cards: [15, 5, 5, 5], hand: hand), reduced: true);
    await run(t, 1000);
    final cards = find.byWidgetPredicate(
      (w) => w is UnoCardView && w.width == TableLayout.handCard,
    );
    Offset at(int i) => t.getCenter(cards.at(i));
    // only the first is playable
    expect(at(1).dx - at(0).dx, greaterThan(35));
    expect(at(8).dx - at(7).dx, lessThan(25));
    expect(at(1).dy - at(0).dy, greaterThan(20));
  });

  testWidgets('tapping a card spreads the cards around it', (t) async {
    await table(t, state(cards: [15, 5, 5, 5], current: 1), reduced: true);
    await run(t, 1000);
    final cards = find.byWidgetPredicate(
      (w) => w is UnoCardView && w.width == TableLayout.handCard,
    );
    double gap(int i) =>
        t.getCenter(cards.at(i + 1)).dx - t.getCenter(cards.at(i)).dx;
    expect(gap(7), lessThan(25));

    await t.tapAt(t.getTopLeft(cards.at(7)) + const Offset(4, 20));
    await run(t, 500);
    for (var i = 5; i <= 9; i++) {
      expect(gap(i), greaterThan(35), reason: 'after card $i');
    }
    expect(gap(1), lessThan(25));
    expect(gap(12), lessThan(25));

    // tapped again, they close up
    await t.tapAt(t.getTopLeft(cards.at(7)) + const Offset(4, 20));
    await run(t, 500);
    expect(gap(7), lessThan(25));
  });

  testWidgets('any hand fits between my seat and the Ekkaa button', (t) async {
    for (final size in const [Size(914.3, 411.4), Size(640, 360)]) {
      for (final n in [20, 40]) {
        await table(t, state(cards: [n, 5, 5, 5]));
        t.view.physicalSize = size;
        await run(t, 2000);
        final cards = find.byWidgetPredicate(
          (w) => w is UnoCardView && w.width == TableLayout.handCard,
        );
        expect(cards, findsNWidgets(n));
        final left = t.getRect(find.byType(MySeat)).right;
        final right = t.getRect(find.text('Ekkaa!').first).left;
        for (var i = 0; i < n; i++) {
          final centre = t.getCenter(cards.at(i)).dx;
          expect(
            centre - TableLayout.handCard / 2,
            greaterThan(left - 12),
            reason: '$n at $size',
          );
          expect(
            centre + TableLayout.handCard / 2,
            lessThan(right + 12),
            reason: '$n at $size',
          );
        }
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      }
    }
  });

  /// Seven cards, the first a +4.
  const wild4 = UnoCard('none', 'wild4', 0);
  final mine = [wild4, for (var i = 1; i < 7; i++) UnoCard('red', 'number', i)];
  Finder wheels() => find.byWidgetPredicate(
    (w) => w is CustomPaint && '${w.painter.runtimeType}' == 'WheelPainter',
  );

  testWidgets('my wild goes to the pile once and the picker fills', (t) async {
    final semantics = t.ensureSemantics();
    final c = await table(t, state(hand: mine));
    await run(t);
    final d = shown(t).director;
    await t.drag(
      find.bySemanticsLabel(RegExp('Playable none wild4')),
      const Offset(0, -150),
    );
    await run(t, 1500);
    expect(d.asking, isNotNull);
    expect(c.plays, isEmpty, reason: 'no colour yet');
    expect((inHand(), d.pile.last.card.kind), (6, 'wild4'));
    expect(find.text('Choose a color'), findsOneWidget);

    // something unrelated arrives from the server meanwhile
    next(c, state(seq: 2, hand: mine));
    await run(t, 500);
    expect((inHand(), d.pile.last.card.kind), (6, 'wild4'));

    await t.tap(find.bySemanticsLabel('Choose green'));
    await t.pump();
    expect(c.plays, ['0 green']);
    await t.pump(const Duration(milliseconds: 500));
    await t.pump(const Duration(milliseconds: 500));
    // the name sits on one line inside the wheel
    final name = t.getSize(find.text('GREEN').first);
    expect(name.width, greaterThan(name.height * 2));
    next(
      c,
      state(
        seq: 3,
        cards: [6, 7, 7, 7],
        hand: mine.sublist(1),
        current: 1,
        pending: 4,
        top: wild4,
        color: 'green',
      ),
    );
    for (var i = 0; i < 120; i++) {
      await t.pump(const Duration(milliseconds: 50));
      expect(wheels().evaluate().length, lessThan(2), reason: 'one wheel');
      expect(inHand(), 6, reason: 'never back in my hand');
      expect(d.pile.where((l) => l.card.kind == 'wild4'), hasLength(1));
      if (d.asking != null) {
        expect(shown(t).g.color, 'blue', reason: 'old colour till it fills');
      }
    }
    expect((d.busy, d.asking, shown(t).g.color), (false, null, 'green'));
    expect(c.acks.last, 3);
    semantics.dispose();
  });

  testWidgets('if my time runs out in the picker, it closes', (t) async {
    final semantics = t.ensureSemantics();
    final c = await table(t, state(hand: mine));
    await run(t);
    final d = shown(t).director;
    await t.drag(
      find.bySemanticsLabel(RegExp('Playable none wild4')),
      const Offset(0, -150),
    );
    await run(t, 1500);
    expect(d.asking, isNotNull);
    // the server drew for me and moved on
    next(
      c,
      state(
        seq: 2,
        cards: [8, 7, 7, 7],
        hand: [...mine, mine.last],
        current: 1,
      ),
    );
    await run(t);
    expect((d.asking, d.busy, inHand()), (null, false, 8));
    expect(c.plays, isEmpty);
    expect(d.pile.where((l) => l.card.kind == 'wild4'), isEmpty);
    semantics.dispose();
  });

  testWidgets('the match ends: hold, winner, then the results', (t) async {
    final c = await table(t, state(cards: [7, 1, 5, 5], current: 1));
    await run(t);
    final d = shown(t).director;
    next(
      c,
      state(
        seq: 2,
        phase: 'game_over',
        current: 1,
        cards: [7, 0, 5, 5],
        places: [0, 1, 0, 0],
        ranking: [1, 2, 3, 0],
        top: const UnoCard('blue', 'number', 3),
      ),
    );
    var ms = 0, landed = -1, moment = -1, results = -1;
    final top = d.pile.last.id;
    while (results < 0 && ms < 8000) {
      await t.pump(const Duration(milliseconds: 50));
      ms += 50;
      if (landed < 0 && d.pile.last.id != top) landed = ms;
      if (moment < 0 && find.text('1st').evaluate().isNotEmpty) moment = ms;
      if (find.byType(ResultsScreen).evaluate().isNotEmpty) results = ms;
    }
    expect(moment - landed, inInclusiveRange(400, 700), reason: 'hold');
    expect(results - landed, inInclusiveRange(1500, 1900), reason: 'moment');
    await run(t);
  });

  Finder marker() => find.byWidgetPredicate(
    (w) => w is CustomPaint && '${w.painter.runtimeType}' == '_Wedge',
  );

  /// Which side of the ring the marker is on.
  String side(WidgetTester t) {
    final ring = t.getCenter(find.byType(RoundTable));
    final d =
        t.getCenter(marker()) -
        Offset(
          ring.dx,
          t.getCenter(find.bySemanticsLabel(RegExp('lockwise'))).dy,
        );
    if (d.dy.abs() > d.dx.abs()) return d.dy > 0 ? 'down' : 'up';
    return d.dx > 0 ? 'right' : 'left';
  }

  testWidgets('the marker slides round the way play goes', (t) async {
    final semantics = t.ensureSemantics();
    final c = await table(t, state());
    expect(marker(), findsNothing, reason: 'not while dealing');
    await run(t);
    expect(side(t), 'down');
    var seq = 1;
    var cards = [7, 7, 7, 7];

    /// The sides the marker is seen on as it goes to [seat]; [from] played
    /// [top] to send it there, if given.
    Future<List<String>> go(
      int seat, {
      int dir = 1,
      int? from,
      UnoCard top = const UnoCard('blue', 'number', 7),
    }) async {
      if (from != null) cards = [...cards]..[from] -= 1;
      next(
        c,
        state(seq: ++seq, cards: cards, current: seat, dir: dir, top: top),
      );
      final seen = <String>[side(t)];
      for (var i = 0; i < 100; i++) {
        await t.pump(const Duration(milliseconds: 25));
        final now = side(t);
        if (now != seen.last) seen.add(now);
      }
      return seen;
    }

    expect(await go(1), ['down', 'left']);
    expect(await go(2), ['left', 'up']);
    expect(await go(3), ['up', 'right']);
    expect(await go(0), ['right', 'down']);
    expect(await go(1), ['down', 'left']);
    // a skip goes straight past whoever lost their turn: 1 skips 2
    expect(await go(3, from: 1, top: const UnoCard('blue', 'skip', 0)), [
      'left',
      'up',
      'right',
    ]);
    // and after a reverse it goes round the other way
    expect(
      await go(2, dir: -1, from: 3, top: const UnoCard('blue', 'reverse', 0)),
      ['right', 'up'],
    );
    expect(await go(1, dir: -1), ['up', 'left']);
    expect(await go(0, dir: -1), ['left', 'down']);
    expect(await go(3, dir: -1), ['down', 'right']);
    next(
      c,
      state(
        seq: ++seq,
        phase: 'game_over',
        cards: cards,
        current: 3,
        places: [2, 1, 3, 4],
        ranking: [1, 0, 2, 3],
      ),
    );
    await run(t);
    expect(marker(), findsNothing, reason: 'not on the results');
    semantics.dispose();
  });

  testWidgets('the shuffle waits for the table to fade in', (t) async {
    await table(t, state());
    final d = shown(t).director;
    expect(d.fx.sprites.value, isEmpty);
    await run(t, 400);
    expect(d.fx.sprites.value, isNotEmpty);
    await run(t);
  });

  testWidgets('a card from the middle of nine: the rest closes up', (t) async {
    final nine = [for (var i = 0; i < 9; i++) UnoCard('red', 'number', i)];
    final c = await table(t, state(cards: [9, 7, 7, 7], hand: nine));
    await run(t);
    final mine = find.byWidgetPredicate(
      (w) => w is UnoCardView && w.width == TableLayout.handCard,
    );
    Map<int, double> places() => {
      for (var i = 0; i < mine.evaluate().length; i++)
        (mine.evaluate().elementAt(i).widget as UnoCardView).card!.num: t
            .getCenter(mine.at(i))
            .dx,
    };
    var was = places();
    next(
      c,
      state(
        seq: 2,
        cards: [8, 7, 7, 7],
        hand: [...nine]..removeAt(4),
        current: 1,
        top: nine[4],
        color: 'red',
      ),
    );
    for (var i = 0; i < 60; i++) {
      await t.pump(const Duration(milliseconds: 16));
      final now = places();
      for (final num in now.keys) {
        expect((now[num]! - was[num]!).abs(), lessThan(14), reason: '$num');
      }
      was = now;
    }
    expect(was.keys, isNot(contains(4)));
    expect(was, hasLength(8));
    await run(t);
  });

  testWidgets('my wild as the second to last card', (t) async {
    final semantics = t.ensureSemantics();
    final two = [wild4, const UnoCard('red', 'number', 1)];
    final c = await table(t, state(cards: [2, 7, 7, 7], hand: two));
    await run(t);
    final d = shown(t).director;
    await t.drag(
      find.bySemanticsLabel(RegExp('Playable none wild4')),
      const Offset(0, -150),
    );
    await run(t, 1500);
    await t.tap(find.bySemanticsLabel('Choose yellow'));
    next(
      c,
      state(
        seq: 2,
        cards: [1, 7, 7, 7],
        hand: two.sublist(1),
        current: 1,
        pending: 4,
        top: wild4,
        color: 'yellow',
      ),
    );
    var picker = false, burst = false;
    for (var i = 0; i < 140; i++) {
      await t.pump(const Duration(milliseconds: 50));
      final wheel = wheels().evaluate().isNotEmpty;
      final ekkaa = find
          .byWidgetPredicate(
            (w) => w is CustomPaint && '${w.painter.runtimeType}' == '_Rays',
          )
          .evaluate()
          .isNotEmpty;
      expect(wheel && ekkaa, isFalse, reason: 'never two big effects');
      picker = picker || wheel;
      burst = burst || ekkaa;
    }
    expect((picker, burst, d.busy), (true, true, false));
    semantics.dispose();
  });
}
