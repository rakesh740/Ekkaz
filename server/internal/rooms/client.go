package rooms

import (
	"context"
	"encoding/json"
	"strings"
	"sync/atomic"
	"time"

	"github.com/coder/websocket"

	"eno-server/internal/protocol"
)

// Client is one WebSocket connection. All writes go through the send channel.
type Client struct {
	conn   *websocket.Conn
	send   chan []byte
	cancel context.CancelFunc
	room   atomic.Pointer[Room] // set once the client has joined a room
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

// Serve runs a connection until it closes.
func (m *Manager) Serve(parent context.Context, conn *websocket.Conn) {
	ctx, cancel := context.WithCancel(parent)
	c := &Client{conn: conn, send: make(chan []byte, 64), cancel: cancel}
	conn.SetReadLimit(4096)
	go c.writeLoop(ctx)
	defer func() {
		cancel()
		conn.Close(websocket.StatusNormalClosure, "")
		if room := c.room.Load(); room != nil {
			room.do(func() { room.disconnect(c) })
		}
	}()

	for {
		_, data, err := conn.Read(ctx)
		if err != nil {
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
		room := m.create()
		room.do(func() { room.join(c, in) })
	case "join_room":
		if c.room.Load() != nil {
			c.sendError("already in a room")
			return
		}
		room := m.get(strings.ToUpper(strings.TrimSpace(in.Code)))
		if room == nil {
			c.sendError("room not found")
			return
		}
		room.do(func() { room.join(c, in) })
	default:
		room := c.room.Load()
		if room == nil {
			c.sendError("join a room first")
			return
		}
		room.do(func() { room.handle(c, in) })
	}
}
