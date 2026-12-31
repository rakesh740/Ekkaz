package rooms

import (
	"context"
	"encoding/json"
	"log/slog"
	"strings"
	"sync/atomic"
	"time"

	"github.com/coder/websocket"

	"ekkaz-server/internal/protocol"
	"ekkaz-server/internal/stats"
)

// What one connection may send. The app sends a few messages per turn.
const (
	msgPerSecond = 10
	msgBurst     = 40
)

// joinWait is how long a new connection has to get into a room before it is dropped.
var joinWait = 20 * time.Second

// Client is one WebSocket connection. All writes go through the send channel.
type Client struct {
	conn   *websocket.Conn
	send   chan []byte
	cancel context.CancelFunc
	room   atomic.Pointer[Room] // set once the client has joined a room
	ip     string               // what per-address limits are counted against
}

// Send queues a message. If the client is too slow to keep up it is dropped.
func (c *Client) Send(v any) {
	b, err := json.Marshal(v)
	if err != nil {
		return
	}
	select {
	case c.send <- b:
	default:
		c.cancel()
	}
}

func (c *Client) sendError(msg string) { c.Send(protocol.Error{Type: "error", Message: msg}) }

func (c *Client) writeLoop(ctx context.Context) {
	ping := time.NewTicker(25 * time.Second) // keeps proxies from closing idle sockets
	defer ping.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case b := <-c.send:
			wctx, cancel := context.WithTimeout(ctx, 10*time.Second)
			err := c.conn.Write(wctx, websocket.MessageText, b)
			cancel()
			if err != nil {
				c.cancel()
				return
			}
		case <-ping.C:
			pctx, cancel := context.WithTimeout(ctx, 10*time.Second)
			err := c.conn.Ping(pctx)
			cancel()
			if err != nil {
				c.cancel()
				return
			}
		}
	}
}

// Serve runs a connection until it closes. ip identifies the caller for limits.
func (m *Manager) Serve(parent context.Context, conn *websocket.Conn, ip string) {
	ctx, cancel := context.WithCancel(parent)
	c := &Client{conn: conn, send: make(chan []byte, 64), cancel: cancel, ip: ip}
	conn.SetReadLimit(4096)
	idle := time.AfterFunc(joinWait, func() {
		if c.room.Load() == nil {
			cancel()
		}
	})
	defer idle.Stop()
	go c.writeLoop(ctx)
	defer func() {
		cancel()
		conn.Close(websocket.StatusNormalClosure, "")
		if room := c.room.Load(); room != nil {
			room.do(func() { room.disconnect(c) })
		}
	}()

	tokens, last := float64(msgBurst), time.Now()
	for {
		_, data, err := conn.Read(ctx)
		if err != nil {
			return
		}
		stats.Messages.Add(1)
		now := time.Now()
		tokens, last = min(msgBurst, tokens+now.Sub(last).Seconds()*msgPerSecond), now
		if tokens--; tokens < 0 {
			stats.DroppedFlood.Add(1)
			slog.Warn("connection dropped", "reason", "flood", "ip", c.ip)
			conn.Close(websocket.StatusPolicyViolation, "too many messages")
			return
		}
		var in protocol.In
		if err := json.Unmarshal(data, &in); err != nil {
			c.sendError("bad message")
			continue
		}
		m.dispatch(c, in)
	}
}

func (m *Manager) dispatch(c *Client, in protocol.In) {
	switch in.Type {
	case "ping":
		return
	case "create_room":
		if c.room.Load() != nil {
			c.sendError("already in a room")
			return
		}
		if !m.creates.Allow(c.ip) {
			stats.RejectedRate.Add(1)
			c.sendError("too many rooms, wait a minute")
			return
		}
		room := m.create()
		if room == nil {
			stats.RejectedCapacity.Add(1)
			c.sendError("server is full, try again later")
			return
		}
		// a token belongs to an old seat: in a new room it would be refused, and
		// the room would be left open with nobody in it
		in.Token = ""
		room.call(func() { room.join(c, in) })
	case "join_room":
		if c.room.Load() != nil {
			c.sendError("already in a room")
			return
		}
		if !m.misses.Has(c.ip) {
			stats.RejectedRate.Add(1)
			c.sendError("too many wrong codes, wait a minute")
			return
		}
		room := m.get(strings.ToUpper(strings.TrimSpace(in.Code)))
		if room == nil {
			m.misses.Allow(c.ip)
			stats.FailedJoins.Add(1)
			c.sendError("room not found")
			return
		}
		room.call(func() { room.join(c, in) })
	default:
		room := c.room.Load()
		if room == nil {
			c.sendError("join a room first")
			return
		}
		room.do(func() { room.handle(c, in) })
	}
}
