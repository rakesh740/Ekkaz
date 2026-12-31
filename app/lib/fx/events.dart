import '../net/models.dart';

/// Something that happened at the table and deserves to be shown.
enum FxType {
  shuffle, // the deck is shuffled
  deal, // a new round: everyone gets their cards
  flip, // the first discard is turned over
  play, // [seat] put [card] on the pile
  draw, // [seat] took [n] cards; [isPenalty] if they had to
  turn, // the turn went from [seat] (-1: nobody yet) to [to]
  skip, // [seat] lost their turn
  reverse, // the direction of play flipped
  color, // a wild: [color] was chosen
  ring, // the colour or direction on the table changes now
  penalty, // [seat] now owes [n] cards: only the badge says so
  lastCard, // [seat] called Ekkaa
  caught, // [seat] was caught without calling
  finished, // [seat] played their last card
}

class FxEvent {
  final FxType type;
  final int seat, to, n;
  final UnoCard? card;
  final String color; // of the card, or the one chosen for a wild
  final bool isPenalty;
  const FxEvent(
    this.type, {
    this.seat = 0,
    this.to = 0,
    this.n = 0,
    this.card,
    this.color = 'none',
    this.isPenalty = false,
  });

  @override
  String toString() =>
      '${type.name}(seat: $seat, to: $to, n: $n, color: $color'
      '${isPenalty ? ', penalty' : ''})';
}

/// The round was just dealt: seven cards each and nobody out. A first discard of
/// +2 has already made the first player take two more.
bool isFreshDeal(GameState g) {
  if (g.over || g.players.any((p) => p.finished)) return false;
  final extra = g.players.where((p) => p.cards != 7).toList();
  return extra.isEmpty ||
      (g.top.kind == 'draw2' && extra.length == 1 && extra.first.cards == 9);
}

List<FxEvent> _deal(GameState g) => [
  const FxEvent(FxType.shuffle),
  const FxEvent(FxType.deal),
  const FxEvent(FxType.flip),
  for (final p in g.players)
    if (p.cards > 7)
      FxEvent(FxType.draw, seat: p.seat, n: p.cards - 7, isPenalty: true),
  FxEvent(FxType.turn, seat: -1, to: g.current),
];

/// The next seat still in the game after [from], going the way [g] goes.
int _after(GameState g, int from) {
  final n = g.players.length;
  for (var i = 1; i <= n; i++) {
    final s = (from + g.dir * i) % n;
    if (!g.players[s].finished) return s;
  }
  return from;
}

/// What happened between [prev] and [next], in the order to show it: the card
/// lands, its effect, the wheel, the new ring, "Ekkaa!", and last the turn. The
/// server only sends states, so everything is read from the difference.
List<FxEvent> eventsBetween(GameState? prev, GameState next) {
  if (prev == null || prev.over) {
    return isFreshDeal(next) ? _deal(next) : const [];
  }
  final n = next.players.length;
  if (prev.players.length != n) return const [];

  final out = <FxEvent>[];
  int gained(int s) => next.players[s].cards - prev.players[s].cards;
  FxEvent ring() => FxEvent(FxType.ring, color: next.color);

  // the draw pile suddenly refilled: the discards were shuffled back in
  if (next.drawCount > prev.drawCount + 5) {
    out.add(const FxEvent(FxType.shuffle));
  }

  // one card fewer for whoever had the turn: they played it (the card itself
  // may look just like the one under it)
  final actor = prev.current;
  if (gained(actor) == -1) {
    final card = next.top;
    final color = card.isWild ? next.color : card.color;
    out.add(FxEvent(FxType.play, seat: actor, card: card, color: color));
    switch (card.kind) {
      case 'skip':
        out.add(FxEvent(FxType.skip, seat: _after(next, actor), color: color));
      case 'reverse':
        out.add(FxEvent(FxType.reverse, seat: actor, color: color));
    }
    if ((card.kind == 'draw2' || card.kind == 'wild4') && !next.over) {
      out.add(
        FxEvent(
          FxType.penalty,
          seat: next.current,
          n: next.pending,
          color: color,
        ),
      );
    }
    if (card.isWild) {
      out.add(FxEvent(FxType.color, seat: actor, color: color));
    }
    out.add(ring());
    if (next.players[actor].cards == 1 && next.catchable != actor) {
      out.add(FxEvent(FxType.lastCard, seat: actor, color: color));
    }
  }

  // the first card was a wild and its colour has just been picked
  if (prev.phase == 'start_color' && next.phase != 'start_color') {
    out
      ..add(FxEvent(FxType.color, seat: actor, color: next.color))
      ..add(ring());
  }

  // a late call: nothing moved, but they can no longer be caught
  final open = prev.catchable;
  var caught = -1;
  if (open != -1 && next.catchable != open) {
    if (gained(open) == 2 && open != actor) {
      caught = open;
      out.add(FxEvent(FxType.caught, seat: open));
    } else if (next.catchable == -1 &&
        next.current == prev.current &&
        next.phase == prev.phase &&
        List.generate(n, gained).every((d) => d == 0)) {
      out.add(FxEvent(FxType.lastCard, seat: open, color: next.color));
    }
  }

  for (var s = 0; s < n; s++) {
    final d = gained(s);
    if (d > 0) {
      out.add(
        FxEvent(
          FxType.draw,
          seat: s,
          n: d,
          isPenalty: s == caught || (s == actor && prev.pending > 0),
        ),
      );
    }
    if (next.players[s].finished && !prev.players[s].finished) {
      // the server also ranks everyone when the game ends: only those who
      // emptied their hand have finished
      if (next.players[s].cards == 0) {
        out.add(FxEvent(FxType.finished, seat: s, n: next.players[s].place));
      }
    }
  }

  if (next.current != prev.current && !next.over) {
    out.add(FxEvent(FxType.turn, seat: prev.current, to: next.current));
  }
  return out;
}
