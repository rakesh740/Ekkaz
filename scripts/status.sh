#!/bin/sh
# Is the laptop server up, can players reach it, and what is it doing?
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
. "$root/server/config/local.env"
if ! curl -fsS -m 3 "http://127.0.0.1:$PORT/healthz" >/dev/null 2>&1; then
  echo "server is DOWN"
  exit 1
fi
echo "server is up"
echo "allowed countries (from the config): ${ALLOW_COUNTRIES:-all}"
if [ "${BLOCK_SERVERS:-0}" = 1 ]; then echo "cloud and hosting networks: refused"; fi
url="$(cat "$root/server/logs/public-url" 2>/dev/null || true)"
if [ -n "$url" ]; then
  health="$(echo "$url" | sed 's|^wss:|https:|; s|/ws$|/healthz|')"
  if curl -fsS -m 10 --doh-url https://cloudflare-dns.com/dns-query "$health" >/dev/null 2>&1; then
    echo "reachable from the internet at $url"
    curl -fsS -m 10 "$health" >/dev/null 2>&1 ||
      echo "  but this network's own DNS cannot find it: devices on this Wi-Fi may fail to connect"
  else
    echo "NOT reachable at $url"
  fi
fi
curl -fsS -m 3 "http://$METRICS_ADDR/metrics" | grep -v '^#'
