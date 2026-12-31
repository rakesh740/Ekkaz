import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ekkaz_app/net/client.dart';
import 'package:ekkaz_app/screens/home_screen.dart';
import 'package:ekkaz_app/theme.dart';

void main() {
  testWidgets('Join room is enabled once four characters are typed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(client: GameClient())),
    );
    await tester.ensureVisible(find.text('Join with code'));
    await tester.tap(find.text('Join with code'));
    await tester.pump();

    Pill join() => tester.widget<Pill>(find.widgetWithText(Pill, 'Join room'));
    expect(join().onTap, isNull);

    final code = find.byType(TextField).last;
    await tester.enterText(code, 'abc');
    await tester.pump();
    expect(join().onTap, isNull, reason: 'three characters is not a code');

    await tester.enterText(code, 'abcd');
    await tester.pump();
    expect(join().onTap, isNotNull);

    await tester.enterText(code, 'ab');
    await tester.pump();
    expect(join().onTap, isNull);
  });
}
