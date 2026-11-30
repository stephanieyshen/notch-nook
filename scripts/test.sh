#!/usr/bin/env bash
# Run the tests. With only the Command Line Tools installed, SwiftPM doesn't pass the
# Swift Testing macro plugin to the compiler, so `swift test` alone fails with
# "plugin for module 'TestingMacros' not found". Point it at the plugin explicitly.
set -euo pipefail
cd "$(dirname "$0")/.."
PLUGINS="$(xcode-select -p)/usr/lib/swift/host/plugins/testing"
if [[ -d "$PLUGINS" ]]; then
  exec swift test -Xswiftc -plugin-path -Xswiftc "$PLUGINS" "$@"
fi
exec swift test "$@"
