# 3D performance strategy

How every 3D scene in this game is built so it opens at once and runs on modest hardware,
without giving up its look. These rules apply to people and agents alike, to new work and to
every change to existing scenes, assets, shaders and lights. The measurements behind them are in
[PERFORMANCE_AUDIT.md](PERFORMANCE_AUDIT.md).

## Goals

- **Opens at once.** A play scene is ready in under a second. The game opens straight to a
  live menu, with no loading card.
- **Never hitches.** No frame over 33 ms once a scene is shown, on any GPU driver.
- **Runs anywhere.** 60 fps at 1080p on integrated graphics (Intel Iris Xe or Radeon 680M
  class). On the reference machine (RTX 3080 Ti) that means about 1.5 ms of GPU time.
- **Keeps the current look.** Full native resolution, smooth pieces, real-time light on the
  board. We get speed from structure, not by lowering the picture.

## Decisions

- **Renderer: Compatibility (OpenGL).** Vulkan (Forward+ and Mobile) was measured: once its
  caches are warm it loads and draws at the same cost, with 2 to 3 times the VRAM, and on a
  first launch it is slower. Don't propose a renderer switch without new measurements.
- **Resolution: native, one 3D viewport.** No low internal resolution and no second viewport
  for the board.
- **Look: as it is now.** Optimization must not visibly change what you see from the play
  view. Check with a before/after still (`experiments/board/capture_play.gd`).

## The architecture

### 1. A scene is a play set plus a backdrop

The camera never leaves the player's seat. In play it looks down at the board; later it may
circle the board. Everything a scene builds falls into one of two parts:

- **Play set:** what can be seen from the scene's **camera envelope**. The envelope is every
  shot the scene uses: the seated or intro shots, the play view, and the full circle around the
  board if the board can be rotated. Only the play set is real 3D, with live lights and
  animation. It is typically the table, the board and pieces, the opponent, and what stands
  within 2 to 3 m.
- **Backdrop:** the rest of the room, pre-rendered from the full scene into a panorama at the
  board. It's drawn as the background (sky or a far sphere), with no lights, shadows or scripts.
  The camera only turns and moves a little around a fixed point, so a panorama holds up.

Each scene declares its envelope (a list of camera transforms plus an orbit radius). The bake
tool (section 6) keeps the meshes inside it and renders the rest into the backdrop.

Today 66% of the inn's meshes are never on screen, and off-screen objects still cost their
shadows, scripts, materials and compile time.

### 2. One shader library

- All surfaces use the shared library in `common/shaders/`: at most 8 spatial shaders (wood,
  masonry/plaster, stone/ground, metal, cloth/skin, glass/liquid, foliage, unshaded effects).
  They are driven by uniforms, textures and vertex colours.
- A scene may add **at most 2** shaders of its own, each with a header comment saying why the
  library can't do it. Library and own shaders together stay within the scene budget of 8.
- **Static procedural detail is baked into textures.** Grain, stains, brick and paving
  patterns that don't move get rendered from their procedural shader into a 512 or 1024
  texture once, at bake time. The procedural shader stays as the bake source, so the look is
  unchanged. Per-pixel noise at runtime is only for things that animate (fire, liquid, foam).
- Runtime fragment cost: at most 3 noise evaluations per pixel, and no loop over 9
  iterations.
- Per-object variation (tint, wear, seed) goes in vertex colours or MultiMesh custom data,
  not in a new material per object.

### 3. Standard light rigs

Every scene lights its play set with one rig from `common/light_rigs.gd`:

- **Key:** one shadowed light. A directional light outdoors, an omni or spot light indoors.
- **Fills:** up to 3 unshadowed lights. No object may be reached by more than 4 lights in
  total, since Compatibility draws an extra pass for each light beyond the first.
- **Ambient** from the environment.

Candles, embers, lamps and windows that don't light the board are glowing materials, not
Light3D nodes. The set of lights reaching the board never changes during play.

Shadow settings: directional at most 2 splits, max distance at most 12 m, map size 4096.
Positional atlas 4096. Soft-shadow filter quality 2. `cast_shadow` on only for the play set's
objects that throw a shadow onto the board or table.

### 4. Shaders compile once, at launch

Because the library and rigs are small and fixed, every variant the game can need is known
up front.

- At launch, `common/shader_warmup.gd` draws a **shader gallery**: each library shader under
  each rig, behind the menu's first frames, in under a second. No scene builds another scene
  just to compile it.
- Warm-up groups by shader and lighting signature (never by material), and lets groups in by a
  time budget per frame rather than a fixed count.
- A scene's own (at most 2) shaders are warmed when the scene loads, before it is shown.
- `ShaderWarmup.keep` holds everything for the session.

### 5. Share everything, instance everything

- One mesh resource per shape: primitive meshes and materials are created once per set of
  parameters and reused. Never call `Mesh.new()` or `Material.new()` per object in a loop.
- Anything that appears more than about 4 times is a MultiMesh (the model is
  `common/scene_kit.gd`'s box batching).
- **Decoration is static.** Background copies of gameplay things (pieces on other tables, sets
  on shelves) use no `_process`, are drawn as a MultiMesh per module at a fixed low LOD, and
  share materials. Gameplay pieces are only the ones on the board.
- **Per-frame scripts do work proportional to what changed.** No `find_children` or
  `get_nodes_in_group` in `_process`. Animate with shader `TIME` or one global shader uniform.
  At most 30 processing nodes per scene.

### 6. Scenes are baked, then loaded in the background

The builder scripts (`inn_world.gd`, `alley_world.gd`...) stay the source of truth, but they
run at **bake time**, not on every visit:

- A bake tool (`tools/bake/bake_scene.gd`, in the spirit of `bake_wood_hd.gd`) runs the
  builder. It keeps the play set inside the camera envelope, renders the backdrop panorama,
  bakes static procedural surfaces to textures, merges static geometry by material, and saves
  a `.scn` plus its textures.
- The runtime loads the baked `.scn`; `_ready` only sets up dynamic things (the match, the
  opponent, the pieces).
- Every scene reachable from the map is requested with `ResourceLoader.load_threaded_request`
  when the map shows it, so entering it is instant.
- A test fails if a baked scene is older than its builder sources, so the bake never drifts.

### 7. Assets

| Asset | Triangles (LOD0) | Textures |
|---|---|---|
| Gameplay piece (base + body + head, any build) | ≤ 12K, with LODs | none (shader finish) |
| Opponent figure | ≤ 20K | ≤ 1024 or shader |
| Small prop (mug, candle, bottle) | ≤ 1.5K | ≤ 512, 1 material |
| Medium prop (chair, barrel, table) | ≤ 3K | ≤ 512, 1 material |
| Large prop in the play set | ≤ 15K | ≤ 1024, ≤ 2 materials |
| Ground or heightfield in the play set | ≤ 20K | tiling ≤ 1024 |
| Backdrop | none (panorama) | one 4096×2048 panorama, VRAM compressed |

- Textures: power-of-two sizes, **VRAM Compressed** with mipmaps, normal maps marked as normal
  maps. Embedded GLB textures as Basis Universal (`gltf/embedded_image_handling=2`) or extracted
  and compressed. Nothing Lossless or uncompressed on a 3D surface.
- GLBs: under 1 MB, imported with `meshes/generate_lods` and `meshes/create_shadow_meshes`.
- Asset-harness output is decimated to these budgets before it enters the game. Pass
  `--target-faces` accordingly: quads about double when triangulated.

## Scene budgets

`tools/perf/budgets.json` holds these; `tools/perf/check_budgets.py` checks them.

| Measure | Target |
|---|---|
| Open, warm (`open_ms`) | ≤ 1,000 ms |
| Worst frame while opening | ≤ 100 ms |
| Worst frame in play (p99) | ≤ 33 ms |
| GPU time, reference machine | ≤ 1.5 ms |
| 3D viewports | 1 |
| Triangles per frame, shadows included | ≤ 400K |
| Shadow triangles | ≤ 1× the visible triangles |
| Draw calls | ≤ 300 |
| Geometry instances | ≤ 600 |
| Materials | ≤ 60 |
| Distinct shaders | ≤ 8 |
| Lights / shadowed lights | ≤ 6 / 1 |
| Processing nodes | ≤ 30 |
| Texture memory / video memory | ≤ 96 MB / ≤ 256 MB |

## How it's enforced

Every change that touches a 3D scene, asset, shader, light or VFX:

1. Measures the affected scenes before and after:
   ```sh
   tools/perf/profile_all.sh inn/Inn.tscn | python tools/perf/check_budgets.py
   ```
   Leave out the scene to measure all of them. The Godot window must stay visible.
2. **Must not regress.** The check fails if any figure rises over the scene's baseline in
   `tools/perf/baseline.json` (beyond a small tolerance for noise). A regression is fixed, not
   explained.
3. **Ratchets improvements.** When figures improve, rerun with `--ratchet` and commit the
   lowered `baseline.json` with the change, so the gain can't be lost later.
4. **New scenes meet the targets from the start.** Check with `--strict`. That includes the
   proof-of-concept encounters on the `nathan-encounters` branch (the places and the street
   battle): one comes to main only once it has been rebuilt to this strategy and passes
   `--strict`. The sewer (`sewer/`) was the first back, then the town gate (`town_gate/`).
5. Puts the figures that changed in the commit message.
6. For a visual change, includes a play-view still before and after, to show the look held.

Existing scenes are over many targets today. The audit's migration plan brings them in,
starting with the inn. Until a scene meets the targets, its baseline is its ceiling.

## What exists today

| Piece | State |
|---|---|
| Profiler, budget check, baseline (`tools/perf/`) | in place |
| `common/shader_warmup.gd` | in place: groups by shader and lighting, on a frame-time budget |
| Shader library `common/shaders/` | not built yet (step 6) |
| Light rigs `common/light_rigs.gd` | not built yet (step 5) |
| Shader gallery warm-up at launch | not built yet (step 6) |
| Bake tool `tools/bake/bake_scene.gd`, backdrops, threaded loading | not built yet (step 8) |

Until a piece exists, follow its rule in spirit. Reuse the closest existing shader instead of
writing a near-copy. Use no more lights than a rig allows. Build nothing outside the camera
envelope that the backdrop will later replace. When you build one of these pieces, update
this table.
