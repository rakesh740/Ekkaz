#!/bin/sh
# Prints an app key, creating it the first time: app-key.sh [local|release]
set -eu
file="$(dirname "$0")/../app/${1:-release}.env.json"
if [ ! -f "$file" ]; then
  umask 077
  printf '{"EKKAZ_APP_KEY":"%s"}\n' "$(openssl rand -hex 32)" > "$file"
fi
sed -n 's/.*"EKKAZ_APP_KEY":"\([^"]*\)".*/\1/p' "$file"
