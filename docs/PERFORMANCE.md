# Performance and payload budget

Compare against preview commit `464d585`, not the much larger published
v0.0.2 packages. Use decimal MB, compare the complete offline installer per
architecture, and measure the tracked tree separately from Git history.

## Reproduce

- `scripts/benchmark-rooms.sh` measures synchronous room activation in an
  isolated save profile. Run the same display driver, resolution and fixture
  twice on each commit. Report first-visit and revisit median/P95 separately.
  It excludes the deliberate room transition animation and presentation of
  the next GPU frame.
- `godot --path godot res://tests/battle_draw_bench.tscn` needs a graphical
  display. Counts script draw callbacks, not render-server draw calls or FPS.
- `scripts/ci.sh --release` builds the complete offline archives and checks
  the APK signature and packed textures. Release CI runs this script with slim
  templates, checks package budgets, then boots each desktop archive on its
  native OS. A local run uses the templates you have installed.

## Approach

- Prefer runtime reuse over rebuilding. A bounded cache keeps recent room and
  enemy art across scene changes, dropping it when the OS reports memory
  pressure. A source-scene index avoids copying and scanning whole maps.
- Share the room atlas, keep original frame ordering and timing, and size
  battle sprites and effects for the size at which they are drawn. Reuse
  one variable Chinese font at all three weights. Bake the blue-floor seam
  fix into its tiles rather than resampling every rendered frame.
- Maintain two independent texture goals: small download bytes and stable
  render cost. The next performance pass should profile real device CPU and
  GPU frame time before introducing VRAM compression or lowering the render
  resolution.

## Framework choice

[Godot custom export templates](https://docs.godotengine.org/en/stable/engine_details/development/compiling/optimizing_for_size.html)
let us remove unused engine modules while keeping the present scenes, route
fixtures, CJK UI, saves and native desktop/Android exports.
[Godot's GPU guide](https://docs.godotengine.org/en/stable/tutorials/performance/gpu_optimization.html)
also distinguishes batching and GPU bandwidth from file compression.
[Defold](https://defold.com/manuals/optimization-size/) is the strongest
alternative to prototype if native engine overhead still blocks the target,
not a drop-in conversion: the GDScript/game UI and save compatibility would
need their own implementation and tests.
[PixiJS](https://pixijs.com/8.x/guides/concepts/performance-tips) is a 2D
renderer, not a replacement for the rest of this engine; a browser build or
wrapper changes the platform and installation tradeoffs.
