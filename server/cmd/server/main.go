// Command server runs the Ekkaz game server. Settings come from the environment:
//
//	APP_KEY           key(s) the app must send, comma separated (required unless EKKAZ_DEV=1)
//	EKKAZ_DEV=1         local development: no key needed
//	METRICS_TOKEN     if set, /metrics is served to "Authorization: Bearer <token>"
//	METRICS_ADDR      if set, /metrics is also served on this private port, no token
//	CLIENT_IP_HEADER  header the proxy puts the caller's address in (Fly-Client-IP, X-Forwarded-For)
//	MAX_CONNS, MAX_CONNS_PER_IP, MAX_ROOMS
//	PORT              listening port (default 8080)
//	BIND_ADDR         listen on this address only (127.0.0.1 behind a tunnel); default all
package main

import (
	"context"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"strconv"
	"strings"
	"syscall"
	"time"

	"ekkaz-server/internal/gate"
	"ekkaz-server/internal/rooms"
	"ekkaz-server/internal/server"
	"ekkaz-server/internal/stats"
)

const minKeyLen = 24

func fail(msg string, args ...any) {
	slog.Error(msg, args...)
	os.Exit(1)
}

func envInt(name string, def int) int {
	s := os.Getenv(name)
	if s == "" {
		return def
	}
	n, err := strconv.Atoi(s)
	if err != nil || n < 1 {
		fail("must be a positive number", "setting", name, "value", s)
	}
	return n
}

func serve(addr string, h http.Handler) *http.Server {
	srv := &http.Server{Addr: addr, Handler: h, ReadHeaderTimeout: 10 * time.Second,
		ReadTimeout: 15 * time.Second, WriteTimeout: 15 * time.Second, // WebSockets are exempt
		IdleTimeout: 60 * time.Second, MaxHeaderBytes: 8 << 10}
	go func() {
		slog.Info("listening", "addr", addr)
		if err := srv.ListenAndServe(); err != http.ErrServerClosed {
			fail("server stopped", "error", err)
		}
	}()
	return srv
}

func main() {
	slog.SetDefault(slog.New(slog.NewJSONHandler(os.Stdout, nil)))

	var keys []string
	for _, k := range strings.Split(os.Getenv("APP_KEY"), ",") {
		if k = strings.TrimSpace(k); k != "" {
			if len(k) < minKeyLen {
				fail("APP_KEY is too short", "minimum", minKeyLen)
			}
			keys = append(keys, k)
		}
	}
	if len(keys) == 0 {
		// refuse to start rather than go on the internet open by mistake
		if os.Getenv("EKKAZ_DEV") != "1" {
			fail("set APP_KEY, or EKKAZ_DEV=1 for local development")
		}
		slog.Warn("development mode: no app key, anyone can connect")
	}

	g := gate.New(gate.Config{
		Keys:           keys,
		ClientIPHeader: os.Getenv("CLIENT_IP_HEADER"),
		MaxConns:       envInt("MAX_CONNS", 500),
		MaxConnsPerIP:  envInt("MAX_CONNS_PER_IP", 30),
	})
	mgr := rooms.NewManager()
	mgr.SetMaxRooms(envInt("MAX_ROOMS", 200))

	port := os.Getenv("PORT") // Render and Fly provide it
	if port == "" {
		port = "8080"
	}
	servers := []*http.Server{serve(os.Getenv("BIND_ADDR")+":"+port, server.Handler(g, mgr, os.Getenv("METRICS_TOKEN")))}
	if addr := os.Getenv("METRICS_ADDR"); addr != "" {
		mux := http.NewServeMux()
		mux.HandleFunc("GET /metrics", server.Metrics)
		servers = append(servers, serve(addr, mux))
	}

	go func() {
		for range time.Tick(5 * time.Minute) {
			slog.Info("stats", "connections", stats.Connections.Load(), "rooms", stats.Rooms.Load(),
				"games_started", stats.GamesStarted.Load(), "failed_joins", stats.FailedJoins.Load(),
				"rejected_key", stats.RejectedKey.Load(), "rejected_rate", stats.RejectedRate.Load(),
				"panics", stats.Panics.Load())
		}
	}()

	stop := make(chan os.Signal, 1)
	signal.Notify(stop, syscall.SIGINT, syscall.SIGTERM)
	<-stop
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	for _, s := range servers {
		s.Shutdown(ctx)
	}
}
