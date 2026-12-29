// Plain Dart classes mirroring the server's JSON messages (see server/internal/protocol).

class UnoCard {
  final String color; // red yellow green blue none
  final String kind; // number skip reverse draw2 wild wild4
  final int num;
  const UnoCard(this.color, this.kind, this.num);

  factory UnoCard.fromJson(Map<String, dynamic> j) => UnoCard(
    j['color'] as String,
    j['kind'] as String,
    (j['num'] ?? 0) as int,
  );

  bool get isWild => kind == 'wild' || kind == 'wild4';

  /// Looks the same (two cards of a deck often do).
  bool sameAs(UnoCard o) => color == o.color && kind == o.kind && num == o.num;
}

class Member {
  final String id, name;
  final bool bot, host, connected;
  const Member(this.id, this.name, this.bot, this.host, this.connected);

  factory Member.fromJson(Map<String, dynamic> j) => Member(
    j['id'],
    j['name'],
    j['bot'] ?? false,
    j['host'] ?? false,
    j['connected'] ?? true,
  );
}

class RoomInfo {
  final String code;
  final List<Member> members;
  final bool started;
  const RoomInfo(this.code, this.members, this.started);

  factory RoomInfo.fromJson(Map<String, dynamic> j) => RoomInfo(j['code'], [
    for (final m in (j['members'] ?? []) as List) Member.fromJson(m),
  ], j['started'] ?? false);
}

class Player {
  final int seat, cards;
  final int place; // 1 = first to finish, 2 = second...; 0 = still playing
  final String id, name;
  final bool bot, connected;
  const Player(
    this.seat,
    this.id,
    this.name,
    this.cards,
    this.place,
    this.bot,
    this.connected,
  );

  factory Player.fromJson(Map<String, dynamic> j) => Player(
    j['seat'],
    j['id'],
    j['name'],
    j['cards'],
    j['place'] ?? 0,
    j['bot'] ?? false,
    j['connected'] ?? true,
  );

  bool get finished => place > 0;

  Player copyWith({int? cards, int? place}) => Player(
    seat,
    id,
    name,
    cards ?? this.cards,
    place ?? this.place,
    bot,
    connected,
  );
}

/// The player's private view of the table.
class GameState {
  final String phase; // start_color | play | drawn | game_over
  final int you, current, dir, drawCount, catchable, turnLeft, turnLimit;
  final int
  pending; // cards owed by the current player unless they stack a +2/+4
  final List<UnoCard> hand;
  final List<int> playable;
  final List<Player> players;
  final List<int> finished; // seats that played all their cards, in order
  final List<int>
  ranking; // final order of every seat (only when the game is over)
  final UnoCard top;
  final String color;
  final int seq; // echoed back when its animations are done
  final List<List<UnoCard>> hands; // everyone's, only once the game is over

  const GameState({
    required this.phase,
    required this.you,
    required this.current,
    required this.dir,
    required this.drawCount,
    this.pending = 0,
    required this.catchable,
    required this.turnLeft,
    required this.turnLimit,
    required this.hand,
    required this.playable,
    required this.players,
    required this.finished,
    required this.ranking,
    required this.top,
    required this.color,
    this.seq = 0,
    this.hands = const [],
  });

  factory GameState.fromJson(Map<String, dynamic> j) => GameState(
    phase: j['phase'],
    you: j['you'],
    current: j['current'],
    dir: j['dir'],
    drawCount: j['drawCount'],
    pending: j['pending'] ?? 0,
    catchable: j['catchable'],
    turnLeft: j['turnLeft'] ?? 0,
    turnLimit: j['turnLimit'] ?? 30,
    hand: [for (final c in j['hand'] as List) UnoCard.fromJson(c)],
    playable: [for (final i in j['playable'] as List) i as int],
    players: [for (final p in j['players'] as List) Player.fromJson(p)],
    finished: [for (final i in (j['finished'] ?? []) as List) i as int],
    ranking: [for (final i in (j['ranking'] ?? []) as List) i as int],
    top: UnoCard.fromJson(j['top']),
    color: j['color'],
    seq: j['seq'] ?? 0,
    hands: [
      for (final h in (j['hands'] ?? []) as List)
        [for (final c in h as List) UnoCard.fromJson(c)],
    ],
  );

  /// For showing a state a piece at a time while it is being animated.
  GameState copyWith({
    String? phase,
    int? current,
    int? dir,
    int? pending,
    int? catchable,
    int? turnLeft,
    List<UnoCard>? hand,
    List<int>? playable,
    List<Player>? players,
    UnoCard? top,
    String? color,
  }) => GameState(
    phase: phase ?? this.phase,
    you: you,
    current: current ?? this.current,
    dir: dir ?? this.dir,
    drawCount: drawCount,
    pending: pending ?? this.pending,
    catchable: catchable ?? this.catchable,
    turnLeft: turnLeft ?? this.turnLeft,
    turnLimit: turnLimit,
    hand: hand ?? this.hand,
    playable: playable ?? this.playable,
    players: players ?? this.players,
    finished: finished,
    ranking: ranking,
    top: top ?? this.top,
    color: color ?? this.color,
    seq: seq,
    hands: hands,
  );

  bool get myTurn => current == you;
  bool get over => phase == 'game_over';
  Player get me => players[you];
}
