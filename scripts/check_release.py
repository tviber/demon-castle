"""Check the final APK, not just Godot's intermediate export preset."""
import json
import re
import sys
from pathlib import Path
from zipfile import ZipFile

project, apk = map(Path, sys.argv[1:3])
with ZipFile(apk) as archive:
    names = set(archive.namelist())
    required = {"assets/project.binary", "assets/scenes/main.tscn.remap",
                "assets/assets.sparsepck", "lib/arm64-v8a/libgodot_android.so"}
    required.update("assets/data/" + item.name for item in (project / "data").glob("*.json"))
    if (project / "assets/ui/fonts/OFL.txt").exists():
        required.add("assets/assets/ui/fonts/OFL.txt")
    if required - names or any(n.startswith(("assets/tests/", "assets/dev/")) for n in names):
        raise SystemExit(f"Unexpected runtime contents; missing: {sorted(required - names)}")

    # An editor-enabled room script silently embeds full RGB images into
    # exported .res files. Each map should carry only a header and tile IDs.
    rooms = json.loads((project / "data/rooms_walk.json").read_text())["rooms"]
    for room in rooms.values():
        path = room["background"].replace("res://", "assets/")
        if path + ".remap" in names:
            target = re.search(rb'^path="res://([^"]+)"$', archive.read(path + ".remap"), re.M)
            if not target:
                raise SystemExit(f"Missing exported room mapping: {path}")
            path = "assets/" + target[1].decode()
        size = archive.getinfo(path).file_size
        if not 0 < size <= 2048 + room["width"] * room["height"] * 4:
            raise SystemExit(f"Expected compact room layout: {path} ({size:,} bytes)")

    imported = webps = 0
    for meta in (project / "assets").rglob("*.import"):
        match = re.search(r'^path="res://([^"]+)"$', meta.read_text(), re.M)
        if not match:
            raise SystemExit(f"No imported resource: {meta}")
        path = match[1]
        payload = archive.read("assets/" + path)
        if not payload or payload != (project / path).read_bytes():
            raise SystemExit(f"Export disagrees with staged resource: {path}")
        imported += 1
        # Transparent animation sheets keep Godot's alpha-border processing.
        if meta.name.endswith(".webp.import") and meta.relative_to(project).parts[1] in {"maps", "backgrounds", "ui"}:
            if payload[56:] != meta.with_suffix("").read_bytes():
                raise SystemExit(f"WebP payload was re-encoded: {meta.name}")
            webps += 1

size = apk.stat().st_size
if not webps or size > 135_000_000:
    raise SystemExit(f"APK budget exceeded or no WebP textures: {size:,} bytes, {webps} WebPs")
print(f"RELEASE_APK bytes={size} imported={imported} original_webp={webps}")
