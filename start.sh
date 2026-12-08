#!/bin/zsh
# Session Terminal launcher: starts the server if needed, then opens the window.
#   ./start.sh        open the app
#   ./start.sh stop   stop the server (ends every terminal it holds)
DIR="${0:A:h}"
STATE="$HOME/.session-terminal"
PORT="${SESSION_TERMINAL_PORT:-47321}"
mkdir -p "$STATE"

if [[ "$1" == "stop" ]]; then
  [[ -f "$STATE/server-$PORT.pid" ]] && kill "$(cat "$STATE/server-$PORT.pid")" 2>/dev/null && echo "stopped"
  exit 0
fi

find_python() {
  for py in /opt/homebrew/bin/python3 /usr/local/bin/python3 "$(command -v python3)" /usr/bin/python3; do
    [[ -x "$py" ]] && "$py" -c 'import sys; sys.exit(sys.version_info < (3, 9))' 2>/dev/null && { echo "$py"; return; }
  done
}

if ! curl -fs "http://127.0.0.1:$PORT/health" >/dev/null 2>&1; then
  PY="$(find_python)"
  if [[ -z "$PY" ]]; then
    osascript -e 'display alert "Session Terminal needs Python 3.9 or newer" message "Install it with: xcode-select --install (or brew install python), then open the app again."'
    exit 1
  fi
  nohup "$PY" "$DIR/server.py" >> "$STATE/server.log" 2>&1 &
  for i in {1..50}; do
    curl -fs "http://127.0.0.1:$PORT/health" >/dev/null 2>&1 && break
    sleep 0.1
  done
fi

URL="http://127.0.0.1:$PORT/#t=$(cat "$STATE/token")"
for browser in "Google Chrome" "Microsoft Edge" "Brave Browser" "Chromium"; do
  if [[ -d "/Applications/$browser.app" ]]; then
    open -na "$browser" --args --app="$URL"
    exit 0
  fi
done
open "$URL"
