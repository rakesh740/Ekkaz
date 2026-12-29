import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../net/client.dart';
import '../net/models.dart';
import '../theme.dart';
import '../widgets/table_layout.dart';
import 'effects.dart';
import 'events.dart';
import 'fx.dart';

/// A card on the discard pile, with the tilt it was dropped with.
class Landed {
  final int id;
  final UnoCard card;
  final double angle;
  final Offset shift; // design px
  const Landed(this.id, this.card, this.angle, this.shift);
}

/// Watches the game and shows what happened, one major effect at a time.
///
/// The server's state is the truth and input works on it, but the table draws
/// [view]: each new state is let into it piece by piece, as the animation gets
/// there. While [busy] the table takes no input, and the server is told to hold
/// the bots and the timer until the queue is empty.
class Director extends ChangeNotifier {
  Director(this.client, this.fx);
  final GameClient client;
  final Fx fx;

  // set by the table on every build
  Palette palette = Palette.light;
  TableLayout? layout;
  bool reducedMotion = false;

  /// What the table shows. Behind the server's state while animations play;
  /// its current seat is -1 until the first turn starts.
  GameState? view;

  /// One per card of [view]'s hand: the same card keeps its id as the hand
  /// changes around it.
  List<int> handIds = const [];

  /// My cards that are marked as playable.
  final glow = <int>{};

  /// Newest last: the top card and a few under it.
  final pile = <Landed>[];
  static const _pileMax = 8;

  bool showDraw = true; // the corner draw pile
  bool showDiscard = true; // the discard pile and the ring round it
  bool busy = false;
  bool dealing = false;

  /// Changes whenever the countdown should start again.
  int turnSerial = 0;

  /// Where my card was when I let go of it, and which one it was.
  Rect? myPlayFrom;
  int? myPlayIdx;

  /// Who has called ENO and still holds one card.
  final calledLast = <int>{};

  /// Who is sulking after a skip or a penalty, numbered so a repeat restarts.
  final sulking = <int, int>{};
  final _sulkTimers = <int, Timer>{};
  int _sulks = 0;

  /// Effects that failed and were skipped, for the tests.
  static int dropped = 0;

  GameState? _last; // the newest state from the server
  List<int> _lastIds = const [];
  int _nextId = 0, _landings = 0;
  final _queue = <Future<void> Function()>[];
  final _random = math.Random();
  bool _disposed = false;

  void start() {
    client.addListener(_onClient);
    _onClient();
  }

  void _onClient() {
    final g = client.game;
    if (g == null || identical(g, _last)) return;
    final prev = _last;
    final events = eventsBetween(prev, g);
    final fresh = prev == null || events.any((e) => e.type == FxType.deal);
    final ids = _idsFor(prev, g, fresh);
    _last = g;
    _lastIds = ids;
    if (view == null) {
      view = g;
      handIds = ids;
      _land(g.top);
      _glowFrom(g, ids);
    }
    play(events);
  }

  /// Which card of the new hand is which card of the old one.
  List<int> _idsFor(GameState? prev, GameState g, bool fresh) {
    if (prev == null || fresh) {
      return [for (var i = 0; i < g.hand.length; i++) _nextId++];
    }
    var left = [for (var i = 0; i < prev.hand.length; i++) i];
    // the card I played is the one that went, even if another looks like it
    final played = myPlayIdx;
    if (played != null &&
        played < left.length &&
        g.hand.length == left.length - 1) {
      final rest = [...left]..removeAt(played);
      if (List.generate(
        rest.length,
        (i) => prev.hand[rest[i]].sameAs(g.hand[i]),
      ).every((same) => same)) {
        left = rest;
      }
      myPlayIdx = null;
    }
    var j = 0;
    return [
      for (final card in g.hand)
        () {
          var at = j;
          while (at < left.length && !prev.hand[left[at]].sameAs(card)) {
            at++;
          }
          if (at == left.length) return _nextId++;
          j = at + 1;
          return _lastIds[left[at]];
        }(),
    ];
  }

  /// Queues [events], then lets the whole of the newest state show.
  void play(List<FxEvent> events) {
    final g = _last;
    if (g == null) return;
    final ids = _lastIds;
    fx.speed = reducedMotion ? 0 : client.fxSpeed;

    if (fx.off && !busy) {
      for (final e in events) {
        if (e.type == FxType.lastCard) calledLast.add(e.seat);
        if (e.type == FxType.skip || (e.type == FxType.draw && e.isPenalty)) {
          _sulk(e.seat);
        }
        if (e.type == FxType.play) _land(e.card!);
      }
      _commit(g, ids);
      _finish();
      return;
    }

    if (!busy && events.any((e) => e.type == FxType.deal)) _blank(g);
    for (final e in events) {
      _queue.add(_step(e, g, ids));
    }
    _queue.add(() async => _commit(g, ids));
    if (busy) {
      _changed();
    } else if (events.isEmpty) {
      _queue.clear();
      _commit(g, ids);
      _finish();
    } else {
      _drain();
    }
  }

  Future<void> _drain() async {
    busy = true;
    _changed();
    await WidgetsBinding.instance.endOfFrame; // so the widgets can be found
    while (_queue.isNotEmpty && !_disposed) {
      try {
        await _queue.removeAt(0)();
      } catch (e) {
        dropped++;
        debugPrint('animation dropped: $e');
      }
    }
    if (!_disposed) _finish();
  }

  void _finish() {
    busy = false;
    client.fxDone(_last?.seq ?? 0);
    _changed();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  // ---------- what the table shows ----------

  /// An empty table, ready to be dealt on.
  void _blank(GameState g) {
    view = g.copyWith(
      current: -1,
      pending: 0,
      catchable: -1,
      color: 'none',
      dir: 1,
      hand: const [],
      playable: const [],
      players: [for (final p in g.players) p.copyWith(cards: 0, place: 0)],
    );
    handIds = const [];
    glow.clear();
    pile.clear();
    calledLast.clear();
    showDraw = showDiscard = false;
    dealing = true;
    _changed();
  }

  /// Everything catches up with [g].
  void _commit(GameState g, List<int> ids) {
    view = g;
    handIds = ids;
    _glowFrom(g, ids);
    if (pile.isEmpty || !pile.last.card.sameAs(g.top)) _land(g.top);
    showDraw = showDiscard = true;
    dealing = false;
    calledLast.removeWhere(
      (s) => s >= g.players.length || g.players[s].cards != 1,
    );
    turnSerial++;
    _changed();
  }

  /// The turn has arrived: the highlight, the countdown and the playable cards.
  void _handTurn(GameState g, List<int> ids) {
    view = view!.copyWith(
      current: g.current,
      turnLeft: g.turnLeft,
      phase: g.phase,
      playable: g.playable,
    );
    _glowFrom(g, ids);
    turnSerial++;
    _changed();
  }

  void _glowFrom(GameState g, List<int> ids) {
    glow.clear();
    if (g.myTurn && (g.phase == 'play' || g.phase == 'drawn')) {
      glow.addAll([
        for (final i in g.playable)
          if (i < ids.length) ids[i],
      ]);
    }
  }

  void _player(int seat, {int Function(int)? cards, int? place}) {
    final v = view!;
    view = v.copyWith(
      players: [
        for (final p in v.players)
          p.seat == seat
              ? p.copyWith(cards: cards?.call(p.cards), place: place)
              : p,
      ],
    );
    _changed();
  }

  void _take(UnoCard card, int id) {
    view = view!.copyWith(hand: [...view!.hand, card]);
    handIds = [...handIds, id];
  }

  void _land(UnoCard card, [double angle = 0]) {
    final n = ++_landings;
    double r(int k) =>
        ((n * k) % 97) / 97 - .5; // stable pseudo-random in -.5..+.5
    pile.add(
      Landed(n, card, angle + r(41) * .5, Offset(r(53) * 12, r(29) * 10)),
    );
    if (pile.length > _pileMax) pile.removeAt(0);
  }

  void _sulk(int seat) {
    _sulkTimers[seat]?.cancel();
    sulking[seat] = ++_sulks;
    final speed = fx.speed > 0 ? fx.speed : 1;
    _sulkTimers[seat] = Timer(
      Duration(milliseconds: (2200 * timeDilation / speed).round()),
      () {
        sulking.remove(seat);
        _changed();
      },
    );
    _changed();
  }

  // ---------- the effects ----------

  /// The work for one event of state [g], whose hand has the ids [ids].
  Future<void> Function() _step(FxEvent e, GameState g, List<int> ids) {
    final angle = (_random.nextDouble() - .5) * .7;
    return () async {
      final t = layout;
      if (t == null || view == null) return;
      final k = t.k;
      final mine = e.seat == g.you;
      final center = t.map(TableLayout.tableCenter, Anchor.center);
      final pileAt = fx.rect('pile');
      final draw = fx.rect('draw');
      final color = e.color == 'none' && g.color == 'none'
          ? orange
          : palette.unoColor(e.color == 'none' ? g.color : e.color);
      Rect? fan(int seat) => fx.rect(seat == g.you ? 'hand' : 'fan$seat');
      final hand = e.seat < 0 ? null : fan(e.seat)?.center;
      final avatar = e.seat < 0 ? null : fx.rect('avatar${e.seat}');

      switch (e.type) {
        case FxType.shuffle:
          // mid-game, the discards under the top card go back into the deck
          if (!dealing && pile.length > 1) {
            pile.removeRange(0, pile.length - 1);
            _changed();
          }
          try {
            if (draw != null) await fx.shuffle(center, draw.center, 56 * k);
          } finally {
            showDraw = true;
            _changed();
          }

        case FxType.deal:
          final n = g.players.length;
          final seats = <int>[];
          final targets = <Offset>[];
          for (var card = 0; card < 7; card++) {
            for (var i = 1; i <= n; i++) {
              final s = (g.you + i) % n;
              final to = fan(s)?.center;
              if (to == null) continue;
              seats.add(s);
              targets.add(to);
            }
          }
          var got = 0;
          try {
            if (draw != null) {
              await fx.deal(draw.center, targets, 34 * k, (i) {
                final s = seats[i];
                if (s == g.you && got < g.hand.length) {
                  _take(g.hand[got], ids[got]);
                  got++;
                }
                _player(s, cards: (c) => c + 1);
              });
            }
          } finally {
            for (var s = 0; s < n; s++) {
              _player(s, cards: (_) => math.min(7, g.players[s].cards));
            }
            view = view!.copyWith(hand: g.hand.take(7).toList());
            handIds = ids.take(7).toList();
            _changed();
          }

        case FxType.flip:
          try {
            if (draw != null && pileAt != null) {
              await fx.flip(g.top, draw.center, pileAt, angle);
            }
          } finally {
            _land(g.top, angle);
            showDiscard = true;
            dealing = false;
            view = view!.copyWith(top: g.top, color: g.color, dir: g.dir);
            _changed();
          }

        case FxType.play:
          Rect? from = mine ? myPlayFrom : null;
          myPlayFrom = null;
          if (mine) {
            // it leaves my hand now, and the others close up
            final gone = handIds.indexWhere((id) => !ids.contains(id));
            if (gone >= 0) {
              from ??= fx.rect('card${handIds[gone]}');
              view = view!.copyWith(
                hand: [...view!.hand]..removeAt(gone),
                playable: const [],
              );
              handIds = [...handIds]..removeAt(gone);
            }
          }
          _player(e.seat, cards: (c) => math.max(0, c - 1));
          final fanRect = fan(e.seat);
          from ??= fanRect == null
              ? null
              : Rect.fromCenter(
                  center: fanRect.center,
                  width: 30 * k,
                  height: 45 * k,
                );
          try {
            if (from != null && pileAt != null) {
              await fx.playCard(
                e.card!,
                from,
                pileAt,
                width: mine ? 84 : 32 * k,
                toWidth: pileAt.width * .9,
                angle: angle,
              );
            }
          } finally {
            _land(e.card!, angle);
            glow.clear();
            view = view!.copyWith(top: e.card);
            _changed();
          }

        case FxType.skip:
          if (hand != null && pileAt != null) {
            await fx.skip(color, pileAt.center, hand, k);
          }
          if (!_disposed) _sulk(e.seat);

        case FxType.reverse:
          if (pileAt != null) await fx.reverse(color, pileAt.center, k);

        case FxType.penalty:
          view = view!.copyWith(pending: g.pending);
          _changed();
          await fx.pulse(
            t.map(TableLayout.badge, Anchor.center),
            '+${g.pending}',
            palette.accent,
          );

        case FxType.color:
          await fx.wild(palette, e.color, center, k);

        case FxType.ring:
          final v = view!;
          final turned = v.color != g.color || v.dir != g.dir;
          view = v.copyWith(color: g.color, dir: g.dir, catchable: g.catchable);
          _changed();
          if (turned) await fx.beat(250); // long enough to be seen changing

        case FxType.lastCard:
          try {
            if (hand != null && avatar != null) {
              await fx.lastCard(hand, avatar.center, k);
            }
          } finally {
            calledLast.add(e.seat);
            _changed();
          }

        case FxType.caught:
          if (hand != null) await fx.caught(hand, k);

        case FxType.draw:
          final coming = [
            if (mine)
              for (var i = 0; i < ids.length; i++)
                if (!handIds.contains(ids[i])) i,
          ];
          if (e.isPenalty) {
            view = view!.copyWith(pending: g.pending);
            _sulk(e.seat);
          }
          var got = 0;
          try {
            if (draw != null && hand != null) {
              await Future.wait([
                fx.drawCards(e.n, draw.center, hand, 40 * k, () {
                  if (got < coming.length) {
                    _take(g.hand[coming[got]], ids[coming[got]]);
                    got++;
                  }
                  _player(e.seat, cards: (c) => c + 1);
                }),
                if (e.isPenalty && pileAt != null)
                  fx.penalty(e.n, color, pileAt.center, k),
              ]);
            }
          } finally {
            if (mine) {
              view = view!.copyWith(hand: g.hand);
              handIds = ids;
            }
            _player(e.seat, cards: (_) => g.players[e.seat].cards);
          }

        case FxType.finished:
          try {
            if (avatar != null && e.n == 1) {
              await fx.winningCard(avatar.center);
              await fx.champion(avatar.center, k);
            }
          } finally {
            _player(e.seat, place: e.n);
          }

        case FxType.turn:
          final from = e.seat < 0
              ? pileAt?.center
              : fx.rect('avatar${e.seat}')?.center;
          final to = fx.rect('avatar${e.to}');
          var arrived = false;
          void arrive() {
            if (arrived || _disposed) return;
            arrived = true;
            _handTurn(g, ids);
          }
          try {
            if (from != null && to != null) {
              await fx.turnTrail(from, to, arrive);
            }
          } finally {
            arrive();
          }
      }
    };
  }

  @override
  void dispose() {
    _disposed = true;
    client.removeListener(_onClient);
    for (final t in _sulkTimers.values) {
      t.cancel();
    }
    super.dispose();
  }
}
