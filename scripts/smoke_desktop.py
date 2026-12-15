"""Boot the extracted release game, not the editor or a separate test pack."""
from pathlib import Path
import hashlib
import plistlib
import subprocess
import sys
import tarfile
from tempfile import TemporaryDirectory

mac = sys.platform == "darwin"
suffix = "macos-universal" if mac else "windows-x86_64"
target = 'macos' if mac else 'windows'
archive, = Path(sys.argv[1]).glob(f"v*/BloodSummonHD-v*-{suffix}.tar.xz")
with archive.open("rb") as fp:
    digest = hashlib.file_digest(fp, "sha256").hexdigest()
# The platform has a single-file manifest before collection; a downloaded
# final artifact has the three-file manifest. Neither path allows duplicates
# or a digest belonging to another file.
entry = f"  ./{archive.name}"
lane = archive.parent / f"SHA256SUMS.{target}"
if lane.exists():
    lines = lane.read_text(encoding="utf-8").splitlines()
else:
    manifest = (archive.parent / "SHA256SUMS").read_text(encoding="utf-8")
    lines = [line for line in manifest.splitlines() if line.endswith(entry)]
if lines != [digest + entry]:
    raise SystemExit(f"Archive checksum mismatch: {archive.name}")

with TemporaryDirectory() as directory:
    root = Path(directory)
    with tarfile.open(archive) as package:
        package.extractall(root, filter="data")
    if mac:
        app, = root.glob("*.app")
        with (app / "Contents/Info.plist").open("rb") as info:
            plist = plistlib.load(info)
        version = archive.parent.name.removeprefix("v")
        if (plist["CFBundleIdentifier"], plist["CFBundleShortVersionString"], plist["CFBundleVersion"]) != (
            "com.demoncastle.bloodsummon", version, version,
        ):
            raise SystemExit("Unexpected Mac bundle ID/version")
        binary = app / "Contents/MacOS" / plist["CFBundleExecutable"]
        if not (app / "Contents/Resources" / f"{binary.stem}.pck").is_file():
            raise SystemExit("No matching .pck in the exported app")
        subprocess.run(["lipo", binary, "-verify_arch", "x86_64", "arm64"], check=True)
        subprocess.run(["codesign", "--verify", "--deep", "--strict", "--all-architectures", app], check=True)
    else:
        binary = root / "BloodSummonHD.exe"

    log = root / "boot.log"
    result = subprocess.run(
        [binary, "--headless", "--verbose", "--log-file", log.as_posix(), "--quit-after", "90"],
        cwd=root, timeout=90,
    )
    lines = log.read_text(encoding="utf-8", errors="replace").splitlines()
    loaded = any("Completed load for: 'res://assets/ui/key-art.webp'" in line for line in lines)
    errors = [line for line in lines if line.startswith(("SCRIPT ERROR:", "ERROR:"))
              and line != "ERROR: 2 resources still in use at exit."]
    if result.returncode or not loaded or errors:
        print("\n".join(lines[-80:]))
        raise SystemExit(f"Game failed to boot: exit={result.returncode} title={loaded} errors={errors}")
    print(f"Booted {archive.name} on {sys.platform}")
