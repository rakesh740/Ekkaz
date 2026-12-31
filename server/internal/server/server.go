// Package server is the HTTP face of the game: /healthz, /ws and /metrics.
package server

import (
	"crypto/subtle"
	"net/http"

	"github.com/coder/websocket"

	"ekkaz-server/internal/gate"
	"ekkaz-server/internal/rooms"
	"ekkaz-server/internal/stats"
)

// Metrics writes the counters.
func Metrics(w http.ResponseWriter, _ *http.Request) {
	w.Header().Set("Content-Type", "text/plain; version=0.0.4")
	stats.Write(w)
}

// Handler serves the public port. With an empty metricsToken, /metrics is not there.
func Handler(g *gate.Gate, mgr *rooms.Manager, metricsToken string) http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, _ *http.Request) { w.Write([]byte("ok")) })
	if metricsToken != "" {
		want := []byte("Bearer " + metricsToken)
		mux.HandleFunc("GET /metrics", func(w http.ResponseWriter, r *http.Request) {
			if subtle.ConstantTimeCompare([]byte(r.Header.Get("Authorization")), want) != 1 {
				http.Error(w, http.StatusText(http.StatusUnauthorized), http.StatusUnauthorized)
				return
			}
			Metrics(w, r)
		})
	}
	mux.HandleFunc("GET /ws", func(w http.ResponseWriter, r *http.Request) {
		ip, release, ok := g.Admit(w, r)
		if !ok {
			return
		}
		defer release()
		conn, err := websocket.Accept(w, r, nil)
		if err != nil {
			return
		}
		mgr.Serve(r.Context(), conn, ip)
	})
	return mux
}
