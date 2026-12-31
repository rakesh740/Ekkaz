package rooms

import (
	"strings"
	"testing"
	"time"

	"ekkaz-server/internal/game"
	"ekkaz-server/internal/protocol"
)

func fakeClient() *Client {
	return &Client{send: make(chan []byte, 256), cancel: func() {}, ip: "a"}
}

// told reports whether the client has been sent a message containing text.
func told(c *Client, text string) bool {
	for {
		select {
		case b := <-c.send:
			if strings.Contains(string(b), text) {
				return true
			}
		default:
			return false
		}
	}
}

func openRooms(m *Manager) int {
	m.mu.Lock()
	defer m.mu.Unlock()
	return len(m.rooms)
}

func TestIdleRoomIsDeletedAndPlayersAreTold(t *testing.T) {
	mgr := NewManager()
	mgr.idleTTL = 200 * time.Millisecond
	c := fakeClient()
	mgr.dispatch(c, protocol.In{Type: "create_room", Name: "x"})

	time.Sleep(500 * time.Millisecond)

	if n := openRooms(mgr); n != 0 {
		t.Fatalf("%d rooms open, want the idle one deleted", n)
	}
	if !told(c, "room closed") || c.room.Load() != nil {
		t.Fatal("the player must be told and freed to join another room")
	}
}

func TestActivityKeepsARoomButAnimationReportsDoNot(t *testing.T) {
	mgr := NewManager()
	mgr.idleTTL = 400 * time.Millisecond
	c := fakeClient()
	mgr.dispatch(c, protocol.In{Type: "create_room", Name: "x"})

	for range 8 { // 800 ms of a player doing things
		time.Sleep(100 * time.Millisecond)
		mgr.dispatch(c, protocol.In{Type: "add_bot"})
	}
	if openRooms(mgr) != 1 {
		t.Fatal("a room in use was deleted")
	}

	// the app sends these by itself, so they are not a sign of a player
	for range 8 {
		time.Sleep(100 * time.Millisecond)
		if c.room.Load() != nil {
			mgr.dispatch(c, protocol.In{Type: "fx_done", Seq: 1})
		}
	}
	if openRooms(mgr) != 0 {
		t.Fatal("animation reports alone kept the room open")
	}
}

func TestEmptyRoomTimeCountsFromTheLastDisconnect(t *testing.T) {
	mgr := NewManager()
	mgr.emptyTTL = 600 * time.Millisecond
	first := fakeClient()
	mgr.dispatch(first, protocol.In{Type: "create_room", Name: "x"})
	room := first.room.Load()
	var token string
	room.call(func() { token = room.members[0].token })

	room.call(func() { room.disconnect(first) })
	time.Sleep(100 * time.Millisecond)
	back := fakeClient()
	mgr.dispatch(back, protocol.In{Type: "join_room", Code: room.code, Token: token})
	time.Sleep(400 * time.Millisecond)
	room.call(func() { room.disconnect(back) })

	time.Sleep(300 * time.Millisecond) // past the first timer, not the second
	if openRooms(mgr) != 1 {
		t.Fatal("deleted early by the timer of an earlier disconnect")
	}
	time.Sleep(600 * time.Millisecond)
	if openRooms(mgr) != 0 {
		t.Fatal("empty room was never deleted")
	}
}

// finishedRoom returns a room whose game between a host and a bot has just ended.
func finishedRoom(t *testing.T) (*Manager, *Client, *Room) {
	mgr := NewManager()
	mgr.doneTTL = 300 * time.Millisecond
	host := fakeClient()
	mgr.dispatch(host, protocol.In{Type: "create_room", Name: "x"})
	mgr.dispatch(host, protocol.In{Type: "add_bot"})
	mgr.dispatch(host, protocol.In{Type: "start"})
	room := host.room.Load()
	room.call(func() {
		room.round.Phase = game.PhaseOver
		room.afterChange()
	})
	return mgr, host, room
}

func TestFinishedGameIsDeleted(t *testing.T) {
	mgr, host, _ := finishedRoom(t)
	if openRooms(mgr) != 1 {
		t.Fatal("the room must stay a while, for the results and Play again")
	}
	time.Sleep(600 * time.Millisecond)
	if openRooms(mgr) != 0 || !told(host, "room closed") {
		t.Fatal("a finished game must be deleted and its players told")
	}
}

func TestPlayAgainKeepsTheRoom(t *testing.T) {
	mgr, host, _ := finishedRoom(t)
	mgr.dispatch(host, protocol.In{Type: "start"})
	time.Sleep(600 * time.Millisecond)
	if openRooms(mgr) != 1 {
		t.Fatal("deleted a room with a new game in it")
	}
}

func TestOnePlayerLeavingDoesNotKeepAFinishedGame(t *testing.T) {
	mgr, host, room := finishedRoom(t)
	friend := fakeClient()
	room.call(func() { room.started, room.round = false, nil })
	mgr.dispatch(friend, protocol.In{Type: "join_room", Code: room.code})
	mgr.dispatch(host, protocol.In{Type: "start"})
	room.call(func() {
		room.round.Phase = game.PhaseOver
		room.afterChange()
	})
	mgr.dispatch(friend, protocol.In{Type: "leave"})
	time.Sleep(600 * time.Millisecond)
	if openRooms(mgr) != 0 {
		t.Fatal("a leaver turned a finished game back into a room that stays")
	}
}
