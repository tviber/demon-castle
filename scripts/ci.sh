#!/usr/bin/env bash
# CI and local release rehearsal. No network calls or publishing here.
set -euo pipefail
cd "$(dirname "$0")/.."
tag=$(sed -nE 's|^config/version="([0-9]+\.[0-9]+\.[0-9]+)"$|v\1|p' godot/project.godot)
[[ $tag =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo 'Expected config/version="X.Y.Z"' >&2; exit 1; }
if grep -E '^(version/name|application/(file_version|product_version|short_version|version))="[^"]+' godot/export_presets.cfg; then
    echo 'Leave preset version strings empty to inherit config/version.' >&2
    exit 1
fi
case "${1:-}" in
    --tag) echo "$tag"; exit ;;
    ""|--release) ;;
    *) echo "Usage: $0 [--tag|--release]" >&2; exit 2 ;;
esac

source scripts/playtest-common.sh
game=${GODOT:-godot}
profile=$(mktemp -d)
trap 'rm -rf -- "$profile"' EXIT
test_project=$PWD/godot
# Warm the import cache once. The launchers copy it into isolated profiles.
playtest_import
# Isolated profiles prevent concurrent Godot imports or saves in the source tree.
scripts/playtest-suite.sh & suite=$!
scripts/playtest-agent.sh --report "$profile/agent.json" & routes=$!
scripts/playtest-check-export.sh --all & packs=$!
failed=0
scripts/playtest-human.sh --verify || failed=1
for lane in "$suite" "$routes" "$packs"; do
    wait "$lane" || failed=1
done
(( failed == 0 )) || exit 1
[[ ${1:-} == --release ]] || exit 0
scripts/package-release.sh
