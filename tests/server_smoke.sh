#!/usr/bin/env bash
# Boots a throwaway Project Zomboid dedicated server with a copy of the mod plus an
# in-engine self-test, prints the results, then shuts the server down.
# Everything is written under WORK_DIR; your own ~/Zomboid is not touched.
#
#   PZ_DIR=/path/to/ProjectZomboid/projectzomboid tests/server_smoke.sh [WORK_DIR]
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
PZ_DIR="${PZ_DIR:-$HOME/.steam/steam/steamapps/common/ProjectZomboid/projectzomboid}"
WORK="${1:-$(mktemp -d)}"
WORK="$(mkdir -p "$WORK" && cd "$WORK" && pwd)"
LOG="$WORK/server.log"
TIMEOUT_SECS="${TIMEOUT_SECS:-600}"

[ -x "$PZ_DIR/start-server.sh" ] || { echo "start-server.sh not found in PZ_DIR=$PZ_DIR" >&2; exit 2; }

MOD="$WORK/mods/ConfigurableHunger"
rm -rf "$MOD"
mkdir -p "$WORK/mods" "$WORK/Server"
cp -r "$REPO/Contents/mods/ConfigurableHunger" "$MOD"
mkdir -p "$MOD/common/media/lua/server"
cp "$REPO/tests/engine_selftest.lua" "$MOD/common/media/lua/server/ConfigurableHunger_SelfTest.lua"

cat > "$WORK/Server/hungertest.ini" <<'EOF'
Mods=ConfigurableHunger
WorkshopItems=
Map=Muldraugh, KY
Public=false
PauseEmpty=false
EOF

echo "Work dir: $WORK"
echo "Starting server (log: $LOG)..."
setsid "$PZ_DIR/start-server.sh" -cachedir="$WORK" -servername hungertest \
    -adminusername admin -adminpassword selftest -ip 127.0.0.1 -nosteam \
    > "$LOG" 2>&1 < /dev/null &
PGID=$!
trap 'kill -TERM -- "-$PGID" 2>/dev/null || true' EXIT

for ((i = 0; i < TIMEOUT_SECS; i++)); do
    if grep -q "\[ConfigurableHunger-selftest\] DONE" "$LOG" 2>/dev/null; then break; fi
    if ! kill -0 "$PGID" 2>/dev/null; then echo "Server exited early." >&2; break; fi
    sleep 1
done

echo
grep -E "\[ConfigurableHunger(-selftest)?\]" "$LOG" || echo "No mod output found."
echo
echo "Lua errors mentioning the mod:"
grep -inE "error|exception" "$LOG" | grep -i "configurablehunger" || echo "  none"

grep -qE "\[ConfigurableHunger-selftest\] DONE [0-9]+ passed, 0 failed" "$LOG"
