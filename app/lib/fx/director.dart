import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../net/client.dart';
import '../net/models.dart';
import '../theme.dart';
import '../widgets/table_layout.dart';
import 'effects.dart';
import 'events.dart';
import 'fx.dart';

/// Watches the game and shows what happened, one major effect at a time.
///
/// The state is always applied first; this only hides what is still "in the
/// air". While [busy] the table takes no input, and the server is told to hold
/// the bots and the timer until the queue is empty.
class Director extends ChangeNotifier {
  Director(this.client, this.fx);
  final GameClient client;
  final Fx fx;

  // set by the table on every build
  Palette palette = Palette.light;
  TableLayout? layout;
  bool reducedMotion = false;

  GameState? _last;
  final _queue = <Future<void> Function()>[];
  final _hidden = <int, int>{}; // seat -> newest cards not yet shown
  final _random = math.Random();
  bool _disposed = false;

  bool busy = false;
  bool dealing = false;

  /// Cards played but still in the air, so not yet on the pile.
  int flying = 0;

  /// The turn of the newest card on the pile.
  double landAngle = 0;

  /// Where my card was when I let go of it.
  Rect? myPlayFrom;

  /// Who has called ENO and still holds one card.
  final calledLast = <int>{};

  /// Who is sulking after being skipped.
  final annoyed = <int, Timer>{};

  /// Effects that failed and were skipped, for the tests.
  static int dropped = 0;

  /// How many of [seat]'s newest cards have not landed yet.
  int hidden(int seat) => _hidden[seat] ?? 0;

  void start() {
    client.addListener(_onClient);
    _onClient();
  }

  void _onClient() {
    final g = client.game;
    if (g == null || identical(g, _last)) return;
    final first = _last == null;
    final events = eventsBetween(_last, g);
    _last = g;
    play(events, settle: first);
  }

  /// Queues [events]. [settle] waits first for the screen to finish turning.
  void play(List<FxEvent> events, {bool settle = false}) {
    final g = _last;
    if (g == null) return;
    fx.speed = reducedMotion ? 0 : client.fxSpeed;
    if (events.any((e) => e.type == FxType.play)) {
      landAngle = (_random.nextDouble() - .5) * .7;
    }
    calledLast.removeWhere((s) => g.players[s].cards != 1);
    if (fx.off) {
      for (final e in events) {
        if (e.type == FxType.lastCard) calledLast.add(e.seat);
        if (e.type == FxType.skip) _annoy(e.seat);
      }
    } else if (events.isNotEmpty) {
      if (settle) {
        // real time, whatever the speed: the phone takes a while to rotate
        _queue.add(
          () =>
              fx.run((1300 * fx.speed).round(), (_) => const SizedBox.shrink()),
        );
      }
      for (final e in events) {
        _queue.add(_step(e, g));
      }
    }
    if (busy) {
      notifyListeners();
    } else if (_queue.isEmpty) {
      _finish();
    } else {
      _drain();
    }
  }

  Future<void> _drain() async {
    busy = client.tableBusy = true;
    notifyListeners();
    await WidgetsBinding.instance.endOfFrame; // so the widgets can be found
    while (_queue.isNotEmpty && !_disposed) {
      try {
        await _queue.removeAt(0)();
      } catch (e) {
        dropped++;
        debugPrint('animation dropped: $e');
      }
      if (!_disposed) notifyListeners();
    }
    if (_disposed) return;
    final over = _last?.over ?? false;
    _finish();
    if (over) client.refresh(); // on to the results
  }

  void _finish() {
    busy = client.tableBusy = false;
    dealing = false;
    flying = 0;
    _hidden.clear();
    client.fxDone(_last?.seq ?? 0);
    notifyListeners();
  }

  void _reveal(int seat) {
    final left = hidden(seat) - 1;
    left > 0 ? _hidden[seat] = left : _hidden.remove(seat);
    if (!_disposed) notifyListeners();
  }

  void _annoy(int seat) {
    annoyed[seat]?.cancel();
    annoyed[seat] = Timer(const Duration(seconds: 2), () {
      annoyed.remove(seat);
      notifyListeners();
    });
  }

  Rect? _fan(GameState g, int seat) =>
      fx.rect(seat == g.you ? 'hand' : 'fan$seat');

  /// The work for one event. Anything it must hide is hidden now, so nothing
  /// shows up early while earlier effects play.
  Future<void> Function() _step(FxEvent e, GameState g) {
    if (e.type == FxType.deal) {
      dealing = true;
      for (var s = 0; s < g.players.length; s++) {
        _hidden[s] = g.players[s].cards;
      }
    }
    if (e.type == FxType.draw) _hidden[e.seat] = hidden(e.seat) + e.n;
    if (e.type == FxType.play) flying++;

    return () async {
      final t = layout;
      if (t == null) return;
      final k = t.k;
      final center = t.map(TableLayout.tableCenter, Anchor.center);
      final pile = fx.rect('pile');
      final draw = fx.rect('draw');
      final color = palette.unoColor(e.color == 'none' ? g.color : e.color);
      final fan = _fan(g, e.seat)?.center;
      final avatar = fx.rect('avatar${e.seat}');

      switch (e.type) {
        case FxType.shuffle:
          if (draw != null) await fx.shuffle(center, draw.center, 56 * k);
        case FxType.deal:
          final n = g.players.length;
          final seats = <int>[];
          final targets = <Offset>[];
          for (var card = 0; card < 7; card++) {
            for (var i = 1; i <= n; i++) {
              final s = (g.you + i) % n;
              final to = _fan(g, s)?.center;
              if (to == null) continue;
              seats.add(s);
              targets.add(to);
            }
          }
          try {
            if (draw != null) {
              await fx.deal(
                draw.center,
                targets,
                34 * k,
                (i) => _reveal(seats[i]),
              );
            }
          } finally {
            dealing = false;
            _hidden.clear();
          }
        case FxType.play:
          final mine = e.seat == g.you;
          final fanRect = _fan(g, e.seat);
          final from =
              (mine ? myPlayFrom : null) ??
              (fanRect == null
                  ? null
                  : Rect.fromCenter(
                      center: fanRect.center,
                      width: 30 * k,
                      height: 45 * k,
                    ));
          myPlayFrom = null;
          try {
            if (from != null && pile != null) {
              await fx.playCard(
                e.card!,
                from,
                pile,
                width: mine ? 84 : 32 * k,
                toWidth: pile.width * .9,
                angle: landAngle,
              );
            }
          } finally {
            if (flying > 0) flying--;
          }
        case FxType.draw:
          try {
            if (draw != null && fan != null) {
              await Future.wait([
                fx.drawCards(
                  e.n,
                  draw.center,
                  fan,
                  40 * k,
                  () => _reveal(e.seat),
                ),
                if (e.stacked) fx.penalty(e.n, color, fan, k),
              ]);
            }
          } finally {
            _hidden.remove(e.seat);
          }
        case FxType.turn:
          final from = fx.rect('avatar${e.seat}');
          final to = fx.rect('avatar${e.to}');
          // alongside whatever comes next: nothing waits for it
          if (from != null && to != null) {
            unawaited(fx.turnTrail(from.center, to));
          }
        case FxType.skip:
          if (fan != null && pile != null) {
            await fx.skip(color, pile.center, fan, k);
          }
          if (!_disposed) _annoy(e.seat);
        case FxType.reverse:
          if (pile != null) await fx.reverse(color, pile.center, k);
        case FxType.color:
          await fx.wild(palette, e.color, center, k);
        case FxType.penalty:
          if (fan != null) await fx.penalty(e.n, color, fan, k);
        case FxType.lastCard:
          void stick() {
            if (_disposed) return;
            calledLast.add(e.seat);
            notifyListeners();
          }
          if (fan != null && avatar != null) {
            unawaited(fx.lastCard(fan, avatar.center, k).whenComplete(stick));
          } else {
            stick();
          }
        case FxType.caught:
          if (fan != null) await fx.caught(fan, k);
        case FxType.finished:
          await fx.winningCard();
      }
    };
  }

  @override
  void dispose() {
    _disposed = true;
    client.removeListener(_onClient);
    client.tableBusy = false;
    for (final t in annoyed.values) {
      t.cancel();
    }
    super.dispose();
  }
}
