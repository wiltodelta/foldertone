#!/bin/bash
# Run XCTest on a fresh Simulator without opening Simulator.app.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RUNNER="${IOS_UI_RUNNER:-$HOME/Documents/GitHub/claude-config/bin/ios-ui-test.py}"
# The runner's own default can be a device type the installed runtime cannot create (iPhone Duo
# on iOS 27.2); a later --device-type argument still overrides this one.
exec uv run --python 3.14 "$RUNNER" --project "$ROOT/Foldertone.xcodeproj" --scheme Foldertone \
  --device-type com.apple.CoreSimulator.SimDeviceType.iPhone-17 "$@"
