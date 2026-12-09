#!/usr/bin/env bash
# Builds BellHop.app with only the Xcode Command Line Tools (no Xcode, no SwiftPM needed).
#   scripts/build.sh            # release build -> build/BellHop.app
#   scripts/build.sh test       # run core unit tests
#   scripts/build.sh install    # build + copy to ~/Applications and relaunch
#   scripts/build.sh icon [palette]  # regenerate icon assets in Resources/ (default: aurora)
# Env: SIGN_ID="<codesigning identity>" (default: "BellHop Dev" if present in keychain, else ad-hoc)
set -euo pipefail
cd "$(dirname "$0")/.."

# Pick an SDK the installed compiler can read (newer CLT SDKs can outpace swiftc).
if [[ -z "${SDKROOT:-}" ]]; then
  for sdk in /Library/Developer/CommandLineTools/SDKs/MacOSX15*.sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26*.sdk; do
    [[ -d "$sdk" && ! -L "$sdk" ]] && SDKROOT="$sdk"
  done
  export SDKROOT
fi

ARCH="$(uname -m)"
TARGET="${ARCH}-apple-macos13.0"
OUT=build
OBJ=$OUT/obj
mkdir -p "$OBJ"
FLAGS=(-sdk "$SDKROOT" -target "$TARGET" -swift-version 5)

build_core() {
  swiftc "${FLAGS[@]}" -O -parse-as-library -module-name BellHopCore \
    -emit-module -emit-module-path "$OBJ/BellHopCore.swiftmodule" \
    -emit-library -static -o "$OBJ/libBellHopCore.a" \
    Sources/BellHopCore/*.swift
}

if [[ "${1:-}" == "test" ]]; then
  build_core
  swiftc "${FLAGS[@]}" -Onone -I "$OBJ" -L "$OBJ" -lBellHopCore \
    Tests/Runner/main.swift Tests/BellHopCoreTests/*.swift -o "$OBJ/tests"
  exec "$OBJ/tests"
fi

if [[ "${1:-}" == "icon" ]]; then
  # Regenerate Resources/AppIcon.icns, MenuBarIcon*.png and logo.png from scripts/icon/*.swift.
  swiftc "${FLAGS[@]}" -O scripts/icon/*.swift -o "$OBJ/make_icon"
  "$OBJ/make_icon" build "${2:-aurora}" Resources
  exit 0
fi

build_core
swiftc "${FLAGS[@]}" -O -parse-as-library -module-name BellHop -I "$OBJ" -L "$OBJ" -lBellHopCore \
  -framework ApplicationServices -framework AVFoundation -framework ServiceManagement \
  Sources/BellHop/*.swift -o "$OBJ/BellHop"

APP=$OUT/BellHop.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$OBJ/BellHop" "$APP/Contents/MacOS/BellHop"
cp Resources/Info.plist "$APP/Contents/Info.plist"
for f in AppIcon.icns MenuBarIcon.png MenuBarIcon@2x.png; do
  if [[ -f "Resources/$f" ]]; then cp "Resources/$f" "$APP/Contents/Resources/"; fi
done

if [[ -z "${SIGN_ID:-}" ]] && security find-identity -p codesigning 2>/dev/null | grep -q '"BellHop Dev"'; then
  SIGN_ID="BellHop Dev"
fi
codesign --force --timestamp=none -s "${SIGN_ID:--}" "$APP"
echo "Built $APP (signed: ${SIGN_ID:-ad-hoc})"

if [[ "${1:-}" == "install" ]]; then
  pkill -x BellHop || true
  mkdir -p ~/Applications
  rm -rf ~/Applications/BellHop.app
  cp -R "$APP" ~/Applications/
  open ~/Applications/BellHop.app
  echo "Installed to ~/Applications/BellHop.app"
fi
