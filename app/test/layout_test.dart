import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:uno_app/net/client.dart';
import 'package:uno_app/net/models.dart';
import 'package:uno_app/screens/game_screen.dart';
import 'package:uno_app/screens/lobby_screen.dart';
import 'package:uno_app/screens/results_screen.dart';
import 'package:uno_app/widgets/avatar.dart';
import 'package:uno_app/widgets/opponent_fan.dart';
import 'package:uno_app/widgets/opponent_seat.dart';
import 'package:uno_app/widgets/uno_card_view.dart';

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

/// Fails unless the card's side edges are vertical and it is not scaled or in
/// perspective. The top and bottom edges may slant.
void expectStanding(Element e, String reason) {
  final m = (e.renderObject! as RenderBox).getTransformTo(null).storage;
  expect([m[2], m[3], m[4], m[6], m[7]], everyElement(0), reason: reason);
  expect(m[1].abs(), lessThanOrEqualTo(.7 + 1e-6), reason: reason);
  expect([m[0], m[5]], everyElement(closeTo(1, 1e-6)), reason: reason);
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

GameClient client(int opponents, int cards, int mine) {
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
      catchable: -1,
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
    testWidgets('nothing overlaps at ${screen.key}', (tester) async {
      tester.view.physicalSize = screen.value;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final problems = <String>[];
      // the first seven cards of every fan, to compare 7, 8 and 20 cards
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
            for (final seat in find.byType(OpponentSeat).evaluate()) {
              Iterable<Element> under(Finder f) => find
                  .descendant(
                    of: find.byElementPredicate((e) => e == seat),
                    matching: f,
                  )
                  .evaluate();
              final elements = under(find.byType(UnoCardView)).toList();
              final backs = [for (final e in elements) painted(tester, e)];
              expect(backs, hasLength(cards), reason: tag);
              for (final e in elements) {
                expectStanding(e, tag);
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

              final fan =
                  under(find.byType(OpponentFan)).single.widget as OpponentFan;
              final avatar = painted(tester, under(find.byType(Avatar)).single);
              // the avatar is the middle of the circle the cards are on; the
              // top seats hold theirs a little above it
              final side = seat.widget as OpponentSeat;
              final middle =
                  avatar.center - Offset(0, side.spec.fanLift * side.t.k);
              for (var i = 0; i < backs.length; i++) {
                final d = (backs[i].center - middle).distance;
                expect(
                  d,
                  i < 7
                      ? closeTo(fan.radius, .01)
                      : closeTo(fan.radius, fan.cardWidth * .15),
                  reason: '$tag: card $i off the circle',
                );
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

              if (cards >= 7) {
                final key = '$opp/$mine/${fans.length}';
                final first = backs.sublist(0, 7);
                final before = spreads.putIfAbsent(key, () => first);
                for (var i = 0; i < 7; i++) {
                  expect(
                    (first[i].topLeft - before[i].topLeft).distance,
                    lessThan(.01),
                    reason: '$tag: card $i moved',
                  );
                }
              }
              owners.add(
                union([
                  avatar,
                  for (final e in under(find.byType(Text)))
                    if ((e.widget as Text).data != 'ENO') painted(tester, e),
                ]),
              );
              expect(owners.last, avatar, reason: '$tag: name off the avatar');
            }

            // my avatar and name, the UNO button, the draw pile, the discard
            final all = find.byType(Avatar).evaluate().toList();
            final me = painted(tester, all.last);
            final you = painted(tester, find.text('You').evaluate().single);
            final uno = painted(tester, find.text('ENO!').evaluate().single);
            final draw = painted(
              tester,
              find.bySemanticsLabel('Draw pile').evaluate().single,
            );
            final hand = [
              for (final e in find.byType(UnoCardView).evaluate())
                if ((e.widget as UnoCardView).width == 84) painted(tester, e),
            ];
            final screenRect = Offset.zero & screen.value;
            final fixed = {
              'my avatar': me.expandToInclude(you),
              'ENO button': uno,
              'draw pile': draw,
            };

            void apart(String a, Rect x, String b, Rect y) {
              final o = x.intersect(y);
              if (o.width > .5 && o.height > .5) {
                problems.add(
                  '$tag: $a over $b by '
                  '${o.width.toStringAsFixed(1)}x${o.height.toStringAsFixed(1)}',
                );
              }
            }

            for (var i = 0; i < fans.length; i++) {
              for (final card in fans[i]) {
                if (!screenRect.contains(card.topLeft) ||
                    !screenRect.contains(card.bottomRight)) {
                  problems.add('$tag: fan $i off screen $card');
                }
                for (var j = 0; j < fans.length; j++) {
                  if (j != i) apart('fan $i', card, 'owner $j', owners[j]);
                  if (j > i) {
                    for (final other in fans[j]) {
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
              for (final f in fixed.entries) {
                apart('owner $i', owners[i], f.key, f.value);
              }
              for (final h in hand) {
                apart('owner $i', owners[i], 'my hand', h);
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
