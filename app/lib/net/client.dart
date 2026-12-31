import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'models.dart';

/// Set for real builds by scripts/build-apk.sh. The fallback is how the Android
/// emulator reaches a development server on the host machine.
const defaultServer = String.fromEnvironment(
  'EKKAZ_SERVER',
  defaultValue: 'ws://10.0.2.2:8080/ws',
);

/// Tells the server that the caller is this app. It can be dug out of an APK,
/// so the server's limits do not rely on it.
const appKey = String.fromEnvironment('EKKAZ_APP_KEY');

/// Release builds only talk over an encrypted connection.
bool serverAllowed(String url, {bool release = kReleaseMode}) =>
    !release || Uri.tryParse(url)?.scheme == 'wss';

enum Conn { offline, connecting, online }

/// Talks to the Go server and holds everything the UI needs. Screens just listen to it.
class GameClient extends ChangeNotifier {
  WebSocketChannel? _ch;
  StreamSubscription? _sub;
  Timer? _retry;
  bool _wantConnected = false;
  int _retries = 0;

  Conn conn = Conn.offline;
  String name = '';

  // session
  String? code, token, youId;
  RoomInfo? room;
  GameState? game;

  // transient messages for the UI (snackbars)
  final events = StreamController<String>.broadcast();

  /// Rebuilds listening screens.
  void refresh() => notifyListeners();

  bool get inRoom => token != null && room != null;
  bool get isHost => room?.members.any((m) => m.id == youId && m.host) ?? false;

  Future<void> loadPrefs() async {
    final p = await SharedPreferences.getInstance();
    name = p.getString('name') ?? '';
    notifyListeners();
  }

  Future<void> saveName(String n) async {
    name = n.trim();
    (await SharedPreferences.getInstance()).setString('name', name);
  }

  // ---------- connection ----------

  Future<WebSocketChannel> _connect() async {
    if (!serverAllowed(defaultServer)) throw StateError('unencrypted server');
    final ch = IOWebSocketChannel.connect(
      Uri.parse(defaultServer),
      headers: {if (appKey.isNotEmpty) 'X-Ekkaz-Key': appKey},
    );
    await ch.ready.timeout(const Duration(seconds: 6));
    return ch;
  }

  /// Opens the socket, then sends [first] once connected. Returns an error text or null.
  Future<String?> _open(Map<String, dynamic> first) async {
    _wantConnected = true;
    await _close();
    conn = Conn.connecting;
    notifyListeners();
    try {
      final ch = await _connect();
      _ch = ch;
      _sub = ch.stream.listen(
        _onMessage,
        onDone: _onClosed,
        onError: (_) => _onClosed(),
      );
      conn = Conn.online;
      _retries = 0;
      notifyListeners();
      send(first);
      return null;
    } catch (_) {
      conn = Conn.offline;
      _wantConnected = false;
      notifyListeners();
      return "Couldn't reach the server. Check your internet or try again later.";
    }
  }

  Future<String?> createRoom() =>
      _open({'type': 'create_room', 'name': name, 'fx': true});

  Future<String?> joinRoom(String c) {
    return _open({
      'type': 'join_room',
      'name': name,
      'code': c.trim().toUpperCase(),
      'fx': true,
    });
  }

  void send(Map<String, dynamic> msg) => _ch?.sink.add(jsonEncode(msg));

  Future<void> _close() async {
    await _sub?.cancel();
    _sub = null;
    await _ch?.sink.close();
    _ch = null;
  }

  void _onClosed() {
    conn = Conn.offline;
    notifyListeners();
    // Unexpected drop while in a room: keep trying to take our seat back.
    if (_wantConnected && token != null && code != null) _scheduleRetry();
  }

  void _scheduleRetry() {
    _retry?.cancel();
    if (_retries >= 15) {
      _reset();
      events.add('Connection lost');
      return;
    }
    _retries++;
    conn = Conn.connecting;
    notifyListeners();
    _retry = Timer(Duration(seconds: _retries < 4 ? 1 : 3), () async {
      final err = await _openKeepSession();
      if (err != null && _wantConnected) _scheduleRetry();
    });
  }

  Future<String?> _openKeepSession() async {
    _wantConnected = true;
    await _close();
    try {
      final ch = await _connect();
      _ch = ch;
      _sub = ch.stream.listen(
        _onMessage,
        onDone: _onClosed,
        onError: (_) => _onClosed(),
      );
      conn = Conn.online;
      notifyListeners();
      send({'type': 'join_room', 'code': code, 'token': token, 'fx': true});
      return null;
    } catch (_) {
      return 'retry';
    }
  }

  // ---------- incoming ----------

  void _onMessage(dynamic raw) {
    final m = jsonDecode(raw as String) as Map<String, dynamic>;
    switch (m['type']) {
      case 'joined':
        code = m['code'];
        token = m['token'];
        youId = m['youId'];
      case 'room':
        room = RoomInfo.fromJson(m);
      case 'state':
        game = GameState.fromJson(m);
      case 'error':
        final msg = m['message'] as String;
        if (msg == 'seat no longer available' ||
            msg == 'room not found' ||
            msg == 'room closed') {
          _reset();
        }
        events.add(msg);
    }
    notifyListeners();
  }

  // ---------- actions ----------

  void leave() {
    send({'type': 'leave'});
    _reset();
  }

  void _reset() {
    _wantConnected = false;
    _retry?.cancel();
    _close();
    code = token = youId = null;
    room = null;
    game = null;
    conn = Conn.offline;
    notifyListeners();
  }

  /// The animations for state [seq] are over: bots and the timer may go on.
  void fxDone(int seq) {
    // no number: a server that does not wait, so there is nothing to tell it
    if (seq > 0) send({'type': 'fx_done', 'seq': seq});
  }

  void addBot() => send({'type': 'add_bot'});
  void removeMember(String id) => send({'type': 'remove', 'id': id});
  void start() => send({'type': 'start'});
  void draw() => send({'type': 'draw'});
  void pass() => send({'type': 'pass'});
  void chooseColor(String c) => send({'type': 'choose_color', 'color': c});
  void callUno() => send({'type': 'call_ekkaz'});
  void catchUno() => send({'type': 'catch_ekkaz'});
  void play(int idx, {String color = '', bool uno = false}) =>
      send({'type': 'play_card', 'idx': idx, 'color': color, 'ekkaz': uno});

  @override
  void dispose() {
    _retry?.cancel();
    _close();
    events.close();
    super.dispose();
  }
}
