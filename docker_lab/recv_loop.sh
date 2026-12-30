#!/bin/sh
# Persistent receiver loop for testing fibrin-drop on a remote Linux host.
PORT="${1:-9300}"
PHRASE="${2:-7-cobalt-tiger}"
OUT="${3:-/tmp/fibrin-received.bin}"
echo "=== [$(date)] Fibrin receiver loop started on $(hostname) (UDP :$PORT) ==="
while true; do
  if [ -x ./ld-linux-x86-64.so.2 ]; then
    ./ld-linux-x86-64.so.2 --library-path . ./fibrin-drop recv "$PORT" "$PHRASE" "$OUT"
  else
    ./fibrin-drop recv "$PORT" "$PHRASE" "$OUT"
  fi
  if [ -f "$OUT" ]; then
    sha256sum "$OUT"
  fi
  echo "--- [$(date)] ready for next transfer ---"
  sleep 0.2
done
