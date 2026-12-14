#!/usr/bin/env bash
set -euo pipefail
project=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
source "$project/../scripts/playtest-common.sh"
playtest_init DCRegression
playtest_import
playtest_verify_profile
playtest_run 120 --headless --path "$test_project" "${1:-res://tests/issue_2_regression.tscn}"
