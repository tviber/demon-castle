"""Use only native engine bytes from verified release 49811396440 (48b29b19)."""
import hashlib
import os
from pathlib import Path
import subprocess
import sys
import tarfile
from zipfile import ZipFile

# An input change means rebuild, never "try the closest" release or cache key.
INPUTS = {
    "ENGINE_VERSION": "4.7.2-stable",
    "ENGINE_SHA": "e954996374cbd1cb5d72e0e3781cc537408e6ce73b010b12c6c2f308a820690a",
    "SCONS_SHA": "454cef364348053422696e3d2ecb4fa593c96a624f955842eaaea64f95c8d11d",
    "MINGW_VERSION": "20250114",
    "MINGW_SHA": "a16f52dee819797248e6c7d63b8b1e50a92119f45767ecd8e9633d1733b896e2",
    "NDK_VERSION": "29.0.14206865",
}
RECIPE = {
    "scripts/build-slim-engine.sh": "94096a4850fcad1aa502acce691f25cf55b68296cd08b73d97ecd9f88d34cbc0",
    "scripts/macos_arch.py": "cc4c73bd6da2dfcd2bef6df4af8be9c19634d791d18e5472fb75d40aebbd175c",
}
# Each member is read into memory, never extracted to an archive-supplied path.
PINS = {
    "macos": (
        "macos-universal.tar.xz", "cfc7bdbbbc0fa1ffab1d41212dbb15820a11600c4e40d31b0e8ed2516d0e1eb3",
        {"./恶魔城 · 血之召唤 HD.app/Contents/MacOS/恶魔城 · 血之召唤 HD":
         ("godot_macos_release.universal", "a467358eb36289b7aa7489d9d6551558e1a7f221829d4b93fa7a89fcb988cc0b")},
    ),
    "windows": (
        "windows-x86_64.tar.xz", "b57e3098b4aec9abbbf593d33beb1147878e123b35c20349db1f79b4329c681f",
        {"./BloodSummonHD.exe":
         ("windows_release_x86_64.exe", "5dfac30b0e2477a3b9b0bd1d7876354ad418565fa0f14c1e278a37f0f7f2fb4d")},
    ),
    "android": (
        "android-arm64.apk", "4724553a55845cad1ef1a6c381829d1e33e229486883a879efdab946b892c460",
        {"lib/arm64-v8a/libgodot_android.so":
         ("libgodot_android.so", "9a320a58ea2872129f914d872af1ba5a227b4654d3a7a0d95397bbbdcb056787"),
         "lib/arm64-v8a/libc++_shared.so":
         ("libc++_shared.so", "c4c2fe5cbcb1fba0003a31fc7ab29a9bb12df6cc187ec45a806462540e83d93b")},
    ),
}


def digest(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def extract(target, archive, out):
    _, expected, members = PINS[target]
    if digest(archive) != expected:
        raise SystemExit("Pinned release archive SHA256 mismatch")
    if target == "android":
        with ZipFile(archive) as source:
            files = {m: source.read(m) for m in members}
    else:
        member, = members
        with tarfile.open(archive, "r:xz") as source:
            entry, = (m for m in source if m.name == member and m.isfile())
            files = {member: source.extractfile(entry).read()}
    out.mkdir()
    with (out / "SHA256SUMS").open("x") as checks:
        for member, data in files.items():
            name, sha = members[member]
            if hashlib.sha256(data).hexdigest() != sha:
                raise SystemExit(f"Pinned {name} SHA256 mismatch")
            (out / name).write_bytes(data)
            print(f"{sha}  {name}", file=checks)


def main():
    target = os.environ["TARGET"]
    if any(os.environ.get(k) != v for k, v in INPUTS.items()) or any(
        digest(path) != sha for path, sha in RECIPE.items()
    ):
        print("Engine inputs changed; using exact build path.")
        return
    tmp = Path(os.environ["RUNNER_TEMP"])
    archive = tmp / PINS[target][0]
    url = f"https://github.com/tviber/demon-castle/releases/download/v0.0.4/BloodSummonHD-v0.0.4-{archive.name}"
    if subprocess.run(["curl", "-fsSL", "--retry", "2", "--max-time", "60", url, "-o", archive]).returncode:
        print("Pinned archive unavailable; using exact build path.")
        return
    extract(target, archive, tmp / "runtime")
    with open(os.environ["GITHUB_OUTPUT"], "a") as output:
        print("ready=true", file=output)


if __name__ == "__main__":
    main()
