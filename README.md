# Ekkaz Adda

Android Ekkaz for 2–6 players (friends online plus bots). Flutter app + Go server.

```
server/   Go WebSocket server. Holds all the rules, runs bots, hides other players' hands.
app/      Flutter Android app.
```

## 1. Run the server on your laptop
```
brew install ngrok
ngrok config add-authtoken <your-token>   # once, from dashboard.ngrok.com
scripts/run-local.sh      # server + tunnel; Ctrl-C stops both
scripts/status.sh         # in another terminal: is it up, and the counters
```
The server listens only on the laptop itself. A tunnel gives it a public `wss://` address, so
there is no router port to open and your home address is not shown to players.

Choose the tunnel in `server/config/local.env`:

| `TUNNEL` | Address | Needs |
|---|---|---|
| `ngrok` (default) | fixed: your account's dev domain | free ngrok account; monthly limit of 1 GB sent and 20,000 requests |
| `quick` | **changes on every start**; for trying it out | `brew install cloudflared`, no account |
| `cloudflare` | fixed; strongest against floods | a domain on Cloudflare: `cloudflared tunnel login`, `cloudflared tunnel create ekkaz`, `cloudflared tunnel route dns ekkaz <host>`, set `PUBLIC_HOST` and `CF_NAME` |

With `ngrok`, requests the server refuses still count towards the monthly limit, so someone who
finds the address could use it up and take the game offline until the next month. See usage on the
ngrok dashboard.

A new `quick` address can take a few minutes to appear, and some networks cannot look it up at
all. `scripts/status.sh` says which; a phone on mobile data is a good second test.

`ALLOW_COUNTRIES=IN` in the same file turns away callers from other countries at ngrok, before
they reach the laptop. The country is guessed from the IP address, so a VPN with a server in an
allowed country still gets through. Those refusals are not in the server's counters or logs, and
an uptime service outside the allowed countries will report the server as down. Restart after
changing it.

`BLOCK_SERVERS=1` likewise refuses callers on cloud and hosting networks (AWS, Azure, Google,
DigitalOcean and others, plus a public list of hosting providers). No list is complete, and it also
refuses a player whose VPN or privacy app goes through such a network. It judges the network, not
the device: a script on a home computer passes, and still needs the app key.

Rooms that are no longer in use are deleted: 2 minutes after a game ends unless the host starts
another, after 10 minutes with no player doing anything, or 5 minutes after everyone disconnects.

Logs go to the terminal and `server/logs/`. The Mac is kept from idle sleep while the server
runs; closing the lid or losing the internet still ends the games.

## 2. Share the app
With the server running:
```
scripts/build-apk.sh local     # -> dist/ekkaz-<version>-and-arm64.apk
```
The APK is for 64-bit ARM phones on Android 7.0 or newer. It will not install on 32-bit phones (not
supported yet) and leaves out Intel ones, such as Intel-based emulators or Chromebooks.
Anyone with that file can play, from any network. The key is in `app/local.env.json` (not in git).
The server address is built into the APK and cannot be changed in the app. With the `quick` tunnel
(not `ngrok`) it stops working at the next restart: build and share a new APK, or use a fixed address.

To work on the app with an emulator, without a tunnel:
```
cd server && EKKAZ_DEV=1 go run ./cmd/server
cd app && flutter run
```

## 3. Play
1. One person taps **Create a room** and shares the 4-character code.
2. Friends tap **Join with code**. The host can **Add a bot** to fill seats.
3. The host taps **Start game** (2–6 players).
4. Play all your cards to get out. The first **two** players out win (with 2 players, the first out wins).
   Everyone else is ranked by fewest cards left. The results screen shows a 1st/2nd/3rd podium and the rest below.
5. You have **30 seconds** per turn. If the timer runs out the server plays a move for you.

See every screen (with fake data, no server needed): `cd app && flutter run -t lib/gallery_main.dart`. Open a screen, then use the arrows in its top right corner to step through the others. None of this is in the APK.
Saved screenshots are in `screenshots/`.

## Later: move the server to a host
These steps use [Fly.io](https://fly.io), which gives you HTTPS and graphs. You need your own account.

```
brew install flyctl && fly auth login
cd server
fly launch --no-deploy --copy-config --name <your-app-name>
fly secrets set APP_KEY="$(../scripts/app-key.sh)" METRICS_TOKEN="$(openssl rand -hex 24)"
fly deploy --ha=false
curl https://<your-app-name>.fly.dev/healthz    # -> ok
```
Run **exactly one machine** (`--ha=false`): rooms live in memory, so two machines would not see
each other's rooms. A deploy or restart ends the games in progress.

Other hosts work too: run `server/Dockerfile` behind HTTPS and set the settings below.

| Setting | Meaning |
|---|---|
| `APP_KEY` | Key the app must send (24+ characters, comma separated to rotate). Required. |
| `METRICS_TOKEN` | Serves `/metrics` to `Authorization: Bearer <token>`. |
| `METRICS_ADDR` | Serves `/metrics` on a private port without a token. |
| `CLIENT_IP_HEADER` | Header your proxy puts the caller's address in. Set it only behind a proxy. |
| `MAX_CONNS`, `MAX_CONNS_PER_IP`, `MAX_ROOMS` | 500, 30, 200 |

## APK for the internet server
```
scripts/build-apk.sh wss://<your-app-name>.fly.dev/ws
# -> dist/ekkaz-internet-<version>-and-arm64.apk
```
This puts the server address and app key into the APK. The key is in `app/release.env.json`
(not in git). Back that file up. This build refuses unencrypted `ws://` servers.

## Security
- Only callers with the app key get a WebSocket; browsers are refused.
- Per address: connection rate, open connections, rooms created, wrong room codes.
- Per connection: message rate and size, and 20 s to get into a room.
- IPv6 callers are counted by /64. Refusals are logged at most 30 a minute.
- Network floods are for the tunnel or host to absorb: the server cannot do that itself.
  A large enough attack, or one by someone who has the key, can still stop new games.
- **Limit of the key:** anyone who has the APK can extract it. It keeps out scanners and casual
  visitors, not a determined person. Share the APK only with people you trust. If the key leaks,
  add a new one (`APP_KEY=new,old`), ship a new APK, then drop the old one.

## Monitoring
- **On the laptop:** `scripts/status.sh`.
- **Is it up:** point an uptime service (such as UptimeRobot) at `/healthz` so you get an alert.
- **Graphs (Fly):** `fly dashboard` -> Metrics -> Grafana, the `ekkaz_*` series.
- **By hand:** `curl -H "Authorization: Bearer <METRICS_TOKEN>" https://<your-app-name>.fly.dev/metrics`
- **Logs:** `fly logs`. JSON lines for rooms, games, refused connections, and totals every 5 minutes.
- Worth a look: `ekkaz_panics_total` above 0 (a bug), or fast growth in `ekkaz_rejected_total` or
  `ekkaz_failed_joins_total` (someone probing).
