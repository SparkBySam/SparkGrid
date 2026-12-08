#!/bin/bash
# Commit gate. Every stage must pass, and the gate stops at the first failure.
# lint, format, layers, privacy-assets and the package build run side by side;
# then ledger and fuzz; then KPI runs beside the app and iPad builds. Each stage prints one line with its time.
# Exit 10 from a stage is a documented skip, not a weakened check.
# A local KPI skip is a failure. Hosted CI may still skip that stage.
# Each run gets its own folder under /tmp (SPARK_GRID_CI_TMP) for logs and
# derived data, so two runs on one Mac do not clash. It is deleted on exit.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

now() {
  perl -MTime::HiRes=time -e 'printf "%.6f", time'
}
since() {
  perl -MTime::HiRes=time -e 'printf "%.1f", time - $ARGV[0]' "$1"
}
started="$(now)"

ci_tmp="$(mktemp -d /tmp/spark-grid-ci.XXXXXX)"
export SPARK_GRID_CI_TMP="$ci_tmp"
bg_pids=()

# Stops a background stage and everything it started (swift build, xcodebuild).
kill_tree() {
  local pid="$1" child
  for child in $(pgrep -P "$pid" 2>/dev/null || true); do
    kill_tree "$child"
  done
  kill "$pid" 2>/dev/null || true
}

cleanup_ci() {
  local pid
  for pid in "${bg_pids[@]+"${bg_pids[@]}"}"; do
    kill_tree "$pid"
  done
  wait 2>/dev/null || true
  rm -rf "$ci_tmp"
}
trap cleanup_ci EXIT

hosted_ci() {
  [[ -n "${CI:-}" || -n "${SPARK_GRID_CI:-}" ]]
}

# Runs one stage into its own log and records its exit code and time.
exec_stage() {
  local name="$1"
  shift
  local t0 code
  t0="$(now)"
  set +e
  "$@" >"$ci_tmp/$name.log" 2>&1
  code=$?
  set -e
  since "$t0" >"$ci_tmp/$name.time"
  echo "$code" >"$ci_tmp/$name.code"
}

fail_gate() {
  local name="$1"
  cat "$ci_tmp/$name.log" >&2
  echo "$name: FAIL ($(cat "$ci_tmp/$name.time")s)"
  echo "FAIL ($(since "$started")s)"
  exit 1
}

# Prints the stage's line and stops the gate when it failed.
report_stage() {
  local name="$1"
  local code secs reason
  code="$(cat "$ci_tmp/$name.code")"
  secs="$(cat "$ci_tmp/$name.time")"
  if [[ "$code" -eq 0 ]]; then
    echo "$name: PASS (${secs}s)"
  elif [[ "$code" -eq 10 ]]; then
    if [[ "$name" == "kpi" ]] && ! hosted_ci; then
      fail_gate "$name"
    fi
    reason="$(tr '\n' ' ' <"$ci_tmp/$name.log" | sed 's/[[:space:]]*$//')"
    echo "$name: SKIP ${reason} (${secs}s)"
  else
    fail_gate "$name"
  fi
}

run_stage() {
  exec_stage "$@"
  report_stage "$1"
}

start_stage() {
  exec_stage "$@" &
  bg_pids+=("$!")
}

privacy_and_assets() {
  set +e
  "$root/scripts/check-privacy.sh"
  local privacy=$?
  "$root/scripts/check-assets.sh"
  local assets=$?
  set -e
  [[ "$privacy" -eq 0 && "$assets" -eq 0 ]]
}

# End of a phase and before a merge. The pre-commit hook runs this when a
# staged path is under Packages/SparkGridCore/Sources other than Rendering,
# under corpus, or is scripts/check-kpi.sh.
kpi_stage() {
  "$root/scripts/check-kpi.sh"
}

# The quick checks need no build, so they run while the package builds.
start_stage lint "$root/scripts/lint.sh"
start_stage format "$root/scripts/check-format.sh"
start_stage layers "$root/scripts/check-layers.sh"
start_stage privacy-assets privacy_and_assets
start_stage package "$root/scripts/check-package.sh" release
names=(lint format layers privacy-assets package)
for i in "${!names[@]}"; do
  wait "${bg_pids[$i]}" || true
  report_stage "${names[$i]}"
done
bg_pids=()

# ledger and fuzz reuse the package's debug build in .build, so they run before
# KPI starts and nothing else uses .build while KPI's swift run holds it.
run_stage ledger "$root/scripts/check-ledger.sh"
run_stage fuzz "$root/scripts/check-fuzz.sh"

# KPI runs on one core for about five minutes and needs only the package's
# release build, so it runs while the app and iPad builds use the other cores.
start_stage kpi kpi_stage
run_stage xcodebuild "$root/scripts/check-xcodebuild.sh"
run_stage ios-package "$root/scripts/check-ios-package.sh"
wait "${bg_pids[0]}" || true
bg_pids=()
report_stage kpi

echo "PASS ($(since "$started")s)"
