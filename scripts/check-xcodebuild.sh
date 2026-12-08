#!/bin/bash
# Release build of the app into a derived-data folder of this run, deleted when the stage ends.
# The app embeds the Quick Look extension (target dependency), so this one build also
# builds Spark Grid Quick Look in Release. A second Quick Look build in its own folder
# compiled everything again for nothing.
# Exit 10 when hosted CI does not have Xcode 27. That skip does not change
# the deployment target or the Swift language mode.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d "${SPARK_GRID_CI_TMP:-/tmp}/spark-grid-ci-app.XXXXXX")"
trap 'rm -rf "$work"' EXIT

if [[ -n "${CI:-}" ]]; then
  line="$(xcodebuild -version | awk 'NR==1 {print $2}')"
  major="${line%%.*}"
  if [[ -z "$major" || ! "$major" =~ ^[0-9]+$ ]]; then
    echo "xcodebuild: could not read the Xcode version" >&2
    exit 1
  fi
  if [[ "$major" -lt 27 ]]; then
    echo "Xcode ${line} is older than 27. Deployment target stays macOS 14.0. Swift stays 5.0."
    exit 10
  fi
fi

xcodebuild \
  -project "$root/Spark Grid.xcodeproj" \
  -scheme "Spark Grid" \
  -configuration Release \
  -destination "platform=macOS" \
  -derivedDataPath "$work" \
  CODE_SIGNING_ALLOWED=NO \
  build

appex="$(find "$work/Build/Products/Release" -maxdepth 5 -name 'Spark Grid Quick Look.appex' -path '*PlugIns*' | head -1)"
if [[ -z "$appex" ]]; then
  echo "xcodebuild: Spark Grid.app has no Spark Grid Quick Look.appex in PlugIns" >&2
  exit 1
fi
