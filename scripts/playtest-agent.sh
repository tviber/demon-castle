#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
case_id= report= screenshots= gui=0
while (($#)); do
  case "$1" in
    --case) case_id="${2:?missing case}"; shift 2 ;;
    --report) report="${2:?missing path}"; shift 2 ;;
    --screenshots) screenshots="${2:?missing directory}"; shift 2 ;;
    --gui) gui=1; shift ;;
    -h|--help)
      echo "Usage: scripts/playtest-agent.sh [--case ID|furnace|left-hall|hut|ice-prison|gallery-library|feedback|portal-graybox|indigo-actions|npc-choices] [--report FILE] [--gui [--screenshots DIR]]"
      echo "Runs fixture-start keyboard replays in an isolated save profile. Prints PLAYTEST_RESULT <JSON>; exits 1 on a failed route. GODOT selects Godot 4."
      exit 0 ;;
    *) printf 'Unknown argument: %s\n' "$1" >&2; exit 2 ;;
  esac
done
if [[ ( "$case_id" == indigo-actions || "$case_id" == npc-choices ) && "$gui" != 1 ]]; then
  echo "The $case_id route requires --gui for pointer hit-testing." >&2
  exit 2
fi
if [[ -n "$screenshots" && "$gui" != 1 ]]; then
  echo "--screenshots requires --gui" >&2
  exit 2
fi
report=${report:-"$PWD/playtest-agent.json"}
case "$report" in /*) ;; *) report="$PWD/$report";; esac
mkdir -p "$(dirname "$report")"
if [[ -n "$screenshots" ]]; then
  mkdir -p "$screenshots"
  screenshots=$(cd "$screenshots" && pwd -P)
fi
export DC_PLAYTEST_CASE="$case_id" DC_PLAYTEST_REPORT="$report" DC_PLAYTEST_SCREENSHOT="$screenshots"
project="$root/godot"
# shellcheck source=playtest-common.sh
source "$root/scripts/playtest-common.sh"
playtest_init
python3 "$root/scripts/portal_reference.py" > "$test_project/dev/portal_reference.json"
playtest_import >&2
# The complete replay includes the late-game routes and timed credits.
# Keep the existing ceiling for individually selected routes.
timeout_seconds=90
if [[ -z "$case_id" ]]; then
  timeout_seconds=150
fi
if [[ "$gui" == 1 ]]; then
  playtest_run "$timeout_seconds" --path "$test_project" res://tests/playtest/agent_routes.tscn
else
  playtest_run "$timeout_seconds" --headless --path "$test_project" res://tests/playtest/agent_routes.tscn
fi
