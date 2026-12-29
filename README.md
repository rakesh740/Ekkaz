# ENO Friends

Android ENO for 2–6 players (friends online plus bots). Flutter app + Go server.

```
server/   Go WebSocket server. Holds all the rules, runs bots, hides other players' hands.
app/      Flutter Android app.
```

## 1. Run the server
```
cd server
go test ./...        # optional: runs the rule and bot tests
go run ./cmd/server  # listens on :8080 (health check: http://localhost:8080/healthz)
```

## 2. Run the app
You need an Android emulator or a phone with USB debugging on.

```
cd app
flutter devices
flutter run
```

Server address (tap the gear icon on the home screen):
- **Android emulator:** `ws://10.0.2.2:8080/ws` (default; 10.0.2.2 means "my Mac")
- **Real phone on the same Wi-Fi:** `ws://<your-mac-ip>:8080/ws`  (find it with `ipconfig getifaddr en0`)
- **Deployed server:** `wss://<your-app>.fly.dev/ws`

## 3. Play
1. One person taps **Create a room** and shares the 4-character code.
2. Friends tap **Join with code**. The host can **Add a bot** to fill seats.
3. The host taps **Start game** (2–6 players).
4. Play all your cards to get out. The first **two** players out win (with 2 players, the first out wins).
   Everyone else is ranked by fewest cards left. The results screen shows a 1st/2nd/3rd podium and the rest below.
5. You have **30 seconds** per turn. If the timer runs out the server plays a move for you.

See every screen (with fake data, no server needed): `cd app && flutter run -t lib/gallery_main.dart`.
Saved screenshots are in `screenshots/`.

## Build an APK to share
```
cd app && flutter build apk --release
# -> build/app/outputs/flutter-apk/app-release.apk
```

## Deploy the server
`server/Dockerfile` builds a tiny image. Deploy it to Fly.io or Render, then put the
`wss://…/ws` address in the app's settings.
