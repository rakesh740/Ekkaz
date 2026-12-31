package gate

import (
	"crypto/sha256"
	"crypto/subtle"
	"log/slog"
	"net"
	"net/http"
	"net/netip"
	"strings"
	"sync"

	"ekkaz-server/internal/stats"
)

// KeyHeader carries the app key on the WebSocket upgrade request.
const KeyHeader = "X-Ekkaz-Key"

type Config struct {
	// Keys the app may present. Several allow a new key to be rolled out while
	// old installs still work. Empty means no check (local development only).
	Keys []string
	// ClientIPHeader is the header a trusted proxy puts the caller's address in.
	// Leave empty when the server is reached directly: callers can forge headers.
	ClientIPHeader string
	MaxConns       int // whole server
	MaxConnsPerIP  int // generous: mobile carriers put many users behind one address
}

type Gate struct {
	cfg      Config
	connects *Limiter
	logs     *Limiter // keeps an attack from filling the disk with refusals

	mu    sync.Mutex
	total int
	perIP map[string]int
}

func New(cfg Config) *Gate {
	return &Gate{cfg: cfg, connects: NewLimiter(60, 30), logs: NewLimiter(30, 30), perIP: map[string]int{}}
}

// ClientIP is what limits are counted against: the caller's IPv4 address, or
// its IPv6 /64, since one subscriber has that whole block to draw on.
func (g *Gate) ClientIP(r *http.Request) string {
	host := ""
	if h := g.cfg.ClientIPHeader; h != "" {
		// A proxy adds to what the caller sent, as a longer list or (ngrok) as
		// another header line, so only the very last entry is its own.
		parts := strings.Split(strings.Join(r.Header.Values(h), ","), ",")
		host = strings.TrimSpace(parts[len(parts)-1])
	}
	if host == "" {
		var err error
		if host, _, err = net.SplitHostPort(r.RemoteAddr); err != nil {
			host = r.RemoteAddr
		}
	}
	if a, err := netip.ParseAddr(host); err == nil && a.Is6() && !a.Is4In6() {
		if p, err := a.WithZone("").Prefix(64); err == nil {
			return p.String()
		}
	}
	return host
}

func (g *Gate) keyOK(got string) bool {
	if len(g.cfg.Keys) == 0 {
		return true
	}
	// compare digests so the time taken says nothing about the key
	sum := sha256.Sum256([]byte(got))
	ok := 0
	for _, k := range g.cfg.Keys {
		want := sha256.Sum256([]byte(k))
		ok |= subtle.ConstantTimeCompare(sum[:], want[:])
	}
	return ok == 1
}

// Admit checks an upgrade request. When it is refused the response has been
// written; otherwise release must be called once the connection ends.
func (g *Gate) Admit(w http.ResponseWriter, r *http.Request) (ip string, release func(), ok bool) {
	ip = g.ClientIP(r)
	refuse := func(status int, reason string) (string, func(), bool) {
		if g.logs.Allow("refused") { // the counters still see every one
			slog.Warn("connection refused", "reason", reason, "ip", ip)
		}
		http.Error(w, http.StatusText(status), status)
		return ip, nil, false
	}
	// the rate limit comes first, so it also slows down anyone guessing the key
	if !g.connects.Allow(ip) {
		stats.RejectedRate.Add(1)
		return refuse(http.StatusTooManyRequests, "rate")
	}
	// browsers always send Origin and the app never does
	if r.Header.Get("Origin") != "" {
		stats.RejectedOrigin.Add(1)
		return refuse(http.StatusForbidden, "origin")
	}
	if !g.keyOK(r.Header.Get(KeyHeader)) {
		stats.RejectedKey.Add(1)
		return refuse(http.StatusUnauthorized, "key")
	}

	g.mu.Lock()
	defer g.mu.Unlock()
	if g.total >= g.cfg.MaxConns || g.perIP[ip] >= g.cfg.MaxConnsPerIP {
		stats.RejectedCapacity.Add(1)
		return refuse(http.StatusServiceUnavailable, "capacity")
	}
	g.total++
	g.perIP[ip]++
	stats.Connections.Add(1)
	stats.ConnectionsTotal.Add(1)
	var once sync.Once
	return ip, func() {
		once.Do(func() {
			g.mu.Lock()
			defer g.mu.Unlock()
			g.total--
			if g.perIP[ip]--; g.perIP[ip] == 0 {
				delete(g.perIP, ip)
			}
			stats.Connections.Add(-1)
		})
	}, true
}
