#!/bin/bash
# Builds the SparkGridCore package for iPad, so a Mac-only change can't break the iPad
# version without anyone noticing (Nov 21), and runs the engine tests on an iPad simulator
# when one is installed (EngineTests scheme, Nov 23). Exit 10 when this Mac has no iOS SDK.
# The simulator test build compiles the same package for iPad, so the separate device build
# runs only when no iPad simulator is installed (Dec 4).
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
dd="$(mktemp -d "${SPARK_GRID_CI_TMP:-/tmp}/spark-grid-ci-ios.XXXXXX")"

cleanup() {
  rm -rf "$dd"
}
trap cleanup EXIT

if ! xcrun --sdk iphoneos --show-sdk-path >/dev/null 2>&1; then
  echo "No iOS SDK on this Mac."
  exit 10
fi

cd "$root/Packages/SparkGridCore"

# The first available iPad simulator; none means build only.
ipad="$(xcrun simctl list devices available 2>/dev/null |
  sed -n 's/^ *iPad[^(]*(.*) (\([0-9A-F-]\{36\}\)) (.*$/\1/p' | head -1)"
if [[ -z "$ipad" ]]; then
  xcodebuild \
    -scheme SparkGridCore \
    -destination 'generic/platform=iOS' \
    -derivedDataPath "$dd" \
    -quiet \
    build
  echo "No iPad simulator; built for iPad without running the tests."
  exit 0
fi
xcodebuild \
  -scheme EngineTests \
  -destination "platform=iOS Simulator,id=$ipad" \
  -derivedDataPath "$dd" \
  -quiet \
  test
