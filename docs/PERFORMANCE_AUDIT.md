# 3D performance audit, December 2026

A measured audit of the 3D scenes' load time and frame cost, ranked by impact. The standing
rules that came out of it are in [PERFORMANCE.md](PERFORMANCE.md); this file is the evidence
and the work list. Re-run the numbers with `tools/perf/profile_all.sh`.

## Decisions taken

- **Main keeps only the inn** (and the menu). The five places and the street battle are proofs
  of concept, moved to the `nathan-encounters` branch so their rendering approach doesn't
  carry over. Their figures below are kept for reference.

- **Keep the current look**, at native resolution. Low internal resolution was considered and
  dropped: it hurts board readability, and the GPU cost of full resolution is small (about
  1 ms in the inn).
- **Stay on the Compatibility renderer** (finding 10).
- **Optimize aggressively around structure:** play set plus backdrop, one shader library,
  standard light rigs, a launch-time warm-up, baked scenes. The strategy is
  [PERFORMANCE.md](PERFORMANCE.md); the inn goes first.

## How it was measured

`tools/perf/profile_scene.gd` opens each scene as play does (seated at the board, no intro),
times loading, building and every frame until play begins, then draws 300 frames and records
per-viewport GPU time, draw calls, triangles (shadow passes separately), memory and a census.

- Machine: RTX 3080 Ti, 1600x900, Godot 4.7.2 .NET, Compatibility renderer.
- The NVIDIA driver forces vsync, so whole-frame times read 8.33 ms everywhere. GPU time per
  viewport and the counts are the reliable figures.
- Emptying Godot's shader cache did not give a true cold start: the NVIDIA driver keeps its
  own GL cache. The cold figures below come from the repo's history (RX 7900 XT) and from the
  first beach run of this audit, before the driver had cached it.
- A 3080 Ti is far above any likely minimum spec. Read the GPU times as proportions: an
  integrated GPU is roughly 10 to 15 times slower.

## The numbers

| Scene | Open (s) | GPU ms (stage + sharp) | Triangles/frame | of which shadow | Draw calls | Instances | Distinct shaders | Materials |
|---|---|---|---|---|---|---|---|---|
| Main menu (includes inn pre-warm) | 5.5 | 0.48 | 318K | 101K | 517 | 171 | 19 | 76 |
| Inn | 4.9 | 0.57 + 0.41 | 182K | 0 | 887 | 3,244 | 28 | 755 |
| Apothecary | 0.8 | 0.80 + 0.63 | 485K | 0 | 459 | 386 | 18 | 92 |
| Beach | 1.0 | 2.14 + 0.45 | 1,784K | 1,388K | 517 | 571 | 15 | 89 |
| Mountain | 1.2 | 3.37 + 0.45 | 3,039K | 2,472K | 338 | 298 | 13 | 59 |
| Sewer | 0.8 | 2.89 + 0.47 | 2,832K | 2,267K | 993 | 322 | 12 | 74 |
| Town gate | 0.8 | 1.83 + 0.52 | 677K | 527K | 954 | 347 | 14 | 103 |

Texture memory is 151 to 228 MB per scene; total video memory 169 to 255 MB.

## Findings, by impact

### 1. Shader warm-up: the biggest load-time cost (load time, every launch)

- **What:** on AMD the inn's shaders took 30 to 40 s at every launch (commit 4f21e56) and
  11.6 s on a second visit before `ShaderWarmup.keep`. Here, with every shader already in
  the driver's cache, the launch still takes 5.5 s and the inn 4.9 s. Places have no
  warm-up at all: the first beach run of this audit froze on one 3.5 s frame.
- **Why:** three things multiply.
  - `ShaderWarmup.warm` lets in 6 new *materials* per frame. The inn has 755 materials but
    only 28 distinct shaders, so warm-up takes at least 126 frames even when nothing needs
    compiling. That is most of the 4 s.
  - There are too many distinct shaders: 76 `.gdshader` files, most of them used by one
    scene (rug, sandstone, paving, beach_wood, weathered_plank, table_top...).
  - The Compatibility renderer compiles a variant for each combination of shader and
    lighting: how many omni, spot and directional lights reach the object, which of them
    cast shadows, the shadow filter, fog, and the extra layer bit the sharp layer adds to
    every light. The inn has 9 omni lights; the apothecary has 10 plus a spot.
- **Fix (structural):**
  1. Key warm-up groups by *shader and lighting signature*, not by material, and let groups
     in by a time budget (say 30 ms per frame) rather than a fixed count. When the shaders are
     cached this brings warm-up down to a few frames.
  2. Build a **shared shader library**: about 8 surface shaders (wood, masonry/plaster,
     stone/terrain, metal, cloth, glass/liquid, foliage, unshaded effects), all driven by
     uniforms and textures. Fold the per-place shaders into it. A new shader file needs a
     reason the library can't cover.
  3. **Standard light rigs:** a fixed set of light layouts (for example, one shadowed key plus
     up to 3 unshadowed fills reaching any object). Then places share variants instead of
     each compiling its own.
  4. At launch, warm a **shader gallery** (each library shader under each rig) behind the
     menu card, instead of building the whole inn. Every place then opens warm, including
     the five that have no warm-up today.

### 2. Shadow passes: the biggest GPU cost outdoors (frame time)

- **What:** shadow triangles are 4 to 5 times the visible triangles in the beach, mountain and
  sewer (1.4M to 2.5M per frame). They are most of those scenes' GPU time.
- **Why:** the place sun (`place_world.gd _sun`) uses 4 blended PSSM splits out to 40 m on
  an 8192 map, for a camera 0.9 m from the board. Every prop and the terrain cast shadows
  into all four splits. The positional shadow atlas is 8192 in both the stage and the sharp
  layer, and the soft shadow filter is set to Ultra (quality 3) project-wide.
- **Fix:** use 2 splits (or orthogonal) and a max distance of 10 to 15 m for the play view.
  Turn off `cast_shadow` on the terrain, distant scenery and small props. Use a 4096
  directional map and a 4096 atlas, and filter quality 2. Expect shadow triangles to drop by
  about 70%, and with them most of the outdoor GPU time.

### 3. The sharp layer draws the board twice (frame time, variants)

- **What:** `common/sharp_layer.gd` renders the board and pieces in a second full-resolution
  SubViewport with 4x MSAA and its own shadow pass. That costs 0.41 to 0.63 ms GPU (12 to 44%
  of each scene's GPU time), up to 182K more shadow triangles, and 82 to 293 more draws. It
  also adds a punch-through copy of every opponent mesh and adds layer 11 to every light.
- **Why:** it existed to keep the board sharp over a 704 px pixel stage. Since 161ca27 the
  stages render at full window resolution, so it now repeats work the stage already does.
- **Fix:** delete it and draw the pieces in the stage. If a low-res stage comes back, render
  one viewport with `scaling_3d_scale` and keep the board in a 2D overlay, not a second 3D
  pass.

### 4. 196 gameplay pieces used as decoration in the inn (CPU, instances)

- **What:** the inn's background tables, the shelf display and the long table games use
  `ChessSet` and full `wood_hd_piece` nodes. Measured: **2.0 ms of CPU per frame** just in
  their `_process` → `_aim_shadow` (9 lights each, two shader parameters each). The pieces
  also add about 1,000 nodes and most of the inn's 10.6M triangles of geometry. LODs keep it
  off the GPU, but not off the CPU or out of memory.
- **Fix:** add a static decor build of a set. It should have no `_process` (aim the contact
  shadow once, or bake it into the board), use one MultiMesh per module mesh at a fixed LOD,
  and share materials. Gameplay pieces stay as they are.

### 5. Scenery triangles and unique meshes (frame time, draw calls, memory)

- **What:** the mountain heightfield is 262K triangles and the beach ground 80K
  (`_heightfield` lets up to 90,000 cells). Opponent spheres go to 40x20 segments. The inn has
  3,244 instances over 2,550 *unique* meshes: every `CylinderMesh.new()` or `BoxMesh.new()`
  is its own resource, so nothing is shared or instanced. Draw calls run 340 to 990.
- **Fix:** cap heightfields at about 40K triangles and put the fine detail in the terrain
  shader (normal from noise). Memoize primitive meshes by their parameters, and use
  `scene_kit`'s MultiMesh batching for every repeated thing, not only boxes. Budget 400 draw
  calls.

### 6. Every scene is built by script on every visit (load time)

- **What:** opening a place costs 250 to 460 ms to load the scene plus 300 to 800 ms in
  `_ready` building it. The world, its meshes, noise images and materials are generated in
  GDScript every visit. The inn rebuilds over 3,000 meshes.
- **Fix (structural):** bake each world to a `.scn` with a tool script, the way
  `bake_wood_hd.gd` bakes the pieces. Load the baked scene with
  `ResourceLoader.load_threaded_request` while the player is on the map. Baked scenes also
  get import-time shadow meshes and vertex compression, and can be inspected in the editor.
  Keep the builder scripts as the source.

### 7. Textures aren't VRAM-compressed (memory, load time)

- **What:** all 19 standalone textures import as Lossless (`compress/mode=0`), and GLB
  textures are embedded uncompressed (`gltf/embedded_image_handling=3`). Each 1024 map is
  about 5.6 MB of VRAM with mipmaps instead of 0.7 to 1.4 MB, and is decoded on the CPU at
  load. Texture memory is 151 to 228 MB per scene. The shop textures are 1254 px, not a
  power of two.
- **Fix:** import 3D textures as VRAM Compressed with mipmaps, and mark normal maps as normal
  maps. Embed GLB textures as Basis Universal, or extract them and VRAM-compress them. Keep
  textures at 512 for props and 1024 for hero surfaces, in power-of-two sizes. Expect texture
  memory to drop about 4x.

### 8. HD piece meshes are heavier than they need to be (disk, load, memory)

- **What:** the heads are 38K to 70K triangles at LOD0 (`CELL = 0.009`), and the fat bodies
  34K (`AROUND_FAT = 96`) against 3.3K for a normal body. That is 13.8 MB of `.res` for 30
  meshes, all loaded with every LOD level. On screen the LODs work: the whole board draws
  only 45K to 86K triangles.
- **Fix:** rebake with coarser settings (heads at most 12K at LOD0, fat bodies at most 6K)
  and compare a still at play distance before and after.

### 9. Project-wide render defaults (frame time, VRAM)

- **What:** `project.godot` sets an 8192 directional map, an 8192 positional atlas and Ultra
  soft shadows for everything. Every place scene copies the 8192 atlas into its stage.
- **Fix:** set the defaults to 4096 and quality 2, and raise them only in a scene that
  measurably needs it (folded into finding 2).

### 10. Renderer choice: switching to Vulkan isn't the fix

Forward+ and Mobile (both on Vulkan here) were measured on the same scenes, first with empty
pipeline caches and then warm:

| Scene | Compatibility | Forward+ cold / warm | Mobile cold / warm |
|---|---|---|---|
| Main menu, open (s) | 5.5 | 12.9 / 5.8 | 9.2 / 5.9 |
| Inn, open (s) | 4.9 | 5.2 / 5.1 | 5.3 / 5.3 |
| Places, open (s) | 0.8 to 1.2 | 2.1 to 3.9 / 0.9 to 1.3 | 1.7 to 2.6 / 1.0 to 1.4 |
| Worst frame, cold launch | 0.23 s | 5.0 s | 2.2 s |
| GPU ms (all scenes) | 0.6 to 3.9 | 0.5 to 4.3 | 0.4 to 4.6 |
| Video memory (MB) | 169 to 255 | 362 to 706 | 341 to 563 |

- Warm, Vulkan opens every scene at the same speed or a little slower, draws at the same GPU
  cost and uses 2 to 3 times the VRAM. The load time is the warm-up's pacing and the scripted
  builds (findings 1 and 6), and they cost the same on any renderer. The frame cost is shadows,
  the second viewport and geometry (findings 2, 3 and 5), and they cost the same on any
  renderer.
- Cold, Vulkan is worse: one 5.0 s frozen frame (Forward+) or 2.2 s (Mobile) while the
  engine's own shaders compile. In an export, the shader baker (export preset option) moves
  most of that to export time.
- What Vulkan would genuinely buy: ubershaders draw a not-yet-compiled variant at once
  instead of stalling, and the pipeline cache is Godot's own rather than the GL driver's. That
  matters on drivers where the GL cache doesn't hold (the 30 to 40 s per launch on AMD in
  commit 4f21e56). It couldn't be tested on this NVIDIA machine.
- Mobile issues far fewer draw calls (103 to 404 against 338 to 993): Compatibility draws an
  extra pass for each light beyond the first that reaches an object. Fewer lights per object
  (the light rigs in finding 1) gets most of that back without switching.
- Switching also means re-tuning every scene's look (glow, fog and tonemapping differ), and it
  drops GPUs without Vulkan or D3D12.

Stay on Compatibility and fix findings 1 to 3. Revisit Vulkan if AMD launches still recompile
after the warm-up work, or if a future look needs Forward+ features.

### 11. Most of what's built is never on screen (load, shadows, CPU)

The renderer already skips off-screen geometry when it draws, so hiding it doesn't shrink
the visible triangle count. But a scene still builds, compiles, animates and shadows
everything it contains.

- **The inn:** you sit at the bar from start to finish, and 2,140 of its 3,244 meshes (66%) are
  never in view in the intro or in play (`experiments/inn_load/time_inn_load.gd --offscreen`,
  with a view 30% wider as margin).
- **What hiding everything outside the play view changes** (fixed camera, or a full 360°
  circle around the board):

| Scene | GPU ms | Shadow triangles | Draw calls |
|---|---|---|---|
| Inn | 1.09 → 0.95 (circle 1.03) | 245K → 37K (circle 47K) | 1,614 → 199 (circle 242) |
| Beach | 2.69 → 2.69 | 1.39M → 1.34M | 501 → 407 |
| Mountain | 4.10 → 3.97 | 2.48M → 2.06M | 324 → 224 |
| Sewer | 3.59 → 3.57 | 2.27M → 2.11M | 973 → 635 |

- **Fix (structural):** split each scene into a play set inside the camera envelope and a
  pre-rendered backdrop panorama for the rest (strategy, section 1). Outdoors, the shadow fix
  (finding 2) matters more than the split.

## Already fine

- Prop GLBs: inn props are 0.6K to 3K triangles with 512 textures, and the menu's largest
  prop is 28K. Within budget.
- Piece LODs: generated and used on screen.
- `ShaderWarmup.keep`: a second visit opens in 0.1 to 0.7 s.

## Migration plan

The inn goes first, as the most built-out scene, then the places, then the menu. Each step is
measured with `tools/perf/profile_all.sh | python tools/perf/check_budgets.py --ratchet`.
Its figures go in the commit, along with a before/after play-view still.

1. **Remove the sharp layer.** Draw the board in the stage (finding 3). *Done for the inn:
   GPU 1.04 → 0.69 ms, video memory 255 → 185 MB.*
2. **Shadows:** project defaults to 4096 and quality 2, the place sun to 2 splits and 12 m,
   and prune casters (findings 2 and 9). *Done for the inn: project defaults, and the decor
   sets cast no real shadows. Triangles per frame 184K → 150K, draw calls 897 → 771.*
3. **Warm-up** grouped by shader and lighting, on a time budget (finding 1). *Done: the inn
   opens in 1.3 s (was 4.9 s), the menu in 1.8 s (was 5.4 s).*
4. **Static decor sets.** Drop decor outside the camera envelope (finding 4).
5. **Light rigs:** the inn's 9 omni lights become a key plus at most 3 fills; candles become
   glowing materials (findings 1 and 2).
6. **Shader library.** Fold the inn's 28 shaders into at most 8, bake static procedural
   surfaces to textures, warm a shader gallery at launch, and drop the menu's inn pre-build
   (finding 1).
7. **Mesh and material sharing, MultiMesh, texture import defaults** (findings 5 and 7).
8. **Bake tool:** camera envelope, play set plus backdrop panorama, baked `.scn`, threaded
   loading from the map (findings 6 and 11).
9. **Piece rebake** to at most 12K triangles at LOD0 (finding 8). Then repeat steps 1 to 8
   for the menu. Places from `nathan-encounters` are rebuilt to the strategy as they come to
   main.
