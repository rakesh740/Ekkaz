package rooms

import (
	"fmt"
	"log/slog"
	"math"
	"math/rand"
	"runtime/debug"
	"strings"
	"time"
	"unicode"

	"ekkaz-server/internal/bots"
	"ekkaz-server/internal/game"
	"ekkaz-server/internal/protocol"
	"ekkaz-server/internal/stats"
)

const (
	minPlayers = 2
	maxPlayers = 6
)

// Timings are variables so tests can speed them up.
var (
	turnLimit      = 30 * time.Second // a human who takes longer is auto-played
	emptyRoomTTL   = 5 * time.Minute  // nobody connected
	idleRoomTTL    = 10 * time.Minute // connected, but nobody does anything
	doneRoomTTL    = 2 * time.Minute  // the game is over
	botDelayMin    = 800 * time.Millisecond
	botDelayJitter = 900 * time.Millisecond
	catchDelayMin  = 3000 * time.Millisecond
	catchJitter    = 1500 * time.Millisecond
	fxCap          = 7 * time.Second  // the longest the table waits for animations
	dealCap        = 10 * time.Second // the shuffle and deal are longer
)

var botNames = []string{"Robo", "Pixel", "Turbo", "Nova", "Byte", "Zippy", "Gizmo", "Sparky"}

type member struct {
	id     string // public id, safe to show other players
	token  string // secret, proves identity on reconnect
	name   string
	bot    bool
	client *Client // nil for bots and for disconnected humans
	fx     bool    // sends fx_done when its animations finish
}

// controlledByBot is true when the server must play this seat's turns:
// real bots, and humans who are currently disconnected.
func (m *member) controlledByBot() bool { return m.bot || m.client == nil }

type Room struct {
	code string
	mgr  *Manager
	rng  *rand.Rand

	inbox chan func()
	quit  chan struct{}

	// everything below is only touched from the room goroutine
	members []*member
	hostID  string
	started bool
	round   *game.Round
	version int // bumped on every state change; stale timers compare against it
	closed  bool

	// deleting rooms that nobody uses
	emptyTTL   time.Duration
	idleTTL    time.Duration
	lastActive time.Time // the last time a player did something
	idleTimer  *time.Timer
	emptySeq   int // changes at each disconnect, so only the latest one counts
	doneTTL    time.Duration
	doneTimer  *time.Timer // running while a finished game is waiting to be deleted
	doneSeq    int

	// turn timer: turnSeq changes whenever the player to act changes (a move was made);
	// armedSeq is the turn the timer was last started for.
	turnLimitD   time.Duration
	turnSeq      int
	armedSeq     int
	turnDeadline time.Time
	turnLeftD    time.Duration // what is left of a human's turn while the timer is stopped
	timerGen     int           // changes whenever the turn timer is armed or stopped

	botCatch map[int]int // exposed seat -> id of the bot catch decided for it
	catchID  int

	waiting map[*member]bool // humans still animating: no bot move or timer until empty
	dealing bool             // the next state is a fresh deal
}

func newRoom(code string, mgr *Manager, rng *rand.Rand) *Room {
	return &Room{code: code, mgr: mgr, rng: rng, inbox: make(chan func(), 64), quit: make(chan struct{}),
		turnLimitD: turnLimit, armedSeq: -1}
}

func (r *Room) run() {
	for {
		select {
		case f := <-r.inbox:
			r.safely(f)
		case <-r.quit:
			return
		}
	}
}

// safely runs one piece of work. A panic here would otherwise take down every
// room on the server, so it costs only this room.
func (r *Room) safely(f func()) {
	defer func() {
		if p := recover(); p != nil {
			stats.Panics.Add(1)
			slog.Error("room panic", "panic", fmt.Sprint(p), "stack", string(debug.Stack()))
			r.closeAndTell()
		}
	}()
	f()
}

// call is do, but returns only once the work has run (or the room has closed).
// Joining uses it, so a connection cannot start a second join before the first
// has been recorded.
func (r *Room) call(f func()) {
	done := make(chan struct{})
	r.do(func() {
		defer close(done)
		f()
	})
	select {
	case <-done:
	case <-r.quit:
	}
}

// do queues work onto the room goroutine. Safe to call from anywhere.
func (r *Room) do(f func()) {
	select {
	case r.inbox <- f:
	case <-r.quit:
	}
}

func (r *Room) after(d time.Duration, f func()) {
	time.AfterFunc(d, func() { r.do(f) })
}

// ---------- lifetime ----------

// closeAndTell closes a room that still has players in it. The app knows
// "room closed" and goes back to its home screen.
func (r *Room) closeAndTell() {
	for _, m := range r.members {
		if m.client != nil {
			m.client.sendError("room closed")
		}
	}
	r.close()
}

func (r *Room) watchIdle(d time.Duration) {
	r.idleTimer = time.AfterFunc(d, func() { r.do(r.checkIdle) })
}

// checkIdle deletes the room if no player has done anything for idleTTL, and
// otherwise looks again when that could first be true.
func (r *Room) checkIdle() {
	if r.closed {
		return
	}
	if left := r.idleTTL - time.Since(r.lastActive); left > 0 {
		r.watchIdle(left)
		return
	}
	slog.Info("deleting an idle room")
	r.closeAndTell()
}

// deleteWhenDone starts the countdown once a game is over. Only preparing
// another game stops it: a player leaving the results does not.
func (r *Room) deleteWhenDone() {
	if !r.gameOver() || r.doneTimer != nil {
		return
	}
	r.doneSeq++
	seq := r.doneSeq
	r.doneTimer = time.AfterFunc(r.doneTTL, func() {
		r.do(func() {
			if !r.closed && r.doneTimer != nil && r.doneSeq == seq {
				slog.Info("deleting a finished game")
				r.closeAndTell()
			}
		})
	})
}

// keepOpen calls off the deletion of a finished game.
func (r *Room) keepOpen() {
	if r.doneTimer != nil {
		r.doneTimer.Stop()
		r.doneTimer = nil
	}
}

// ---------- membership ----------

func cleanName(s string) string {
	// control and invisible formatting characters can spoof or break other players' screens
	s = strings.TrimSpace(strings.Map(func(c rune) rune {
		if unicode.IsControl(c) || unicode.Is(unicode.Bidi_Control, c) {
			return -1
		}
		return c
	}, s))
	if rs := []rune(s); len(rs) > 16 {
		s = string(rs[:16])
	}
	if s == "" {
		s = "Player"
	}
	return s
}

func (r *Room) find(c *Client) *member {
	for _, m := range r.members {
		if m.client == c {
			return m
		}
	}
	return nil
}

func (r *Room) seatOf(m *member) int {
	for i, x := range r.members {
		if x == m {
			return i
		}
	}
	return -1
}

func (r *Room) join(c *Client, in protocol.In) {
	if r.closed {
		c.sendError("room closed")
		return
	}
	// Reconnect: same token takes the old seat back.
	if in.Token != "" {
		for _, m := range r.members {
			if !m.bot && m.token == in.Token {
				if m.client != nil && m.client != c {
					m.client.sendError("signed in from another device")
					m.client.room.Store(nil)
					m.client.cancel()
				}
				r.lastActive = time.Now()
				m.client = c
				m.fx = in.Fx
				c.room.Store(r)
				c.Send(protocol.Joined{Type: "joined", Code: r.code, Token: m.token, YouID: m.id})
				r.broadcastRoom()
				r.scheduleBots() // first, so the state carries the countdown
				r.sendState(m)
				return
			}
		}
		c.sendError("seat no longer available")
		return
	}
	if r.started && !r.gameOver() {
		c.sendError("game already in progress")
		return
	}
	r.resetFinishedGame()
	if len(r.members) >= maxPlayers {
		c.sendError("room is full")
		return
	}
	m := &member{id: randomHex(3), token: randomHex(16), name: cleanName(in.Name), client: c, fx: in.Fx}
	r.lastActive = time.Now()
	r.keepOpen()
	r.members = append(r.members, m)
	if r.hostID == "" {
		r.hostID = m.id
	}
	c.room.Store(r)
	c.Send(protocol.Joined{Type: "joined", Code: r.code, Token: m.token, YouID: m.id})
	r.broadcastRoom()
}

// disconnect is called when a socket drops. The seat is kept so the player can come back.
func (r *Room) disconnect(c *Client) {
	m := r.find(c)
	if m == nil {
		return
	}
	m.client = nil
	r.broadcastRoom()
	r.afterChange()
	r.emptySeq++
	seq := r.emptySeq
	r.after(r.emptyTTL, func() {
		if r.emptySeq == seq && !r.hasConnectedHuman() {
			r.close()
		}
	})
}

func (r *Room) hasConnectedHuman() bool {
	for _, m := range r.members {
		if !m.bot && m.client != nil {
			return true
		}
	}
	return false
}

func (r *Room) hasHuman() bool {
	for _, m := range r.members {
		if !m.bot {
			return true
		}
	}
	return false
}

func (r *Room) close() {
	if r.closed {
		return
	}
	r.closed = true
	if r.idleTimer != nil {
		r.idleTimer.Stop()
	}
	r.keepOpen()
	for _, m := range r.members {
		if m.client != nil {
			m.client.room.Store(nil)
		}
	}
	r.mgr.remove(r.code)
	close(r.quit)
}

// removeMember takes a member out of the room. Mid-match a leaving human is replaced by a bot.
func (r *Room) removeMember(m *member) {
	r.resetFinishedGame()
	if r.started && !r.gameOver() {
		m.bot = true
		m.token = ""
		if m.client != nil {
			m.client.room.Store(nil)
			m.client = nil
		}
	} else {
		for i, x := range r.members {
			if x == m {
				r.members = append(r.members[:i], r.members[i+1:]...)
				break
			}
		}
		if m.client != nil {
			m.client.room.Store(nil)
			m.client = nil
		}
	}
	if !r.hasHuman() {
		r.close()
		return
	}
	if r.hostID == m.id {
		for _, x := range r.members {
			if !x.bot && x != m {
				r.hostID = x.id
				break
			}
		}
	}
}

// ---------- message handling ----------

func (r *Room) handle(c *Client, in protocol.In) {
	m := r.find(c)
	if m == nil {
		c.sendError("not in this room")
		return
	}
	// the app reports finished animations by itself, so that is not a sign of a player
	if in.Type != "fx_done" {
		r.lastActive = time.Now()
	}
	isHost := m.id == r.hostID
	switch in.Type {
	case "fx_done":
		r.fxDone(m, in.Seq)
		return
	case "leave":
		r.removeMember(m)
		if !r.closed {
			r.broadcastRoom()
			r.afterChange()
		}
		return
	case "add_bot":
		if !isHost || r.started && !r.gameOver() {
			c.sendError("only the host can add bots before the game starts")
			return
		}
		if len(r.members) >= maxPlayers {
			c.sendError("room is full")
			return
		}
		r.resetFinishedGame()
		r.keepOpen()
		r.members = append(r.members, &member{id: randomHex(3), name: r.freeBotName(), bot: true})
		r.broadcastRoom()
	case "remove":
		if !isHost || r.started && !r.gameOver() {
			c.sendError("only the host can remove players before the game starts")
			return
		}
		r.resetFinishedGame()
		for _, x := range r.members {
			if x.id == in.ID && x.id != r.hostID && (x.bot || x.client == nil) {
				r.removeMember(x)
				break
			}
		}
		r.broadcastRoom()
	case "start":
		if !isHost {
			c.sendError("only the host can start the game")
			return
		}
		if r.started && !r.gameOver() {
			c.sendError("game already started")
			return
		}
		if len(r.members) < minPlayers {
			c.sendError("need at least 2 players (add a bot!)")
			return
		}
		r.keepOpen()
		r.started = true
		stats.GamesStarted.Add(1)
		slog.Info("game started", "players", len(r.members))
		r.round = game.NewRound(len(r.members), r.rng.Intn(len(r.members)), r.rng)
		r.botCatch = map[int]int{}
		r.turnSeq++
		r.dealing = true
		r.broadcastRoom()
		r.afterChange()
	default:
		r.handleGame(m, in)
	}
}

func (r *Room) gameOver() bool { return r.round != nil && r.round.Phase == game.PhaseOver }

// resetFinishedGame returns the room to lobby mode after a finished game.
func (r *Room) resetFinishedGame() {
	if r.gameOver() {
		r.started = false
		r.round = nil
	}
}

func (r *Room) freeBotName() string {
	for _, n := range botNames {
		taken := false
		for _, m := range r.members {
			if m.name == n {
				taken = true
			}
		}
		if !taken {
			return n
		}
	}
	return fmt.Sprintf("Bot%d", len(r.members)+1)
}

func (r *Room) handleGame(m *member, in protocol.In) {
	if !r.started || r.round == nil || r.gameOver() {
		m.client.sendError("no game in progress")
		return
	}
	seat := r.seatOf(m)
	rd := r.round
	var err error
	moved := true // did this action change whose turn it is?
	switch in.Type {
	case "play_card":
		held := len(rd.Hands[seat])
		err = rd.PlayCard(seat, in.Idx, protocol.ParseColor(in.Color), in.Ekkaz)
		if err == nil && held == 1 && len(rd.Hands[seat]) > 1 {
			// sent as an error because that is what the app shows as a message
			m.client.sendError(fmt.Sprintf("Last card must be a number: you drew %d cards.", len(rd.Hands[seat])-1))
		}
	case "draw":
		err = rd.Draw(seat)
	case "pass":
		err = rd.Pass(seat)
	case "choose_color":
		err = rd.ChooseColor(seat, protocol.ParseColor(in.Color))
	case "call_ekkaz":
		moved = false
		if rd.Exposed(seat) {
			rd.CallEkkaz(seat)
		} else {
			err = fmt.Errorf("nothing to call")
		}
	case "catch_ekkaz":
		moved = false
		err = rd.CatchEkkaz(seat, rd.CatchTarget(seat))
	default:
		err = fmt.Errorf("unknown message %q", in.Type)
	}
	if err != nil {
		m.client.sendError(err.Error())
		return
	}
	if moved {
		r.turnSeq++
	}
	r.afterChange()
}

// ---------- game flow ----------

// afterChange runs after anything that may have altered the table.
func (r *Room) afterChange() {
	r.version++
	if r.started && r.round != nil {
		rd := r.round
		// whoever is safe again gets a fresh decision the next time
		for seat := range r.botCatch {
			if !rd.Exposed(seat) {
				delete(r.botCatch, seat)
			}
		}
	}
	r.deleteWhenDone()
	r.hold() // arms the turn timer first, so the states below carry the countdown
	r.broadcastStates()
}

// hold stops the table until every human who animates has reported the current
// state as shown, or fxCap has passed. With nobody to wait for, play goes on at once.
func (r *Room) hold() {
	r.pauseTurnTimer()
	wait := fxCap
	if r.dealing {
		wait, r.dealing = dealCap, false
	}
	r.waiting = map[*member]bool{}
	if r.started && r.round != nil && !r.gameOver() {
		for _, m := range r.members {
			if !m.controlledByBot() && m.fx {
				r.waiting[m] = true
			}
		}
	}
	if len(r.waiting) == 0 {
		r.scheduleBots()
		return
	}
	v := r.version
	r.after(wait, func() {
		if r.version == v && len(r.waiting) > 0 {
			clear(r.waiting)
			r.scheduleBots()
		}
	})
}

func (r *Room) fxDone(m *member, seq int) {
	if seq != r.version || !r.waiting[m] {
		return
	}
	delete(r.waiting, m)
	if len(r.waiting) == 0 {
		r.scheduleBots()
	}
}

func (r *Room) pauseTurnTimer() {
	if !r.turnDeadline.IsZero() {
		r.turnLeftD = time.Until(r.turnDeadline)
		r.turnDeadline = time.Time{}
		r.timerGen++
	}
}

// playFor makes a move for seat p using the bot brain and marks the turn as moved on.
func (r *Room) playFor(p int) {
	rd := r.round
	mv := bots.Decide(rd, p, r.rng)
	// only real bots forget: a turn played for a human still says Ekkaa for them
	if r.members[p].bot && mv.Ekkaz && bots.Forgets(r.rng) {
		mv.Ekkaz = false
	}
	if err := bots.Apply(rd, p, mv); err != nil {
		// Should never happen (bots only make legal moves); fall back to drawing so the game cannot stall.
		_ = rd.Draw(p)
	}
	r.turnSeq++
}

// autoPlay runs when a human's turn timer expires.
func (r *Room) autoPlay(gen int) {
	if r.closed || r.round == nil || r.gameOver() || r.timerGen != gen {
		return // the player moved in time (or the game changed)
	}
	p := r.round.Current
	if r.members[p].controlledByBot() {
		return // the bot path already handles this turn
	}
	r.playFor(p)
	r.afterChange()
}

// scheduleBots arranges the next automatic action: a bot move, the 30-second timer for a
// human's turn, or a bot catching a missed Ekkaa. It does nothing while animations play.
func (r *Room) scheduleBots() {
	if !r.started || r.round == nil || r.closed || r.gameOver() {
		r.turnDeadline = time.Time{}
		return
	}
	if len(r.waiting) > 0 {
		return
	}
	rd := r.round
	v := r.version
	actor := rd.Current
	if r.members[actor].controlledByBot() {
		r.turnDeadline = time.Time{} // bots do not get a visible timer
		delay := botDelayMin + time.Duration(r.rng.Int63n(int64(botDelayJitter)))
		r.after(delay, func() {
			if r.version != v || r.closed || r.gameOver() {
				return
			}
			p := r.round.Current
			if !r.members[p].controlledByBot() {
				return // the human came back in the meantime
			}
			r.playFor(p)
			r.afterChange()
		})
	} else {
		if r.armedSeq != r.turnSeq { // a new turn: the full time
			r.armedSeq, r.turnLeftD, r.turnDeadline = r.turnSeq, r.turnLimitD, time.Time{}
		}
		if r.turnDeadline.IsZero() {
			r.turnDeadline = time.Now().Add(r.turnLeftD)
			r.timerGen++
			gen := r.timerGen
			r.after(r.turnLeftD, func() { r.autoPlay(gen) })
		}
	}
	r.scheduleCatches()
}

// scheduleCatches has a bot notice each player who forgot Ekkaa, deciding once per
// player and leaving the humans a head start. Later moves do not call it off.
func (r *Room) scheduleCatches() {
	rd := r.round
	for vul := range r.members {
		if _, decided := r.botCatch[vul]; decided || !rd.Exposed(vul) {
			continue
		}
		r.catchID++
		id := r.catchID
		r.botCatch[vul] = id
		if !bots.ShouldCatch(r.rng) {
			continue
		}
		r.after(catchDelayMin+time.Duration(r.rng.Int63n(int64(catchJitter))), func() {
			if r.closed || r.round != rd || r.botCatch[vul] != id {
				return
			}
			for seat, m := range r.members {
				if seat != vul && !rd.Out(seat) && m.controlledByBot() {
					if err := rd.CatchEkkaz(seat, vul); err == nil {
						r.afterChange()
					}
					return
				}
			}
		})
	}
}

// ---------- output ----------

func (r *Room) broadcastRoom() {
	msg := protocol.Room{Type: "room", Code: r.code, Started: r.started && !r.gameOver()}
	for _, m := range r.members {
		msg.Members = append(msg.Members, protocol.Member{
			ID: m.id, Name: m.name, Bot: m.bot, Host: m.id == r.hostID, Connected: m.bot || m.client != nil,
		})
	}
	for _, m := range r.members {
		if m.client != nil {
			m.client.Send(msg)
		}
	}
}

func (r *Room) broadcastStates() {
	for _, m := range r.members {
		r.sendState(m)
	}
}

func (r *Room) sendState(m *member) {
	if m.client == nil || !r.started || r.round == nil {
		return
	}
	m.client.Send(r.viewFor(r.seatOf(m)))
}

func (r *Room) viewFor(seat int) protocol.State {
	rd := r.round
	st := protocol.State{
		Type: "state", You: seat, Top: protocol.CardOf(rd.Top()), Color: rd.Color.String(),
		Dir: rd.Dir, Current: rd.Current, DrawCount: len(rd.DrawPile), Pending: rd.Pending, Catchable: rd.CatchableFor(seat),
		Hand: make([]protocol.Card, 0, len(rd.Hands[seat])), Playable: []int{},
		Finished: append([]int{}, rd.Finished...), Ranking: []int{},
		TurnLimit: int(r.turnLimitD / time.Second), Seq: r.version,
	}
	for _, c := range rd.Hands[seat] {
		st.Hand = append(st.Hand, protocol.CardOf(c))
	}
	switch rd.Phase {
	case game.PhaseStartColor:
		st.Phase = "start_color"
	case game.PhaseDrawn:
		st.Phase = "drawn"
	case game.PhaseOver:
		st.Phase = "game_over"
		st.Ranking = append(st.Ranking, rd.Ranking...)
		// nothing left to hide: the results turn the remaining hands face up
		for _, hand := range rd.Hands {
			cards := make([]protocol.Card, 0, len(hand))
			for _, c := range hand {
				cards = append(cards, protocol.CardOf(c))
			}
			st.Hands = append(st.Hands, cards)
		}
	default:
		st.Phase = "play"
	}
	if rd.Phase != game.PhaseOver {
		var d time.Duration
		if !r.turnDeadline.IsZero() {
			d = time.Until(r.turnDeadline)
		} else if len(r.waiting) > 0 && !r.members[rd.Current].controlledByBot() {
			// the clock has not started: show what it will start from
			d = r.turnLimitD
			if r.armedSeq == r.turnSeq {
				d = r.turnLeftD
			}
		}
		if left := int(math.Ceil(d.Seconds())); left > 0 {
			st.TurnLeft = left
		}
	}
	if seat == rd.Current && !rd.Out(seat) {
		switch rd.Phase {
		case game.PhasePlay:
			st.Playable = append(st.Playable, rd.PlayableIdx(seat)...)
		case game.PhaseDrawn:
			st.Playable = append(st.Playable, rd.PlayableIdx(seat)...)
		}
	}
	place := map[int]int{}
	order := rd.Finished
	if rd.Phase == game.PhaseOver {
		order = rd.Ranking
	}
	for i, s := range order {
		place[s] = i + 1
	}
	for i, m := range r.members {
		st.Players = append(st.Players, protocol.Player{
			Seat: i, ID: m.id, Name: m.name, Cards: len(rd.Hands[i]), Place: place[i],
			Bot: m.bot, Connected: m.bot || m.client != nil,
		})
	}
	return st
}
