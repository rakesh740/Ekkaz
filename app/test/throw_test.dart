import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:ekkaz_app/fx/director.dart';
import 'package:ekkaz_app/fx/fx.dart';
import 'package:ekkaz_app/net/client.dart';
import 'package:ekkaz_app/screens/animation_test_screen.dart';
import 'package:ekkaz_app/screens/home_screen.dart';
import 'package:ekkaz_app/widgets/round_table.dart';
import 'package:ekkaz_app/widgets/uno_card_view.dart';

Future<void> run(WidgetTester t, [int ms = 4000]) async {
  for (var i = 0; i < ms; i += 50) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

/// Opens the test screen the way a player does, from home.
Future<Director> open(WidgetTester t, {bool reduced = false}) async {
  t.view.physicalSize = const Size(914.3, 411.4);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
        child: child!,
      ),
      home: HomeScreen(client: GameClient()),
    ),
  );
  await t.ensureVisible(find.text('Test animations'));
  await t.tap(find.text('Test animations'));
  await run(t, 2000);
  expect(find.byType(AnimationTestScreen), findsOneWidget);
  return t.widget<RoundTable>(find.byType(RoundTable)).director;
}

/// The turn between the top two cards of the pile, in degrees.
int lastTurn(Director d) {
  final [under, top] = d.pile.sublist(d.pile.length - 2);
  expect(top.turn.abs(), 1);
  final degrees = ((top.angle - under.angle) * 180 / math.pi).round();
  expect(degrees, top.turn * 60);
  return degrees;
}

/// The screen corners of the card [finder] finds.
List<Offset> corners(WidgetTester t, Finder finder) => [
  t.getTopLeft(finder),
  t.getTopRight(finder),
  t.getBottomRight(finder),
  t.getBottomLeft(finder),
];

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUp(() => Director.dropped = 0);
  tearDown(() => expect(Director.dropped, 0));

  testWidgets('every throw lands 60° from the card under it', (t) async {
    final d = await open(t);
    expect(d.pile, hasLength(1));
    for (final button in ['Their throw', 'My throw', 'Wild']) {
      for (var i = 0; i < 3; i++) {
        final top = d.pile.last.id;
        await t.tap(find.text(button));
        await run(t);
        if (button == 'Wild') {
          d.asking!.pick('red');
          d.asking!.done();
          await run(t);
        }
        expect(d.pile.last.id, isNot(top), reason: '$button $i');
        lastTurn(d);
        expect(d.busy, isFalse);
      }
    }
    await t.tap(find.text('Clear pile'));
    await t.pump();
    expect(d.pile, hasLength(1));
  });

  testWidgets('a throw ends exactly where the card rests', (t) async {
    await open(t);
    final flying = find.descendant(
      of: find.byType(FxLayer),
      matching: find.byType(UnoCardView),
    );
    for (final button in ['My throw', 'Their throw', 'Their throw']) {
      await t.tap(find.text(button));
      List<Offset>? last;
      for (var i = 0; i < 500; i++) {
        await t.pump(const Duration(milliseconds: 5));
        if (flying.evaluate().isNotEmpty) {
          last = corners(t, flying);
        } else if (last != null) {
          break;
        }
      }
      final d = t.widget<RoundTable>(find.byType(RoundTable)).director;
      final discard = find.byWidgetPredicate(
        (w) => '${w.runtimeType}' == '_Discard',
      );
      final resting = corners(
        t,
        find.descendant(
          of: find.descendant(
            of: discard,
            matching: find.byKey(ValueKey(d.pile.last.id)),
          ),
          matching: find.byType(UnoCardView),
        ),
      );
      for (var i = 0; i < 4; i++) {
        expect((last![i] - resting[i]).distance, lessThan(.5), reason: button);
      }
      await run(t);
    }
  });

  testWidgets('with reduced motion the card just appears, turned', (t) async {
    final d = await open(t, reduced: true);
    await t.tap(find.text('Their throw'));
    await t.pump();
    expect(d.pile, hasLength(2));
    lastTurn(d);
  });
}
