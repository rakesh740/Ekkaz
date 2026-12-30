// Package gate decides who may connect: the app key check and per-address limits.
package gate

import (
	"sync"
	"time"
)

type bucket struct {
	tokens float64
	last   time.Time
}

// Limiter is a token bucket per key: Burst at once, then PerMinute.
type Limiter struct {
	PerMinute, Burst float64

	mu      sync.Mutex
	buckets map[string]*bucket
	swept   time.Time
}

func NewLimiter(perMinute, burst float64) *Limiter {
	return &Limiter{PerMinute: perMinute, Burst: burst, buckets: map[string]*bucket{}}
}

// refill returns the up-to-date bucket for key. The caller holds mu.
func (l *Limiter) refill(key string, now time.Time) *bucket {
	// forget addresses that have been quiet long enough to be full again
	full := time.Duration(l.Burst / l.PerMinute * float64(time.Minute))
	if now.Sub(l.swept) > time.Minute {
		for k, b := range l.buckets {
			if now.Sub(b.last) > full {
				delete(l.buckets, k)
			}
		}
		l.swept = now
	}
	b := l.buckets[key]
	if b == nil {
		b = &bucket{tokens: l.Burst, last: now}
		l.buckets[key] = b
	}
	b.tokens = min(l.Burst, b.tokens+now.Sub(b.last).Minutes()*l.PerMinute)
	b.last = now
	return b
}

// Allow takes one token, or reports that there is none.
func (l *Limiter) Allow(key string) bool {
	l.mu.Lock()
	defer l.mu.Unlock()
	b := l.refill(key, time.Now())
	if b.tokens < 1 {
		return false
	}
	b.tokens--
	return true
}

// Has reports whether a token is left, without taking it.
func (l *Limiter) Has(key string) bool {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.refill(key, time.Now()).tokens >= 1
}
