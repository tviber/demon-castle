"""Read and write the losslessly packed, generated original-event snapshot."""
import json
import lzma
from pathlib import Path

SCENE_SNAPSHOT = Path(__file__).resolve().parents[1] / "reference/scene-events.json.xz"


def read_snapshot(path: Path = SCENE_SNAPSHOT):
    opener = lzma.open if path.suffix == ".xz" else open
    with opener(path, "rt", encoding="utf-8") as handle:
        return json.load(handle)


def write_snapshot(document, path: Path = SCENE_SNAPSHOT) -> None:
    payload = (json.dumps(document, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
    path.write_bytes(lzma.compress(payload, preset=9))
