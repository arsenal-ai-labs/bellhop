#!/usr/bin/env bash
# Builds BellHop.app with plain swiftc (works with only the Xcode Command Line Tools, or with Xcode).
#   scripts/build.sh                  # build for this Mac -> build/BellHop.app
#   scripts/build.sh test             # run core unit tests
#   scripts/build.sh install          # build + copy to ~/Applications and relaunch
#   scripts/build.sh dmg              # universal (arm64 + x86_64), ad-hoc signed -> build/BellHop-<version>.dmg
#   scripts/build.sh icon [palette]   # regenerate icon assets in Resources/ (default: aurora)
# Env:
#   SIGN_ID   codesigning identity (default: "BellHop Dev" if in keychain, else ad-hoc; dmg is always ad-hoc)
#   VERSION   marketing version, e.g. 0.2.0 (default: from Resources/Info.plist; a leading "v" is stripped)
#   ARCHS     space-separated architectures (default: this Mac's; dmg: "arm64 x86_64")
set -euo pipefail
cd "$(dirname "$0")/.."

CMD="${1:-build}"

# Pick an SDK the installed compiler can read. Newer Command Line Tools SDKs can outpace swiftc,
# so prefer a concrete 26.x/15.x CLT SDK; otherwise use whatever xcrun reports (e.g. Xcode on CI).
if [[ -z "${SDKROOT:-}" ]]; then
  for sdk in /Library/Developer/CommandLineTools/SDKs/MacOSX15*.sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26*.sdk; do
    if [[ -d "$sdk" && ! -L "$sdk" ]]; then SDKROOT="$sdk"; fi
  done
  : "${SDKROOT:=$(xcrun --sdk macosx --show-sdk-path)}"
  export SDKROOT
fi

OUT=build
OBJ=$OUT/obj
mkdir -p "$OBJ"
HOST_ARCH="$(uname -m)"
if [[ "$CMD" == "dmg" ]]; then ARCHS="${ARCHS:-arm64 x86_64}"; else ARCHS="${ARCHS:-$HOST_ARCH}"; fi

flags() { echo -sdk "$SDKROOT" -target "$1-apple-macos13.0" -swift-version 5; }

build_core() { # <arch>
  local a="$1" o="$OBJ/$1"
  mkdir -p "$o"
  # shellcheck disable=SC2046
  swiftc $(flags "$a") -O -parse-as-library -module-name BellHopCore \
    -emit-module -emit-module-path "$o/BellHopCore.swiftmodule" \
    -emit-library -static -o "$o/libBellHopCore.a" \
    Sources/BellHopCore/*.swift
}

build_app_binary() { # <arch>
  local a="$1" o="$OBJ/$1"
  build_core "$a"
  # shellcheck disable=SC2046
  swiftc $(flags "$a") -O -parse-as-library -module-name BellHop -I "$o" -L "$o" -lBellHopCore \
    -framework ApplicationServices -framework AVFoundation -framework ServiceManagement \
    Sources/BellHop/*.swift -o "$o/BellHop"
}

case "$CMD" in
  test)
    build_core "$HOST_ARCH"
    # shellcheck disable=SC2046
    swiftc $(flags "$HOST_ARCH") -Onone -I "$OBJ/$HOST_ARCH" -L "$OBJ/$HOST_ARCH" -lBellHopCore \
      Tests/Runner/main.swift Tests/BellHopCoreTests/*.swift -o "$OBJ/tests"
    exec "$OBJ/tests"
    ;;
  icon)
    # Regenerate Resources/AppIcon.icns, MenuBarIcon*.png and logo.png from scripts/icon/*.swift.
    # shellcheck disable=SC2046
    swiftc $(flags "$HOST_ARCH") -O scripts/icon/*.swift -o "$OBJ/make_icon"
    "$OBJ/make_icon" build "${2:-aurora}" Resources
    exit 0
    ;;
  build|install|dmg) ;;
  *) echo "unknown command: $CMD" >&2; exit 2 ;;
esac

# --- Binary (one per arch, merged into a universal binary when needed) ---
bins=()
for a in $ARCHS; do
  build_app_binary "$a"
  bins+=("$OBJ/$a/BellHop")
done
if [[ ${#bins[@]} -gt 1 ]]; then lipo -create "${bins[@]}" -output "$OBJ/BellHop"; else cp "${bins[0]}" "$OBJ/BellHop"; fi

# --- Bundle ---
APP=$OUT/BellHop.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$OBJ/BellHop" "$APP/Contents/MacOS/BellHop"
cp Resources/Info.plist "$APP/Contents/Info.plist"
for f in AppIcon.icns MenuBarIcon.png MenuBarIcon@2x.png; do
  if [[ -f "Resources/$f" ]]; then cp "Resources/$f" "$APP/Contents/Resources/"; fi
done

PLIST="$APP/Contents/Info.plist"
VERSION="${VERSION:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")}"
VERSION="${VERSION#v}"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$PLIST"

# --- Signing ---
if [[ "$CMD" == "dmg" ]]; then
  SIGN_ID="-"   # distributable builds are ad-hoc signed (no Developer ID yet)
elif [[ -z "${SIGN_ID:-}" ]] && security find-identity -p codesigning 2>/dev/null | grep -q '"BellHop Dev"'; then
  SIGN_ID="BellHop Dev"
fi
codesign --force --timestamp=none -s "${SIGN_ID:--}" "$APP"
SIGNED_AS="${SIGN_ID:--}"; [[ "$SIGNED_AS" == "-" ]] && SIGNED_AS="ad-hoc"
echo "Built $APP $VERSION ($BUILD_NUMBER) [$(lipo -archs "$APP/Contents/MacOS/BellHop")] signed: $SIGNED_AS"

# --- Install / package ---
if [[ "$CMD" == "install" ]]; then
  pkill -x BellHop || true
  mkdir -p ~/Applications
  rm -rf ~/Applications/BellHop.app
  cp -R "$APP" ~/Applications/
  open ~/Applications/BellHop.app
  echo "Installed to ~/Applications/BellHop.app"
fi

if [[ "$CMD" == "dmg" ]]; then
  DMG="$OUT/BellHop-$VERSION.dmg"
  STAGE="$OUT/dmg-stage"
  rm -rf "$STAGE" "$DMG"
  mkdir -p "$STAGE"
  cp -R "$APP" "$STAGE/"
  ln -s /Applications "$STAGE/Applications"
  hdiutil create -quiet -volname "BellHop $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG"
  rm -rf "$STAGE"
  (cd "$OUT" && shasum -a 256 "$(basename "$DMG")" > "$(basename "$DMG").sha256")
  echo "Packaged $DMG"
  cat "$DMG.sha256"
fi
