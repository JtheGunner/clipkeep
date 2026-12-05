#!/usr/bin/env bash
# Assembles build/ClipKnot.app from the SwiftPM release build.
# A bundle is required for SMAppService (launch at login) and for notarization.
#
# Environment:
#   VERSION            marketing version (default 0.1.0)
#   BUILD_NUMBER       bundle version (default 1)
#   BUNDLE_ID          bundle identifier (default li.wuermli.clipknot). The sandbox build uses its
#                      own, so its preferences stay apart from the installed app.
#   APP_PATH           output bundle (default build/ClipKnot.app)
#   CODESIGN_IDENTITY  signing identity, e.g. "Developer ID Application: Name (TEAMID)".
#                      Default: the identity "Clipkeep Local Signing" if
#                      ./scripts/create-signing-identity.sh has created it, else "-" (ad hoc).
#                      An ad-hoc signature changes with every build, so macOS asks for the
#                      Keychain approval and the privacy grants again after each one.
#   APP_INTENTS        0 leaves out the App Intents metadata, so the bundle offers no actions to
#                      the Shortcuts app (default 1)
#   REQUIRE_APP_INTENTS
#                      non-empty: fail instead of building a bundle without that metadata
#
# The metadata is written by appintentsmetadataprocessor, which ships with Xcode only. Without it
# the build continues with a notice. See docs/app-intents-spike.md.
set -euo pipefail

cd "$(dirname "$0")/.."

processor=""
xcode_build=""
if [[ "${APP_INTENTS:-1}" != 0 ]]; then
  if ! processor="$(xcrun --find appintentsmetadataprocessor 2>/dev/null)" ||
    ! xcode_build="$(xcodebuild -version 2>/dev/null | awk '/^Build version/ {print $3}')" ||
    [[ -z "$xcode_build" ]]; then
    processor=""
    echo "Notice: Xcode is not available, so this build has no actions for the Shortcuts app." >&2
  fi
fi
if [[ -z "$processor" && -n "${REQUIRE_APP_INTENTS:-}" ]]; then
  echo "The App Intents metadata is required, but it cannot be generated." >&2
  exit 1
fi

bin_dir="$(swift build -c release --show-bin-path)"
# The processor reads the constant values the compiler gathers. The "swiftbuild" build system
# (output below out/Products) emits them by itself, the older native one only when asked.
swift_flags=()
if [[ -n "$processor" && "$bin_dir" != */out/Products/* ]]; then
  swift_flags=(-Xswiftc -emit-const-values
    -Xswiftc -Xfrontend -Xswiftc -const-gather-protocols-file
    -Xswiftc -Xfrontend -Xswiftc "$PWD/Resources/appintents-const-protocols.json")
fi
swift build -c release ${swift_flags[@]+"${swift_flags[@]}"}
app="${APP_PATH:-build/ClipKnot.app}"
bundle_id="${BUNDLE_ID:-li.wuermli.clipknot}"
version="${VERSION:-0.1.0}"
build_number="${BUILD_NUMBER:-1}"
local_identity="Clipkeep Local Signing"
identity="${CODESIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
  if security find-identity -v -p codesigning | grep -qF "\"$local_identity\""; then
    identity="$local_identity"
  else
    identity="-"
  fi
fi

rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$bin_dir/ClipKnot" "$app/Contents/MacOS/ClipKnot"

# SwiftPM stamps the binary as linked against the deployment target's SDK (14.0). macOS then runs
# the app in compatibility mode with the old control look. Stamp the SDK that built it instead,
# keeping the minimum OS version.
sdk_version="$(xcrun --show-sdk-version)"
vtool -set-build-version macos 14.0 "$sdk_version" -replace \
  -output "$app/Contents/MacOS/ClipKnot" "$app/Contents/MacOS/ClipKnot"

# The command-line tool for the scriptable interface. It sits in Contents/Helpers, not in
# Contents/MacOS: "clipknot" and "ClipKnot" would be the same file name on a case-insensitive
# volume. It links only system libraries, so it needs no framework and no rpath. The deep
# signature below covers it.
helper="$app/Contents/Helpers/clipknot"
mkdir -p "$app/Contents/Helpers"
cp "$bin_dir/clipknot-cli" "$helper"
vtool -set-build-version macos 14.0 "$sdk_version" -replace -output "$helper" "$helper"

# SQLCipher ships as a dynamic framework that the executable loads through @rpath.
mkdir -p "$app/Contents/Frameworks"
cp -R "$bin_dir/SQLCipher.framework" "$app/Contents/Frameworks/"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$app/Contents/MacOS/ClipKnot"

# The app icon (Finder, Launchpad, dialogs, notifications) and the menu bar icon (a template image
# the app loads from Contents/Resources).
resources="$app/Contents/Resources"
mkdir -p "$resources"
cp assets/logo/clipknot.icns "$resources/ClipKnot.icns"
cp assets/logo/png/clipknot-menubar.png assets/logo/png/clipknot-menubar@2x.png "$resources/"

# The metadata of the Shortcuts actions. It is a resource of the bundle, so it goes in before
# signing.
if [[ -n "$processor" ]]; then
  arch="$(uname -m)"
  if [[ "$bin_dir" == */out/Products/* ]]; then
    const_values="$(find "${bin_dir%/Products/*}/Intermediates.noindex" \
      -path "*/Release/*/Objects-normal/$arch/ClipKnot-primary.swiftconstvalues")"
  else
    const_values="$bin_dir/ClipKnot.build/ClipKnot.swiftconstvalues"
  fi
  if [[ ! -s "$const_values" ]]; then
    echo "The build left no constant values for the ClipKnot module." >&2
    exit 1
  fi
  lists="$(mktemp -d)"
  trap 'rm -rf "$lists"' EXIT
  find "$PWD/Sources/ClipKnot" -name '*.swift' | sort > "$lists/sources"
  echo "$const_values" > "$lists/const-values"
  "$processor" \
    --output "$resources" \
    --toolchain-dir "${processor%/usr/bin/*}" \
    --module-name ClipKnot \
    --sdk-root "$(xcrun --sdk macosx --show-sdk-path)" \
    --xcode-version "$xcode_build" \
    --platform-family macOS \
    --deployment-target 14.0 \
    --target-triple "$arch-apple-macos14.0" \
    --source-file-list "$lists/sources" \
    --swift-const-vals-list "$lists/const-values"
fi

cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>$bundle_id</string>
  <key>CFBundleName</key><string>ClipKnot</string>
  <key>CFBundleExecutable</key><string>ClipKnot</string>
  <key>CFBundleIconFile</key><string>ClipKnot</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$build_number</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSAppleEventsUsageDescription</key><string>ClipKnot liest die Adresse des aktiven Browser-Tabs, um Kopien dem Kontext zuzuordnen.</string>
</dict>
</plist>
PLIST
if [[ "$identity" == Developer\ ID\ Application:* ]]; then
  # Hardened runtime and a secure timestamp are required for notarization.
  allowed_entitlements="com.apple.security.automation.apple-events"
  codesign --force --deep --options runtime --timestamp \
    --entitlements Resources/ClipKnot.entitlements --sign "$identity" "$app"
else
  # Ad hoc or a self-signed identity. The hardened runtime makes dyld ignore DYLD_INSERT_LIBRARIES,
  # so another process cannot have its code loaded that way. These identities have no team
  # identifier, so the library validation that comes with the runtime would refuse the embedded
  # SQLCipher framework; the entitlements of this branch switch it off. What that leaves open: a
  # library put in the place of one inside the bundle still loads. That needs no write access to the
  # installed app, because a changed copy of the bundle loads it as well. Check both with
  # ./scripts/check-injection.sh.
  # --deep gives the helper the same entitlements, although it needs none of them.
  allowed_entitlements="com.apple.security.automation.apple-events
com.apple.security.cs.disable-library-validation"
  codesign --force --deep --options runtime \
    --entitlements Resources/ClipKnot-SelfSigned.entitlements --sign "$identity" "$app"
fi

# Neither protection shows when it is missing, so check the signatures instead of trusting the
# options above: the hardened runtime on both executables, and no entitlement beyond the ones named
# here, whatever the entitlements files say.
for signed in "$app" "$helper"; do
  details="$(codesign --display --verbose=2 "$signed" 2>&1)"
  if ! grep -qE 'flags=0x[0-9a-f]+\([^)]*runtime' <<< "$details"; then
    echo "The hardened runtime is missing on $signed." >&2
    exit 1
  fi
  granted="$(codesign --display --entitlements - --xml "$signed" 2>/dev/null |
    plutil -convert xml1 -o - -)"
  unwanted="$(sed -n 's/.*<key>\(.*\)<\/key>.*/\1/p' <<< "$granted" |
    grep -vxF "$allowed_entitlements" || true)"
  if [[ -n "$unwanted" ]]; then
    echo "Unwanted entitlements on $signed: $unwanted" >&2
    exit 1
  fi
done

# A bundle without its icons would still run, so check for them here instead of finding out in the
# menu bar. The signature seals them: this runs after signing and fails if a file is missing.
for resource in ClipKnot.icns clipknot-menubar.png clipknot-menubar@2x.png; do
  if [[ ! -s "$resources/$resource" ]]; then
    echo "The bundle is missing Contents/Resources/$resource." >&2
    exit 1
  fi
done
if [[ ! -x "$helper" ]]; then
  echo "The bundle is missing an executable Contents/Helpers/clipknot." >&2
  exit 1
fi
# The processor also succeeds when it finds nothing, so look for every action.
if [[ -n "$processor" ]]; then
  for action in SearchEntriesIntent ReadEntryIntent AddTextIntent CopyEntryIntent; do
    if ! plutil -extract "actions.$action" json -o /dev/null \
      "$resources/Metadata.appintents/extract.actionsdata"; then
      echo "The App Intents metadata is missing the action $action." >&2
      exit 1
    fi
  done
fi
codesign --verify --deep --strict "$app"
echo "Built $app (signed with: $identity)"
