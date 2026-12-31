import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:ekkaz_app/net/client.dart';
import 'package:ekkaz_app/net/models.dart';
import 'package:ekkaz_app/screens/game_screen.dart';
import 'package:ekkaz_app/screens/lobby_screen.dart';
import 'package:ekkaz_app/screens/results_screen.dart';
import 'package:ekkaz_app/widgets/avatar.dart';
import 'package:ekkaz_app/widgets/opponent_fan.dart';
import 'package:ekkaz_app/widgets/opponent_seat.dart';
import 'package:ekkaz_app/widgets/table_layout.dart';
import 'package:ekkaz_app/widgets/turn_marker.dart';
import 'package:ekkaz_app/widgets/uno_card_view.dart';

/// The bounding box of a widget as painted, perspective and tilt included.
Rect painted(WidgetTester tester, Element e) {
  final box = e.renderObject! as RenderBox;
  final s = box.size;
  final pts = [
    for (final p in [
      Offset.zero,
      Offset(s.width, 0),
      Offset(0, s.height),
      Offset(s.width, s.height),
    ])
      box.localToGlobal(p),
  ];
  return pts
      .skip(1)
      .fold(
        Rect.fromPoints(pts.first, pts.first),
        (r, p) => r.expandToInclude(Rect.fromPoints(p, p)),
      );
}

/// Fails unless the card stands upright: its side edges are vertical.
void expectStanding(Element e, String reason) {
  final c = corners(e);
  expect(c[0].dx, closeTo(c[3].dx, .01), reason: reason);
  expect(c[1].dx, closeTo(c[2].dx, .01), reason: reason);
  expect(c[3].dy, greaterThan(c[0].dy), reason: reason);
}

/// From [p] to the nearest point of [e] as drawn, tilted or not; 0 inside it.
double distance(Offset p, Element e) {
  final box = e.renderObject! as RenderBox;
  if (box.size.contains(box.globalToLocal(p))) return 0;
  final w = box.size.width, h = box.size.height;
  final c = [
    for (final o in [Offset.zero, Offset(w, 0), Offset(w, h), Offset(0, h)])
      box.localToGlobal(o),
  ];
  return [
    for (var i = 0; i < 4; i++) toSegment(p, c[i], c[(i + 1) % 4]),
  ].reduce(math.min);
}

double toSegment(Offset p, Offset a, Offset b) {
  final d = b - a, v = p - a;
  final s = ((v.dx * d.dx + v.dy * d.dy) / d.distanceSquared).clamp(0.0, 1.0);
  return (v - d * s).distance;
}

/// The corners of [e] as drawn, tilted or bent.
List<Offset> corners(Element e) {
  final box = e.renderObject! as RenderBox;
  final w = box.size.width, h = box.size.height;
  return [
    for (final o in [Offset.zero, Offset(w, 0), Offset(w, h), Offset(0, h)])
      box.localToGlobal(o),
  ];
}

List<Offset> square(Rect r) => [
  r.topLeft,
  r.topRight,
  r.bottomRight,
  r.bottomLeft,
];

/// Whether two convex shapes overlap by more than half a pixel.
bool overlap(List<Offset> a, List<Offset> b) {
  for (final shape in [a, b]) {
    for (var i = 0; i < shape.length; i++) {
      final edge = shape[(i + 1) % shape.length] - shape[i];
      final n = Offset(-edge.dy, edge.dx) / edge.distance;
      final p = [for (final c in a) c.dx * n.dx + c.dy * n.dy];
      final q = [for (final c in b) c.dx * n.dx + c.dy * n.dy];
      if (p.reduce(math.max) <= q.reduce(math.min) + .5 ||
          q.reduce(math.max) <= p.reduce(math.min) + .5) {
        return false;
      }
    }
  }
  return true;
}

Rect union(Iterable<Rect> r) => r.reduce((a, b) => a.expandToInclude(b));

/// The app without animations: these check where things come to rest.
MaterialApp still(Widget home, {Key? key}) => MaterialApp(
  key: key,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: true),
    child: child!,
  ),
  home: home,
);

GameClient client(int opponents, int cards, int mine, {int catchable = -1}) {
  const names = ['Rakesh', 'Robo', 'Pixel', 'Turbo', 'Nova', 'Byte'];
  const colors = ['red', 'yellow', 'green', 'blue'];
  return GameClient()
    ..conn = Conn.online
    ..game = GameState(
      phase: 'play',
      you: 0,
      current: 0,
      dir: 1,
      drawCount: 50,
      pending: 0,
      catchable: catchable,
      turnLeft: 30,
      turnLimit: 45,
      hand: [
        for (var i = 0; i < mine; i++) UnoCard(colors[i % 4], 'number', i % 10),
      ],
      playable: const [],
      players: [
        for (var i = 0; i <= opponents; i++)
          Player(i, 'id$i', names[i], i == 0 ? mine : cards, 0, i != 0, true),
      ],
      finished: const [],
      ranking: const [],
      top: const UnoCard('blue', 'number', 7),
      color: 'blue',
    );
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  // logical sizes of 2400x1080 @2.625, 1920x1080 @2.625 and 1280x720 @2
  const screens = {
    '2400x1080': Size(914.3, 411.4),
    '1920x1080': Size(731.4, 411.4),
    '1280x720': Size(640, 360),
  };

  testWidgets('only the game table asks for landscape', (tester) async {
    final asked = <List<Object?>>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemChrome.setPreferredOrientations') {
          asked.add(call.arguments as List<Object?>);
        }
        return null;
      },
    );
    await tester.pumpWidget(still(GameScreen(client: client(4, 7, 7))));
    expect(asked.last, [
      'DeviceOrientation.landscapeLeft',
      'DeviceOrientation.landscapeRight',
    ]);
    await tester.pumpWidget(const SizedBox());
    expect(asked.last, ['DeviceOrientation.portraitUp']);
  });

  testWidgets('lobby and results fit a portrait phone', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final size in const [Size(411.4, 914.3), Size(360, 640)]) {
      tester.view.physicalSize = size;
      final c = client(5, 3, 0)
        ..code = 'WGL8'
        ..youId = 'id0'
        ..room = RoomInfo('WGL8', [
          for (var i = 0; i < 6; i++)
            Member('id$i', 'Player $i', i != 0, i == 0, true),
        ], false);
      c.game = GameState(
        phase: 'game_over',
        you: 0,
        current: 0,
        dir: 1,
        drawCount: 0,
        pending: 0,
        catchable: -1,
        turnLeft: 0,
        turnLimit: 45,
        hand: const [],
        playable: const [],
        players: c.game!.players,
        finished: const [],
        ranking: const [0, 1, 2, 3, 4, 5],
        top: c.game!.top,
        color: 'blue',
      );
      for (final screen in [LobbyScreen(client: c), ResultsScreen(client: c)]) {
        await tester.pumpWidget(MaterialApp(home: screen));
        expect(tester.takeException(), isNull, reason: '$screen at $size');
      }
      // the table gets one portrait frame or so while the phone turns
      await tester.pumpWidget(still(GameScreen(client: client(5, 7, 7))));
      await tester.pump(const Duration(seconds: 3));
      expect(tester.takeException(), isNull, reason: 'table at $size');
      await tester.pumpWidget(const SizedBox());
    }
  });

  for (final screen in screens.entries) {
    testWidgets('the Kaat button is clear at ${screen.key}', (tester) async {
      tester.view.physicalSize = screen.value;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final problems = <String>[];
      for (var opp = 1; opp <= 5; opp++) {
        for (var seat = 1; seat <= opp; seat++) {
          for (final cards in [1, 7, 20]) {
            final tag = '$opp opp, seat $seat, $cards cards';
            await tester.pumpWidget(
              still(
                key: ValueKey(tag),
                GameScreen(client: client(opp, cards, 15, catchable: seat)),
              ),
            );
            await tester.pump(const Duration(seconds: 3)); // let the deal end
            await tester.pump(const Duration(seconds: 3));
            final circle = tester.getRect(find.byKey(const ValueKey('kaat')));
            final tap = tester.getSize(
              find
                  .ancestor(
                    of: find.byKey(const ValueKey('kaat')),
                    matching: find.byType(GestureDetector),
                  )
                  .first,
            );
            expect(tap.shortestSide, greaterThanOrEqualTo(40), reason: tag);
            final screenRect = Offset.zero & screen.value;
            if (screenRect.intersect(circle) != circle) {
              problems.add('$tag: off screen $circle');
            }
            for (final other in [
              ...find.byType(UnoCardView).evaluate(),
              ...find.byType(Avatar).evaluate(),
              ...find.text('Ekkaa!').evaluate(),
              // the label under it, the padding included
              ...find
                  .ancestor(
                    of: find.text('No Ekkaa!'),
                    matching: find.byType(Container),
                  )
                  .evaluate()
                  .take(1),
              ...find.bySemanticsLabel('Draw pile').evaluate(),
              ...find.byIcon(Icons.arrow_back_rounded).evaluate(),
            ]) {
              final gap = distance(circle.center, other) - circle.width / 2;
              if (gap < -.5) {
                problems.add(
                  '$tag: over ${other.widget.runtimeType} by '
                  '${(-gap).toStringAsFixed(1)}',
                );
              }
            }
          }
        }
      }
      expect(problems, isEmpty, reason: problems.take(25).join('\n'));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('nothing overlaps at ${screen.key}', (tester) async {
      tester.view.physicalSize = screen.value;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final problems = <String>[];
      // the outline of every fan, to compare 7, 8 and 20 cards
      final spreads = <String, List<Rect>>{};

      for (var opp = 1; opp <= 5; opp++) {
        for (final cards in [1, 7, 8, 20]) {
          for (final mine in [1, 7, 15]) {
            await tester.pumpWidget(
              still(
                key: ValueKey('$opp-$cards-$mine'),
                GameScreen(client: client(opp, cards, mine)),
              ),
            );
            await tester.pump(const Duration(seconds: 3)); // let the deal end
            await tester.pump(const Duration(seconds: 3));
            final tag = '$opp opp, $cards cards, hand $mine';

            final fans = <List<Rect>>[]; // every card, per opponent
            final owners = <Rect>[]; // avatar (the name is on it)
            final shapes = <List<List<Offset>>>[]; // the fans as drawn
            final markers = <Rect>[]; // the turn marker, at each opponent
            for (final seat in find.byType(OpponentSeat).evaluate()) {
              Iterable<Element> under(Finder f) => find
                  .descendant(
                    of: find.byElementPredicate((e) => e == seat),
                    matching: f,
                  )
                  .evaluate();
              final elements = under(find.byType(UnoCardView)).toList();
              final backs = [for (final e in elements) painted(tester, e)];
              expect(backs, hasLength(math.min(cards, 5)), reason: tag);
              for (final e in elements) {
                expect(e.size, elements.first.size, reason: tag);
              }
              final box = painted(
                tester,
                under(find.byType(OpponentFan)).single,
              ).inflate(.5);
              expect(
                box.expandToInclude(union(backs)),
                box,
                reason: '$tag: cards outside the fan box',
              );
              expect(under(find.text('$cards')), isEmpty, reason: 'a count');
              fans.add(backs);
              shapes.add([for (final e in elements) corners(e)]);

              final avatar = painted(tester, under(find.byType(Avatar)).single);
              final side = seat.widget as OpponentSeat;
              final mid = side.t.map(TableLayout.tableCenter, Anchor.center);
              final hand = union(backs);
              final anchor = side.spec.anchor;
              if (anchor == Anchor.topSeat && side.spec.swapped) {
                expect(
                  hand.right,
                  lessThanOrEqualTo(avatar.left),
                  reason: '$tag: the hand is on the left of this avatar',
                );
              } else if (anchor == Anchor.topSeat) {
                expect(
                  hand.left,
                  greaterThanOrEqualTo(avatar.right),
                  reason: '$tag: the hand is on the right across the table',
                );
              } else {
                expect(
                  hand.center.dx,
                  anchor == Anchor.leftSeat
                      ? greaterThan(avatar.right)
                      : lessThan(avatar.left),
                  reason: '$tag: not facing the middle',
                );
              }
              // where the turn marker lies when it points at this player
              final angle = anchor == Anchor.leftSeat
                  ? math.pi
                  : anchor == Anchor.rightSeat
                  ? 0.0
                  : (avatar.center - mid).direction;
              markers.add(
                Rect.fromCircle(
                  center: TurnMarker.spot(
                    angle,
                    mid,
                    side.t.k,
                    double.infinity,
                  ),
                  radius: TurnMarker.width / 2 * side.t.k,
                ),
              );
              for (var i = 0; i < backs.length; i++) {
                expectStanding(elements[i], '$tag: card $i');
                // cards may only tuck just behind a corner of their owner; a
                // slanted card does not fill its bounding box, so sample it
                final box = elements[i].renderObject! as RenderBox;
                final under = avatar.deflate(6);
                for (var x = 0; x <= 8; x++) {
                  for (var y = 0; y <= 8; y++) {
                    final p = box.localToGlobal(
                      Offset(box.size.width * x / 8, box.size.height * y / 8),
                    );
                    expect(
                      under.contains(p),
                      isFalse,
                      reason: '$tag: card $i under its owner',
                    );
                  }
                }
              }

              if (cards >= 5) {
                // the same space for the hand, however many cards
                final key = '$opp/$mine/${fans.length}';
                final ends = [union(backs), union(backs)];
                final before = spreads.putIfAbsent(key, () => ends);
                for (var i = 0; i < 2; i++) {
                  expect(
                    (ends[i].topLeft - before[i].topLeft).distance,
                    lessThan(.01),
                    reason: '$tag: the arch changed',
                  );
                }
              }
              owners.add(
                union([
                  avatar,
                  for (final e in under(find.byType(Text)))
                    if (!['E', '$cards'].contains((e.widget as Text).data))
                      painted(tester, e),
                ]),
              );
              expect(owners.last, avatar, reason: '$tag: name off the avatar');
            }

            // three across the table: room between them to tell whose is whose
            if (opp == 5) {
              final k = math.min(
                screen.value.width / 700,
                screen.value.height / 393,
              );
              final across = [
                for (var i = 1; i <= 3; i++) union([owners[i], ...fans[i]]),
              ]..sort((a, b) => a.left.compareTo(b.left));
              for (var i = 1; i < across.length; i++) {
                expect(
                  across[i].left - across[i - 1].right,
                  greaterThan(45 * k),
                  reason: '$tag: top players $i too close',
                );
              }
            }

            // my avatar and name, the UNO button, the draw pile, the discard
            final all = find.byType(Avatar).evaluate().toList();
            final me = painted(tester, all.last);
            final you = painted(tester, find.text('You').evaluate().single);
            final uno = painted(tester, find.text('Ekkaa!').evaluate().single);
            final hand = [
              for (final e in find.byType(UnoCardView).evaluate())
                if ((e.widget as UnoCardView).width == TableLayout.handCard)
                  corners(e),
            ];
            // the other cards on the table: the piles
            final theirs = {
              ...find
                  .descendant(
                    of: find.byType(OpponentSeat),
                    matching: find.byType(UnoCardView),
                  )
                  .evaluate(),
            };
            final piles = [
              for (final e in find.byType(UnoCardView).evaluate())
                if ((e.widget as UnoCardView).width != TableLayout.handCard &&
                    !theirs.contains(e))
                  corners(e),
            ];
            final screenRect = Offset.zero & screen.value;
            final fixed = {
              'my avatar': square(me.expandToInclude(you)),
              'Ekkaa button': square(uno),
              'draw pile': corners(
                find.bySemanticsLabel('Draw pile').evaluate().single,
              ),
              for (var i = 0; i < piles.length; i++) 'pile card $i': piles[i],
            };

            void apart(String a, List<Offset> x, String b, List<Offset> y) {
              if (overlap(x, y)) problems.add('$tag: $a over $b');
            }

            for (var i = 0; i < shapes.length; i++) {
              for (final card in shapes[i]) {
                if (!card.every(screenRect.inflate(.5).contains)) {
                  problems.add('$tag: fan $i off screen $card');
                }
                for (var j = 0; j < shapes.length; j++) {
                  if (j != i) {
                    apart('fan $i', card, 'owner $j', square(owners[j]));
                  }
                  if (j > i) {
                    for (final other in shapes[j]) {
                      apart('fan $i', card, 'fan $j', other);
                    }
                  }
                }
                for (final f in fixed.entries) {
                  apart('fan $i', card, f.key, f.value);
                }
                for (final h in hand) {
                  apart('fan $i', card, 'my hand', h);
                }
              }
              final owner = square(owners[i]);
              for (var j = 0; j < markers.length; j++) {
                final marker = square(markers[j]);
                apart('owner $i', owner, 'marker $j', marker);
                for (final card in shapes[i]) {
                  apart('fan $i', card, 'marker $j', marker);
                }
              }
              for (final f in fixed.entries) {
                apart('owner $i', owner, f.key, f.value);
              }
              for (final h in hand) {
                apart('owner $i', owner, 'my hand', h);
              }
            }
            expect(tester.takeException(), isNull, reason: tag);
          }
        }
      }
      expect(problems, isEmpty, reason: problems.take(25).join('\n'));
      await tester.pumpWidget(const SizedBox());
    });
  }
}
