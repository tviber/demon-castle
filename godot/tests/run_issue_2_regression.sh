#!/usr/bin/env bash
set -euo pipefail
project=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
source "$project/../scripts/playtest-common.sh"
playtest_init DCRegression
playtest_import
playtest_verify_profile
display=(--headless)
if [[ ${DC_RENDER_TEST:-0} == 1 ]]; then
    display=(--rendering-method gl_compatibility --audio-driver Dummy)
fi
playtest_run 120 "${display[@]}" --path "$test_project" "${1:-res://tests/issue_2_regression.tscn}"
