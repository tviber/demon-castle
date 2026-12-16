# Original scene snapshot

`scene-events.json.xz` contains the original byte-for-byte generated `scene-events.json`.
The validators read it directly through Python's standard library; no install step is needed.
To inspect it elsewhere: `xz -dc reference/scene-events.json.xz > /tmp/scene-events.json`.
Generated provenance fields refer to the uncompressed member name.

For battles, `scripts/validate_original_combat.py` compares the remake's original
fighter IDs, per-enemy HP/XP/gold, and drop chances with the bundled tables. The
bundled edition is authoritative where the community guide lists a battle total
or observed loot rather than individual fighter records:

- Each church fire spirit gives 100 XP and 300 gold. Only the second carries a
  ruby (99%). The two ice guards each have 99% red and green potion drops; the
  ice apostle instead guarantees the iron key and gold potion.
- The fixed council-corridor Alice is fighter 69. This does not re-enable the
  fighter-67 roaming variant, which is not part of the remake's normal pools.
- The two prologue Dracula battles use fighter 60, then 62 and 61. Only the
  ending uses 57 and 56 or, once event 101 is set, 65 and 66.
- Dread Lord drops use the individual rates in the fighter table, not bundles
  inferred from sample victories in the guide. Existing loot in saves is
  retained; adjusting later victories never revokes previously earned items.
