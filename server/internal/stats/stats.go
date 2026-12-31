// Package stats holds the server's counters and writes them in Prometheus text format.
package stats

import (
	"fmt"
	"io"
	"runtime"
	"sync/atomic"
	"time"
)

var (
	Connections atomic.Int64 // open right now
	Rooms       atomic.Int64 // open right now

	ConnectionsTotal atomic.Int64
	Messages         atomic.Int64
	RoomsCreated     atomic.Int64
	GamesStarted     atomic.Int64
	Panics           atomic.Int64 // any value above 0 is a bug

	// refused connections and requests, by reason
	RejectedKey      atomic.Int64 // missing or wrong app key
	RejectedOrigin   atomic.Int64 // came from a web browser
	RejectedRate     atomic.Int64 // too many from one address
	RejectedCapacity atomic.Int64 // server or address is full
	DroppedFlood     atomic.Int64 // connection sent messages too fast
	FailedJoins      atomic.Int64 // wrong room code: a high rate means guessing

	started = time.Now()
)

// Write prints every metric.
func Write(w io.Writer) {
	var mem runtime.MemStats
	runtime.ReadMemStats(&mem)
	gauge := func(name string, v int64) { fmt.Fprintf(w, "# TYPE %s gauge\n%s %d\n", name, name, v) }
	counter := func(name string, v int64) { fmt.Fprintf(w, "# TYPE %s counter\n%s %d\n", name, name, v) }

	gauge("ekkaz_connections", Connections.Load())
	gauge("ekkaz_rooms", Rooms.Load())
	gauge("ekkaz_goroutines", int64(runtime.NumGoroutine()))
	gauge("ekkaz_heap_bytes", int64(mem.HeapAlloc))
	gauge("ekkaz_uptime_seconds", int64(time.Since(started).Seconds()))
	counter("ekkaz_connections_total", ConnectionsTotal.Load())
	counter("ekkaz_messages_total", Messages.Load())
	counter("ekkaz_rooms_created_total", RoomsCreated.Load())
	counter("ekkaz_games_started_total", GamesStarted.Load())
	counter("ekkaz_panics_total", Panics.Load())
	counter("ekkaz_dropped_flood_total", DroppedFlood.Load())
	counter("ekkaz_failed_joins_total", FailedJoins.Load())
	fmt.Fprintln(w, "# TYPE ekkaz_rejected_total counter")
	for _, r := range []struct {
		reason string
		v      int64
	}{
		{"key", RejectedKey.Load()},
		{"origin", RejectedOrigin.Load()},
		{"rate", RejectedRate.Load()},
		{"capacity", RejectedCapacity.Load()},
	} {
		fmt.Fprintf(w, "ekkaz_rejected_total{reason=%q} %d\n", r.reason, r.v)
	}
}
