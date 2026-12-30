package game

import (
	"math/rand"
	"testing"
)

func num(c Color, n int) Card  { return Card{Color: c, Kind: Number, Num: n} }
func act(c Color, k Kind) Card { return Card{Color: c, Kind: k} }

var (
	wild  = Card{Color: NoColor, Kind: Wild}
	wild4 = Card{Color: NoColor, Kind: Wild4}
)

// setup builds a round in a known state: hands, top card, and whose turn it is (clockwise).
func setup(top Card, current int, hands ...[]Card) *Round {
	r := &Round{
		N: len(hands), Hands: hands, Dir: 1, Phase: PhasePlay, out: make([]bool, len(hands)),
		Current: current, Discard: []Card{top}, Color: top.Color,
		rng: rand.New(rand.NewSource(1)),
	}
	if top.Color == NoColor {
		r.Color = Red
	}
	// a plentiful, known draw pile
	for i := 0; i < 40; i++ {
		r.DrawPile = append(r.DrawPile, num(Blue, 1))
	}
	return r
}

// catchLatest has catcher catch whoever the table would offer them.
func catchLatest(r *Round, catcher int) (int, error) {
	v := r.CatchTarget(catcher)
	if err := r.CatchEno(catcher, v); err != nil {
		return -1, err
	}
	return v, nil
}

func TestDeck(t *testing.T) {
	d := NewDeck()
	if len(d) != 108 {
		t.Fatalf("deck has %d cards, want 108", len(d))
	}
	counts := map[Kind]int{}
	for _, c := range d {
		counts[c.Kind]++
	}
	want := map[Kind]int{Number: 76, Skip: 8, Reverse: 8, Draw2: 8, Wild: 4, Wild4: 4}
	for k, n := range want {
		if counts[k] != n {
			t.Errorf("%s: got %d want %d", k, counts[k], n)
		}
	}
}

func TestNewRoundDeals(t *testing.T) {
	for n := 2; n <= 6; n++ {
		for seed := int64(0); seed < 200; seed++ {
			r := NewRound(n, 0, rand.New(rand.NewSource(seed)))
			total := len(r.DrawPile) + len(r.Discard)
			for p := 0; p < n; p++ {
				if len(r.Hands[p]) != HandSize && r.Phase != PhaseOver {
					// Draw2 start gives the first player 2 extra
					if len(r.Hands[p]) != HandSize+2 {
						t.Fatalf("n=%d seed=%d player %d has %d cards", n, seed, p, len(r.Hands[p]))
					}
				}
				total += len(r.Hands[p])
			}
			if total != 108 {
				t.Fatalf("cards not conserved: %d", total)
			}
			if r.Discard[0].Kind == Wild4 {
				t.Fatal("wild4 must not start the discard pile")
			}
		}
	}
}

func TestMatchingRules(t *testing.T) {
	r := setup(num(Red, 5), 0, []Card{num(Blue, 5), num(Blue, 7), num(Red, 1), act(Red, Skip), wild}, []Card{num(Green, 1)})
	got := r.PlayableIdx(0)
	want := []int{0, 2, 3, 4} // same number, same color, same color, wild
	if len(got) != len(want) {
		t.Fatalf("playable %v want %v", got, want)
	}
	for i := range want {
		if got[i] != want[i] {
			t.Fatalf("playable %v want %v", got, want)
		}
	}
	if err := r.PlayCard(0, 1, NoColor, false); err != ErrCantPlay {
		t.Fatalf("blue 7 on red 5 should fail, got %v", err)
	}
}

func TestSymbolMatching(t *testing.T) {
	r := setup(act(Red, Skip), 0, []Card{act(Blue, Skip), num(Blue, 3)}, []Card{num(Green, 1)}, []Card{num(Green, 1)})
	if err := r.PlayCard(0, 0, NoColor, false); err != nil {
		t.Fatal("skip on skip should be legal:", err)
	}
}

func TestNotYourTurn(t *testing.T) {
	r := setup(num(Red, 5), 0, []Card{num(Red, 1), num(Red, 2)}, []Card{num(Red, 3), num(Red, 4)})
	if err := r.PlayCard(1, 0, NoColor, false); err != ErrNotYourTurn {
		t.Fatalf("got %v", err)
	}
}

func TestSkip(t *testing.T) {
	r := setup(num(Red, 5), 0, []Card{act(Red, Skip), num(Red, 1)}, []Card{num(Green, 1)}, []Card{num(Green, 1)})
	_ = r.PlayCard(0, 0, NoColor, false)
	if r.Current != 2 {
		t.Fatalf("current=%d want 2", r.Current)
	}
}

func TestReverseThreePlayers(t *testing.T) {
	r := setup(num(Red, 5), 0, []Card{act(Red, Reverse), num(Red, 1)}, []Card{num(Green, 1)}, []Card{num(Green, 1)})
	_ = r.PlayCard(0, 0, NoColor, false)
	if r.Dir != -1 || r.Current != 2 {
		t.Fatalf("dir=%d current=%d want -1, 2", r.Dir, r.Current)
	}
}

func TestReverseTwoPlayersActsLikeSkip(t *testing.T) {
	r := setup(num(Red, 5), 0, []Card{act(Red, Reverse), num(Red, 1)}, []Card{num(Green, 1)})
	_ = r.PlayCard(0, 0, NoColor, false)
	if r.Current != 0 {
		t.Fatalf("current=%d want 0 (same player again)", r.Current)
	}
}

func TestDraw2(t *testing.T) {
	r := setup(num(Red, 5), 0, []Card{act(Red, Draw2), num(Red, 1)}, []Card{num(Green, 1)}, []Card{num(Green, 1)})
	_ = r.PlayCard(0, 0, NoColor, false)
	if r.Pending != 2 || r.Current != 1 {
		t.Fatalf("pending=%d current=%d want 2, 1", r.Pending, r.Current)
	}
	_ = r.Draw(1) // cannot stack: takes both cards and loses the turn
	if len(r.Hands[1]) != 3 || r.Current != 2 || r.Pending != 0 {
		t.Fatalf("victim hand=%d current=%d pending=%d want 3, 2, 0", len(r.Hands[1]), r.Current, r.Pending)
	}
}

func TestDraw2StacksOnDraw2(t *testing.T) {
	r := setup(num(Red, 5), 0, []Card{act(Red, Draw2), num(Red, 1)}, []Card{act(Green, Draw2), num(Green, 4)}, []Card{num(Green, 1)})
	_ = r.PlayCard(0, 0, NoColor, false)
	// only the +2 may be played now, not the green 4
	if idx := r.PlayableIdx(1); len(idx) != 1 || r.Hands[1][idx[0]].Kind != Draw2 {
		t.Fatalf("only +2 should be playable, got %v", idx)
	}
	if err := r.PlayCard(1, 1, NoColor, false); err != ErrCantPlay {
		t.Fatalf("number card on a pending +2: got %v", err)
	}
	if err := r.PlayCard(1, 0, NoColor, false); err != nil {
		t.Fatal(err)
	}
	if r.Pending != 4 || r.Current != 2 {
		t.Fatalf("pending=%d current=%d want 4, 2", r.Pending, r.Current)
	}
	_ = r.Draw(2)
	if len(r.Hands[2]) != 5 || r.Current != 0 || r.Pending != 0 {
		t.Fatalf("hand=%d current=%d pending=%d want 5, 0, 0", len(r.Hands[2]), r.Current, r.Pending)
	}
}

func TestWild4StacksOnDraw2(t *testing.T) {
	r := setup(num(Red, 5), 0, []Card{act(Red, Draw2), num(Red, 1)}, []Card{wild4, num(Green, 4)}, []Card{act(Green, Draw2), wild4})
	_ = r.PlayCard(0, 0, NoColor, false)
	if err := r.PlayCard(1, 0, Green, false); err != nil {
		t.Fatal("+4 on a pending +2 should be legal:", err)
	}
	if r.Pending != 6 || r.Current != 2 || r.Color != Green {
		t.Fatalf("pending=%d current=%d color=%s", r.Pending, r.Current, r.Color)
	}
	// once a +4 is on top, a +2 no longer answers it
	if idx := r.PlayableIdx(2); len(idx) != 1 || r.Hands[2][idx[0]].Kind != Wild4 {
		t.Fatalf("only +4 should be playable, got %v", idx)
	}
}

func TestOnlyWild4StacksOnWild4(t *testing.T) {
	r := setup(num(Red, 5), 0, []Card{wild4, num(Green, 3)}, []Card{wild4, act(Green, Draw2), wild}, []Card{num(Green, 2)})
	_ = r.PlayCard(0, 0, Blue, false)
	if r.Pending != 4 || r.Current != 1 || r.Color != Blue {
		t.Fatalf("pending=%d current=%d color=%s", r.Pending, r.Current, r.Color)
	}
	if err := r.PlayCard(1, 1, NoColor, false); err != ErrCantPlay {
		t.Fatalf("+2 on +4 must be refused, got %v", err)
	}
	if err := r.PlayCard(1, 2, Red, false); err != ErrCantPlay {
		t.Fatalf("plain wild on +4 must be refused, got %v", err)
	}
	if err := r.PlayCard(1, 0, Green, false); err != nil {
		t.Fatal(err)
	}
	if r.Pending != 8 || r.Current != 2 {
		t.Fatalf("pending=%d current=%d want 8, 2", r.Pending, r.Current)
	}
}

func TestWild4PlayableAnytime(t *testing.T) {
	r := setup(num(Red, 5), 0, []Card{wild4, num(Red, 1)}, []Card{num(Green, 1)})
	found := false
	for _, i := range r.PlayableIdx(0) {
		found = found || r.Hands[0][i].Kind == Wild4
	}
	if !found {
		t.Fatal("wild4 should be playable even while holding the current color")
	}
}

func TestWildNeedsColor(t *testing.T) {
	r := setup(num(Red, 5), 0, []Card{wild, num(Red, 1)}, []Card{num(Green, 1)})
	if err := r.PlayCard(0, 0, NoColor, false); err != ErrNeedColor {
		t.Fatalf("got %v", err)
	}
	if err := r.PlayCard(0, 0, Green, false); err != nil {
		t.Fatal(err)
	}
	if r.Color != Green || r.Current != 1 {
		t.Fatalf("color=%s current=%d", r.Color, r.Current)
	}
}

func TestDrawUnplayableEndsTurn(t *testing.T) {
	r := setup(num(Red, 5), 0, []Card{num(Green, 1)}, []Card{num(Green, 2)})
	// draw pile is blue 1: not playable on red 5
	if err := r.Draw(0); err != nil {
		t.Fatal(err)
	}
	if r.Current != 1 || r.Phase != PhasePlay || len(r.Hands[0]) != 2 {
		t.Fatalf("current=%d phase=%d hand=%d", r.Current, r.Phase, len(r.Hands[0]))
	}
}

func TestDrawPlayableCanBePlayedOrPassed(t *testing.T) {
	r := setup(num(Red, 5), 0, []Card{num(Green, 1), num(Green, 2)}, []Card{num(Green, 2)})
	r.DrawPile[len(r.DrawPile)-1] = num(Red, 9)
	_ = r.Draw(0)
	if r.Phase != PhaseDrawn {
		t.Fatal("should be in drawn phase")
	}
	if err := r.PlayCard(0, 0, NoColor, false); err != ErrBadCard {
		t.Fatalf("only the drawn card may be played, got %v", err)
	}
	if err := r.Pass(0); err != nil {
		t.Fatal(err)
	}
	if r.Current != 1 {
		t.Fatal("pass should advance turn")
	}
}

func TestEnoCatch(t *testing.T) {
	r := setup(num(Red, 5), 0, []Card{num(Red, 1), num(Red, 2)}, []Card{num(Green, 1), num(Green, 2)}, []Card{num(Green, 1)})
	_ = r.PlayCard(0, 0, NoColor, false) // down to 1 card, no ENO called
	if !r.Exposed(0) {
		t.Fatal("player 0 should be catchable")
	}
	if _, err := catchLatest(r, 0); err == nil {
		t.Fatal("cannot catch yourself")
	}
	who, err := catchLatest(r, 2)
	if err != nil || who != 0 || len(r.Hands[0]) != 3 {
		t.Fatalf("who=%d err=%v hand=%d", who, err, len(r.Hands[0]))
	}
}

func TestEnoCalledIsSafe(t *testing.T) {
	r := setup(num(Red, 5), 0, []Card{num(Red, 1), num(Red, 2)}, []Card{num(Green, 1), num(Green, 2)})
	_ = r.PlayCard(0, 0, NoColor, true)
	if r.Exposed(0) {
		t.Fatal("called ENO: nobody to catch")
	}
}

func TestEnoLateCallSaves(t *testing.T) {
	r := setup(num(Red, 5), 0, []Card{num(Red, 1), num(Red, 2)}, []Card{num(Green, 1), num(Green, 2)})
	_ = r.PlayCard(0, 0, NoColor, false)
	r.CallEno(0)
	if _, err := catchLatest(r, 1); err == nil {
		t.Fatal("late call should protect the player")
	}
}

func TestEnoCatchSurvivesLaterTurns(t *testing.T) {
	r := setup(num(Red, 5), 0, []Card{num(Red, 2), num(Red, 1)}, []Card{num(Green, 1), num(Green, 2)}, []Card{num(Green, 1), num(Green, 3)})
	_ = r.PlayCard(0, 0, NoColor, false)
	_ = r.Draw(1)
	_ = r.Draw(2)
	if who, err := catchLatest(r, 2); err != nil || who != 0 || len(r.Hands[0]) != 3 {
		t.Fatalf("who=%d err=%v hand=%d", who, err, len(r.Hands[0]))
	}
	if _, err := catchLatest(r, 1); err == nil {
		t.Fatal("cannot be caught twice")
	}
}

func TestEnoLateCallAfterLaterTurns(t *testing.T) {
	r := setup(num(Red, 5), 0, []Card{num(Red, 2), num(Red, 1)}, []Card{num(Green, 1), num(Green, 2)})
	_ = r.PlayCard(0, 0, NoColor, false)
	_ = r.Draw(1)
	r.CallEno(0)
	if _, err := catchLatest(r, 1); err == nil {
		t.Fatal("late call should protect the player")
	}
}

func TestEnoExposureEndsWhenCardCountChanges(t *testing.T) {
	r := setup(num(Red, 5), 0, []Card{num(Red, 2), num(Green, 2)}, []Card{num(Green, 1), num(Green, 3)})
	_ = r.PlayCard(0, 0, NoColor, false)
	_ = r.Draw(1)
	_ = r.Draw(0) // the exposed player draws: two cards again
	if r.Exposed(0) {
		t.Fatal("no longer holding one card")
	}
}

func TestSeveralExposedPlayers(t *testing.T) {
	r := setup(num(Red, 5), 0, []Card{num(Red, 1), num(Green, 2)}, []Card{num(Red, 3), num(Green, 4)}, []Card{num(Green, 1), num(Green, 3)})
	_ = r.PlayCard(0, 0, NoColor, false)
	_ = r.PlayCard(1, 0, NoColor, false)
	for viewer, want := range []int{0, 1, 1} { // yourself first, else the latest
		if got := r.CatchableFor(viewer); got != want {
			t.Fatalf("viewer %d sees %d want %d", viewer, got, want)
		}
	}
	if who, _ := catchLatest(r, 2); who != 1 {
		t.Fatalf("caught %d want 1", who)
	}
	if who, _ := catchLatest(r, 2); who != 0 {
		t.Fatalf("caught %d want 0", who)
	}
}

func TestTwoPlayersFirstFinisherEndsGame(t *testing.T) {
	r := setup(num(Red, 5), 0, []Card{num(Red, 1)}, []Card{num(Green, 7), act(Green, Skip)})
	_ = r.PlayCard(0, 0, NoColor, false)
	if r.Phase != PhaseOver || len(r.Ranking) != 2 || r.Ranking[0] != 0 || r.Ranking[1] != 1 {
		t.Fatalf("phase=%d ranking=%v", r.Phase, r.Ranking)
	}
}

func TestSecondFinisherEndsGameAndRestAreRankedByCards(t *testing.T) {
	// 4 players. Seat 0 and seat 1 go out; seats 2 (3 cards) and 3 (1 card) are left.
	r := setup(num(Red, 5), 0,
		[]Card{num(Red, 1)},
		[]Card{num(Red, 2)},
		[]Card{num(Green, 7), num(Green, 3), num(Green, 4)},
		[]Card{num(Green, 9)},
	)
	_ = r.PlayCard(0, 0, NoColor, false)
	if r.Phase == PhaseOver {
		t.Fatal("one finisher must not end a 4-player game")
	}
	if !r.Out(0) || r.Current != 1 {
		t.Fatalf("out0=%v current=%d", r.Out(0), r.Current)
	}
	_ = r.PlayCard(1, 0, NoColor, false)
	if r.Phase != PhaseOver {
		t.Fatal("two finishers must end the game")
	}
	want := []int{0, 1, 3, 2} // seat 3 has fewer cards than seat 2
	for i, w := range want {
		if r.Ranking[i] != w {
			t.Fatalf("ranking=%v want %v", r.Ranking, want)
		}
	}
}

func TestFinishedPlayersAreSkipped(t *testing.T) {
	r := setup(num(Red, 5), 0,
		[]Card{num(Red, 1)},
		[]Card{num(Green, 1), num(Green, 2)},
		[]Card{num(Green, 3), num(Green, 4)},
		[]Card{num(Green, 5), num(Green, 6)},
	)
	_ = r.PlayCard(0, 0, NoColor, false) // seat 0 out
	r.Current = 3
	r.Color, r.Discard = Green, []Card{num(Green, 8)}
	_ = r.PlayCard(3, 0, NoColor, false)
	if r.Current != 1 {
		t.Fatalf("after seat 3 the turn must skip finished seat 0, got %d", r.Current)
	}
}

func TestDraw2NeverHitsFinishedPlayer(t *testing.T) {
	r := setup(num(Red, 5), 0,
		[]Card{num(Red, 1)},
		[]Card{num(Green, 1), num(Green, 2)},
		[]Card{act(Green, Draw2), num(Green, 4), num(Green, 5)},
		[]Card{num(Green, 5), num(Green, 6), num(Green, 7)},
	)
	_ = r.PlayCard(0, 0, NoColor, false) // seat 0 out
	r.Current, r.Dir = 2, -1             // seat 2 plays towards seat 1, then seat 0 (finished) must be skipped
	r.Color, r.Discard = Green, []Card{num(Green, 8)}
	_ = r.PlayCard(2, 0, NoColor, false) // draw 2 is owed by seat 1 (seat 0 is out and skipped)
	if r.Current != 1 {
		t.Fatalf("current=%d want 1", r.Current)
	}
	_ = r.Draw(1)
	if len(r.Hands[1]) != 4 || len(r.Hands[0]) != 0 {
		t.Fatalf("hands: seat1=%d seat0=%d", len(r.Hands[1]), len(r.Hands[0]))
	}
	if r.Current != 3 {
		t.Fatalf("current=%d want 3 (seat 0 is out)", r.Current)
	}
}

func TestReverseActsLikeSkipWhenTwoActiveLeft(t *testing.T) {
	r := setup(num(Red, 5), 0,
		[]Card{num(Red, 1)},
		[]Card{act(Green, Reverse), num(Green, 2)},
		[]Card{num(Green, 3), num(Green, 4), num(Green, 5)},
	)
	_ = r.PlayCard(0, 0, NoColor, false) // seat 0 out; 3 players -> game continues (needs 2 winners)
	if r.Phase == PhaseOver {
		t.Fatal("game must continue after one finisher")
	}
	r.Color, r.Discard = Green, []Card{num(Green, 8)}
	_ = r.PlayCard(1, 0, NoColor, false) // two active players left: reverse = skip
	if r.Current != 1 {
		t.Fatalf("current=%d want 1 (same player again)", r.Current)
	}
}

func TestDeckReshuffle(t *testing.T) {
	r := setup(num(Red, 5), 0, []Card{num(Green, 1)}, []Card{num(Green, 2)})
	r.DrawPile = nil
	r.Discard = []Card{num(Red, 1), num(Red, 2), num(Red, 3), num(Red, 5)}
	_ = r.Draw(0)
	if len(r.Discard) != 1 || r.Top() != num(Red, 5) {
		t.Fatalf("top card must stay: %v", r.Discard)
	}
	if len(r.Hands[0]) != 2 {
		t.Fatal("player should have drawn after reshuffle")
	}
}

func TestStartCardEffects(t *testing.T) {
	// try many seeds, verify invariants for every start-card type
	seen := map[Kind]bool{}
	for seed := int64(0); seed < 3000; seed++ {
		r := NewRound(4, 0, rand.New(rand.NewSource(seed)))
		k := r.Discard[0].Kind
		seen[k] = true
		switch k {
		case Skip:
			if r.Current != 2 {
				t.Fatalf("skip start: current=%d", r.Current)
			}
		case Reverse:
			if r.Dir != -1 || r.Current != 0 {
				t.Fatalf("reverse start: dir=%d current=%d", r.Dir, r.Current)
			}
		case Draw2:
			if len(r.Hands[1]) != HandSize+2 || r.Current != 2 {
				t.Fatalf("draw2 start: hand=%d current=%d", len(r.Hands[1]), r.Current)
			}
		case Wild:
			if r.Phase != PhaseStartColor || r.Current != 1 {
				t.Fatalf("wild start: phase=%d current=%d", r.Phase, r.Current)
			}
			if err := r.ChooseColor(1, Yellow); err != nil || r.Color != Yellow || r.Phase != PhasePlay {
				t.Fatalf("choose color failed: %v", err)
			}
		}
	}
	for _, k := range []Kind{Number, Skip, Reverse, Draw2, Wild} {
		if !seen[k] {
			t.Errorf("start kind %s never seen", k)
		}
	}
}

// randomPlayout drives a full game with random legal moves and checks it always ends sensibly.
func randomPlayout(t *testing.T, n int, seed int64) {
	rng := rand.New(rand.NewSource(seed))
	r := NewRound(n, rng.Intn(n), rng)
	for steps := 0; steps < 200000; steps++ {
		total := len(r.DrawPile) + len(r.Discard)
		for _, h := range r.Hands {
			total += len(h)
		}
		if total != 108 {
			t.Fatalf("seed %d: cards not conserved (%d)", seed, total)
		}
		if r.Phase == PhaseOver {
			want := WinnerSlots
			if n-1 < want {
				want = n - 1
			}
			if len(r.Finished) != want || len(r.Ranking) != n {
				t.Fatalf("seed %d n=%d: finished=%v ranking=%v", seed, n, r.Finished, r.Ranking)
			}
			seen := map[int]bool{}
			for _, p := range r.Ranking {
				if seen[p] {
					t.Fatalf("seed %d: duplicate in ranking %v", seed, r.Ranking)
				}
				seen[p] = true
			}
			return
		}
		p := r.Current
		if r.Out(p) {
			t.Fatalf("seed %d n=%d: turn given to finished player %d", seed, n, p)
		}
		var err error
		switch r.Phase {
		case PhaseStartColor:
			err = r.ChooseColor(p, Color(rng.Intn(4)))
		case PhaseDrawn:
			if rng.Intn(2) == 0 {
				err = r.PlayCard(p, r.drawnIdx, Color(rng.Intn(4)), true)
			} else {
				err = r.Pass(p)
			}
		default:
			if idx := r.PlayableIdx(p); len(idx) > 0 {
				err = r.PlayCard(p, idx[rng.Intn(len(idx))], Color(rng.Intn(4)), rng.Intn(5) != 0)
			} else {
				err = r.Draw(p)
			}
			if rng.Intn(4) == 0 {
				_, _ = catchLatest(r, (p+1)%n)
			}
		}
		if err != nil {
			t.Fatalf("seed %d n=%d: unexpected error %v (phase %d)", seed, n, err, r.Phase)
		}
	}
	t.Fatalf("seed %d n=%d: game did not finish", seed, n)
}

func TestRandomPlayoutsAlwaysFinish(t *testing.T) {
	for n := 2; n <= 6; n++ {
		for seed := int64(0); seed < 300; seed++ {
			randomPlayout(t, n, seed)
		}
	}
}

func TestThrowingSpecialAsLastCardCostsTwo(t *testing.T) {
	for _, last := range []Card{act(Red, Draw2), act(Red, Skip), act(Red, Reverse), wild, wild4} {
		r := setup(num(Red, 5), 0, []Card{last}, []Card{num(Green, 1)}, []Card{num(Green, 2)})
		if err := r.PlayCard(0, 0, Blue, false); err != nil {
			t.Fatal(last.Kind, err)
		}
		if len(r.Hands[0]) != 3 || r.Hands[0][0] != last || len(r.Discard) != 1 {
			t.Fatalf("%v: hand=%v discards=%d", last.Kind, r.Hands[0], len(r.Discard))
		}
		if r.Current != 1 || r.Color != Red || r.Pending != 0 || len(r.Finished) != 0 {
			t.Fatalf("%v: current=%d color=%s pending=%d finished=%v", last.Kind, r.Current, r.Color, r.Pending, r.Finished)
		}
	}
}

func TestDrawingWithSpecialLastCardHasNoPenalty(t *testing.T) {
	r := setup(num(Red, 5), 0, []Card{act(Green, Skip)}, []Card{num(Green, 1)})
	if err := r.Draw(0); err != nil {
		t.Fatal(err)
	}
	if len(r.Hands[0]) != 2 {
		t.Fatalf("hand=%d want 2", len(r.Hands[0]))
	}
}

func TestThrowingSpecialAsLastCardOnPendingDraw(t *testing.T) {
	r := setup(num(Red, 5), 0, []Card{act(Red, Draw2), num(Red, 1)}, []Card{wild4}, []Card{num(Green, 2)})
	_ = r.PlayCard(0, 0, NoColor, false)
	if err := r.PlayCard(1, 0, Blue, false); err != nil {
		t.Fatal(err)
	}
	// the two owed, plus two for the throw
	if len(r.Hands[1]) != 5 || r.Pending != 0 || r.Current != 2 {
		t.Fatalf("hand=%d pending=%d current=%d want 5, 0, 2", len(r.Hands[1]), r.Pending, r.Current)
	}
}
