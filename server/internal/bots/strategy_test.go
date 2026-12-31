package bots

import (
	"math/rand"
	"testing"

	"ekkaz-server/internal/game"
)

// Every bot-only game, for every table size, must finish with the right winners
// and never produce an illegal move.
func TestBotOnlyGamesAlwaysFinish(t *testing.T) {
	games := 0
	for n := 2; n <= 6; n++ {
		for seed := int64(0); seed < 200; seed++ {
			rng := rand.New(rand.NewSource(seed*10 + int64(n)))
			r := game.NewRound(n, rng.Intn(n), rng)
			for steps := 0; steps < 100000 && r.Phase != game.PhaseOver; steps++ {
				p := r.Current
				if err := Apply(r, p, Decide(r, p, rng)); err != nil {
					t.Fatalf("n=%d seed=%d: bot %d made illegal move: %v", n, seed, p, err)
				}
				if v := r.CatchTarget(-1); v != -1 && ShouldCatch(rng) {
					_ = r.CatchEkkaz(r.NextSeat(v), v)
				}
			}
			if r.Phase != game.PhaseOver {
				t.Fatalf("n=%d seed=%d: game never finished", n, seed)
			}
			want := game.WinnerSlots
			if n-1 < want {
				want = n - 1
			}
			if len(r.Finished) != want || len(r.Ranking) != n {
				t.Fatalf("n=%d seed=%d: finished=%v ranking=%v", n, seed, r.Finished, r.Ranking)
			}
			games++
		}
	}
	t.Logf("simulated %d complete games", games)
}

// With a +2 or +4 pending, a bot may only stack the same card or a +4, or draw.
func TestBotsOnlyStackAllowedCards(t *testing.T) {
	rng := rand.New(rand.NewSource(1))
	checked := 0
	for seed := int64(0); seed < 3000; seed++ {
		r := game.NewRound(4, 0, rand.New(rand.NewSource(seed)))
		for steps := 0; steps < 400 && r.Phase != game.PhaseOver; steps++ {
			p := r.Current
			if r.Pending > 0 {
				mv := Decide(r, p, rng)
				if mv.Kind == ActPlay {
					if k := r.Hands[p][mv.Idx].Kind; k != r.PendingKind && k != game.Wild4 {
						t.Fatalf("seed %d: bot answered pending %v with %v", seed, r.PendingKind, k)
					}
				}
				checked++
			}
			if err := Apply(r, p, Decide(r, p, rng)); err != nil {
				t.Fatal(err)
			}
		}
	}
	if checked == 0 {
		t.Fatal("never saw a pending draw")
	}
}

func TestBotDrawsRatherThanThrowSpecialLastCard(t *testing.T) {
	rng := rand.New(rand.NewSource(1))
	r := game.NewRound(4, 0, rand.New(rand.NewSource(1)))
	r.Phase, r.Pending = game.PhasePlay, 0
	r.Hands[r.Current] = []game.Card{{Color: game.NoColor, Kind: game.Wild}}
	if mv := Decide(r, r.Current, rng); mv.Kind != ActDraw {
		t.Fatalf("got move %v, want draw", mv.Kind)
	}
}
