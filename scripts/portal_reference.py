"""Extract original hotspot geometry into the temporary playtest project only."""
import json

from scene_snapshot import read_snapshot

if __name__ == "__main__":
    result = {}
    for scene in read_snapshot()["scenes"]:
        commands = {}
        for event in scene["transitions"]:
            if event["source"]["kind"] != "hotspot":
                continue
            commands[event["command_ref"]] = {
                "tiles": event["source"]["coords"],
                "scene": event["target_scene"],
                "landing": [event["x"], event["y"]],
                "mode": event["mode"],
            }
        result[str(scene["scene"])] = commands
    print(json.dumps(result, separators=(",", ":")))
