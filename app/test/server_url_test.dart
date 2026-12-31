import 'package:flutter_test/flutter_test.dart';
import 'package:ekkaz_app/net/client.dart';

void main() {
  test('release builds only accept an encrypted server', () {
    expect(serverAllowed('wss://example.fly.dev/ws', release: true), isTrue);
    expect(serverAllowed('ws://10.0.2.2:8080/ws', release: true), isFalse);
    expect(serverAllowed('not a url', release: true), isFalse);
    expect(serverAllowed('ws://10.0.2.2:8080/ws', release: false), isTrue);
  });
}
