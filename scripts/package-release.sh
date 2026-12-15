#!/usr/bin/env bash
# By default, package all targets using the locally installed Godot templates.
# CI invokes one target per worker alongside the independent regression job.
set -euo pipefail
cd "$(dirname "$0")/.."
target=${1:-all}
case "$target" in all|windows|macos|android) ;; *) exit 2 ;; esac
tag=$(scripts/ci.sh --tag)
dest="$PWD/dist/$tag"
if [[ -e $dest ]]; then
    echo "Refusing to overwrite $dest" >&2
    exit 1
fi

source scripts/playtest-common.sh
game=${GODOT:-godot}
profile=$(mktemp -d)
profile=$(cd "$profile" && pwd -P)
trap 'rm -rf -- "$profile"' EXIT
test_project=$profile/release
out=$profile/assets
base="BloodSummonHD-$tag"
mkdir "$out"
if [[ $(uname -s) == Darwin ]]; then
    GNU_TAR=gtar
fi

export_game() {
    local status=0
    playtest_run 300 --headless --path "$test_project" "$@" >"$profile/export.log" 2>&1 || status=$?
    if (( status != 0 )) || grep -Eq '^(SCRIPT )?ERROR:' "$profile/export.log"; then
        printf 'Godot export failed (status %s): %s\n' "$status" "$*" >&2
        tail -100 "$profile/export.log" >&2
        exit 1
    fi
}
# Keep generated data and signing material out of the working tree.
cp -a godot "$test_project"
playtest_import
touch "$test_project/.release-stage"
playtest_run 300 --headless --path "$test_project" --script "$PWD/scripts/pack_webp.gd"

# Normalize archive metadata and compare each extracted build byte-for-byte.
pack_desktop() {
    local dir=$1 archive=$2
    # Both binaries contain x86-64 code. Avoid the newer ARM64 filter on older macOS decoders.
    "${GNU_TAR:-tar}" -C "$dir" --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner \
        -cf - . | xz -T1 --x86 --lzma2=preset=7 > "$archive"
    mkdir "$dir.check"
    tar -C "$dir.check" -xf "$archive"
    diff -qr "$dir" "$dir.check"
    printf '%s\t%s\n' "$(wc -c < "$archive")" "$archive"
}
verify_pack() {
    local pck=$1
    local log=$profile/resource-check.log
    test -s "$pck"
    if ! playtest_run 60 --headless --path "$(dirname "$pck")" \
            --main-pack "$pck" \
            --script "$PWD/scripts/check_backgrounds.gd" >"$log" 2>&1 ||
       ! grep -F 'RELEASE_BACKGROUNDS_OK' "$log" || grep -Eq '^(SCRIPT )?ERROR:' "$log"; then
        tail -100 "$log" >&2
        exit 1
    fi
}
if [[ $target == all || $target == windows ]]; then
    mkdir "$profile/windows"
    export_game --export-release 'Windows Desktop' "$profile/windows/BloodSummonHD.exe"
    test -s "$profile/windows/BloodSummonHD.exe"
    test -s "$profile/windows/BloodSummonHD.pck"
    pack_desktop "$profile/windows" "$out/$base-windows-x86_64.tar.xz"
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
    verify_pack "$profile/windows.check/BloodSummonHD.pck"
fi
if [[ $target == all || $target == macos ]]; then
    export_game --export-release macOS "$profile/mac.zip"
    unzip -q "$profile/mac.zip" -d "$profile/mac"
    pack_desktop "$profile/mac" "$out/$base-macos-universal.tar.xz"
    test -x "$profile/mac.check/"*.app/Contents/MacOS/*
    verify_pack "$profile/mac.check/"*.app/Contents/Resources/*.pck
fi
if [[ $target == all || $target == android ]]; then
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
fi

# apksigner can also emit an .idsig, which is not a release asset.
shopt -s nullglob
(cd "$out" && shasum -a 256 ./*.apk ./*.tar.xz > SHA256SUMS)
mkdir -p dist
mkdir "$dest"
mv "$out"/*.apk "$out"/*.tar.xz "$out"/SHA256SUMS "$dest/"
echo "Release files: $dest"
