#!/usr/bin/env bash
# Linux CI and local release rehearsal. No network calls or publishing here.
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
scripts/playtest-suite.sh
scripts/playtest-human.sh --verify
scripts/playtest-agent.sh --report "$profile/agent.json"
for preset in 'Windows Desktop' macOS Android; do
    scripts/playtest-check-export.sh "$preset"
done
[[ ${1:-} == --release ]] || exit 0

out=$profile/assets
base="BloodSummonHD-$tag"
mkdir "$out" "$profile/windows"
export_game() {
    if ! playtest_run 300 --headless --path "$test_project" "$@" >"$profile/export.log" 2>&1 ||
       grep -Eq '^(SCRIPT )?ERROR:' "$profile/export.log"; then
        tail -100 "$profile/export.log" >&2
        exit 1
    fi
}
export_game --export-release 'Windows Desktop' "$profile/windows/BloodSummonHD.exe"
(cd "$profile/windows" && test -s BloodSummonHD.exe && test -s BloodSummonHD.pck &&
    zip -q "$out/$base-windows-x86_64.zip" BloodSummonHD.exe BloodSummonHD.pck)
export_game --export-release macOS "$out/$base-macos-universal.zip"
unzip -tq "$out/$base-macos-universal.zip"
export_game --export-debug Android "$out/$base-android-arm64-debug.apk"
"${ANDROID_HOME:?Set ANDROID_HOME}/build-tools/36.0.0/apksigner" verify "$out/$base-android-arm64-debug.apk"
(cd "$out" && sha256sum ./*.apk ./*.zip > SHA256SUMS)
mkdir -p dist
mkdir "dist/$tag"
mv "$out"/* "dist/$tag/"
echo "Release files: dist/$tag"
