import 'package:flutter_test/flutter_test.dart';
import 'package:ekkaz_app/fx/events.dart';
import 'package:ekkaz_app/net/models.dart';

GameState state({
  String phase = 'play',
  List<int> cards = const [7, 5, 5, 5],
  List<int> places = const [0, 0, 0, 0],
  int current = 0,
  int dir = 1,
  int pending = 0,
  int catchable = -1,
  int drawCount = 50,
  UnoCard top = const UnoCard('blue', 'number', 7),
  String color = 'blue',
}) => GameState(
  phase: phase,
  you: 0,
  current: current,
  dir: dir,
  drawCount: drawCount,
  pending: pending,
  catchable: catchable,
  turnLeft: 0,
  turnLimit: 45,
  hand: const [],
  playable: const [],
  players: [
    for (var i = 0; i < cards.length; i++)
      Player(i, 'id$i', 'P$i', cards[i], places[i], i != 0, true),
  ],
  finished: const [],
  ranking: const [],
  top: top,
  color: color,
);

List<String> names(List<FxEvent> e) => [for (final x in e) x.type.name];

void main() {
  test('a fresh deal shuffles and deals, a rejoin does not', () {
    final fresh = state(cards: const [7, 7, 7, 7]);
    const dealt = ['shuffle', 'deal', 'flip', 'turn'];
    expect(names(eventsBetween(null, fresh)), dealt);
    expect(eventsBetween(null, state()), isEmpty);
    expect(names(eventsBetween(state(phase: 'game_over'), fresh)), dealt);
  });

  test('a first discard of +2 is dealt, then drawn for', () {
    final e = eventsBetween(
      null,
      state(
        cards: const [7, 9, 7, 7],
        current: 2,
        top: const UnoCard('red', 'draw2', 0),
        color: 'red',
      ),
    );
    expect(names(e), ['shuffle', 'deal', 'flip', 'draw', 'turn']);
    expect((e[3].seat, e[3].n, e[3].isPenalty, e.last.to), (1, 2, true, 2));
  });

  test('a card like the one on top still counts as played', () {
    final e = eventsBetween(state(), state(cards: [6, 5, 5, 5], current: 1));
    expect(names(e), ['play', 'ring', 'turn']);
    expect((e.first.seat, e.last.to), (0, 1));
  });

  test('skip names the player passed over, past anyone who is out', () {
    const skip = UnoCard('red', 'skip', 0);
    var e = eventsBetween(
      state(),
      state(cards: [6, 5, 5, 5], current: 2, top: skip, color: 'red'),
    );
    expect(e.firstWhere((x) => x.type == FxType.skip).seat, 1);
    e = eventsBetween(
      state(cards: [7, 0, 5, 5], places: [0, 1, 0, 0]),
      state(
        cards: [6, 0, 5, 5],
        places: [0, 1, 0, 0],
        current: 3,
        top: skip,
        color: 'red',
      ),
    );
    expect(e.firstWhere((x) => x.type == FxType.skip).seat, 2);
  });

  test('reverse flips once', () {
    final e = eventsBetween(
      state(),
      state(
        cards: [6, 5, 5, 5],
        current: 3,
        dir: -1,
        top: const UnoCard('green', 'reverse', 0),
        color: 'green',
      ),
    );
    expect(names(e), ['play', 'reverse', 'ring', 'turn']);
    expect(e[1].color, 'green');
  });

  test('+4: the badge, the wheel, the ring, then the cards when taken', () {
    final played = state(
      cards: [6, 5, 5, 5],
      current: 1,
      pending: 4,
      top: const UnoCard('none', 'wild4', 0),
      color: 'red',
    );
    final e = eventsBetween(state(), played);
    expect(names(e), ['play', 'penalty', 'color', 'ring', 'turn']);
    expect((e[1].seat, e[1].n, e[1].color), (1, 4, 'red'));
    final took = eventsBetween(
      played,
      state(cards: [6, 9, 5, 5], current: 2, drawCount: 46),
    );
    expect(names(took), ['draw', 'turn']);
    expect((took[0].seat, took[0].n, took[0].isPenalty), (1, 4, true));
  });

  test('down to one card: called, late, or caught', () {
    final two = state(cards: [2, 5, 5, 5]);
    expect(names(eventsBetween(two, state(cards: [1, 5, 5, 5], current: 1))), [
      'play',
      'ring',
      'lastCard',
      'turn',
    ]);
    // a wild as the second to last card: the wheel before "Ekkaa!"
    expect(
      names(
        eventsBetween(
          two,
          state(
            cards: [1, 5, 5, 5],
            current: 1,
            top: const UnoCard('none', 'wild', 0),
            color: 'green',
          ),
        ),
      ),
      ['play', 'color', 'ring', 'lastCard', 'turn'],
    );
    final forgot = state(cards: [1, 5, 5, 5], current: 1, catchable: 0);
    expect(names(eventsBetween(two, forgot)), ['play', 'ring', 'turn']);
    expect(
      names(eventsBetween(forgot, state(cards: [1, 5, 5, 5], current: 1))),
      ['lastCard'],
    );
    expect(
      names(eventsBetween(forgot, state(cards: [3, 5, 5, 5], current: 1))),
      ['caught', 'draw'],
    );
    // the chance just ran out as the next player moved: no call to show
    expect(
      names(eventsBetween(forgot, state(cards: [1, 4, 5, 5], current: 2))),
      ['play', 'ring', 'turn'],
    );
  });

  test('the last card finishes, a reshuffle shuffles', () {
    final e = eventsBetween(
      state(cards: [1, 5, 5, 5]),
      state(cards: [0, 5, 5, 5], places: [1, 0, 0, 0], current: 1),
    );
    expect(names(e), ['play', 'ring', 'finished', 'turn']);
    expect(e[2].n, 1);
    expect(names(eventsBetween(state(drawCount: 1), state(drawCount: 30))), [
      'shuffle',
    ]);
  });
}
