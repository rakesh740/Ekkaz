#!/bin/bash
# Runs the game server on this laptop, with a tunnel that puts it on the internet.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
set -a
. "$root/server/config/local.env"
APP_KEY="$("$root/scripts/app-key.sh" local)"
set +a

# the tunnel names the header that carries the player's real address
case "$TUNNEL" in
  quick) need=cloudflared; export CLIENT_IP_HEADER=CF-Connecting-IP ;;
  cloudflare) need=cloudflared; export CLIENT_IP_HEADER=CF-Connecting-IP; : "${PUBLIC_HOST:?set it in server/config/local.env}" ;;
  ngrok) need=ngrok; export CLIENT_IP_HEADER=X-Forwarded-For ;;
  *) echo "TUNNEL must be quick, ngrok or cloudflare" >&2; exit 1 ;;
esac
command -v "$need" >/dev/null || { echo "install it first: brew install $need" >&2; exit 1; }
if [ "$TUNNEL" = ngrok ] && [ -z "${NGROK_AUTHTOKEN:-}" ] &&
  ! grep -qs authtoken "$HOME/Library/Application Support/ngrok/ngrok.yml" "$HOME/.config/ngrok/ngrok.yml"; then
  echo "ngrok has no token yet. Copy it from https://dashboard.ngrok.com/get-started/your-authtoken" >&2
  echo "then run once: ngrok config add-authtoken <your-token>" >&2
  exit 1
fi

# stop rather than run open while the config says otherwise
countries="${ALLOW_COUNTRIES:-}"
block_servers="${BLOCK_SERVERS:-0}"
if [ -n "$countries" ] || [ "$block_servers" != 0 ]; then
  [ "$TUNNEL" = ngrok ] || { echo "ALLOW_COUNTRIES and BLOCK_SERVERS only work with TUNNEL=ngrok: empty them to go on" >&2; exit 1; }
  [[ -z "$countries" || "$countries" =~ ^[A-Z]{2}(,[A-Z]{2})*$ ]] || { echo "ALLOW_COUNTRIES must look like IN or IN,NP" >&2; exit 1; }
  [[ "$block_servers" =~ ^[01]$ ]] || { echo "BLOCK_SERVERS must be 0 or 1" >&2; exit 1; }
fi

# networks servers run on, as ngrok names them
server_networks="public.brianhama.bad-asn-list com.aws com.google com.microsoft.azure
  com.oracle.oci com.digitalocean com.linode com.vultr io.censys.scanners"

# one rule for ngrok: refuse the request when the expression is true
deny() {
  printf '  - expressions:\n      - "%s"\n    actions:\n      - type: deny\n        config:\n          status_code: 403\n' "$1"
}

cd "$root/server"
go build -o bin/ekkaz-server ./cmd/server
mkdir -p logs
for f in logs/local.log logs/tunnel.log; do
  if [ -f "$f" ] && [ "$(wc -c < "$f")" -gt 10000000 ]; then mv "$f" "$f.old"; fi
done
: > logs/tunnel.log
rm -f logs/public-url

pids=()
trap 'kill "${pids[@]}" 2>/dev/null || true' EXIT
trap 'exit 0' INT TERM

bin/ekkaz-server >> logs/local.log 2>&1 &
server=$!; pids+=("$server")
sleep 1
kill -0 "$server" 2>/dev/null || { tail -n 3 logs/local.log >&2; exit 1; }

local_url="http://127.0.0.1:$PORT"
policy=""
if [ -n "$countries" ] || [ "$block_servers" = 1 ]; then
  policy=logs/policy.yml
  {
    echo "on_http_request:"
    if [ -n "$countries" ]; then
      deny "!(conn.geo.country_code in ['${countries//,/\',\'}'])"
    fi
    if [ "$block_servers" = 1 ]; then
      match=""
      for n in $server_networks; do match="$match${match:+ || }'$n' in conn.client_ip.categories"; done
      deny "$match"
    fi
  } > "$policy"
fi
case "$TUNNEL" in
  quick) cloudflared tunnel --no-autoupdate --url "$local_url" >> logs/tunnel.log 2>&1 & ;;
  cloudflare) cloudflared tunnel --no-autoupdate run --url "$local_url" "$CF_NAME" >> logs/tunnel.log 2>&1 & ;;
  # --inspect=false: otherwise ngrok keeps each request, app key included, for its local web page
  ngrok) ngrok http ${PUBLIC_HOST:+--url="https://$PUBLIC_HOST"} ${policy:+--traffic-policy-file="$policy"} --inspect=false --log=stdout "$local_url" >> logs/tunnel.log 2>&1 & ;;
esac
tunnel=$!; pids+=("$tunnel")

host="$PUBLIC_HOST"
if [ -z "$host" ]; then
  # the tunnel chooses the address: read it from its log
  case "$TUNNEL" in
    # not api.trycloudflare.com, which only appears when asking for a tunnel fails
    quick) pattern='https://[a-z0-9]+(-[a-z0-9]+)+\.trycloudflare\.com' ;;
    ngrok) pattern='url=https://[^ ]+' ;;
  esac
  for _ in $(seq 1 40); do
    host="$(grep -oE "$pattern" logs/tunnel.log | head -n 1 | sed 's|.*https://||' || true)"
    [ -n "$host" ] && break
    kill -0 "$tunnel" 2>/dev/null || break
    sleep 1
  done
  [ -n "$host" ] || { tail -n 5 logs/tunnel.log >&2; echo "no tunnel address, see server/logs/tunnel.log" >&2; exit 1; }
fi
echo "wss://$host/ws" > logs/public-url
echo "players connect to: wss://$host/ws"
echo "allowed countries: ${countries:-all}"
[ "$block_servers" != 1 ] || echo "cloud and hosting networks: refused"

# A new address takes a while to appear. Ask public DNS, as a player's network
# would: some local resolvers lag behind or block tunnel addresses.
(
  for _ in $(seq 1 18); do
    sleep 10
    curl -fsS -m 8 --doh-url https://cloudflare-dns.com/dns-query "https://$host/healthz" >/dev/null 2>&1 && { echo "reachable from the internet"; exit; }
  done
  echo "WARNING: the address is still not reachable. Stop with Ctrl-C and start again." >&2
) & pids+=($!)

# no idle or (on mains power) system sleep while this script runs
command -v caffeinate >/dev/null && { caffeinate -is -w $$ & pids+=($!); }
tail -n 0 -f logs/local.log & pids+=($!)

while kill -0 "$server" 2>/dev/null && kill -0 "$tunnel" 2>/dev/null; do sleep 2; done
echo "the server or the tunnel stopped, see server/logs/" >&2
exit 1
