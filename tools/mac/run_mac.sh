#!/bin/bash
# Builds the demo for macOS with Igor (VM) and runs its self-test in the logged-in desktop session:  bash tools/mac/run_mac.sh [work folder]
# Igor's last step, signing the .app, fails over SSH (the keychain is locked), but the game data is done by then and the
# runner needs only that.
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; N=GMSupabase; WORK="${1:-/tmp/gmsupabase}"
RT=$(ls -d /Users/Shared/GameMakerStudio2/Cache/runtimes/runtime-* | sort -V | tail -1)
UF=$(dirname "$(ls -t "$HOME/Library/Application Support/GameMakerStudio2"/*/licence.plist | head -1)")
BIN="$WORK/bin"; OUT="$WORK/out"; SAVE="$HOME/Library/Application Support/com.yoyogames.macyoyorunner"
rm -rf "${WORK:?}"; mkdir -p "$BIN" "$OUT" "$WORK/proj"; cp -R "$ROOT/source/GMSupabase_gml/." "$WORK/proj/"
if [ -n "${GMSUPABASE_KEY:-}" ]; then printf '%s' "$GMSUPABASE_KEY" > "$WORK/proj/datafiles/gmsupabase_test_key.txt"; perl -0pi -e 's/"IncludedFiles":\[/"IncludedFiles":[\n    {"\$GMIncludedFile":"","%Name":"gmsupabase_test_key.txt","CopyToMask":-1,"filePath":"datafiles","name":"gmsupabase_test_key.txt","resourceType":"GMIncludedFile","resourceVersion":"2.0",},/' "$WORK/proj/$N.yyp"; fi
(cd "$WORK" && "$RT/bin/igor/osx/arm64/Igor" -j=4 "--project=$WORK/proj/$N.yyp" --config=Default "--rp=$RT" "--uf=$UF" "--cache=$WORK/cache" "--temp=$WORK/temp" \
    "--of=$BIN/game.ios" "--tf=$BIN/game.zip" -r=VM -- mac PackageZip > "$OUT/igor.log" 2>&1)
[ -f "$BIN/assets/game.ios" ] || { echo "COMPILE FAILED"; grep -i error "$OUT/igor.log" | head -20; exit 1; }
cp "$BIN/assets/game.ios" "$BIN/game.ios"; DATA="$BIN/game.ios"
find "$HOME/Library/Application Support" -maxdepth 2 -name 'gmsupabase_autotest_*' -delete 2>/dev/null
open -n -a "$RT/mac/YoYo Runner.app" --env GMSUPABASE_AUTOTEST=1 --env GMSUPABASE_DEBUG="${GMSUPABASE_DEBUG:-0}" --stdout "$OUT/runner.log" --stderr "$OUT/runner.log" --args -game "$DATA"
for i in $(seq 1 "${SECONDS_MAX:-240}"); do sleep 1; LOG=$(find "$HOME/Library/Application Support" -maxdepth 2 -name gmsupabase_autotest_log.txt 2>/dev/null | head -1); [ -n "$LOG" ] && break; done
sleep 1; pkill -f "game $DATA"
[ -n "${LOG:-}" ] || { echo "NO LOG"; tail -30 "$OUT/runner.log"; exit 1; }
cp "$(dirname "$LOG")"/gmsupabase_autotest_* "$OUT/"; rm -f "$(dirname "$LOG")"/gmsupabase_autotest_*
cat "$OUT/gmsupabase_autotest_log.txt"
