#!/usr/bin/env bash
# Checks whether foreign code can be injected into a TEST build of ClipKnot. Run it by hand; CI does
# not run it.
#
#   APP_PATH=build/injection-test/ClipKnot.app BUNDLE_ID=li.wuermli.clipknot.sandbox \
#     CODESIGN_IDENTITY=- APP_INTENTS=0 ./scripts/bundle-app.sh
#   CLIPKNOT_SANDBOX_DIR="$(mktemp -d)/data" ./scripts/check-injection.sh build/injection-test/ClipKnot.app
#
# usage: check-injection.sh [--replace-framework] <bundle.app>
#
# Without an option it starts the app with DYLD_INSERT_LIBRARIES pointing at a small library. With
# --replace-framework it copies the bundle to a temporary directory, puts that library in the place
# of SQLCipher.framework in the copy and starts the copy. The library only writes a marker file and
# ends the process before any code of the app runs.
#
# When the code does not get in, the app starts as a sandbox. The script then checks that it loaded
# SQLCipher and created an encrypted database, and stops it. The app records what is copied while it
# runs, so CLIPKNOT_SANDBOX_DIR must name a directory that is empty or does not exist; the script
# deletes it when it is done.
#
# Exit codes: 0 the code did not run and the app works, 1 the injected code ran, 2 refused or wrong
# usage, 3 no verdict.
set -euo pipefail

refuse() {
  echo "check-injection: $1" >&2
  exit 2
}

no_verdict() {
  echo "check-injection: no verdict: $1" >&2
  exit 3
}

usage="usage: check-injection.sh [--replace-framework] <bundle.app>"
replace_framework=""
if [[ "${1:-}" == "--replace-framework" ]]; then
  replace_framework=1
  shift
fi
[[ $# -eq 1 ]] || refuse "$usage"

data="${CLIPKNOT_SANDBOX_DIR:-}"
[[ -n "$data" ]] || refuse "set CLIPKNOT_SANDBOX_DIR to a temporary directory; without it the app opens the real data."
[[ "$data" == /?* ]] || refuse "CLIPKNOT_SANDBOX_DIR must be an absolute path."
if [[ -e "$data" || -L "$data" ]]; then
  [[ -d "$data" && ! -L "$data" && -z "$(ls -A "$data")" ]] ||
    refuse "CLIPKNOT_SANDBOX_DIR must be empty or not exist, because it is deleted afterwards: $data"
fi

[[ -d "$1" ]] || refuse "not a bundle: $1"
bundle="$(cd "$1" && pwd -P)"
# The file system ignores case, so the comparison does too.
case "$(tr '[:upper:]' '[:lower:]' <<< "$bundle/")" in
  */applications/*) refuse "refusing a bundle in an Applications folder: $bundle" ;;
esac
binary="$bundle/Contents/MacOS/ClipKnot"
[[ -f "$binary" && -x "$binary" ]] || refuse "no executable Contents/MacOS/ClipKnot in $bundle"
[[ ! -L "$binary" && "$(cd "$(dirname "$binary")" && pwd -P)" == "$bundle/Contents/MacOS" ]] ||
  refuse "the executable must lie inside the bundle, not behind a link."
bundle_id="$(plutil -extract CFBundleIdentifier raw -o - "$bundle/Contents/Info.plist")" ||
  refuse "the bundle has no identifier."
[[ "$bundle_id" != "li.wuermli.clipknot" ]] ||
  refuse "build the test bundle with its own BUNDLE_ID, not the one of the installed app."

work="$(cd "$(mktemp -d)" && pwd -P)"
pid=""

stop_app() {
  [[ -n "$pid" ]] || return 0
  kill "$pid" 2>/dev/null || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    kill -0 "$pid" 2>/dev/null || break
    sleep 0.5
  done
  kill -9 "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
  pid=""
}

cleanup() {
  stop_app
  rm -rf "$work" "$data"
}
trap cleanup EXIT
trap 'exit 3' INT TERM HUP

cat > "$work/marker.c" <<'C'
#include <fcntl.h>
#include <stdlib.h>
#include <unistd.h>

__attribute__((constructor)) static void leave_marker(void) {
  const char *path = getenv("INJECTION_MARKER");
  if (path != NULL) {
    int file = open(path, O_WRONLY | O_CREAT, 0600);
    if (file >= 0) close(file);
  }
  _exit(0);
}
C
printf 'int main(void) { return 0; }\n' > "$work/control.c"

arch="$(uname -m)"
marker="$work/marker"
xcrun clang -arch "$arch" -dynamiclib "$work/marker.c" -o "$work/marker.dylib"

# Without this control a broken test library would look like a protected app.
xcrun clang -arch "$arch" "$work/control.c" -o "$work/control"
DYLD_INSERT_LIBRARIES="$work/marker.dylib" INJECTION_MARKER="$marker" "$work/control"
[[ -e "$marker" ]] || no_verdict "the test library does not run even in an unprotected program."
rm "$marker"

if [[ -n "$replace_framework" ]]; then
  ditto "$bundle" "$work/copy.app"
  framework="$work/copy.app/Contents/Frameworks/SQLCipher.framework/Versions/A"
  [[ -f "$framework/SQLCipher" ]] || no_verdict "the bundle has no SQLCipher.framework."
  # The replacement passes every symbol on to the original, so the app can still be linked to it.
  mv "$framework/SQLCipher" "$framework/SQLCipher-original"
  install_name_tool -id @rpath/SQLCipher.framework/Versions/A/SQLCipher-original \
    "$framework/SQLCipher-original" 2>/dev/null
  codesign --force --sign - "$framework/SQLCipher-original" 2>/dev/null
  xcrun clang -arch "$arch" -dynamiclib "$work/marker.c" -o "$framework/SQLCipher" \
    -install_name @rpath/SQLCipher.framework/Versions/A/SQLCipher \
    -compatibility_version 1 -current_version 9999 \
    -Wl,-rpath,@loader_path -Wl,-reexport_library,"$framework/SQLCipher-original"
  binary="$work/copy.app/Contents/MacOS/ClipKnot"
  echo "Starting a copy of the bundle with a replaced SQLCipher.framework."
  CLIPKNOT_SANDBOX_DIR="$data" INJECTION_MARKER="$marker" "$binary" > "$work/app.log" 2>&1 &
else
  echo "Starting the app with DYLD_INSERT_LIBRARIES."
  CLIPKNOT_SANDBOX_DIR="$data" INJECTION_MARKER="$marker" \
    DYLD_INSERT_LIBRARIES="$work/marker.dylib" "$binary" > "$work/app.log" 2>&1 &
fi
pid=$!

database="$data/clipknot.db"
for _ in $(seq 1 60); do
  [[ ! -e "$marker" && ! -s "$database" ]] || break
  kill -0 "$pid" 2>/dev/null || break
  sleep 0.5
done

if [[ -e "$marker" ]]; then
  echo "INJECTED: the foreign code ran inside the process of the app."
  exit 1
fi
if ! kill -0 "$pid" 2>/dev/null; then
  cat "$work/app.log" >&2
  no_verdict "the app ended without running the foreign code."
fi
[[ -s "$database" ]] || no_verdict "the app runs but created no database in the sandbox directory."

# Give the app time to finish opening, so a crash right after the start does not pass.
sleep 3
kill -0 "$pid" 2>/dev/null || no_verdict "the app ended shortly after creating its database."
[[ ! -e "$marker" ]] || { echo "INJECTED: the foreign code ran inside the process of the app."; exit 1; }
open_files="$(lsof -p "$pid" 2>/dev/null || true)"
grep -qF "/Contents/Frameworks/SQLCipher.framework/" <<< "$open_files" ||
  no_verdict "the app runs without having loaded the bundled SQLCipher."
[[ "$(head -c 15 "$database")" != "SQLite format 3" ]] ||
  no_verdict "the database is not encrypted."

echo "BLOCKED: the foreign code did not run."
echo "The app started as a sandbox, loaded the bundled SQLCipher and created an encrypted database."
