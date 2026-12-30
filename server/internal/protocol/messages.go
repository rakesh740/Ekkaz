// Package protocol defines the JSON messages exchanged over the WebSocket.
package protocol

import "eno-server/internal/game"

// ---- client -> server ----

// In is every message a client can send. Only the fields relevant to Type are used.
//
//	create_room {name}            join_room {name, code, token?}
//	add_bot   remove_bot {id}     start
//	play_card {idx, color, eno}   draw   pass   choose_color {color}
//	call_eno   catch_eno   leave
//	fx_done {seq}: the animations for state seq have finished (only for clients that sent fx)
type In struct {
	Type  string `json:"type"`
	Name  string `json:"name,omitempty"`
	Code  string `json:"code,omitempty"`
	Token string `json:"token,omitempty"`
	ID    string `json:"id,omitempty"`
	Idx   int    `json:"idx,omitempty"`
	Color string `json:"color,omitempty"`
	Eno   bool   `json:"eno,omitempty"`
	// Fx on create_room/join_room asks the server to wait for fx_done after each state.
	Fx  bool `json:"fx,omitempty"`
	Seq int  `json:"seq,omitempty"`
}

// ---- server -> client ----

type Card struct {
	Color string `json:"color"` // red yellow green blue none
	Kind  string `json:"kind"`  // number skip reverse draw2 wild wild4
	Num   int    `json:"num"`
}

func CardOf(c game.Card) Card {
	return Card{Color: c.Color.String(), Kind: c.Kind.String(), Num: c.Num}
}

func ParseColor(s string) game.Color {
	for c := game.Red; c <= game.Blue; c++ {
		if c.String() == s {
			return c
		}
	}
	return game.NoColor
}

// Joined is sent to a client once it has entered a room. Token proves identity on reconnect.
type Joined struct {
	Type  string `json:"type"` // "joined"
	Code  string `json:"code"`
	Token string `json:"token"`
	YouID string `json:"youId"`
}

type Member struct {
	ID        string `json:"id"`
	Name      string `json:"name"`
	Bot       bool   `json:"bot"`
	Host      bool   `json:"host"`
	Connected bool   `json:"connected"`
}

// Room describes the lobby. Sent whenever membership changes.
type Room struct {
	Type    string   `json:"type"` // "room"
	Code    string   `json:"code"`
	Members []Member `json:"members"`
	Started bool     `json:"started"` // a match is in progress
}

type Player struct {
	Seat      int    `json:"seat"`
	ID        string `json:"id"`
	Name      string `json:"name"`
	Cards     int    `json:"cards"`
	Place     int    `json:"place"` // 1 = first to finish, 2 = second...; 0 = still playing
	Bot       bool   `json:"bot"`
	Connected bool   `json:"connected"`
}

// State is a player's private view of the table: only their own hand is included.
type State struct {
	Type      string   `json:"type"`  // "state"
	Phase     string   `json:"phase"` // start_color | play | drawn | game_over
	You       int      `json:"you"`
	Hand      []Card   `json:"hand"`
	Playable  []int    `json:"playable"` // indices into Hand the player may play now
	Players   []Player `json:"players"`
	Top       Card     `json:"top"`
	Color     string   `json:"color"` // color currently in force
	Dir       int      `json:"dir"`
	Current   int      `json:"current"` // seat that must act
	DrawCount int      `json:"drawCount"`
	Pending   int      `json:"pending"`         // cards the current player must draw unless they stack a +2/+4
	Catchable int      `json:"catchable"`       // your seat if you still owe an ENO, else one you can catch, or -1
	Finished  []int    `json:"finished"`        // seats that played all their cards, in order
	Ranking   []int    `json:"ranking"`         // final order of every seat (only when the game is over)
	TurnLeft  int      `json:"turnLeft"`        // seconds the current player has left, 0 if no timer runs
	TurnLimit int      `json:"turnLimit"`       // length of a turn in seconds
	Seq       int      `json:"seq"`             // echo it in fx_done
	Hands     [][]Card `json:"hands,omitempty"` // everyone's, only once the game is over
}

type Event struct {
	Type string `json:"type"` // "event"
	Text string `json:"text"`
}

type Error struct {
	Type    string `json:"type"` // "error"
	Message string `json:"message"`
}
