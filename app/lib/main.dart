import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'net/client.dart';
import 'screens/game_screen.dart';
import 'screens/home_screen.dart';
import 'screens/lobby_screen.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // portrait everywhere; the game table turns itself to landscape
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const UnoApp());
}

class UnoApp extends StatefulWidget {
  const UnoApp({super.key});

  @override
  State<UnoApp> createState() => _UnoAppState();
}

class _UnoAppState extends State<UnoApp> {
  final client = GameClient();
  final messenger = GlobalKey<ScaffoldMessengerState>();
  StreamSubscription<String>? _events;

  @override
  void initState() {
    super.initState();
    client.loadPrefs();
    // Show server events ("Sam says Ekkaa!", errors...) as short toasts.
    _events = client.events.stream.listen((text) {
      messenger.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(text),
            duration: const Duration(milliseconds: 2200),
          ),
        );
    });
  }

  @override
  void dispose() {
    _events?.cancel();
    client.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Ekkaz Adda',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: messenger,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      home: ListenableBuilder(
        listenable: client,
        builder: (context, _) {
          final g = client.game;
          // Once the game ends the server reports started=false, but the table
          // stays, with the results over it, until the host starts again or
          // someone leaves.
          if (client.inRoom &&
              g != null &&
              (g.over || (client.room?.started ?? false))) {
            return GameScreen(client: client);
          }
          if (client.inRoom) return LobbyScreen(client: client);
          return HomeScreen(client: client);
        },
      ),
    );
  }
}
