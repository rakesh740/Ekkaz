// Package game holds the pure Ekkaz rules: no networking, no timers.
// Everything here is deterministic given a random source, which keeps it easy to test.
package game

import (
	"fmt"
	"math/rand"
)

type Color int

const (
	Red Color = iota
	Yellow
	Green
	Blue
	NoColor // wild cards carry no color of their own
)

var colorNames = [...]string{"red", "yellow", "green", "blue", "none"}

func (c Color) String() string { return colorNames[c] }

// Valid reports whether c is one of the four playable colors.
func (c Color) Valid() bool { return c >= Red && c <= Blue }

type Kind int

const (
	Number Kind = iota
	Skip
	Reverse
	Draw2
	Wild
	Wild4
)

var kindNames = [...]string{"number", "skip", "reverse", "draw2", "wild", "wild4"}

func (k Kind) String() string { return kindNames[k] }

type Card struct {
	Color Color
	Kind  Kind
	Num   int // only meaningful when Kind == Number
}

func (c Card) String() string {
	if c.Kind == Number {
		return fmt.Sprintf("%s %d", c.Color, c.Num)
	}
	if c.Color == NoColor {
		return c.Kind.String()
	}
	return fmt.Sprintf("%s %s", c.Color, c.Kind)
}

// Points is the card's value when counting opponents' hands at round end.
func (c Card) Points() int {
	switch c.Kind {
	case Number:
		return c.Num
	case Skip, Reverse, Draw2:
		return 20
	default: // Wild, Wild4
		return 50
	}
}

// NewDeck builds the classic 108-card deck (unshuffled).
func NewDeck() []Card {
	deck := make([]Card, 0, 108)
	for col := Red; col <= Blue; col++ {
		deck = append(deck, Card{Color: col, Kind: Number, Num: 0})
		for n := 1; n <= 9; n++ {
			deck = append(deck, Card{Color: col, Kind: Number, Num: n}, Card{Color: col, Kind: Number, Num: n})
		}
		for _, k := range []Kind{Skip, Reverse, Draw2} {
			deck = append(deck, Card{Color: col, Kind: k}, Card{Color: col, Kind: k})
		}
	}
	for i := 0; i < 4; i++ {
		deck = append(deck, Card{Color: NoColor, Kind: Wild}, Card{Color: NoColor, Kind: Wild4})
	}
	return deck
}

func shuffle(cards []Card, rng *rand.Rand) {
	rng.Shuffle(len(cards), func(i, j int) { cards[i], cards[j] = cards[j], cards[i] })
}
