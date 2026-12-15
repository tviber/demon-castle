#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
project="$root/godot"
source "$root/scripts/playtest-common.sh"
playtest_init DCRegression
playtest_import
playtest_verify_profile
for mode in route sweep; do
    playtest_run 240 --path "$test_project" --audio-driver Dummy --script "$root/scripts/benchmark_rooms.gd" -- "--$mode"
done
