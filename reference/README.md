# Original scene snapshot

`scene-events.json.xz` contains the original byte-for-byte generated `scene-events.json`.
The validators read it directly through Python's standard library; no install step is needed.
To inspect it elsewhere: `xz -dc reference/scene-events.json.xz > /tmp/scene-events.json`.
Generated provenance fields refer to the uncompressed member name.
