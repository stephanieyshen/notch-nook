#!/usr/bin/env bash
# Build Notch Nook and wrap it in a .app bundle (needed for the Spotify permission prompt).
# Usage: scripts/build-app.sh [debug|release]   (default: release)
#        scripts/build-app.sh --run              (release build, then restart the app)
set -euo pipefail
cd "$(dirname "$0")/.."

RUN=0
CONFIG=release
for arg in "$@"; do
  case "$arg" in
    --run) RUN=1 ;;
    debug|release) CONFIG="$arg" ;;
    *) echo "unknown argument: $arg" >&2; exit 2 ;;
  esac
done

swift build -c "$CONFIG"
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

APP="build/NotchNook.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN_DIR/NotchNook" "$APP/Contents/MacOS/NotchNook"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# Sign with the local identity from scripts/make-signing-identity.sh if it exists, so macOS keeps
# the app's permissions across rebuilds. Otherwise ad-hoc (permissions may reset each build).
if security find-identity -p codesigning 2>/dev/null | grep -q "Notch Nook Local"; then
  codesign --force --sign "Notch Nook Local" "$APP"
else
  codesign --force --sign - "$APP"
fi
echo "Built $APP"

if [[ $RUN == 1 ]]; then
  pkill -x NotchNook 2>/dev/null || true
  open "$APP"
fi
