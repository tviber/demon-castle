"""Check both Mach-O slices using the selected Xcode toolchain."""
from pathlib import Path
import subprocess
import sys


def require_universal(binary: Path) -> None:
    architectures = subprocess.check_output(
        ["xcrun", "lipo", "-archs", str(binary)], text=True,
    ).split()
    if sorted(architectures) != ["arm64", "x86_64"]:
        raise SystemExit(f"Expected exactly arm64 + x86_64 in {binary}; got {architectures}")


if __name__ == "__main__":
    require_universal(Path(sys.argv[1]))
