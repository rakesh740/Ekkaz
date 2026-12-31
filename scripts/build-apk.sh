#!/bin/sh
# Builds a release APK into dist/, for 64-bit ARM phones on Android 7.0+.
# 32-bit phones are not supported yet.
#   build-apk.sh local          server on this laptop (start run-local.sh first)
#   build-apk.sh wss://host/ws  server elsewhere
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
case "${1:-}" in
  local)
    . "$root/server/config/local.env"
    name=local
    if [ -n "$PUBLIC_HOST" ]; then
      url="wss://$PUBLIC_HOST/ws"
    else
      url="$(cat "$root/server/logs/public-url" 2>/dev/null || true)"
      [ -n "$url" ] || { echo "start scripts/run-local.sh first" >&2; exit 1; }
    fi ;;
  wss://*)
    name=release; url="$1" ;;
  *)
    echo "usage: $0 local | wss://<server>/ws" >&2; exit 1 ;;
esac
"$root/scripts/app-key.sh" "$name" >/dev/null
cd "$root/app"
# --split-per-abi also drops the 32-bit libraries that plugins bring along. Without
# it a 32-bit phone would install the app and then crash on opening it.
flutter build apk --release \
  --target-platform android-arm64 \
  --split-per-abi \
  --split-debug-info="$root/dist/symbols" \
  --dart-define-from-file="$name.env.json" \
  --dart-define=EKKAZ_SERVER="$url"
# the file name says the version and which phones it installs on
version="$(sed -n 's/^version: *\([^+ ]*\).*/\1/p' pubspec.yaml)"
out="ekkaz-$version-and-arm64.apk"
[ "$name" = local ] || out="ekkaz-internet-$version-and-arm64.apk"
mkdir -p "$root/dist"
cp build/app/outputs/flutter-apk/app-arm64-v8a-release.apk "$root/dist/$out"
echo "built dist/$out for $url"
