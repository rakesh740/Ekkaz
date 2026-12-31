package rooms

import (
	"context"
	"encoding/json"
	"fmt"
	"math/rand"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"

	"ekkaz-server/internal/game"
	"ekkaz-server/internal/protocol"
)

// Timings are set once for the whole test binary (never restored), so leftover room
// goroutines from earlier tests cannot race with a cleanup.
func init() {
	turnLimit, botDelayMin, botDelayJitter = 2*time.Second, time.Millisecond, time.Millisecond
	catchDelayMin, catchJitter = 5*time.Millisecond, time.Millisecond
	fxCap, dealCap = 400*time.Millisecond, 400*time.Millisecond
}

func fastTimings(t *testing.T) {}

func newServer(t *testing.T) (*httptest.Server, string) {
	mgr := NewManager()
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		conn, err := websocket.Accept(w, r, &websocket.AcceptOptions{InsecureSkipVerify: true})
		if err != nil {
			return
		}
		mgr.Serve(r.Context(), conn, r.RemoteAddr)
	}))
	t.Cleanup(srv.Close)
	return srv, "ws" + strings.TrimPrefix(srv.URL, "http")
}

type testClient struct {
	t    *testing.T
	conn *websocket.Conn
	ctx  context.Context
}

func dial(t *testing.T, url string) *testClient {
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	t.Cleanup(cancel)
	conn, _, err := websocket.Dial(ctx, url, nil)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { conn.CloseNow() })
	return &testClient{t: t, conn: conn, ctx: ctx}
}

func (c *testClient) send(in protocol.In) {
	b, _ := json.Marshal(in)
	if err := c.conn.Write(c.ctx, websocket.MessageText, b); err != nil {
		c.t.Fatal(err)
	}
}

// next reads the next message and returns its type and raw bytes.
func (c *testClient) next() (string, []byte) {
	_, data, err := c.conn.Read(c.ctx)
	if err != nil {
		c.t.Fatal("read:", err)
	}
	var h struct{ Type string }
	_ = json.Unmarshal(data, &h)
	return h.Type, data
}

// waitFor reads until a message of the given type arrives.
func (c *testClient) waitFor(typ string) []byte {
	for {
		tp, data := c.next()
		if tp == typ {
			return data
		}
	}
}

// autoplay is a simple human: plays the first legal card, otherwise draws.
func (c *testClient) autoplay(st protocol.State) {
	if st.Current != st.You {
		return
	}
	switch st.Phase {
	case "start_color":
		c.send(protocol.In{Type: "choose_color", Color: "red"})
	case "drawn":
		c.send(protocol.In{Type: "pass"})
	case "play":
		if len(st.Playable) > 0 {
			c.send(protocol.In{Type: "play_card", Idx: st.Playable[0], Color: "blue", Ekkaz: true})
		} else {
			c.send(protocol.In{Type: "draw"})
		}
	}
}

func TestFullGameHumanPlusBots(t *testing.T) {
	_, url := newServer(t)
	host := dial(t, url)

	host.send(protocol.In{Type: "create_room", Name: "Alice"})
	var joined protocol.Joined
	_ = json.Unmarshal(host.waitFor("joined"), &joined)
	if len(joined.Code) != 4 || strings.ContainsAny(joined.Code, "01IO") {
		t.Fatalf("bad room code %q", joined.Code)
	}

	for i := 0; i < 3; i++ {
		host.send(protocol.In{Type: "add_bot"})
	}
	host.send(protocol.In{Type: "start"})

	acted := "" // what the table looked like when the player last moved
	for {
		tp, data := host.next()
		// the simple player below may throw a special card last, which is not a fault
		if tp == "error" && !strings.Contains(string(data), "Last card must be a number") {
			t.Fatalf("server error: %s", data)
		}
		if tp != "state" {
			continue
		}
		var st protocol.State
		_ = json.Unmarshal(data, &st)
		if st.Phase == "game_over" {
			if len(st.Finished) != 2 || len(st.Ranking) != 4 {
				t.Fatalf("expected 2 winners and a full ranking, got finished=%v ranking=%v", st.Finished, st.Ranking)
			}
			for i, seat := range st.Ranking {
				if st.Players[seat].Place != i+1 {
					t.Fatalf("player %d has place %d, want %d", seat, st.Players[seat].Place, i+1)
				}
			}
			return
		}
		// a bot catching a missed Ekkaa sends the same turn again: move once
		seen := fmt.Sprint(st.Phase, st.Top, st.Pending, st.Hand)
		if st.Current != st.You || seen == acted {
			continue
		}
		acted = seen
		time.Sleep(100 * time.Millisecond) // any faster counts as flooding
		host.autoplay(st)
	}
}

// A human who does nothing is played automatically when their 30s (here 2s) run out.
// movedWithoutMe reports whether the table moved on from a turn of a player who
// sends nothing. mine keeps the state in which that turn was last seen.
func movedWithoutMe(mine **protocol.State, st protocol.State) bool {
	if was := *mine; was != nil && (st.Current != st.You || len(st.Hand) != len(was.Hand) || st.Top != was.Top) {
		return true
	}
	if st.Current == st.You {
		*mine = &st
	}
	return false
}

func TestIdleHumanIsAutoPlayed(t *testing.T) {
	_, url := newServer(t)
	host := dial(t, url)
	host.send(protocol.In{Type: "create_room", Name: "Sleepy"})
	host.waitFor("joined")
	host.send(protocol.In{Type: "add_bot"})
	host.send(protocol.In{Type: "start"})

	sawTimer, sawAuto := false, false
	var mine *protocol.State
	for !sawAuto {
		tp, data := host.next()
		switch tp {
		case "state":
			var st protocol.State
			_ = json.Unmarshal(data, &st)
			sawAuto = movedWithoutMe(&mine, st)
			if st.Current == st.You && st.TurnLeft > 0 {
				sawTimer = true
				if st.TurnLimit != 2 {
					t.Fatalf("turnLimit=%d want 2", st.TurnLimit)
				}
			}
		case "error":
			t.Fatalf("server error: %s", data)
		}
	}
	if !sawTimer {
		t.Fatal("clients should be told how many seconds are left on their turn")
	}
}

func TestRoomLimitsAndJoinByCode(t *testing.T) {
	_, url := newServer(t)
	host := dial(t, url)
	host.send(protocol.In{Type: "create_room", Name: "Host"})
	var joined protocol.Joined
	_ = json.Unmarshal(host.waitFor("joined"), &joined)

	for i := 0; i < 5; i++ { // 1 human + 5 bots = 6 seats
		host.send(protocol.In{Type: "add_bot"})
	}
	host.send(protocol.In{Type: "add_bot"}) // 7th must be refused
	var sawFull bool
	for !sawFull {
		tp, data := host.next()
		if tp == "error" && strings.Contains(string(data), "full") {
			sawFull = true
		}
	}

	late := dial(t, url)
	late.send(protocol.In{Type: "join_room", Name: "Late", Code: strings.ToLower(joined.Code)})
	if tp, _ := late.next(); tp != "error" {
		t.Fatalf("joining a full room should fail, got %s", tp)
	}

	bad := dial(t, url)
	bad.send(protocol.In{Type: "join_room", Name: "X", Code: "ZZZZ"})
	if tp, _ := bad.next(); tp != "error" {
		t.Fatal("unknown room should fail")
	}
}

func TestOnlyHostCanStartAndNeedsTwoPlayers(t *testing.T) {
	_, url := newServer(t)
	host := dial(t, url)
	host.send(protocol.In{Type: "create_room", Name: "Host"})
	var joined protocol.Joined
	_ = json.Unmarshal(host.waitFor("joined"), &joined)

	host.send(protocol.In{Type: "start"})
	if tp, _ := host.waitForType("error"); tp != "error" {
		t.Fatal("starting alone must fail")
	}

	guest := dial(t, url)
	guest.send(protocol.In{Type: "join_room", Name: "Guest", Code: joined.Code})
	guest.waitFor("joined")
	guest.send(protocol.In{Type: "start"})
	if tp, _ := guest.waitForType("error"); tp != "error" {
		t.Fatal("non-host start must fail")
	}
}

func (c *testClient) waitForType(typ string) (string, []byte) {
	for {
		tp, data := c.next()
		if tp == typ {
			return tp, data
		}
	}
}

func TestReconnectKeepsSeatAndBotCoversMeanwhile(t *testing.T) {
	fastTimings(t)
	_, url := newServer(t)
	host := dial(t, url)
	host.send(protocol.In{Type: "create_room", Name: "Alice"})
	var joined protocol.Joined
	_ = json.Unmarshal(host.waitFor("joined"), &joined)
	host.send(protocol.In{Type: "add_bot"})
	host.send(protocol.In{Type: "start"})
	host.waitFor("state")

	// drop the connection mid-game; the server must keep playing for the absent player
	host.conn.CloseNow()
	time.Sleep(300 * time.Millisecond)

	back := dial(t, url)
	back.send(protocol.In{Type: "join_room", Code: joined.Code, Token: joined.Token})
	var j2 protocol.Joined
	_ = json.Unmarshal(back.waitFor("joined"), &j2)
	if j2.YouID != joined.YouID {
		t.Fatal("reconnect must restore the same seat")
	}
	var st protocol.State
	_ = json.Unmarshal(back.waitFor("state"), &st)
	// the bot covering for us may already have won the 2-player game
	if len(st.Hand) == 0 && st.Phase != "game_over" {
		t.Fatal("reconnected player should see their hand")
	}
}

func TestStateHidesOtherHands(t *testing.T) {
	fastTimings(t)
	_, url := newServer(t)
	host := dial(t, url)
	host.send(protocol.In{Type: "create_room", Name: "Alice"})
	host.waitFor("joined")
	host.send(protocol.In{Type: "add_bot"})
	host.send(protocol.In{Type: "start"})
	raw := host.waitFor("state")
	if strings.Count(string(raw), `"hand"`) != 1 {
		t.Fatal("state must contain exactly one hand")
	}
	var st protocol.State
	_ = json.Unmarshal(raw, &st)
	for _, p := range st.Players {
		if p.Seat != st.You && p.Cards == 0 {
			t.Fatal("opponents should show a card count")
		}
	}
}

// A client that animates holds the bots and the turn timer until it says it is done.
func TestTableWaitsForAnimations(t *testing.T) {
	_, url := newServer(t)
	host := dial(t, url)
	host.send(protocol.In{Type: "create_room", Name: "Alice", Fx: true})
	host.waitFor("joined")
	host.send(protocol.In{Type: "add_bot"})
	host.send(protocol.In{Type: "start"})

	read := func() protocol.State {
		var st protocol.State
		_ = json.Unmarshal(host.waitFor("state"), &st)
		return st
	}
	st := read()
	silent, acked := false, false
	for i := 0; i < 200 && !(silent && acked) && st.Phase != "game_over"; i++ {
		if st.Current == st.You {
			if st.TurnLeft != st.TurnLimit && st.Phase == "play" {
				t.Fatalf("the clock ran before fx_done: %d of %d", st.TurnLeft, st.TurnLimit)
			}
			host.send(protocol.In{Type: "fx_done", Seq: st.Seq})
			host.autoplay(st)
			st = read()
			continue
		}
		from := time.Now()
		if !silent { // say nothing: the bot moves only after the cap
			st = read()
			if d := time.Since(from); d < 300*time.Millisecond {
				t.Fatalf("bot moved after %v without fx_done", d)
			}
			silent = true
			continue
		}
		host.send(protocol.In{Type: "fx_done", Seq: st.Seq})
		st = read()
		if d := time.Since(from); d > 300*time.Millisecond {
			t.Fatalf("bot took %v after fx_done", d)
		}
		acked = true
	}
	if !silent || !acked {
		t.Skip("the game ended before both cases came up")
	}
}

// An unanswered state still ends: the timer starts after the cap and plays for us.
func TestSilentClientIsStillAutoPlayed(t *testing.T) {
	_, url := newServer(t)
	host := dial(t, url)
	host.send(protocol.In{Type: "create_room", Name: "Mute", Fx: true})
	host.waitFor("joined")
	host.send(protocol.In{Type: "add_bot"})
	host.send(protocol.In{Type: "start"})
	var mine *protocol.State
	for {
		tp, data := host.next()
		if tp == "error" {
			t.Fatalf("server error: %s", data)
		}
		if tp == "state" {
			var st protocol.State
			_ = json.Unmarshal(data, &st)
			if movedWithoutMe(&mine, st) {
				return
			}
		}
	}
}

// Other players' cards are secret until the game is over.
func TestHandsAreRevealedOnlyWhenTheGameIsOver(t *testing.T) {
	rng := rand.New(rand.NewSource(1))
	r := &Room{rng: rng, round: game.NewRound(3, 0, rng), started: true}
	for i := range 3 {
		r.members = append(r.members, &member{id: fmt.Sprint(i), bot: true})
	}
	if st := r.viewFor(0); st.Hands != nil {
		t.Fatalf("hands sent during play: %v", st.Hands)
	}
	r.round.Phase = game.PhaseOver
	st := r.viewFor(0)
	if len(st.Hands) != 3 {
		t.Fatalf("want 3 hands, got %d", len(st.Hands))
	}
	for i, h := range st.Hands {
		if len(h) != len(r.round.Hands[i]) {
			t.Fatalf("seat %d: %d cards, want %d", i, len(h), len(r.round.Hands[i]))
		}
	}
}

// A bot's catch must land even though other moves were made after it was decided.
func TestBotCatchIsNotCancelledByLaterMoves(t *testing.T) {
	for seed := int64(1); seed <= 10; seed++ {
		r := newRoom("TEST", nil, rand.New(rand.NewSource(seed)))
		// a connected player to hold the turn, so that nothing else moves
		person := &Client{send: make(chan []byte, 64), cancel: func() {}}
		r.members = []*member{{name: "a", bot: true}, {name: "b", bot: true}, {name: "c", client: person}}
		r.round = game.NewRound(3, 0, r.rng)
		r.started, r.botCatch = true, map[int]int{}
		rd := r.round
		rd.Phase, rd.Current, rd.Pending, rd.Color = game.PhasePlay, 0, 0, game.Red
		rd.Hands[0] = []game.Card{{Color: game.Red, Kind: game.Number, Num: 1}, {Color: game.Red, Kind: game.Number, Num: 2}}
		if err := rd.PlayCard(0, 0, game.NoColor, false); err != nil {
			t.Fatal(err)
		}
		rd.Current = 2
		go r.run()
		r.do(func() {
			r.scheduleCatches()
			r.version += 3 // other moves happen before the bot reacts
		})
		time.Sleep(50 * time.Millisecond)
		caught := make(chan bool)
		r.do(func() {
			caught <- !rd.Exposed(0) && len(rd.Hands[0]) == 3
			r.closed = true
		})
		ok := <-caught
		close(r.quit)
		if ok {
			return
		}
	}
	t.Fatal("no bot ever caught the player")
}

// A token on create_room used to make a room that nobody was in and nothing closed.
func TestCreateRoomWithATokenLeavesNoEmptyRoom(t *testing.T) {
	mgr := NewManager()
	c := &Client{send: make(chan []byte, 16), cancel: func() {}, ip: "a"}
	mgr.dispatch(c, protocol.In{Type: "create_room", Name: "x", Token: "stale"})
	mgr.mu.Lock()
	open := len(mgr.rooms)
	mgr.mu.Unlock()
	room := c.room.Load()
	if open != 1 || room == nil {
		t.Fatalf("open=%d joined=%v: want the caller in their new room", open, room != nil)
	}
	room.do(func() { room.close() })
}
