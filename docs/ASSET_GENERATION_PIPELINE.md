# Asset generation pipeline: tested decisions

## Corrected sampling reruns — 2026-12-06

Implemented official 12-step Euler schedules with exact float32 shifted timesteps,
structure shift 5 / shape shift 3, CFG 7.5, rescale .7/.5 and guidance interval
[.6,1]. ModelSamplingSD3 is now applied before CFGOverride captures its cutoff.
`verify_official_sampling.py` passed schedule equality and every guidance decision.
The CLI refuses legacy `--textured`; use the separate high-detail geometry export.
`export-official` runs the pinned upstream remesh block with band 1, projection 0,
500K target in the existing isolated environment. UV/texture baking is not included.

Same references/seed 42, still 512, sequential jobs: chimney `c830223c183e`, original
box lantern `d1eb90829136`. New oil-lantern design tested separately as `cdeddf5dfdb2`.
Outputs: `artifacts/asset_harness/corrected_{chimney,lantern,oil}/geometry.glb`.
Final triangle counts: 492,528 / 474,348 / 483,874. No boundary or inconsistently
oriented edges remain, but 126 / 26 / 389 overfull edges remain: not manifold-certified.

Matched front/rear raw and export images and manifests are in
`experiments/chimney_corner/evidence/corrected_sampling/`. Left is old sampling,
right corrected; both export columns use the same official settings. The oil study
instead shows corrected raw left / official export right. Lighting, scale and cameras
are fixed. Remeshing makes the major visible improvement. Sampling changes surface
details but is not a clear quality win on these references; chimney brick joints and
inferred wear remain imperfect. The oil lantern is more distinctive and coherent,
but remains a study with uneven surfaces. No additional reduction or scene integration.

This establishes sampling/export settings parity only, not complete official inference
parity: native INT8 weights, preprocessing/RNG and 512 versus default 1024 cascade
remain differences. No new final PBR bake was tested. Do not infer model-wide quality
from this single-seed comparison. See the evidence README for exact controls.

## Audit correction — 2026-12-06

Do **not** conclude that the observed artifacts are inherent to TRELLIS.2. The
earlier tests were not equivalent to the official end-to-end pipeline. The code
comparison and controlled export trials below supersede that interpretation.

Official sources inspected:
- [demo export](https://github.com/microsoft/TRELLIS.2/blob/main/app.py)
- [example export](https://github.com/microsoft/TRELLIS.2/blob/main/example.py)
- [model configuration](https://huggingface.co/microsoft/TRELLIS.2-4B/blob/main/pipeline.json)
- [flow sampler](https://github.com/microsoft/TRELLIS.2/blob/main/trellis2/pipelines/samplers/flow_euler.py)

The official demo uses `remesh=True`, `remesh_band=1`, `remesh_project=0`, and a
500K-face default export target. The earlier local official-export runner used
the other branch, `remesh=False`. Its source file is byte-identical to the current
upstream postprocess.py (SHA256 `ef51a1ba0f2748ffb4c265b47d382cee956f23c6a52d0f3587e6d8beccb7e54a`).
Executing upstream code verbatim did not establish equivalence to the official app's settings.

`experiments/chimney_corner/audit_official_remesh.py` now runs the official demo's
geometry branch against both preserved ComfyUI raw meshes, at their actual 512 grid.
No inference was rerun and no source was replaced. Results:
- Chimney: 1,402,240 raw faces -> 481,168 faces; boundary edges 17,349 -> 0;
  inconsistent two-face edges 71,327 -> 0; overfull edges 20,326 -> 49.
- Cleaner lantern: 2,043,284 raw faces -> 470,246 faces; boundaries 14,830 -> 0;
  inconsistent edges 80,616 -> 0; overfull edges 26,264 -> 112.

Matched neutral front/rear renders show substantially cleaner surfaces after the
official demo remesh. Some detail is softened. This is export-stage evidence, not
proof of official-inference parity or topology certification. O-Voxel intentionally
supports open and non-manifold geometry; those counts alone are not defects.

Separate additional reductions remain unsatisfactory at the project budgets:
the remeshed chimney at 13,970 faces loses brick definition and develops pinched
surfaces, and the lantern at 1,414 faces loses frame/handle construction. A 99,922-face
remeshed lantern is cleaner than the previous 98,075-face no-remesh candidate.
These are geometry-only comparisons with identical smooth shading, not rebaked
or approved runtime assets. Official remeshing is not the earlier rejected Blender
voxel reconstruction/smoothing recipe.

The graph also differs from official sampling. `audit_sampling.py` executes the
installed schedule functions on CPU and verifies:
- Structure shift 5 and shape shift 3 match the intended official shifts.
- Shape uses 20 steps rather than the official default 12.
- Shape CFGOverride `.769` captures shift 3 and cuts guidance at sigma ~0.474,
  not the official 0.6. Structure's `.667` override is captured before the shift-5
  patch, using shift 3, and is effectively correct (~0.59964). Node order matters.
- `normal_scheduler` includes a near-zero sampling step and does not match the
  official shifted `linspace(1,0,steps+1)` sequence. At 12 structure steps, the
  maximum sigma difference is ~0.288; at the local 20 shape steps, ~0.127.
- CFG rescaling is implemented in x0 space in both; no obvious rescale-space bug
  was found. Small numerical differences still exist.

Other unisolated differences: native INT8 convrot weights versus official BF16 flow
weights; local BF16 VAE versus official FP16 decoder checkpoint names; native 512
generation versus default official 1024 cascade; preprocessing implementation and
background-removal checkpoint; per-stage reseeding versus a shared Torch RNG stream.
512 is itself a supported official mode, not an invalid setting. Equal seed numbers
do not imply identical noise across implementations. The DINOv3 backbone family
matches, but feature/numeric parity has not been established. Full official inference
was not run: its documented tested platform is Linux with at least 24GB VRAM, while
this PC is Windows/12GB. Do not replace that missing control with a claim of model failure.

Evidence: `experiments/chimney_corner/evidence/official_audit/`; generated geometry
stays in ignored `artifacts/asset_harness/official_remesh_audit/`. Runtime scenes,
working ComfyUI installation and original meshes were not changed by this audit.

Next benchmark order: official inference/export control where feasible; corrected
native sampling with explicit official sigmas and guidance cutoffs; visualbruno's
ComfyUI-Trellis2 as a same-model independent wrapper; TripoSG and Hunyuan3D-2 shape
as independent models. Keep raw generation, recommended export, reduction and PBR
baking separate, with the same two references, matched views and several seeds.
StableGen is a useful documented native-ComfyUI workflow comparator, not independent
inference. LATO.2 is a separate topology reconstruction benchmark, not a generator.

Reddit leads (anecdotes, not controlled results):
[native holes versus wrapper](https://www.reddit.com/r/StableDiffusion/comments/1wucthp/local_image_to_3d_high_quality_low_poly_preserve/),
[StableGen remesh report](https://www.reddit.com/r/TopologyAI/comments/1xmgkdl/generated_the_props_and_the_character_with/).
Primary implementations:
[visualbruno wrapper](https://github.com/visualbruno/ComfyUI-Trellis2),
[StableGen settings](https://github.com/sakalond/StableGen/wiki/TRELLIS.2-mesh-generation),
[TripoSG](https://github.com/VAST-AI-Research/TripoSG),
[Hunyuan3D-2](https://github.com/Tencent-Hunyuan/Hunyuan3D-2),
[Hunyuan3D-2GP](https://github.com/deepbeepmeep/Hunyuan3D-2GP),
[LATO.2 wrapper](https://github.com/sakalond/ComfyUI-LATO2).

The earlier experiment record follows; its no-remesh outputs are historical candidates.

Updated 2026-12-06 after the rooftop lantern experiment. This is the current decision
record; older harness recipes and early lantern reports describe experiments, not
blanket approval of their outputs. Detailed evidence is in
[the lantern log](../experiments/rooftop_lantern/README.md).

## Working contract

- Use the requested real ComfyUI/TRELLIS.2 -> Blender -> Godot workflow for foreground
  generated assets. Preserve the generated source. Do not silently replace it with
  a procedural approximation or substitute a rendered image for a claimed 3D result.
- Generate major props individually from readable references. Assemble the scene
  afterward, keeping the board/pieces readable and compatible with shared gameplay.
- Fix routine tooling problems autonomously. Stop and explain fundamental blockers.
- Preserve references, exact workflow JSON, seeds, model/tool versions, raw outputs,
  intermediate candidates, validation reports and matched comparison renders.
- Separate geometry, texture and presentation changes so a regression can be located.
  A successful export or manifold check is not an art-quality pass.
- Shape preservation takes priority over forcing a triangle count. Oversized trials
  remain experiments until scene/asset budgets and visual review pass.
- Use two CPU workers and sequential heavy jobs on this PC. Stop the task's idle
  ComfyUI process before Blender/Godot GPU work; do not stop unrelated processes.
  A prior workload coincided with a Windows watchdog crash; causation was not proven.
  No BIOS change is required or authorized by this pipeline. Avoid stress testing.

## 1. Reference design

Use one complete subject, plain background, modest perspective, consistent joints,
clear silhouettes and distinguishable materials. For initial tests prefer opaque
panels over glass, broad surfaces over dense decorative detail, and restrained wear.
AI references can contain construction ambiguities that generation turns into geometry.
For humanoids require an A/T pose, separated limbs and clearly spread fingers.

The cleaner lantern changed construction, opacity and texture complexity together;
its improvement does not isolate opacity or prove AI references intrinsically bad.
Keep the same generation graph/seed when testing a reference change.

## 2. Preserve and inspect raw generation

Use the geometry-only workflow first. Installed native minimum supported generation
is 512: structure grid 32, shape decode 32*16. We did not obtain a supported lower
resolution generation workflow. Do not label simplification as lower-poly generation.

Seed 42 and the original graph were retained through the cleaner reference comparison.
Raw meshes were ~2M triangles. Audit boundaries, edges incident to >2 faces, inconsistent
winding, degenerates, duplicates and connected components. Show the raw shape before
cleanup. A raw decoder output is not guaranteed watertight or ready for retopology.

## 3. Use the reference export geometry stages before reduction

For this test the official TRELLIS.2 `o-voxel/o_voxel/postprocess.py` geometry section
ran verbatim with CuMesh, `remesh=False`, target 1,000,000. It fills holes, builds a BVH,
simplifies, removes duplicates/small components, repairs non-manifold edges and unifies
orientations. See [runner](../experiments/rooftop_lantern/run_official_export.py).
This is the official geometry section, not a claim that full official texture export
or the complete official model-inference implementation was used.

The serialization investigation established exact decoder->GLB vertices (after axis
rotation) and face indices. Float32 VAE replay did not materially improve defects;
independent sparse-neighbor checks found no corner lookup error. No decoder source
bug or serialization fix was established. Quantized vs full-precision generation
was not compared. The actual integration gap was bypassing reference postprocessing.

Cleaner raw -> official geometry result:
- 2,043,284 -> 941,603 triangles.
- 26,264 -> 0 overfull edges; 80,616 -> 1 inconsistent two-face edges.
- 14,830 -> 34,215 boundary edges: NOT watertight despite improved appearance.
- 99th-percentile sampled bidirectional surface distance <0.009% of object height;
  sampled maximum 0.317%. These are not exact Hausdorff/self-intersection guarantees.

## 4. Inspect seams; simplify with visual stop conditions

Only 7,632/34,215 boundary edges were in exactly coincident edge groups. Diagnostic
exact welding left 26,534 boundaries and recreated 699 overfull edges. Do not weld
everything blindly or assume all remaining edges are harmless UV seams.

Try each reduction independently from the official processed source. The tested
bounded CuMesh collapse trials used default weights, at most 80 steps and threshold
at most 1e-5. See [runner](../experiments/rooftop_lantern/trial_official_reduction.py).
100K target produced 98,075 triangles; 30K produced 28,364. The 98K version is the
provisional candidate; 28K visibly damaged handle/frame edges and is not preferred.
The candidate remains open and has a few invalid/degenerate elements. A static prop
need not always be watertight, but visible gaps and shading errors still need review.

Compare identical neutral material, camera and lighting on both front and rear;
measure sampled distances and inspect thin parts/silhouettes. Never accept solely
because a numeric error percentile or target count passes. Manual Blender retopology
guided by the TRELLIS source remains a fallback, not a completed step.

Rejected routes: aggressive original raw decimation plateaued near 221K and damaged
surfaces; voxel reconstruction + smoothing + ~3K reduction produced the rejected
rounded/playdough lantern. QuadriFlow preflight and scale workarounds did not produce
an acceptable asset. Do not recycle that old `lantern.glb` as the approved prop.

## 5. Generate textures, bake onto the selected geometry

The working texture path uses the same seed-42 cleaner shape, TRELLIS texture seed 43,
then 1024px base colour, metallic and roughness maps. Bake against the dense reference
onto the selected 98K mesh. Do not invoke the legacy textured graph's 25K decimator.
Do not bake dense mesh defects into a normal map by default. Keep panels opaque;
emission/light is an explicit presentation choice, not an inferred generated feature.

Important installed ComfyUI behavior: `UnwrapMesh` with weld_distance=0 still chooses
an epsilon weld. It changed geometry and failed verification. The tested adapter
[texture_mesh_input.py](../experiments/rooftop_lantern/texture_mesh_input.py) disables
welding through isolated function globals, retaining native charting/packing without
globally patching ComfyUI. Input arrays bypass importer cleanup. UV seam vertex
duplication is expected; triangle coordinates/winding must remain identical.

[texture_98k.py](../experiments/rooftop_lantern/texture_98k.py) is the tested example;
[verification](../experiments/rooftop_lantern/verify_textured_98k.py) checks all visible
triangles and regenerated dense source exactly. Final GLB contains 98,075 triangles
(six pre-existing zero-area faces), 63,128 UV vertices, two embedded images, one
material, 3,598,620 bytes. It is not topology-certified or budget-approved.

## 6. Judge inside Godot

Use Compatibility at native resolution, existing scene lighting and the actual
pixel-finish shader. Do not promise a low-resolution filter to hide broken geometry.
Check play distance and close views before art approval. Current brass reads very
dark in the inn; reducing metallic strength to 0.45 did not meaningfully improve
the tested angle. Main deliverable retains untouched TRELLIS maps/material. No
emission or extra lights were added. This remains a visual prototype.

Runtime candidate: `experiments/rooftop_lantern/lantern_98k_textured.glb`.
Preview: Godot `--script res://experiments/rooftop_lantern/preview_ingame.gd -- --textured-98k`.
Screenshots: `textured_98k_ingame_lit_detail.png`, `textured_98k_ingame_pixel.png`.
Playable scenes remain unchanged. Before integration obey [performance](PERFORMANCE.md),
run scene profiling/budget checks and save demos per [CLAUDE.md](../CLAUDE.md).

## Local tools and reproducibility

- Repo: `C:/Users/isaac/Documents/git/godot_chess`.
- ComfyUI portable: `.tools/ComfyUI_windows_portable`, Python 3.13, Torch 2.14.1+cu130,
  native TRELLIS nodes; loopback API `http://127.0.0.1:8188`.
- Blender: `C:/Users/isaac/Documents/Blender/blender.exe` (5.3.0); use
  `--background --factory-startup --threads 2 --python-exit-code 1` for batch scripts.
- Godot: `C:/Users/isaac/Documents/Godot/Godot_v4.7.2-stable_mono_win64_console.exe`.
- Official geometry environment: `.tools/trellis_official_export/Scripts/python.exe`,
  Python 3.10.22, Torch 2.6.0+cu124, CuMesh 0.0.1+cu124torch2.6. Isolated from ComfyUI.
  Working third-party upstream CuMesh Windows build is recorded in the lantern log.
  The earlier Deathdadev wheel lacked RTX 3080 Ti kernels and was replaced.
- Hardware: RTX 3080 Ti 12GB, i9-12900K, RAM32GB. Reuse models; do not reinstall
  the working generator to solve exporter dependencies.
- Job roots under ignored `artifacts/asset_harness`: `7ba20ec46891` original raw,
  `clean_reference` cleaner raw, `official_export` geometry stages, `official_reduction`
  trials, `lantern_98k_textured` bake. `model_00002.glb` is the accepted no-weld bake;
  `model_00001.glb` is the rejected implicit-weld result.
- Custom nodes: `lantern_mesh_input` needed for no-weld bake; `lantern_diagnostics`
  captures only with TRELLIS_DIAG_DIR set. Leave diagnostic capture off normally.
- Tools/models/raw jobs are ignored local artifacts, not backed up by a source commit.
  Keep final selected assets, reference images, scripts and compact reports in project
  paths. Current scripts are tested examples with hardcoded lantern paths, not a
  fully generalized production harness. Parameterize carefully for the next asset.
- Demos: `C:/Users/isaac/Desktop/godot_chess_demos/assets/`; still workflow updates
  them. Current work has not been committed/pushed as part of this documentation task.
