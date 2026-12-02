#!/usr/bin/env bash
# Runs ClipKnot as a throwaway sandbox: its own data directory, no Keychain (no password prompts),
# demo data, and preferences apart from the installed app. The real data is never touched.
#
#   ./scripts/sandbox.sh start [--fresh]   build the sandbox app and start it
#   ./scripts/sandbox.sh stop              quit the sandbox app
#   ./scripts/sandbox.sh area <1-7>        select a sidebar area (1 Zwischenablage ... 7 Einstellungen);
#                                          needs Accessibility permission for the terminal
#   ./scripts/sandbox.sh click <title>     press the button with this title in the front window
#                                          (needs Accessibility permission for the terminal)
#   ./scripts/sandbox.sh shot <name>       save a screenshot of the main window to the
#                                          screenshots directory (needs Screen Recording
#                                          permission for the terminal)
#   ./scripts/sandbox.sh shots <name>      save a screenshot of every window of the sandbox app
#                                          (main window, palette, notes, dialogs) as <name>-N.png
#
# Environment: SANDBOX_DIR (default build/sandbox/data), SHOT_DIR (default build/sandbox/shots),
# SANDBOX_APP_INTENTS (1 gives the sandbox app its own actions in the Shortcuts app, default 0).
# Careful: an action that starts the sandbox app does not set CLIPKNOT_SANDBOX_DIR, so that
# instance opens the real data. Run such actions only while the sandbox is running.
set -euo pipefail

cd "$(dirname "$0")/.."
root="$PWD/build/sandbox"
data="${SANDBOX_DIR:-$root/data}"
shots="${SHOT_DIR:-$root/shots}"
app="$root/ClipKnot-Sandbox.app"

# The data directory is deleted by --fresh and handed to the app: it must be a real absolute path.
if [[ "$data" != /* || "$data" == "/" ]]; then
  echo "SANDBOX_DIR must be an absolute path, got: $data" >&2
  exit 2
fi
bundle_id="li.wuermli.clipknot.sandbox"

stop_app() {
  pkill -f "$app/Contents/MacOS/ClipKnot" 2>/dev/null || true
}

case "${1:-}" in
  start)
    stop_app
    if [[ "${2:-}" == "--fresh" && -e "$data" ]]; then
      # Only a directory this script created (it holds the sandbox key) is ever deleted.
      if [[ ! -f "$data/database.key" ]]; then
        echo "Refusing to delete $data: it is not a sandbox data directory." >&2
        exit 1
      fi
      rm -rf "$data"
    fi
    mkdir -p "$root"
    APP_PATH="$app" BUNDLE_ID="$bundle_id" CODESIGN_IDENTITY=- \
      APP_INTENTS="${SANDBOX_APP_INTENTS:-0}" REQUIRE_APP_INTENTS= ./scripts/bundle-app.sh
    open -n "$app" --env CLIPKNOT_SANDBOX_DIR="$data"
    ;;
  stop)
    stop_app
    ;;
  area)
    number="${2:?usage: sandbox.sh area <1-7>}"
    [[ "$number" =~ ^[1-7]$ ]] || { echo "The area is a number from 1 to 7." >&2; exit 2; }
    pid="$(pgrep -f "$app/Contents/MacOS/ClipKnot" | head -1)"
    [[ -n "$pid" ]] || { echo "The sandbox app is not running." >&2; exit 1; }
    osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to set frontmost to true" \
      -e "tell application \"System Events\" to keystroke \"$number\" using command down"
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
  click)
    title="${2:?usage: sandbox.sh click <title>}"
    pid="$(pgrep -f "$app/Contents/MacOS/ClipKnot" | head -1)"
    [[ -n "$pid" ]] || { echo "The sandbox app is not running." >&2; exit 1; }
    osascript - "$pid" "$title" <<'APPLESCRIPT'
on run argv
  set targetPid to (item 1 of argv) as integer
  set wanted to item 2 of argv
  tell application "System Events"
    set proc to first process whose unix id is targetPid
    set frontmost of proc to true
    repeat with w in windows of proc
      set elements to entire contents of w
      repeat with e in elements
        try
          if (role of e) is "AXButton" and (title of e) is wanted then
            click e
            return "clicked"
          end if
        end try
      end repeat
    end repeat
  end tell
  return "no button with this title"
end run
APPLESCRIPT
    ;;
  shots)
    name="${2:?usage: sandbox.sh shots <name>}"
    mkdir -p "$shots"
    pid="$(pgrep -f "$app/Contents/MacOS/ClipKnot" | head -1)"
    [[ -n "$pid" ]] || { echo "The sandbox app is not running." >&2; exit 1; }
    index=0
    for window_id in $(osascript -l JavaScript -e '
      ObjC.import("CoreGraphics");
      const list = ObjC.deepUnwrap(ObjC.castRefToObject($.CGWindowListCopyWindowInfo(1, 0)));
      list.filter(x => x.kCGWindowOwnerPID === '"$pid"' && x.kCGWindowBounds.Width > 100 && x.kCGWindowBounds.Height > 40).map(x => x.kCGWindowNumber).join(" ")'); do
      index=$((index + 1))
      screencapture -x -l "$window_id" "$shots/$name-$index.png"
      echo "$shots/$name-$index.png"
    done
    ;;
  *)
    echo "usage: $0 start [--fresh] | stop | area <1-7> | click <title> | shot <name> | shots <name>" >&2
    exit 2
    ;;
esac
