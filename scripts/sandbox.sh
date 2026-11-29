#!/usr/bin/env bash
# Runs ClipKnot as a throwaway sandbox: its own data directory, no Keychain (no password prompts),
# demo data, and preferences apart from the installed app. The real data is never touched.
#
#   ./scripts/sandbox.sh start [--fresh]   build the sandbox app and start it
#   ./scripts/sandbox.sh stop              quit the sandbox app
#   ./scripts/sandbox.sh shot <name>       save a screenshot of the sandbox window to the
#                                          screenshots directory (needs Screen Recording
#                                          permission for the terminal)
#
# Environment: SANDBOX_DIR (default build/sandbox/data), SHOT_DIR (default build/sandbox/shots).
set -euo pipefail

cd "$(dirname "$0")/.."
root="$PWD/build/sandbox"
data="${SANDBOX_DIR:-$root/data}"
shots="${SHOT_DIR:-$root/shots}"
app="$root/ClipKnot-Sandbox.app"
bundle_id="li.wuermli.clipknot.sandbox"

stop_app() {
  pkill -f "$app/Contents/MacOS/ClipKnot" 2>/dev/null || true
}

case "${1:-}" in
  start)
    stop_app
    [[ "${2:-}" == "--fresh" ]] && rm -rf "$data"
    mkdir -p "$root"
    APP_PATH="$app" BUNDLE_ID="$bundle_id" CODESIGN_IDENTITY=- ./scripts/bundle-app.sh
    open -n "$app" --env CLIPKNOT_SANDBOX_DIR="$data"
    ;;
  stop)
    stop_app
    ;;
  shot)
    name="${2:?usage: sandbox.sh shot <name>}"
    mkdir -p "$shots"
    # Match by process: the installed ClipKnot may run at the same time under the same name.
    pid="$(pgrep -f "$app/Contents/MacOS/ClipKnot" | head -1)"
    [[ -n "$pid" ]] || { echo "The sandbox app is not running." >&2; exit 1; }
    window_id="$(osascript -l JavaScript -e '
      ObjC.import("CoreGraphics");
      const list = ObjC.deepUnwrap(ObjC.castRefToObject($.CGWindowListCopyWindowInfo(1, 0)));
      const w = list.find(x => x.kCGWindowOwnerPID === '"$pid"' && x.kCGWindowLayer === 0 && x.kCGWindowBounds.Width > 200);
      w ? String(w.kCGWindowNumber) : "";')"
    [[ -n "$window_id" ]] || { echo "No sandbox window found." >&2; exit 1; }
    screencapture -x -l "$window_id" "$shots/$name.png"
    echo "$shots/$name.png"
    ;;
  *)
    echo "usage: $0 start [--fresh] | stop | shot <name>" >&2
    exit 2
    ;;
esac
