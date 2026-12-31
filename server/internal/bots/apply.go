package bots

import "ekkaz-server/internal/game"

// Apply performs a bot's move using the same engine calls a human's message would trigger.
func Apply(r *game.Round, p int, m Move) error {
	switch m.Kind {
	case ActPlay:
		return r.PlayCard(p, m.Idx, m.Color, m.Ekkaz)
	case ActDraw:
		return r.Draw(p)
	case ActPass:
		return r.Pass(p)
	case ActChooseColor:
		return r.ChooseColor(p, m.Color)
	}
	return nil
}
