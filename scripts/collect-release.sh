#!/usr/bin/env bash
# All platform artifacts come from this run. Require exact names, commit, bytes.
set -euo pipefail
cd "$(dirname "$0")/.."
tag=$(scripts/ci.sh --tag)
folder=${1:?artifact directory}
base="BloodSummonHD-$tag"
shopt -s dotglob nullglob
dirs=("$folder"/*)
[[ ${#dirs[@]} == 1 && ${dirs[0]} == "$folder/$tag" && -d ${dirs[0]} ]]
source="$PWD/docs/releases/$tag.md"
cd "$folder/$tag"
entries=(*)
[[ ${#entries[@]} == 9 ]]
for target in android macos windows; do
    case "$target" in
        android) filename="$base-android-arm64.apk" ;;
        macos) filename="$base-macos-universal.tar.xz" ;;
        windows) filename="$base-windows-x86_64.tar.xz" ;;
    esac
    [[ -s $filename && $(< "BUILD.$target") == "$GITHUB_SHA" ]]
    got=$(shasum -a 256 "./$filename")
    [[ $got == "$(< "SHA256SUMS.$target")" ]]
done
rm BUILD.android BUILD.macos BUILD.windows SHA256SUMS.android SHA256SUMS.macos SHA256SUMS.windows
shasum -a 256 ./*.apk ./*.tar.xz > SHA256SUMS
cp "$source" release-notes.md
test -s release-notes.md
