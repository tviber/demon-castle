#!/usr/bin/env bash
# Source from scripts that have a private, automatically cleaned temporary directory.
prepare_android_signing() {
    export GODOT_ANDROID_KEYSTORE_RELEASE_PATH="$1/android-release.p12"
    export GODOT_ANDROID_KEYSTORE_RELEASE_USER=release
    if [[ ${ANDROID_TEMP_SIGNING:-} == 1 && ${GITHUB_ACTIONS:-} != true &&
          -z ${ANDROID_KEYSTORE_B64:-}${ANDROID_KEYSTORE_PASSWORD:-}${ANDROID_SIGNER_SHA256:-} ]]; then
        GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD=$(openssl rand -hex 16)
        export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD
        keytool -genkeypair -keystore "$GODOT_ANDROID_KEYSTORE_RELEASE_PATH" -storetype PKCS12 \
            -storepass:env GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD -alias release -keyalg RSA -keysize 2048 \
            -validity 10000 -dname 'CN=Local rehearsal only' -noprompt
        return
    fi

    if [[ -z ${ANDROID_KEYSTORE_B64:-} || -z ${ANDROID_KEYSTORE_PASSWORD:-} ||
          ! ${ANDROID_SIGNER_SHA256:-} =~ ^[0-9a-f]{64}$ ]]; then
        echo 'Android release signing requires ANDROID_KEYSTORE_B64, ANDROID_KEYSTORE_PASSWORD and ANDROID_SIGNER_SHA256.' >&2
        return 1
    fi

    export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD="$ANDROID_KEYSTORE_PASSWORD"
    (umask 077; python3 -c 'import base64, os, sys
sys.stdout.buffer.write(base64.b64decode(os.environ["ANDROID_KEYSTORE_B64"], validate=True))' \
        > "$GODOT_ANDROID_KEYSTORE_RELEASE_PATH")
    unset ANDROID_KEYSTORE_B64 ANDROID_KEYSTORE_PASSWORD
    local digest
    digest=$(keytool -exportcert -keystore "$GODOT_ANDROID_KEYSTORE_RELEASE_PATH" \
        -storepass:env GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD -alias release | openssl dgst -sha256) || return 1
    if [[ ${digest##* } != "$ANDROID_SIGNER_SHA256" ]]; then
        echo 'Android keystore certificate does not match the pinned signer.' >&2
        return 1
    fi
}

android_apksigner() {
    "${ANDROID_HOME:?Set ANDROID_HOME}/build-tools/36.0.0/apksigner" "$@"
}

verify_android_signer() {
    local certificates
    certificates=$(android_apksigner verify --print-certs "$1") || return 1
    if [[ -n ${ANDROID_SIGNER_SHA256:-} && $(sed -nE 's/^Signer #[0-9]+ certificate SHA-256 digest: (.*)$/\1/p' <<< "$certificates") != "$ANDROID_SIGNER_SHA256" ]]; then
        echo 'APK does not have exactly the pinned Android signer.' >&2
        return 1
    fi
}
