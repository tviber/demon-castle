"""Boot the extracted release game, not the editor or a separate test pack."""
from pathlib import Path
import subprocess
import sys
import tarfile
from tempfile import TemporaryDirectory

mac = sys.platform == "darwin"
suffix = "macos-universal" if mac else "windows-x86_64"
archive, = Path(sys.argv[1]).glob(f"v*/BloodSummonHD-v*-{suffix}.tar.xz")
with TemporaryDirectory() as directory:
    root = Path(directory)
    with tarfile.open(archive) as package:
        package.extractall(root, filter="data")
    if mac:
        app, = root.glob("*.app")
        binary, = app.glob("Contents/MacOS/*")
        archs = subprocess.check_output(["xcrun", "lipo", "-archs", binary], text=True).split()
        if sorted(archs) != ["arm64", "x86_64"]:
            raise SystemExit(f"{binary}: expected arm64 and x86_64, found {archs}")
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
