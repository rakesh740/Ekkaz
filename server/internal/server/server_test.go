package server

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"

	"ekkaz-server/internal/gate"
	"ekkaz-server/internal/protocol"
	"ekkaz-server/internal/rooms"
)

const key = "test-key"

func start(t *testing.T, cfg gate.Config, maxRooms int) *httptest.Server {
	if cfg.MaxConns == 0 {
		cfg.MaxConns = 100
	}
	if cfg.MaxConnsPerIP == 0 {
		cfg.MaxConnsPerIP = 100
	}
	mgr := rooms.NewManager()
	mgr.SetMaxRooms(maxRooms)
	srv := httptest.NewServer(Handler(gate.New(cfg), mgr, "metrics-token"))
	t.Cleanup(srv.Close)
	return srv
}

func dial(t *testing.T, srv *httptest.Server, h http.Header) (*websocket.Conn, int) {
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	t.Cleanup(cancel)
	conn, res, err := websocket.Dial(ctx, "ws"+strings.TrimPrefix(srv.URL, "http")+"/ws",
		&websocket.DialOptions{HTTPHeader: h})
	if err != nil {
		if res == nil {
			t.Fatal(err)
		}
		return nil, res.StatusCode
	}
	t.Cleanup(func() { conn.CloseNow() })
	return conn, res.StatusCode
}

func withKey(k string) http.Header { return http.Header{gate.KeyHeader: {k}} }

// ask sends one message and returns the first reply.
func ask(t *testing.T, c *websocket.Conn, in protocol.In) (typ, message string) {
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	b, _ := json.Marshal(in)
	if err := c.Write(ctx, websocket.MessageText, b); err != nil {
		t.Fatal(err)
	}
	_, data, err := c.Read(ctx)
	if err != nil {
		t.Fatal(err)
	}
	var reply protocol.Error
	_ = json.Unmarshal(data, &reply)
	return reply.Type, reply.Message
}

func TestOnlyTheAppGetsIn(t *testing.T) {
	srv := start(t, gate.Config{Keys: []string{"old-key", key}}, 10)

	for name, h := range map[string]http.Header{"no key": {}, "wrong key": withKey("nope")} {
		if _, status := dial(t, srv, h); status != http.StatusUnauthorized {
			t.Errorf("%s: status %d, want 401", name, status)
		}
	}
	browser := withKey(key)
	browser.Set("Origin", "https://example.com")
	if _, status := dial(t, srv, browser); status != http.StatusForbidden {
		t.Errorf("browser: status %d, want 403", status)
	}
	for _, k := range []string{key, "old-key"} {
		c, _ := dial(t, srv, withKey(k))
		if c == nil {
			t.Fatalf("key %q was refused", k)
		}
		if typ, _ := ask(t, c, protocol.In{Type: "create_room", Name: "A"}); typ != "joined" {
			t.Errorf("create_room replied %q", typ)
		}
	}
}

func TestConnectionCaps(t *testing.T) {
	srv := start(t, gate.Config{MaxConnsPerIP: 2}, 10)
	a, _ := dial(t, srv, nil)
	dial(t, srv, nil)
	if _, status := dial(t, srv, nil); status != http.StatusServiceUnavailable {
		t.Fatalf("third connection: status %d, want 503", status)
	}
	a.Close(websocket.StatusNormalClosure, "")
	for i := 0; ; i++ {
		if c, _ := dial(t, srv, nil); c != nil {
			break
		}
		if i == 10 {
			t.Fatal("the closed connection was never released")
		}
		time.Sleep(20 * time.Millisecond)
	}
}

func TestRoomCap(t *testing.T) {
	srv := start(t, gate.Config{}, 1)
	a, _ := dial(t, srv, nil)
	ask(t, a, protocol.In{Type: "create_room"})
	b, _ := dial(t, srv, nil)
	if _, msg := ask(t, b, protocol.In{Type: "create_room"}); !strings.Contains(msg, "full") {
		t.Fatalf("second room: %q", msg)
	}
}

func TestGuessingCodesIsSlowed(t *testing.T) {
	srv := start(t, gate.Config{}, 10)
	c, _ := dial(t, srv, nil)
	for i := range 30 {
		_, msg := ask(t, c, protocol.In{Type: "join_room", Code: "0000"}) // 0 is never in a code
		if strings.Contains(msg, "too many") {
			if i != 10 {
				t.Errorf("limited after %d misses, want 10", i)
			}
			return
		}
	}
	t.Fatal("never limited")
}

func TestFloodIsDropped(t *testing.T) {
	srv := start(t, gate.Config{}, 10)
	c, _ := dial(t, srv, nil)
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	for range 100 {
		if c.Write(ctx, websocket.MessageText, []byte(`{"type":"ping"}`)) != nil {
			break
		}
	}
	_, _, err := c.Read(ctx)
	if websocket.CloseStatus(err) != websocket.StatusPolicyViolation {
		t.Fatalf("read after flooding: %v", err)
	}
}

func TestForgedAddressHeaderIsIgnoredWithoutAProxy(t *testing.T) {
	g := gate.New(gate.Config{})
	r := httptest.NewRequest("GET", "/ws", nil)
	r.Header.Set("Fly-Client-IP", "1.2.3.4")
	if ip := g.ClientIP(r); ip == "1.2.3.4" {
		t.Fatal("trusted a header nobody was told to trust")
	}
	g = gate.New(gate.Config{ClientIPHeader: "X-Forwarded-For"})
	r.Header.Set("X-Forwarded-For", "6.6.6.6, 1.2.3.4")
	if ip := g.ClientIP(r); ip != "1.2.3.4" {
		t.Fatalf("got %q, want the entry the proxy added", ip)
	}
	r.Header.Set("X-Forwarded-For", "6.6.6.6") // sent by the caller
	r.Header.Add("X-Forwarded-For", "1.2.3.4") // added by the proxy as its own line
	if ip := g.ClientIP(r); ip != "1.2.3.4" {
		t.Fatalf("got %q from two header lines, want the one the proxy added", ip)
	}
}

func TestOneIPv6SubscriberIsOneCaller(t *testing.T) {
	g := gate.New(gate.Config{ClientIPHeader: "CF-Connecting-IP"})
	ip := func(a string) string {
		r := httptest.NewRequest("GET", "/ws", nil)
		r.Header.Set("CF-Connecting-IP", a)
		return g.ClientIP(r)
	}
	if ip("2001:db8:1:2::1") != ip("2001:db8:1:2:ffff::9") {
		t.Error("addresses in one /64 are counted apart")
	}
	if ip("2001:db8:1:2::1") == ip("2001:db8:1:3::1") || ip("203.0.113.1") == ip("203.0.113.2") {
		t.Error("separate callers are counted together")
	}
}

func TestMetricsNeedTheToken(t *testing.T) {
	srv := start(t, gate.Config{}, 10)
	get := func(auth string) int {
		req, _ := http.NewRequest("GET", srv.URL+"/metrics", nil)
		req.Header.Set("Authorization", auth)
		res, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		res.Body.Close()
		return res.StatusCode
	}
	if got := get(""); got != http.StatusUnauthorized {
		t.Errorf("no token: %d", got)
	}
	if got := get("Bearer metrics-token"); got != http.StatusOK {
		t.Errorf("with token: %d", got)
	}
}
