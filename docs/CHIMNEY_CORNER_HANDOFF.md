# Chimney corner scene handoff

## Scale, ambiance and PS1 finish — 2026-12-06 (latest)

User feedback: scene felt flat; pixelation read as a CD-ROM point-and-click (a fixed 6 px
mosaic over smooth, filtered renders), not PS1. Board must stay legible.

**Scale.** The neighbours were 1 m dollhouse boxes 1.3 m behind a real 47 cm board. Everything
past the parapet is now real metres. The two generated hero roofs keep their exact framing:
they are pushed out along their view rays by 8x about the seated camera (left roof ~17 m out,
eaves 6 m below us; middle roof ~26 m). Their old box shells and the right-hand block, whose
flat top read as a floor continuing our ledge, are gone.

**Depth.** `build_rooftop_set.gd` now bakes a low-poly city (rows 24-124 m out, eaves falling
from 24.5° to 16.3° below the horizon toward the river, so the plate's bridge and dome clear
them) plus a tall arched-window building framing the right edge. 130 houses, 13K triangles in
two merged surfaces: one shaded atlas draw, one unshaded lit-window draw. Faces are emitted
camera-facing (fixed camera); unseen sides are skipped. Beyond 70 m: two storeys, 4-sided
pots, no dormers. Textures are painted at bake time by `paint_city_atlas.gd` (PS1-style 64 px
tiles in a 256 atlas, plus `coping.png` dressed stone replacing cobbles on the parapet).
Bake order: paint, `--import`, then the set builder (not headless).
Environment depth fog (5-190 m, curve 0.5) plus height fog under -13 m separates the rows;
the plate sits at 260 m with fog disabled; atmosphere sheets are `fog_disabled`.

**Ambiance.** Cool lilac key from the right (roof slopes and stacks catch it; pieces get a
cool side against the warm lantern); flickering lantern fill (0.62 energy, presentation-only
`_process`) and emission; a camera-facing lantern halo; gas-lamp halos in the streets (one
merged mesh); three fog banks at 26/58/115 m.

**Playable camera (follow-up).** User found the original ~30° board angle unplayable. A first
fix counter-rotated everything past the parapet under a `Backdrop` node so the vista kept its
shallow composition while the camera looked down; the user rejected it ("none of the
perspective works"), and it is gone. Now there is one honest camera: `rooftop.gd` SEAT, eye
(0, 0.66, 0.80) looking at (0, 0.20, -0.14), about 26° down, scene FOV 60. The wide lens keeps
the skyline, sky and smoke in the top of the frame while the board sits low at a playable angle
with the parapet's front face below it (clear of the status line). `build_rooftop_set.gd`
splits its old constant: CAMERA/LOOK_AT (= SEAT; faces wound toward it, unseen sides skipped,
lamp halos face it) and LAYOUT (0, 0.50, 0.88; the origin the hero roofs were pushed out from
and the row angles are measured from, so the layout did not move). Keep SEAT and CAMERA in step
and rebake when the seat changes. Height fog is back (density 0.05 under -13 m).
Strict budgets pass: 363,437 primitives, 8 shaders, 0.40 ms stage GPU (with living lights).

**Living lights (follow-up).** User: lantern "blown out and doesn't behave like flame"; wanted
movement in the backdrop. The white globe came from LanternFill sitting 9.5 cm *in front of*
the glass, floodlighting it. Now the light hangs above the wick inside the globe (lights the
burner, brick and board, not the lantern's own face), and three camera-facing cards lie over the
globe along the eye's ray (GLASS_REACH 9.5 cm clears glass and guard from 30° above): an amber
glass glow, the flame (atmosphere shader `flame` mode: teardrop, blue root, wavers and leans),
and the wide halo. The flame card turns to the eye about the vertical axis only (world-upright,
so it leans on screen with the lantern under perspective, as a real flame would) and is scaled
toward the eye from the wick until it clears the glass, keeping its exact screen position.
`rooftop.gd _flicker_flame()` drives light energy/colour/sway, glass
emission, glow and flame from one FastNoiseLite: slow breath, constant flutter, and draughts
that shrink, lean and redden it. City windows: `city_windows.gdshader` replaces the unshaded
window material; the builder writes a per-window seed and opening coordinates into vertex
colour (separate RNG, so the layout is unchanged). Per window: gas swell, ~1/3 firelight,
people crossing in front of the lamp, ~1/7 rooms going dark for a spell. The hero roofs' big
windows are driven from `_play_roof_windows()` (left hearth, middle gas lamp with a passer-by).
Shader budget: the painted plate moved into the atmosphere shader (`plate` mode, transparent,
render_priority -1) to free the unshaded-standard key, so distinct shaders stay at 8.
`capture_lights.gd flame|windows` makes deterministic frames and asserts the lights change.

**Framing and pacing (follow-up).** User: left side felt empty; a lit slit above the near
building's cornice looked like a mistake; light play "looks like a rave". The slit was a
see-through gap: the shells under the hero roofs had no tops, so the gap between cornice and
hero eaves showed lit dormers on the row behind; both shells now have lead flats. Light play
slowed to dusk pace: window firelight ~1/5 of windows at 0.9 Hz and ±9%, crossings every 1-3
minutes per window (40% chance, 4-7 s), ~6% of rooms going dark for minutes; flame flutter
2.6/5.5 Hz, draughts every ~10 s; hero windows slower and gentler. `capture_lights.gd` frames
are 0.1 s apart (10 fps = real time).

**Lip pulled forward (follow-up).** A second flue added to fill the left read as tacked on, so
it is gone; instead the chimney moved left (x -0.78) so its base clears the frame edge, the
lantern stands just right of it (x -0.47), and the parapet runs on to x -1.5. The whole play set
(parapet, board, chimney, lantern, both fills) sits 8 cm nearer the seat (`rooftop.gd` LIP,
`build_rooftop_set.gd` LIP_Z), so the board centre is seen at ~41° instead of ~38° (since raised: the seat now sits at 0.98 m, centre ~51°, far rank ~34°) and is larger
in frame. The seat tilts ~5.5° further down (look-at y 0.084) to keep the board's front edge
above the status line. The sky plate, its plumes and fog banks stay where they were composed
(`BACKDROP_VIEW`, the previous seat): world-fixed like the city, so everything past the parapet
slides up together. verify_play now checks plate coverage on the top corners and mid-height
sides (below that the plate passes behind the parapet). Strict budgets pass: 374,483
primitives, 8 shaders, 0.42 ms stage GPU.

**Finish.** `common/scenery_pixel_finish.gdshader`: pixel grid follows `virtual_lines` = 270
(3 px at 900p, 4 at 1080p), 15-bit colour through a full 4x4 Bayer dither on that grid, hard
point sampling; hero/city textures use nearest filtering. Gameplay silhouette unchanged and
sharp (`gameplay_dither` uniform exists, default 0).

**Inspection fix (shared).** `board_inspect.gd` skips meshes in group `inspect_self_dimming`
and exposes `dim_amount()`; the rooftop's effect sheets join it and fade via the atmosphere
`fade` uniform. Before, the black overlay darkened each plume/halo quad's whole rectangle.
Note: the overlay is fogged like any material, so distant scenery dims toward fog teal.

Checks: strict budgets pass (`evidence/ambiance/perf_after.log`): 394,439 primitives (383,029
before; 400K cap), 167 draws, 8 shaders, 85 MB textures (89 before), 0.41 ms stage GPU,
1.48 ms p99. `verify_play.gd` and `verify_pixel_filter.gd` pass (all five views). Hero-roof
LOD bias had no effect (their unwelded bakes do not simplify); not relied on. Evidence and
iterations: `evidence/ambiance/` (`before.png`, `v1..v10.png`, `before_after.png`).
`capture_detail.gd` renders narrow-lens debug/asset stills from the seat. Demos updated:
scenes/chimney-corner.png, other/chimney-smoke.gif (now includes flicker; built with the
ComfyUI embedded Python, which has Pillow), assets/rooftop-city.png,
other/chimney-corner-before-after.png. No commit.

## Rooftop depth revision — 2026-12-06

User rejected the prior fine-pixel city-card composition as flat. This pass keeps
camera/board/hero props, replaces disconnected slabs with a continuous supported
stone shelf and orthogonal return, and adds baked neighboring building shells,
cornices, window recesses and a lower actual generated roof in the middle distance.
`build_rooftop_set.gd` bakes `RoofStructure.tscn` using shared scene-kit MultiMeshes.
Run with the actual renderer (not headless): dummy rendering does not save buffers.
The distant plate is now `city_atmospheric.png`, cropped to keep bridge/dome high;
texture repeat disabled. Nearby building shells are real geometry. No new gameplay.

Pixel blocks increased 3 → 6 native stage pixels, dither reduced .32 → .08 and
palette blend .60 → .45. Board silhouette exclusion remains unchanged. Two additional
animated plumes have world-space roots on the actual roofs; distant roots use updated
plate UVs. Camera does not move during inspection; only board rotates/lifts.

`prepare_middle_roof.py` derives `props/middle_roof.glb` from textured left_roof.
Final method ONLY removes rear-facing faces outside the fixed camera envelope
(51,696 retained triangles); the simplification attempt damaged railing and was
replaced. The generated near roof remains untouched. Never use this view-dependent
mesh for a free-orbit camera. Source material maps retained, imported compressed
with mipmaps. Frame inspection confirmed railing/window silhouette retained.

Final checks: 54 run tests pass, verify_play passes inspection/picking/three aspects/
zoom/move/AI/undo, verify_pixel_filter passes all five views (22,171 unchanged protected
samples at normal view), smoke capture observes animation. Strict scene budgets pass:
383,029 rendered primitives, 8 spatial shaders, 89 MB textures, 510 ms open, 1.28 ms
p99 frame, .39 ms stage GPU. Evidence: perf_depth.log, verify_depth.log,
verify_pixel_depth.log, smoke_depth.log, play_view.png and smoke.gif. Saved configured
scene/GIF demos. This is a reviewable composition revision, not user-approved final art.


## Scenery-only pixel filter — 2026-12-06

Implemented the user's requested split. `common/scenery_pixel_finish.gdshader`
applies a three-stage-pixel grid and the existing menu's 31-step palette/Bayer blend
to scenery, including props, backdrop and the animated atmosphere. The prior
grade/vignette is retained for both scenery and gameplay. HUD remains native.
Camera and all asset/board transforms are unchanged.

`common/gameplay_silhouette.gd` and `.gdshader` project cached board/piece geometry
on the GPU into a **2D-only** mask viewport (`disable_3d=true`). There is still just
one 3D scene, native stage size, and one set of 3D lighting/shadow passes. Mask geometry
uses imported LOD indices at a conservative half-pixel projected threshold; original
stage shading and MSAA pixels are retained inside the silhouette plus a one-pixel
edge guard. Masks follow current transforms at frame_pre_draw and refresh on added
gameplay meshes, including moves/promotions. No screen rectangle or fixed board crop.

This helper is reusable but currently enabled only in the rooftop's presentation
hook. Its union silhouette is appropriate to this fixed-camera play/inspection
envelope, where gameplay is foreground. It does not perform a separate depth test
against scenery: encounters with an opponent's hand crossing in front of the board
need occluder-aware masking before adopting it. Do not claim a universal depth mask.
2D MSAA is unsupported by Compatibility; the mask uses the original 3D MSAA color
with a one-native-stage-pixel protection guard, not unsupported 2D antialiasing.

Evidence: `pixel_disabled.png`, `pixel_play.png`, `pixel_inspect.png`,
`pixel_aspect_900.png`, `pixel_aspect_2100.png`, `pixel_mask.png`, `verify_pixel.log`.
`verify_pixel_filter.gd` toggles only the filter with motion frozen and proves
protected samples unchanged (22,171 normal-play samples; 11,918 inspected;
9,096 portrait) while scenery changes. Also covers ultrawide and real move/AI.
The checker samples normalized coordinates because window stretch can make the
stage/mask larger than the final window capture. Shared gameplay smoke test and all
54 run-contract tests pass. `perf_pixel.log` passes strict scene budgets; the extra
mask is a 2D pass, not a second 3D viewport. No commits/push or unrelated resets.
Final still and smoke GIF are updated in the configured demos folder.

## Real left roof and animated exhaust — 2026-12-06

Nearest left roof is now a generated 3D model (`props/left_roof.glb`), with the
existing camera, board, chimney and oil-lantern transforms preserved. New plate
`references/city_no_smoke.png` removes both the duplicated left building and ALL
painted exhaust, while retaining the distant bridge/city and low atmospheric fog.
Four separate plumes attach to measured factory-stack UV anchors; shader billows
travel upward/downwind with independent phases. No gameplay RNG or state changes.
`atmosphere.gdshader` adds fixed-anchor directional advection using the shared menu
noise include, with at most three noise evaluations. One rooftop shader serves fog
and smoke; the original menu shader is unchanged. Low fog remains separately animated.

Roof provenance: `references/roof_smoke_provenance.md`; generation job
`artifacts/asset_harness/c223df0db7ad`, official export `left_roof_official`, selected
geometry and paired previews `left_roof_runtime`, bake/package `corrected_roof_textured`.
The 15K target trial badly collapsed and was rejected; selected mesh has 99,921
triangles, one 1024 PBR set plus isolated amber-window emission. This exceeds the
15K large-prop and 1 MB GLB budgets (5.8 MB GLB): experimental, not production-approved.
Official mesh is preserved. Bake verifier passes exact positions/winding and seeded
source equality. Source normals transferred without moving vertices. Some generated
window/roof detail remains imperfect. No substitution of procedural roof geometry.
Task-owned ComfyUI PID 13444 was stopped idle before final Blender/Godot work.

Validation: all 54 run tests pass. `verify_roof.log` checks inspection/picking,
move/AI/undo and plate/plume anchors over three window aspects and three zooms.
`verify_smoke.log` confirms changing plume pixels with the camera fixed. Six-second
demo `smoke.gif` (60 frames / 10 fps, 1.2 MB); capture source `capture_smoke.gd`.
Strict scene budget pass in `perf_roof.log`: 422 ms open, 1.07 ms p99, .42 ms GPU,
266,309 rendered triangles, 121 draws, 8 shaders, 76 MB textures. Prior scene evidence
in `evidence/before_roof_smoke.png` and `evidence/perf_before_roof_smoke.log`.

**Pixel-filter direction confirmed by user (implemented in the checkpoint above):** environment/props/smoke should receive
the pixel treatment, while board and pieces stay sharp. This is NOT implemented yet.
The inherited `common/scene_finish.gdshader` currently applies only grade/vignette,
explicitly excluding the menu pixel grid/dither. Do not claim the scene already uses
selective filtering. Implement a dedicated follow-up that preserves native rendering,
the single 3D viewport, board inspection and correct object-edge occlusion; do not
reintroduce the old low-resolution stage plus second board viewport removed for perf.

## Corrected prop integration — 2026-12-06

User requested replacing the broken chimney and box lantern while preserving the
latest framing. Both are now replaced by `props/chimney_corrected.glb` and
`props/oil_corrected.glb`. Camera, board transform, backdrop and parapet framing are
unchanged. Chimney retains its corrected source's intentional/imperfect surface
damage; the earlier missing wedges from the failed reduction are gone. Oil lantern
uses the revised rounded design, with localized glass emission and warm unshadowed
fill. Glass remains opaque/frosted, not transparent with a separate visible flame.

Preserved official source meshes: `corrected_chimney/geometry.glb` and
`corrected_oil/geometry.glb` under `artifacts/asset_harness`. Runtime reductions and
paired front/rear evidence: `artifacts/asset_harness/rooftop_corrected_runtime`.
Blender collapse: chimney 14,997 triangles; oil 29,975 triangles. The 1.5K oil trial
visibly destroyed the body/handle and is retained as rejected evidence. **Oil is
still above the 1.5K small-prop budget, and both embedded-texture GLBs exceed 1 MB.**
These remain experimental assets, not production-budget approved. Do not force
another destructive reduction or label scene-level passes as per-asset approval.

Texture jobs: `corrected_chimney_textured` and `corrected_oil_textured` under artifacts.
Seed 42 corrected shape graphs reused; texture seed 43, corrected 12-step shifted
Euler, no-weld UV bake, 1024 chimney / 512 lantern textures. Verifier confirms exact
visible triangle coordinates/winding and exact regenerated dense source meshes.
Packaging transfers source normals without changing geometry, centers the feet,
and bakes an emission mask only for the oil globe. Sources and .blend files retained.
Scripts: `prepare_corrected_props.py`, `texture_corrected_props.py`,
`verify_corrected_textures.py`, `package_corrected_props.py`. Task-owned ComfyUI
PID 14472 was stopped after checking its queue was empty, before Blender/Godot.

Evidence: `play_view.png`, `props/oil_ingame.png`, `props/chimney_ingame.png`,
`perf_props.log`, `verify_props.log`. Strict scene budget pass: 422 ms open,
1.06 ms p99, 0.34 ms GPU, 166,382 rendered triangles (previously 301,028), 117 draws,
8 shaders, 74 MB textures. No registered baseline for this experimental scene was
changed. Demos are copied to the configured Desktop folder; no commit/push.

**Next visual direction from user:** the closest roof on the left should be
considered for a real 3D asset, and smoke should be animated. Keep the established
composition. Extract/generate that roof separately, remove its painted duplicate
from the plate, and retain the distant city/bridge as softer backdrop. The current
plate contains large static painted smoke plumes: remove those before adding
separate animated plumes at stable chimney anchors. Existing small smoke/fog shader
motion is not evidence that the large painted plumes animate. These are follow-up
directions, not work claimed completed by the prop replacement.

## Reference correction — 2026-12-06

User explicitly supplied the stylized composition again as the correct framing
reference (`references/composition_current.png`). It supersedes the prior assumption
that the photographic composition alone should guide framing. Built-in imagegen
removed foreground objects from this reference to make `city_reference_matched.png`,
preserving the large left dormer roof, central roofs, right building and bridge/dome
locations. This is now a single composed architectural plate with separate runtime
fog/smoke; the previous separate near-roof card was removed because its silhouettes
did not match. Most smoke in the reference-matched plate is static, not animated.
The camera is lower, board presentation scale is 1.18, the supporting ledge narrower,
and its right return angles toward the viewer as in the reference. Gameplay stays
the existing sparse 6x6 battle, not the reference's full 8x8 setup. Old chimney and
box lantern still need replacement; this pass does not certify those assets.
Latest evidence: `play_view.png`, `verify_match.log`, `perf_match.log`;
prior still/profile retained under `evidence/before_reference_match.png` and
`evidence/perf_before_reference_match.log`. Coverage tests now check the single plate.

## Composition pass — 2026-12-06

Replaced the sharp crowded city card with `references/city_atmospheric.png` and
added a separate transparent `references/near_roofs.png` layer, with shared animated
mist between the distant city and nearer roofs and a second bank ahead of the roofs.
Built-in imagegen produced both assets; prompts and provenance are in
`experiments/chimney_corner/references/layers_provenance.md`.
Lowered the seated camera, moved the framing chimney left, subdued the paving and
fill lights, and added a real 3D return to the parapet. Board/roof/chimney/lantern
remain 3D. This is a composition pass, **not corrected-prop integration**: the old
damaged chimney and provisional box lantern are still present. Corrected chimney
and revised oil-lantern geometry remain preserved for a subsequent material/budget pass.

Camera-aligned planes suit the verified fixed camera: shared inspection moves the
board, not the camera. Both image planes now preserve aspect by covering/cropping,
and update for shared zoom as well as resize. `verify_play.gd` checks all four
corners of both planes at three aspect ratios and three zoom factors, plus actual
inspection/picking, move/AI, HUD undo and animated fog. Passed. All 54 run tests passed.
Strict profiler: `perf_layers.log`; pre-change evidence is `perf.log` and
`evidence/before_layers.png`. Do not promote the experimental scene or consider the
foreground assets approved based on scene-level performance. No commit/push.

## Latest checkpoint: corrected sampling and lantern redesign

User requested official sampling/export corrections and matched comparisons before
reduction/integration, and rejected the box lantern's overly simple design. Completed
12-step official timestep/guidance corrections and three sequential seed-42 reruns
(same chimney, same box lantern, separate new restrained oil lantern). Evidence:
`experiments/chimney_corner/evidence/corrected_sampling/README.md`.
The new design reference is `experiments/rooftop_lantern/reference_oil.png`.
All exports retain roughly 474–493K triangles using official demo remeshing, with
no additional game-budget reduction. No scene integration or new texture bake.
Export remeshing is a substantial improvement; sampling alone is not a clear visual
win. Full official BF16 inference parity remains untested. Task-owned ComfyUI stopped.

## Continuation checkpoint — 2026-12-06

Subsequent official-pipeline audit: see the correction at the top of
`docs/ASSET_GENERATION_PIPELINE.md`. The official demo uses remesh=True; our earlier
official-export candidate used remesh=False. Actual trials with the demo's remeshing
settings substantially improve the same raw meshes. Sampling schedule and guidance
cutoff mismatches were also verified. Do not treat the prototype's defects as proof
that TRELLIS itself cannot generate coherent geometry. Tight-budget reduction remains
visually poor even after remeshing; no replacement asset has been integrated.

A playable **experimental** scene now exists at
`experiments/chimney_corner/ChimneyCorner.tscn`. Open it directly (F6). It inherits
the shared Encounter, reuses the inn chess set, starts without a cinematic, and
uses ordinary `BattleParameters` from its `rooftop` entry in `run/prototype.json` (map square c4).
It is deliberately not registered on the main run map while asset quality fails.
The shared match adapter now accepts an optional `PreviewConfig`; its default
remains `res://run/prototype.json`, and live RunHost sessions still take precedence.

Camera inspection was verified in code and in game: the shared inspector rotates
and lifts the board, leaving the camera fixed. A camera-aligned distant city card
therefore works with the existing controls. The card overscans the view and was
checked at 1600x900, 900x1200 and 2100x900. The roof lip, board, chimney and lantern
are real 3D. Separate haze and smoke cards use the existing menu mist shader with
presentation-only elapsed time. The scene uses one shadowed directional light and
two unshadowed fills. The roof slab is only a composition blockout and still needs
a better worn stone finish.

Generated references: `references/chimney_reference.png` and `references/city_backdrop.png`
under the experiment. Both used built-in imagegen. The chimney went through the
real local TRELLIS geometry workflow (seed 42), official export geometry stages,
bounded CuMesh reduction, no-weld texture bake (seed 43), Blender packaging and Godot.
Raw job: `artifacts/asset_harness/be2c2ab62fbe`; downstream directories:
`chimney_official`, `chimney_reduction`, `chimney_textured`. Scripts are retained in
the experiment. Blender source: `artifacts/asset_harness/chimney_textured/chimney.blend`.

**Art blocker:** 1,402,240 raw triangles -> 987,826 official -> 14,220 candidate.
The candidate fits the large-prop triangle limit but has visible holes and deformed
masonry edges in the actual play view. It is NOT accepted. Texture verification
confirms unchanged visible triangle positions/winding and identical regenerated
dense shape, so the texture bake did not introduce the shape regression. The 98,075
triangle provisional lantern is unchanged and still violates the small-prop budget.
Neither asset has production approval. Further automatic reduction must not be
presented as an art fix; source-guided retopology/rebaking or a new reference trial
is the pending refinement choice. The rooftop has not been promoted to the main map.

Validation: `dotnet test tests/RogueChess.Runs.Tests/RogueChess.Runs.Tests.csproj`
passed all 54 tests, including the real rooftop fixture through EncounterContractHarness
at seeds 1 and 42 (moves, invalid moves, AI, undo, active saves/replay and resignation).
`verify_play.gd` passed actual Godot inspection, tilted picking, three aspect ratios,
move/AI reply, asynchronous HUD undo and animated fog. `perf.log` passes strict
scene budgets: 493 ms open, 53 ms worst opening frame, 1.03 ms p99, 0.34 ms GPU,
289,714 rendered primitives, 114 draws, 7 shaders, 82 MB textures, 105 MB video.
These scene-level numbers do not certify individual prop budgets or art quality.
No performance baseline was ratcheted for this unapproved experimental asset set.

Latest still: `experiments/chimney_corner/play_view.png`. Saved demos:
`C:/Users/isaac/Desktop/godot_chess_demos/scenes/chimney-corner.png`,
`assets/chimney-raw.png`, and `assets/chimney-reduced-candidate.png` in that same demos root.
The still renderer now includes this experimental scene. All task-started ComfyUI
processes were stopped before Blender/Godot GPU work. No commit or push was made;
pre-existing workspace changes and ignored source artifacts were preserved.

The original handoff below describes the state before this continuation.

## User's objective and art direction

Create a reusable default enemy chess encounter on a rooftop at twilight. The board
balances on the roof lip overlooking an industrial city: smokestacks, main-menu-like
fog, a prominent distant bridge, and a brick chimney framing the foreground. Reuse
the innkeeper encounter's board for now. This is an animated gameplay backdrop, not
a special encounter with an opening cinematic. Do not invent a new gameplay mechanic.

The user chose the chimney-corner composition, especially its bridge and framing
chimney. They like the main menu's low-poly atmosphere but need a readable board.
The subsequent stylized scene reference was considered too clean/cartoon-like;
the user was willing to test it, not approving a cartoon aesthetic as final art.
Aim for worn, moody industrial materials, readable foreground silhouettes, quieter
distant detail and strong board contrast. Preserve native resolution/Compatibility.

References have now been recovered from generated-image storage and copied locally:
- `experiments/chimney_corner/references/chimney_corner_composition.png`: preferred
  composition, bridge/fog/city and left brick chimney. This is the visual north star,
  not a requirement for photorealistic runtime detail.
- `experiments/chimney_corner/references/chimney_corner_stylized_too_clean.png`:
  later look study; useful composition, but explicitly too clean/cartoon-like.
- Lantern reference and tested asset: `experiments/rooftop_lantern/reference_clean.png`
  and `lantern_98k_textured.glb`. This square opaque lantern is a simplified pipeline
  test, different from the original oil lantern in the scene reference. It is a
  provisional reuse candidate, not a final approved style or performance budget.

## Read before doing work

1. `AGENTS.md`, `CLAUDE.md`, `docs/PERFORMANCE.md` and `docs/CONTENT_GUIDE.md`.
2. `docs/ASSET_GENERATION_PIPELINE.md`: current pipeline decisions and tool paths.
3. `experiments/rooftop_lantern/README.md`: detailed experiments, rejected methods,
   exact geometry/texture validation and source provenance.
4. Inspect both scene references and latest lantern in-game screenshots visually.

## Proposed scene split (implementation recommendation, not already built)

- Real 3D foreground: board and pieces, roof lip/parapet and small visible roof
  patch, framing brick chimney, lantern. Generate the chimney as its own ComfyUI/
  TRELLIS asset from a clean reference; refine/assemble using Blender. Do not generate
  the entire city as one dense mesh. The user's latest suggestion explicitly favors
  individual key assets and a partly 2D background.
- Distant city/bridge/sky: a composed 2D image on a backdrop plane, or a curved/panoramic
  surface if needed. Keep the bridge clear through atmospheric depth. Use a handful
  of depth-separated cards only where parallax materially helps.
- Motion: separate restrained fog/smoke layers and perhaps window/lantern flicker.
  Do not bake smoke motion into a still and claim it animated. Fog must not reduce
  board readability. Avoid adding unnecessary runtime lights.
- Determine the actual shared encounter camera envelope first. A single flat card
  is suitable for a constrained view, but its edges/perspective can fail during
  board orbit. Do not disable expected shared controls to hide that without discussing
  the gameplay tradeoff. Use a broader curved backdrop or suitable geometry if needed.
- Start with camera/composition and coarse placement, then asset references/generation.
  Confirm the board remains usable at gameplay distance before spending on details.

## Encounter and implementation constraints

Use `BattleParameters` and inherit `common/Encounter.tscn`; presentation hooks only.
Keep input, moves, undo, clock and leave wiring shared. Authoritative actions belong
to RunSession, simulation state belongs to RunState/EncounterState.Data, gameplay
randomness uses seeded shared contexts. Environment animation must not affect results.
Follow the representative battle-variant contract tests and run
`dotnet test tests/RogueChess.Runs.Tests/RogueChess.Runs.Tests.csproj` when integrating.
Do not fork trace/replay logic or introduce scene-owned hidden gameplay state.

No rooftop encounter has been built in this work. The only in-game lantern placement
so far is a temporary inn preview. The new chat should inspect current shared scene
APIs and run configuration, then implement through those existing contracts.

## Workflow and status

User explicitly requires the real 3D workflow. Fix ordinary tool issues without
repeated approval prompts; pause for fundamental obstacles. Preserve source meshes,
do not force budgets if shape degrades, and do not substitute procedural lantern/
chimney geometry for TRELLIS while claiming to follow the requested pipeline.
Manual retopology of generated assets is an available explicit refinement path.

The 98K lantern's surface is preserved exactly through TRELLIS texture baking. It
still has seams/degenerates and is above a normal small-prop budget; do not silently
mark it production-ready. No new lantern light/emission exists yet; dark brass in
the inn was observed, and lighting/material integration remains an art task.

Use two CPU workers and sequential heavy jobs because of the earlier watchdog crash.
Do not reopen BIOS/overclock investigation unless new evidence requires it. No heavy
jobs were intentionally left running by the handoff. Verify current processes before
starting GPU work. Use project tools already installed; avoid dependency churn.

Current workspace contains uncommitted assets/scripts/docs and unrelated user files.
Do not reset/clean the checkout or include `.codex-attachments` or unrelated test
`.uid` files in commits. This handoff did not request a new commit/push. Final scene
must satisfy performance strategy and save demos automatically. Continue work in
this same repository; local ignored artifacts would not follow a fresh checkout.

