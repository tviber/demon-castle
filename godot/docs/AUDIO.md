# Audio

Godot ships 16 music tracks and 8 sound effects. `godot/scripts/core/audio_manager.gd`
defines the runtime IDs and area mappings. `play_room()` prefers the room's
explicit music, then a room override, safe-room music and finally its area.
`scripts/audio/midi_manifest.json` describes the optional authoring inputs;
`godot/assets/audio/audio_manifest.json` lists the shipped files and hashes.

## Optional authoring

No external audio tools or MIDI files are needed to play, build or export.
For authoring, use Python 3.10+ with FFmpeg and ffprobe on PATH:

```sh
# Check shipped audio, including the PCM cancel sound, and refresh the manifest.
python3 scripts/audio/build_music.py --verify-only

# Rebuild the seven procedural effects. cancel.wav is a checked-in asset,
# not a synthesis recipe, and is verified but never replaced.
python3 scripts/audio/build_music.py --sfx-only --force

# Requires the source MIDI files under original/audio/ (not bundled),
# FluidSynth 2.6.3 and GeneralUser GS 2.0.3.
python3 scripts/audio/build_music.py --music-only --force
```

Set `FLUIDSYNTH_BIN` and `DEMONCASTLE_SF2` to use local installations.
The music pipeline trims tails, normalizes toward −18 LUFS with a −1.5 dBFS
peak ceiling and adds short fades. All streams are 44.1 kHz stereo Vorbis,
except `cancel.wav` (16-bit PCM).

## Licensing and provenance

- The original MIDI arrangements and the associated game remain the property
  of their original rights holders.
- The generated OGG music is a derivative adaptation for this non-commercial
  fan remake. Do not represent it as original or public-domain music.
- GeneralUser GS 2.0.3 permits use in private or commercial music projects and
  allows modification/distribution, but its own license states that the origin
  of every contained sample is not 100% documented. Do not claim every
  SoundFont sample is public domain.
- FluidSynth is an LGPL tool used at build time; it is not bundled in this
  repository.


## Validation

```powershell
python scripts/audio/build_music.py --verify-only
ffprobe -v error -show_entries stream=codec_name,sample_rate,channels -of json godot\assets\audio\music\00-title.ogg
& .\.tools\godot\Godot_v4.7.2-stable_win64_console.exe --headless --path godot --script res://scripts/core/audio_manager.gd --check-only
```

Known limitations:

- GeneralUser GS is an interpretation of the MIDI, not the original phone
  synth or a recovered master recording.
- Exact seamless looping cannot be guaranteed without authored loop points.
- Runtime wiring is intentionally left to the main-scene owner.
