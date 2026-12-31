// Package rooms owns lobbies, connections and the live game loop.
// Each Room runs in its own goroutine and is the only code that touches its state.
package rooms

import (
	"crypto/rand"
	"encoding/binary"
	"encoding/hex"
	"log/slog"
	mrand "math/rand"
	"sync"
	"time"

	"ekkaz-server/internal/gate"
	"ekkaz-server/internal/stats"
)

// Room codes use letters and digits, without look-alikes (0/O, 1/I).
const codeAlphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const codeLen = 4

// Limits on what one address, and the server as a whole, may do with rooms.
const (
	defaultMaxRooms = 200
	// Low, because a lobby whose players left stays open for emptyRoomTTL: one
	// address must not be able to fill the server with them.
	createPerMinute = 2 // rooms per address
	createBurst     = 6
	missPerMinute   = 6 // wrong room codes per address, against guessing
	missBurst       = 10
)

type Manager struct {
	mu       sync.Mutex
	rooms    map[string]*Room
	maxRooms int
	emptyTTL time.Duration // how long a room lives with nobody connected
	idleTTL  time.Duration // how long a room lives with no player doing anything
	doneTTL  time.Duration // how long a finished game waits for "Play again"
	creates  *gate.Limiter
	misses   *gate.Limiter
}

func NewManager() *Manager {
	return &Manager{rooms: map[string]*Room{}, maxRooms: defaultMaxRooms,
		emptyTTL: emptyRoomTTL, idleTTL: idleRoomTTL, doneTTL: doneRoomTTL,
		creates: gate.NewLimiter(createPerMinute, createBurst),
		misses:  gate.NewLimiter(missPerMinute, missBurst)}
}

// SetMaxRooms changes the cap on open rooms. Call it before serving.
func (m *Manager) SetMaxRooms(n int) { m.maxRooms = n }

func (m *Manager) get(code string) *Room {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.rooms[code]
}

func (m *Manager) remove(code string) {
	m.mu.Lock()
	if _, ok := m.rooms[code]; ok {
		delete(m.rooms, code)
		stats.Rooms.Add(-1)
		slog.Info("room closed", "rooms", len(m.rooms))
	}
	m.mu.Unlock()
}

// create makes a room with a fresh unused code and starts its goroutine.
// It returns nil when the server is full.
func (m *Manager) create() *Room {
	m.mu.Lock()
	defer m.mu.Unlock()
	if len(m.rooms) >= m.maxRooms {
		return nil
	}
	var code string
	for {
		code = randomCode()
		if _, taken := m.rooms[code]; !taken {
			break
		}
	}
	r := newRoom(code, m, mrand.New(secureSource{}))
	r.emptyTTL, r.idleTTL, r.doneTTL = m.emptyTTL, m.idleTTL, m.doneTTL
	r.lastActive = time.Now()
	r.watchIdle(r.idleTTL)
	m.rooms[code] = r
	stats.Rooms.Add(1)
	stats.RoomsCreated.Add(1)
	slog.Info("room created", "rooms", len(m.rooms))
	go r.run()
	return r
}

// secureSource feeds math/rand from the system's secure generator. A seeded one
// has so few states that a player could work out the deck from their own hand.
type secureSource struct{}

func (secureSource) Uint64() uint64 {
	var b [8]byte
	if _, err := rand.Read(b[:]); err != nil {
		panic(err)
	}
	return binary.LittleEndian.Uint64(b[:])
}

func (s secureSource) Int63() int64 { return int64(s.Uint64() >> 1) }

func (secureSource) Seed(int64) {}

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
