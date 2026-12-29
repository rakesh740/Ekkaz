// Package rooms owns lobbies, connections and the live game loop.
// Each Room runs in its own goroutine and is the only code that touches its state.
package rooms

import (
	"crypto/rand"
	"encoding/hex"
	mrand "math/rand"
	"sync"
	"time"
)

// Room codes use letters and digits, without look-alikes (0/O, 1/I).
const codeAlphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const codeLen = 4

type Manager struct {
	mu    sync.Mutex
	rooms map[string]*Room
}

func NewManager() *Manager { return &Manager{rooms: map[string]*Room{}} }

func (m *Manager) get(code string) *Room {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.rooms[code]
}

func (m *Manager) remove(code string) {
	m.mu.Lock()
	delete(m.rooms, code)
	m.mu.Unlock()
}

// create makes a room with a fresh unused code and starts its goroutine.
func (m *Manager) create() *Room {
	m.mu.Lock()
	defer m.mu.Unlock()
	var code string
	for {
		code = randomCode()
		if _, taken := m.rooms[code]; !taken {
			break
		}
	}
	r := newRoom(code, m, mrand.New(mrand.NewSource(time.Now().UnixNano())))
	m.rooms[code] = r
	go r.run()
	return r
}

func randomCode() string {
	b := make([]byte, codeLen)
	if _, err := rand.Read(b); err != nil {
		panic(err)
	}
	for i := range b {
		b[i] = codeAlphabet[int(b[i])%len(codeAlphabet)]
	}
	return string(b)
}

func randomHex(n int) string {
	b := make([]byte, n)
	if _, err := rand.Read(b); err != nil {
		panic(err)
	}
	return hex.EncodeToString(b)
}
