package game

import (
	"errors"
	"math/rand"
	"slices"
	"sort"
)

type Phase int

const (
	PhaseStartColor Phase = iota // first card was a Wild: first player must pick a color
	PhasePlay                    // current player plays a card or draws
	PhaseDrawn                   // current player drew a playable card: play it or pass
	PhaseOver                    // enough players have emptied their hands
)

const HandSize = 7

// WinnerSlots is how many players can win. The game ends as soon as that many
// players have played all their cards (or only one player is left in the game).
const WinnerSlots = 2

var (
	ErrWrongPhase     = errors.New("action not allowed right now")
	ErrNotYourTurn    = errors.New("not your turn")
	ErrBadCard        = errors.New("no such card")
	ErrCantPlay       = errors.New("card cannot be played on the current card")
	ErrNeedColor      = errors.New("choose a color for the wild card")
	ErrNothingToCatch = errors.New("nobody to catch")
)

// Round is one game of ENO, from the deal until WinnerSlots players are out of cards.
type Round struct {
	N        int
	Hands    [][]Card
	DrawPile []Card
	Discard  []Card // last element is the top card
	Current  int
	Dir      int   // +1 clockwise, -1 counter-clockwise
	Color    Color // the color currently in force (differs from top card after a Wild)
	Phase    Phase

	// Finished lists seats in the order they played their last card.
	Finished []int
	// Ranking is the final order of all seats, set when Phase == PhaseOver:
	// the finishers first, then everyone else by fewest cards left.
	Ranking []int

	// Pending is the number of cards the current player must draw unless they stack:
	// a Draw Two can be answered with a Draw Two or a Wild +4, a Wild +4 only with
	// another Wild +4. PendingKind is the last one played. Pending == 0 means nothing
	// is stacked.
	Pending     int
	PendingKind Kind

	// exposed lists the players holding one card who have not called ENO, oldest
	// first. See Exposed.
	exposed []int

	out      []bool // seats that have emptied their hand and take no more turns
	drawnIdx int    // index in the current player's hand of the card just drawn (PhaseDrawn)
	rng      *rand.Rand
}

// NewRound deals a fresh game. The dealer is the seat that "dealt"; play starts to their left.
func NewRound(n, dealer int, rng *rand.Rand) *Round {
	r := &Round{N: n, Dir: 1, rng: rng, Hands: make([][]Card, n), out: make([]bool, n)}
	r.DrawPile = NewDeck()
	shuffle(r.DrawPile, rng)

	for i := 0; i < HandSize; i++ {
		for p := 0; p < n; p++ {
			r.Hands[p] = append(r.Hands[p], r.pop())
		}
	}

	// A Wild +4 may not start the discard pile: put it back and flip again.
	for {
		top := r.pop()
		if top.Kind == Wild4 {
			r.DrawPile = append(r.DrawPile, top)
			shuffle(r.DrawPile, rng)
			continue
		}
		r.Discard = []Card{top}
		break
	}

	top := r.Top()
	r.Color = top.Color
	r.Phase = PhasePlay
	switch top.Kind {
	case Skip:
		r.Current = r.next(dealer, 2)
	case Reverse:
		r.Dir = -1
		r.Current = dealer
	case Draw2:
		first := r.next(dealer, 1)
		r.draw(first, 2)
		r.Current = r.next(dealer, 2)
	case Wild:
		r.Phase = PhaseStartColor
		r.Current = r.next(dealer, 1)
	default:
		r.Current = r.next(dealer, 1)
	}
	return r
}

func (r *Round) Top() Card { return r.Discard[len(r.Discard)-1] }

// winnersNeeded is how many finishers end the game: two, or fewer at small tables
// (with 2 players the game ends when the first one finishes).
func (r *Round) winnersNeeded() int {
	if r.N-1 < WinnerSlots {
		return r.N - 1
	}
	return WinnerSlots
}

func (r *Round) activeCount() int { return r.N - len(r.Finished) }

// Out reports whether seat p has already played all their cards.
func (r *Round) Out(p int) bool { return r.out[p] }

// NextSeat is the player who acts after p in the current direction, skipping finished players.
func (r *Round) NextSeat(p int) int { return r.next(p, 1) }

// next moves `steps` active seats from `from` in the current direction. Seats that
// have finished are skipped and do not count as a step.
func (r *Round) next(from, steps int) int {
	s := from
	for i := 0; i < steps; i++ {
		for {
			s = ((s+r.Dir)%r.N + r.N) % r.N
			if !r.out[s] {
				break
			}
		}
	}
	return s
}

func (r *Round) pop() Card {
	c := r.DrawPile[len(r.DrawPile)-1]
	r.DrawPile = r.DrawPile[:len(r.DrawPile)-1]
	return c
}

// draw gives player p up to k cards, reshuffling the discard pile if the deck runs out.
func (r *Round) draw(p, k int) {
	for i := 0; i < k; i++ {
		if len(r.DrawPile) == 0 {
			if len(r.Discard) <= 1 {
				return // nothing left anywhere
			}
			top := r.Top()
			r.DrawPile = append(r.DrawPile, r.Discard[:len(r.Discard)-1]...)
			r.Discard = []Card{top}
			shuffle(r.DrawPile, r.rng)
		}
		r.Hands[p] = append(r.Hands[p], r.pop())
		r.unexpose(p)
	}
}

// playable reports whether c may be played on the current top card / color.
func (r *Round) playable(c Card) bool {
	if r.Pending > 0 {
		// stacking: +2 on +2, +4 on +2 or +4, nothing else
		return c.Kind == Wild4 || c.Kind == r.PendingKind
	}
	if c.Kind == Wild || c.Kind == Wild4 {
		return true // a Wild +4 can be played at any time (there is no challenge)
	}
	if c.Color == r.Color {
		return true
	}
	top := r.Top()
	if c.Kind == Number {
		return top.Kind == Number && top.Num == c.Num
	}
	return top.Kind == c.Kind
}

// CanPlay reports whether c is accepted on the current top card.
func (r *Round) CanPlay(c Card) bool { return r.playable(c) }

// PlayableIdx lists the indices of cards player p could play right now (for bots and UI hints).
func (r *Round) PlayableIdx(p int) []int {
	var out []int
	switch r.Phase {
	case PhasePlay:
		for i, c := range r.Hands[p] {
			if r.playable(c) {
				out = append(out, i)
			}
		}
	case PhaseDrawn:
		out = []int{r.drawnIdx}
	}
	return out
}

func (r *Round) advance(steps int) { r.Current = r.next(r.Current, steps) }

func (r *Round) checkTurn(p int) error {
	if r.Phase == PhaseOver {
		return ErrWrongPhase
	}
	if p != r.Current {
		return ErrNotYourTurn
	}
	return nil
}

// ChooseColor is used by the first player when the round opened with a Wild.
func (r *Round) ChooseColor(p int, c Color) error {
	if r.Phase != PhaseStartColor {
		return ErrWrongPhase
	}
	if p != r.Current {
		return ErrNotYourTurn
	}
	if !c.Valid() {
		return ErrNeedColor
	}
	r.Color = c
	r.Phase = PhasePlay
	return nil
}

// PlayCard plays the card at hand index idx. For wilds, color is the chosen color.
// eno means the player called ENO along with this play.
func (r *Round) PlayCard(p, idx int, color Color, eno bool) error {
	if r.Phase != PhasePlay && r.Phase != PhaseDrawn {
		return ErrWrongPhase
	}
	if err := r.checkTurn(p); err != nil {
		return err
	}
	if idx < 0 || idx >= len(r.Hands[p]) {
		return ErrBadCard
	}
	if r.Phase == PhaseDrawn && idx != r.drawnIdx {
		return ErrBadCard // after drawing you may only play the card you drew
	}
	c := r.Hands[p][idx]
	if !r.playable(c) {
		return ErrCantPlay
	}
	if len(r.Hands[p]) == 1 && c.Kind != Number {
		// Only a number card can be the last one. Throwing anything else leaves it
		// in hand and costs two cards, on top of any stacked penalty.
		r.draw(p, r.Pending+2)
		r.Pending = 0
		r.Phase = PhasePlay
		r.advance(1)
		return nil
	}
	isWild := c.Kind == Wild || c.Kind == Wild4
	if isWild && !color.Valid() {
		return ErrNeedColor
	}

	activeBefore := r.activeCount()

	// --- the play is accepted from here on ---
	r.unexpose(p)
	r.Hands[p] = append(r.Hands[p][:idx], r.Hands[p][idx+1:]...)
	r.Discard = append(r.Discard, c)
	if isWild {
		r.Color = color
	} else {
		r.Color = c.Color
	}
	r.Phase = PhasePlay

	out := len(r.Hands[p]) == 0
	if out {
		// From now on this player takes no turns and is never a victim.
		r.out[p] = true
		r.Finished = append(r.Finished, p)
	} else if len(r.Hands[p]) == 1 && !eno {
		r.exposed = append(r.exposed, p)
	}

	switch c.Kind {
	case Reverse:
		r.Dir = -r.Dir
		if activeBefore == 2 {
			r.advance(2) // with two players left Reverse acts like Skip
		} else {
			r.advance(1)
		}
	case Skip:
		r.advance(2)
	case Draw2:
		r.Pending += 2 // the next player stacks another +2 or draws everything
		r.PendingKind = Draw2
		r.advance(1)
	case Wild4:
		r.Pending += 4
		r.PendingKind = Wild4
		r.advance(1)
	default: // Number, Wild
		r.advance(1)
	}

	if out && len(r.Finished) >= r.winnersNeeded() {
		r.finish()
	}
	return nil
}

// Draw takes one card from the deck. If it can be played the player may play it or pass.
// With a stacked +2/+4 pending, drawing takes all of it and ends the turn.
func (r *Round) Draw(p int) error {
	if r.Phase != PhasePlay {
		return ErrWrongPhase
	}
	if err := r.checkTurn(p); err != nil {
		return err
	}
	if r.Pending > 0 {
		r.draw(p, r.Pending)
		r.Pending = 0
		r.advance(1)
		return nil
	}
	before := len(r.Hands[p])
	r.draw(p, 1)
	if len(r.Hands[p]) == before { // deck and discard exhausted
		r.advance(1)
		return nil
	}
	drawn := len(r.Hands[p]) - 1
	if r.playable(r.Hands[p][drawn]) {
		r.drawnIdx = drawn
		r.Phase = PhaseDrawn
		return nil
	}
	r.advance(1)
	return nil
}

// Pass ends the turn after drawing a playable card you chose not to play.
func (r *Round) Pass(p int) error {
	if r.Phase != PhaseDrawn {
		return ErrWrongPhase
	}
	if err := r.checkTurn(p); err != nil {
		return err
	}
	r.Phase = PhasePlay
	r.advance(1)
	return nil
}

// Exposed reports whether p holds one card without having called ENO. They stay
// that way, however many turns pass, until they call it, are caught, or their
// card count changes.
func (r *Round) Exposed(p int) bool { return slices.Contains(r.exposed, p) }

// CatchTarget is the player catcher would catch now: the latest one to be
// exposed, or -1.
func (r *Round) CatchTarget(catcher int) int {
	for i := len(r.exposed) - 1; i >= 0; i-- {
		if r.exposed[i] != catcher {
			return r.exposed[i]
		}
	}
	return -1
}

// CatchableFor is the one seat to show viewer: their own while they can still
// save themselves, otherwise the player they can catch, or -1.
func (r *Round) CatchableFor(viewer int) int {
	if r.Exposed(viewer) {
		return viewer
	}
	return r.CatchTarget(viewer)
}

func (r *Round) unexpose(p int) {
	r.exposed = slices.DeleteFunc(r.exposed, func(s int) bool { return s == p })
}

// CallEno lets an exposed player save themselves by calling ENO late (before
// anyone catches them).
func (r *Round) CallEno(p int) { r.unexpose(p) }

// CatchEno penalises the player CatchTarget names for catcher.
func (r *Round) CatchEno(catcher int) (caught int, err error) {
	v := r.CatchTarget(catcher)
	if err := r.CatchEnoOf(catcher, v); err != nil {
		return -1, err
	}
	return v, nil
}

// CatchEnoOf has catcher penalise v for not calling ENO.
func (r *Round) CatchEnoOf(catcher, v int) error {
	if r.Phase == PhaseOver {
		return ErrWrongPhase
	}
	if v == catcher || !r.Exposed(v) {
		return ErrNothingToCatch
	}
	r.unexpose(v)
	r.draw(v, 2)
	return nil
}

// finish ends the game and fixes the final ranking: finishers in order, then
// the remaining players by fewest cards in hand (ties keep seat order).
func (r *Round) finish() {
	r.Phase = PhaseOver
	r.exposed = nil
	rest := make([]int, 0, r.N)
	for p := 0; p < r.N; p++ {
		if !r.out[p] {
			rest = append(rest, p)
		}
	}
	sort.SliceStable(rest, func(i, j int) bool { return len(r.Hands[rest[i]]) < len(r.Hands[rest[j]]) })
	r.Ranking = append(append([]int{}, r.Finished...), rest...)
}
