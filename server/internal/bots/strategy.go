// Package bots decides what a computer player does. It only reads the round
// and returns a move; the room applies it through the normal engine calls,
// so bots can never do anything a human could not.
package bots

import (
	"math/rand"

	"ekkaz-server/internal/game"
)

type ActionKind int

const (
	ActPlay ActionKind = iota
	ActDraw
	ActPass
	ActChooseColor
)

type Move struct {
	Kind  ActionKind
	Idx   int        // hand index for ActPlay
	Color game.Color // chosen color for wilds / ActChooseColor
	Ekkaz bool       // call Ekkaa together with the play
}

// Decide returns the bot's move. It must only be called when it is player p's turn to act.
func Decide(r *game.Round, p int, rng *rand.Rand) Move {
	hand := r.Hands[p]
	switch r.Phase {
	case game.PhaseStartColor:
		return Move{Kind: ActChooseColor, Color: bestColor(hand, rng)}

	case game.PhaseDrawn:
		idx := r.PlayableIdx(p)
		if len(idx) == 1 {
			return playMove(r, p, idx[0], rng)
		}
		return Move{Kind: ActPass}

	default: // PhasePlay
		idx := r.PlayableIdx(p)
		// throwing a special card as the last one costs two, drawing costs one
		if len(idx) == 0 || (len(hand) == 1 && hand[0].Kind != game.Number) {
			return Move{Kind: ActDraw}
		}
		return playMove(r, p, pick(r, p, idx), rng)
	}
}

// Forgets reports whether a bot going down to one card forgets to call Ekkaa, so
// that there is sometimes a bot to catch.
func Forgets(rng *rand.Rand) bool { return rng.Intn(4) == 0 }

// ShouldCatch reports whether a bot notices that someone forgot to call Ekkaa.
// Bots are a little slow so humans have a fair chance to catch first.
func ShouldCatch(rng *rand.Rand) bool { return rng.Intn(3) != 0 }

func playMove(r *game.Round, p, idx int, rng *rand.Rand) Move {
	c := r.Hands[p][idx]
	m := Move{Kind: ActPlay, Idx: idx, Ekkaz: len(r.Hands[p]) == 2}
	if c.Kind == game.Wild || c.Kind == game.Wild4 {
		rest := make([]game.Card, 0, len(r.Hands[p])-1)
		rest = append(rest, r.Hands[p][:idx]...)
		rest = append(rest, r.Hands[p][idx+1:]...)
		m.Color = bestColor(rest, rng)
	}
	return m
}

// pick chooses among playable cards. Preference order:
//  1. action cards when the next player is close to winning,
//  2. high-value colored cards (get rid of points early),
//  3. wilds last, since they are the most flexible to keep.
func pick(r *game.Round, p int, idx []int) int {
	hand := r.Hands[p]
	next := r.NextSeat(p)
	nextLow := len(r.Hands[next]) <= 2

	numbers := 0
	for _, c := range hand {
		if c.Kind == game.Number {
			numbers++
		}
	}

	best, bestScore := idx[0], -1
	for _, i := range idx {
		c := hand[i]
		score := c.Points() // 0..20 for colored, 50 for wilds
		switch c.Kind {
		case game.Wild, game.Wild4:
			score = 1 // keep wilds for emergencies
			if len(idx) == 1 {
				score = 100
			}
		case game.Skip, game.Draw2, game.Reverse:
			if nextLow {
				score += 100
			}
		case game.Number:
			// only a number card can go out, so hold on to the last one
			if numbers == 1 && len(idx) > 1 {
				score = 0
			}
		}
		if score > bestScore {
			best, bestScore = i, score
		}
	}
	return best
}

// bestColor picks the color the hand holds most of (random if there are none).
func bestColor(hand []game.Card, rng *rand.Rand) game.Color {
	var counts [4]int
	for _, c := range hand {
		if c.Color.Valid() {
			counts[c.Color]++
		}
	}
	best, n := -1, 0
	for col, k := range counts {
		if k > n {
			best, n = col, k
		}
	}
	if best == -1 {
		return game.Color(rng.Intn(4))
	}
	return game.Color(best)
}
