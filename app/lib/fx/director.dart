import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../net/client.dart';
import '../net/models.dart';
import '../theme.dart';
import '../widgets/pile.dart';
import '../widgets/table_layout.dart';
import 'effects.dart';
import 'events.dart';
import 'fx.dart';

/// The colour picker, while it is up.
class ColorAsk {
  final picked = Completer<String?>(); // null: the server moved on without us
  final filled = Completer<void>(); // the wheel has filled with the colour
  void pick(String color) {
    if (!picked.isCompleted) picked.complete(color);
  }

  void done() {
    if (!filled.isCompleted) filled.complete();
  }
}

/// A wild of mine that is on the pile before the server has heard of it.
class _Flown {
  final GameState before;
  final int idx;
  final UnoCard card;
  const _Flown(this.before, this.idx, this.card);

  /// [g] does not have my play in it yet.
  bool waitingOn(GameState g) =>
      g.current == g.you &&
      g.phase == before.phase &&
      g.hand.length == before.hand.length &&
      g.hand[idx].sameAs(card);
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

  /// Who has called Ekkaa and still holds one card.
  final calledLast = <int>{};

  /// Who is sulking after a skip or a penalty, numbered so a repeat restarts.
  final sulking = <int, int>{};
  final _sulkTimers = <int, Timer>{};
  int _sulks = 0;

  /// Leaves only the card in play on the pile, for the animation test screen.
  void clearPile() {
    final v = view;
    if (busy || v == null) return;
    pile.clear();
    _land(v.top);
    _changed();
  }

  /// Effects that failed and were skipped, for the tests.
  static int dropped = 0;

  /// The colour picker to show, if any.
  ColorAsk? asking;

  /// A winner is being celebrated.
  bool winning = false;
  bool shuffling = false;
  int _markerSeat = -1; // the newest player the turn marker has set off to

  /// The seat the marker on the table points at, or -1 for no marker.
  int get marker {
    final v = view;
    if (v == null || v.over || v.current < 0) return -1;
    if (dealing || shuffling || winning || !showDiscard) return -1;
    final s = _markerSeat >= 0 ? _markerSeat : v.current;
    return v.players[s].finished ? -1 : s;
  }

  _Flown? _flown;
  Timer? _flownLimit;
  bool _wheelShown = false; // the picker has already done the wheel
  int? _askedSeq; // the state whose first-card colour I was asked for

  final _onScreen = Completer<void>();

  /// The table has faded in: nothing on it moves before that.
  void tableShown() {
    if (!_onScreen.isCompleted) _onScreen.complete();
  }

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
    final ask = asking;
    if (ask != null && !ask.picked.isCompleted) {
      // the clock ran out while I was picking: the server played for me
      final stale = _flown != null
          ? !_flown!.waitingOn(g)
          : g.phase != 'start_color' || g.current != g.you;
      if (stale) _takeBack(ask);
    }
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

  // ---------- my wild ----------

  /// My Wild: the card goes to the pile at once and stays there while I pick
  /// the colour; [send] then tells the server.
  void playWild(int idx, Rect? from, void Function(String color) send) {
    final g = _last;
    if (g == null || view == null || busy || idx >= handIds.length) return;
    final card = view!.hand[idx];
    final id = handIds[idx];
    final start = from ?? fx.rect('card$id');
    fx.speed = reducedMotion ? 0 : 1;
    _flown = _Flown(g, idx, card);
    myPlayIdx = idx;
    _queue.add(() async {
      view = view!.copyWith(
        hand: [...view!.hand]..removeAt(idx),
        playable: const [],
      );
      handIds = [...handIds]..removeAt(idx);
      glow.clear();
      _player(g.you, cards: (c) => math.max(0, c - 1));
      final t = layout;
      final to = _aim(card);
      try {
        if (start != null && t != null) {
          await fx.playCard(
            card,
            start,
            PileSpot(t),
            to,
            width: TableLayout.handCard,
          );
        }
      } finally {
        _put(to);
        view = view!.copyWith(top: card);
        _changed();
      }
      await _choose((color) {
        send(color);
        // a play that never reaches the server must not stay on the pile
        _flownLimit = Timer(const Duration(seconds: 6), _giveUp);
      });
    });
    _drain();
  }

  /// The first card was a wild and the colour is mine to pick.
  void askStartColor(void Function(String color) send) {
    final g = _last;
    if (g == null || busy || asking != null || g.seq == _askedSeq) return;
    _askedSeq = g.seq;
    fx.speed = reducedMotion ? 0 : 1;
    _queue.add(() => _choose(send));
    _drain();
  }

  Future<void> _choose(void Function(String color) send) async {
    final ask = asking = ColorAsk();
    _changed();
    final color = await ask.picked.future;
    if (color != null) {
      _wheelShown = true;
      send(color);
      await ask.filled.future;
    }
    if (identical(asking, ask)) asking = null;
    _changed();
  }

  /// Shuts the picker and puts my card back, before anything newer is shown.
  void _takeBack(ColorAsk ask) {
    if (_flown != null && _last != null) {
      if (pile.isNotEmpty) pile.removeLast();
      view = _last;
      handIds = _lastIds;
    }
    _flown = null;
    myPlayIdx = null;
    asking = null;
    ask.picked.complete(null);
  }

  void _giveUp() {
    if (_disposed || _flown == null || busy) return;
    _flown = null;
    _wheelShown = false;
    if (pile.isNotEmpty) pile.removeLast();
    _commit(_last!, _lastIds);
  }

  /// Queues [events], then lets the whole of the newest state show.
  void play(List<FxEvent> events) {
    final g = _last;
    if (g == null) return;
    final ids = _lastIds;
    fx.speed = reducedMotion ? 0 : 1;

    if (fx.off && !busy) {
      for (final e in events) {
        if (e.type == FxType.lastCard) calledLast.add(e.seat);
        if (e.type == FxType.skip || (e.type == FxType.draw && e.isPenalty)) {
          _sulk(e.seat);
        }
        if (e.type == FxType.play && !_landed(e)) _land(e.card!);
        if (e.type == FxType.color) _wheelShown = false;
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
    await _onScreen.future;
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
    _markerSeat = -1;
    _changed();
  }

  /// [e] is my wild reaching the server: the card is on the pile already.
  bool _landed(FxEvent e) {
    final f = _flown;
    if (f == null || e.seat != f.before.you || !e.card!.sameAs(f.card)) {
      return false;
    }
    _flown = null;
    _flownLimit?.cancel();
    myPlayFrom = null;
    return true;
  }

  /// Everything catches up with [g].
  void _commit(GameState g, List<int> ids) {
    winning = false;
    final f = _flown;
    if (f != null && f.waitingOn(g)) {
      // an unrelated update: my wild stays where it is
      view = g.copyWith(
        hand: [...g.hand]..removeAt(f.idx),
        playable: const [],
        top: f.card,
        players: [
          for (final p in g.players)
            p.seat == g.you ? p.copyWith(cards: p.cards - 1) : p,
        ],
      );
      handIds = [...ids]..removeAt(f.idx);
      glow.clear();
      _changed();
      return;
    }
    view = g;
    handIds = ids;
    _markerSeat = g.current;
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

  /// Where the next card will lie: turned 60° right or left, at random, from
  /// the one on top.
  Landed _aim(UnoCard card) {
    final n = ++_landings;
    double r(int k) =>
        ((n * k) % 97) / 97 - .5; // stable pseudo-random in -.5..+.5
    final turn = pile.isEmpty ? 0 : (_random.nextBool() ? 1 : -1);
    return Landed(
      n,
      card,
      pile.isEmpty ? 0 : pile.last.angle + turn * math.pi / 3,
      Offset(r(53) * 12, r(29) * 10),
      turn,
    );
  }

  void _put(Landed landed) {
    pile.add(landed);
    if (pile.length > _pileMax) pile.removeAt(0);
  }

  void _land(UnoCard card) => _put(_aim(card));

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
          shuffling = true;
          _changed();
          try {
            if (draw != null) await fx.shuffle(center, draw.center, 64 * k);
          } finally {
            shuffling = false;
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
              await fx.deal(draw.center, targets, 39 * k, (i) {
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
          final to = _aim(g.top);
          try {
            if (draw != null) {
              await fx.flip(g.top, draw.center, PileSpot(t), to);
            }
          } finally {
            _put(to);
            showDiscard = true;
            dealing = false;
            view = view!.copyWith(top: g.top, color: g.color, dir: g.dir);
            _changed();
          }

        case FxType.play:
          if (_landed(e)) return;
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
                  width: 35 * k,
                  height: 52 * k,
                );
          final to = _aim(e.card!);
          try {
            if (from != null) {
              await fx.playCard(
                e.card!,
                from,
                PileSpot(t),
                to,
                width: mine ? TableLayout.handCard : SeatSpec.cardWidth * k,
              );
            }
          } finally {
            _put(to);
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
          // my picker has already filled with it: no second wheel
          if (mine && _wheelShown) {
            _wheelShown = false;
            return;
          }
          await fx.wild(palette, e.color, center, k);

        case FxType.ring:
          final v = view!;
          final turned = v.color != g.color || v.dir != g.dir;
          view = v.copyWith(color: g.color, dir: g.dir, catchable: g.catchable);
          _changed();
          // long enough to be seen changing
          if (turned && !g.over) await fx.beat(250);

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
          // the first one out, and whoever's last card ends the match
          try {
            if (avatar != null && (e.n == 1 || g.over)) {
              winning = true;
              _changed();
              if (g.over) await fx.beat(400);
              final size = 84 * k;
              await fx.winner(
                avatar.center,
                t.onFelt(avatar.center, avatar.width / 2, size / 2),
                size,
                e.n,
              );
            }
          } finally {
            winning = g.over;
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
          // the marker sets off with the light, and they land together
          _markerSeat = g.current;
          _changed();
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
    _flownLimit?.cancel();
    tableShown(); // lets a waiting queue run out
    if (asking?.picked.isCompleted == false) asking!.picked.complete(null);
    asking?.done();
    for (final t in _sulkTimers.values) {
      t.cancel();
    }
    super.dispose();
  }
}
