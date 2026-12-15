#!/usr/bin/env bash
# Runnable on GitHub's Linux/macOS builders. Install pinned editor and, if
# requested, only enough of the stock templates for a selected target.
set -euo pipefail
target=${1:-test}
dir=$(mktemp -d "$RUNNER_TEMP/godot.XXXXXXXX")
cd "$dir"
url=https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable
if [[ $RUNNER_OS == macOS ]]; then
    editor=macos.universal
    digest=c58a24e31d720be9d62f60cb5627c4e695fb72f21b0cfe1bc9ccaa9a3b3ba63e
    binary="$dir/Godot.app/Contents/MacOS/Godot"
    data="$HOME/Library/Application Support/Godot"
else
    editor=linux.x86_64
    digest=cadd3204e728a35d3f13adb7fd0d7902636b79f6b95c40c265eb73b6c35329e4
    binary="$dir/Godot_v4.7.2-stable_linux.x86_64"
    data="$HOME/.local/share/godot"
fi
curl -fsSL --retry 4 "${url}_$editor.zip" -o godot.zip
echo "$digest  godot.zip" | shasum -a 256 -c -
unzip -q godot.zip
test -x "$binary"
echo "GODOT=$binary" >> "$GITHUB_ENV"
if [[ $target == test ]]; then
    exit 0
fi

case "$target" in
    windows) files=(templates/windows_release_x86_64_console.exe) ;;
    macos)   files=(templates/macos.zip) ;;
    android) files=(templates/android_release.apk)
             echo "JAVA_HOME=$JAVA_HOME_17_X64" >> "$GITHUB_ENV" ;;
    *)       exit 2 ;;
esac
curl -fsSL --retry 4 "${url}_export_templates.tpz" -o templates.tpz
echo 'f298490b8d44d934be425a5a65a51bf15f422428b229a06a6e11d9ffea248011  templates.tpz' | shasum -a 256 -c -
unzip -qj templates.tpz "${files[@]}" templates/version.txt -d stock
python3 "$GITHUB_WORKSPACE/scripts/stage-slim-engine.py" stock "$RUNNER_TEMP/runtime" "$data/export_templates/4.7.2.stable" "$target"
