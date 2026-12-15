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
# Keep generated data and signing material out of the working tree.
cp -a "$test_project" "$profile/release"
test_project=$profile/release
touch "$test_project/.release-stage"
playtest_run 300 --headless --path "$test_project" --script "$PWD/scripts/pack_webp.gd"
export_game --export-release 'Windows Desktop' "$profile/windows/BloodSummonHD.exe"
# Normalize archive metadata and compare each extracted build byte-for-byte.
pack_desktop() {
    local dir=$1 archive=$2
    # Both binaries contain x86-64 code. Avoid the newer ARM64 filter on older macOS decoders.
    tar -C "$dir" --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner \
        -cf - . | xz -T1 --x86 --lzma2=preset=7 > "$archive"
    mkdir "$dir.check"
    tar -C "$dir.check" -xf "$archive"
    diff -qr "$dir" "$dir.check"
    du -b "$archive"
}
test -s "$profile/windows/BloodSummonHD.exe"
test -s "$profile/windows/BloodSummonHD.pck"
pack_desktop "$profile/windows" "$out/$base-windows-x86_64.tar.xz"
export_game --export-release macOS "$profile/mac.zip"
unzip -q "$profile/mac.zip" -d "$profile/mac"
pack_desktop "$profile/mac" "$out/$base-macos-universal.tar.xz"
test -x "$profile/mac.check/"*.app/Contents/MacOS/*
# The release template has no remote debugger. Never reuse an unrelated
# signing identity; GitHub builds get a temporary key, not an update key.
export GODOT_ANDROID_KEYSTORE_RELEASE_PATH="$profile/signing.keystore"
export GODOT_ANDROID_KEYSTORE_RELEASE_USER=release
GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD=$(openssl rand -hex 16)
export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD
keytool -genkeypair -keystore "$GODOT_ANDROID_KEYSTORE_RELEASE_PATH" \
    -storepass:env GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD -keypass:env GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD \
    -alias "$GODOT_ANDROID_KEYSTORE_RELEASE_USER" -keyalg RSA -keysize 2048 \
    -validity 10000 -dname 'CN=Temporary build' -noprompt
apk="$out/$base-android-arm64.apk"
export_game --export-release Android "$apk"
"${ANDROID_HOME:?Set ANDROID_HOME}/build-tools/36.0.0/apksigner" verify "$apk"
python3 scripts/check_release.py "$test_project" "$apk"
# Boot the actual desktop resource pack without access to loose project files.
# The headless Ogg player can report two live resources at engine shutdown.
log=$profile/boot.log
if ! XDG_DATA_HOME="$profile/boot-data" playtest_run 60 --headless --verbose --path "$profile/windows.check" \
        --main-pack "$profile/windows.check/BloodSummonHD.pck" --quit-after 90 >"$log" 2>&1 ||
   ! grep -Fq "Completed load for: 'res://assets/ui/key-art.webp'" "$log" ||
   grep -E '^(SCRIPT )?ERROR:' "$log" | grep -Ev '^ERROR: 2 resources still in use at exit\.$'; then
    tail -100 "$log" >&2
    exit 1
fi
if ! playtest_run 60 --headless --path "$profile/windows.check" \
        --main-pack "$profile/windows.check/BloodSummonHD.pck" \
        --script "$PWD/scripts/check_backgrounds.gd" >"$log" 2>&1 ||
   ! grep -F 'RELEASE_BACKGROUNDS_OK' "$log" || grep -Eq '^(SCRIPT )?ERROR:' "$log"; then
    tail -100 "$log" >&2
    exit 1
fi
(cd "$out" && sha256sum ./*.apk ./*.tar.xz > SHA256SUMS)
mkdir -p dist
mkdir "dist/$tag"
mv "$out"/*.apk "$out"/*.tar.xz "$out"/SHA256SUMS "dist/$tag/"
echo "Release files: dist/$tag"
