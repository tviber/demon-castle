#!/usr/bin/env bash
# Re-sign only the exact v0.0.6 release bytes. No gameplay or package-ID changes.
set -euo pipefail
source "$(dirname "$0")/android-signing.sh"
input=${1:?Expected the original v0.0.6 APK}
out=${2:?Expected a new output directory for the fixed APK}
[[ ! -e $out ]]
test "$(shasum -a 256 < "$input" | cut -d ' ' -f1)" = 3deb78380d52c259f65ef142846b5fc9126724556c0169bede6ac731e5310d55
profile=$(mktemp -d)
trap 'rm -rf -- "$profile"' EXIT
unset ANDROID_TEMP_SIGNING
prepare_android_signing "$profile"
apk=BloodSummonHD-v0.0.6-android-arm64-stable.apk
android_apksigner sign --ks "$GODOT_ANDROID_KEYSTORE_RELEASE_PATH" --ks-key-alias release \
    --ks-pass env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD --out "$profile/$apk" "$input"
verify_android_signer "$profile/$apk"
"${ANDROID_HOME}/build-tools/36.0.0/zipalign" -c -P 16 4 "$profile/$apk"
python3 - "$input" "$profile/$apk" <<'PY'
import hashlib
import re
import sys
from zipfile import ZipFile

signature = re.compile(r"META-INF/(?:MANIFEST\.MF|[^/]+\.(?:SF|RSA|DSA|EC))", re.I)

def payload(path):
    with ZipFile(path) as apk:
        entries = [n for n in apk.namelist() if not signature.fullmatch(n)]
        if len(set(entries)) != len(entries):
            raise ValueError("Duplicate payload entries")
        return {n: hashlib.sha256(apk.read(n)).digest() for n in entries}

if payload(sys.argv[1]) != payload(sys.argv[2]):
    raise ValueError("Re-signing changed the APK payload")
PY
mkdir "$out"
mv "$profile/$apk" "$out/"
(cd "$out" && shasum -a 256 "./$apk" > SHA256SUMS.android-stable)
