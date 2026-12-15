"""Assemble isolated *export templates*, never modify an existing release or signed APK."""
from pathlib import Path
from shutil import copyfile
import sys
from zipfile import ZipFile

stock, engines, out = map(Path, sys.argv[1:4])
target, = sys.argv[4:] or ["all"]
if target not in {"all", "windows", "macos", "android"}:
    raise SystemExit(f"Unexpected template target: {target}")
if (stock / "version.txt").read_text().strip() != "4.7.2.stable":
    raise SystemExit("Expected Godot 4.7.2.stable templates")
out.mkdir(parents=True, exist_ok=False)
copyfile(stock / "version.txt", out / "version.txt")
if target in {"all", "windows"}:
    console = "windows_release_x86_64_console.exe"
    copyfile(stock / console, out / console)
    windows = "windows_release_x86_64.exe"
    copyfile(engines / windows, out / windows)

for template, replacements in {
    "macos.zip": {"macos_template.app/Contents/MacOS/godot_macos_release.universal"},
    "android_release.apk": {"lib/arm64-v8a/libgodot_android.so", "lib/arm64-v8a/libc++_shared.so"},
}.items():
    if target != "all" and not template.startswith(target):
        continue
    with ZipFile(stock / template) as src, ZipFile(out / template, "x") as dst:
        for entry in src.infolist():
            name = entry.filename
            if name in replacements:
                data = (engines / Path(name).name).read_bytes()
                replacements.remove(name)
            else:
                data = src.read(entry)
            dst.writestr(entry, data)
    if replacements:
        raise SystemExit(f"Missing engine slots: {replacements}")
