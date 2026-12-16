# Original dialogue face audit

Scope: the original scene snapshot and local Java ME JAR, compared against the remake's scripted dialogues. A pose/sprite drawn on the map is not a dialogue bust.

- Original `ag.java` dispatches `say` and `choose` with argument 2 as the face index; `v.java` renders a face only for an index greater than zero, right for 1–6 and left for 11. `z.java` resolves that index as `Face_<id>`. Faces 21–26 are combat HUD crops (`i.java` uses character ID + 20).
- `face/1.png` 箜, `2` 海伦, `3` 威廉, `4` 辛普, `5` 芭芭拉, `6` 阿修罗, `11` 德古拉 are the **seven** genuine original dialogue busts; all seven have existing HD artwork. No new character art was needed. No source support exists for fairy, shop, or service busts.
- There are 574 original `say`/`choose` commands in the snapshot: 250 positive face selections and 324 face-zero commands, including all 69 choices and all 49 system `say -2 0` commands. Character IDs and face IDs are independent. Fairy and service overlays must never infer a face from a world sprite or a speaker label alone.
- Reproduce: `python3 scripts/audit_original_dialogue_faces.py --occurrences` (add `--jar /path/to/original.jar` to verify the native face resources). The output enumerates every original scene number, command ref, original face index, and actor. Repeated text on different scene variants remains a distinct occurrence.

## Positive-portrait command disposition

| Original hooks | Faces/lines | Disposition |
|---|---:|---|
| Scene 4 sprites 0/1, scene 29 sprite 1, scene 31 sprite 2 | 13 | Source service pages use their own face per line, including inspection and rescue sequences. |
| Scene entry 7, 25, 27, 42, 50, 105, 107 | 50 | Original-service entry scripts; exact positive face selections preserved. |
| Scene 38 hotspot 1 and scene 55 hotspot 1 | 34 | Source victory pages present; manuscript also includes separately staged pre-fight lines. |
| Scene 50 sprite 8; scene 104 sprite 3; scene 105 sprites 0/1; scene 113 sprites 0/1 | 8 | Generated original NPC dialogue or service intro; static source matches. |
| Scene 7 hotspot 1, scene 32 hotspot 3, scene 42 hotspot 7 | 3 | Restored source-guarded walk warnings; 7/32 exercised with keyboard input. |
| Scene 54 hotspot 2 | 5 | Restored the five-line William sighting (Kong, William, Kong, Helen, Kong) and its shared CG staging: northern step, three turns, northern exit and disappearance, and return pan. |
| Scene 31 hotspot 2 | 1 | Covered by the source ice boss/rescue routing patch. |
| Scenes 113 sprite 2 and 114/115 sprite 0 | 3 | Covered by the source time-gate routing patch. |
| Scenes 17, 22, 30, 31, 33, 36, 41, 46, 47, 48, 82, 114, 115: chest sprites using `!event[116]` | 19 | Intentionally absent: the remake removes the original premium unlock condition, so does not show a refusal for an unsealed chest. |
| Scene 92 entry | 31 | 11 in the prior release's final fight choreography; 20 initially omitted (10 unconditional Kong/Helen and 10 Asura/Kong conditioned on `!event[95]`), separately owned by the final CG handoff. |
| Scenes 93, 121–125 entry | 83 | Existing CG tables contain the matching text and portrait IDs; text comparison normalized punctuation and embedded speaker tags. |

The table records source/script coverage, not a successful complete playthrough. `original_dialogue_faces_smoke.tscn` separately runs representative real directional input and verifies loaded portrait textures, source guards, and the one-time sighting.

Scene 54 timing reference: source `hotspot:2` uses the existing CG keyframe/beat renderer, not a second movement system. Original `h.java` turns 1→3→2 (right→left→down), `ai.java` and `w.java` use sprite 2's 4 native pixels per tick, and `s.java` runs 16 ticks/s. The 16-pixel tile takes ¼ s; each `wait 3` takes ¾ s; the camera uses the source focus tiles and approximately the source pan timing (the remake viewport and actor-fade are different).
