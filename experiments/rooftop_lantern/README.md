# Lantern pipeline trial

Status: completed isolated TRELLIS.2 -> Blender -> GLB test. No rooftop scene added.

## Deliverables

- `lantern.glb`: 2,900 triangles, one material, embedded 512px textures, 622,744 bytes.
- `preview.png`, `back.png`: actual Blender renders of the exported asset's working mesh.
- `validation.json`: reimported GLB topology and budget checks.
- `reference.png`: image used for generation; `raw_preview.png`: dense source preview.
- `verify_godot.gd`: direct Godot GLTFDocument load and mesh/material checks.

This is a rigid prop, so no skeleton is needed. Glass is opaque, with generated texture
artifacts still visible. Metallic 0.35 and roughness 0.65 are Blender-authored; the
albedo comes from TRELLIS vertex colors. It is a pipeline proof, not final art approval.

## Diagnosis and processing

Blender's QuadriFlow preflight rejects edges whose componentwise coordinate differences
are below 1e-4, even if ordinary manifold checks pass. Scaling the mesh temporarily
allowed QuadriFlow to finish, but its reduced output retained boundary defects. The
accepted alternative reconstructs the dense TRELLIS surface at 256-voxel height,
reduces it with Blender triangle decimation, and locally relaxes intersecting regions.
It does not replace the source with a procedural lantern.

Source: https://github.com/blender/blender/blob/main/source/blender/editors/object/object_remesh.cc

Final GLB reimport: zero boundary/nonmanifold/inconsistent edges, zero degenerate faces,
positive volume, and zero nonadjacent BVH overlap candidates after welding UV seams.
This is a closed manifold game mesh, not a manufacturing certification.

## Local provenance and reproduction

The following directories are local, git-ignored artifacts:

- `artifacts/asset_harness/17288132c771`: original textured job; early reduction damaged geometry.
- `artifacts/asset_harness/7ba20ec46891`: dense TRELLIS geometry, seed 42, plus job/prompt/history.
- `artifacts/asset_harness/667b13c46d15`: dense TRELLIS colored mesh, avoiding early UV simplification.
- `7ba20ec46891/reconstruction_smooth/asset.blend`: accepted reduced mesh with preserved source.
- `7ba20ec46891/completed/lantern.blend`: finished working file with source, UVs, materials and lighting.
- `7ba20ec46891/completed/`: baked textures, GLB, renders and reports.

Scripts in this folder implement generation, reconstruction, Blender preparation,
retopology, baking/export and validation. Run Blender scripts with `--background
--factory-startup --threads 2 --python-exit-code 1 --python SCRIPT -- ARGS`.
`finish_lantern.py` takes reduced blend, output directory, then colored source GLB.
`validate_lantern.py` takes exported GLB and output JSON path.
`finish_lantern.py` explicitly limits render/bake workers to two and disables denoising.

A Windows watchdog crash interrupted the earlier finish. The `final/` GLB and image
were unreadable despite existing on disk; `completed/` was regenerated from the intact
source, visually inspected, and reimport-validated. Earlier rejected artifacts and the
original failure report remain for diagnosis. No BIOS changes were made by this work.

No gameplay scene changed, so scene performance baselines were not rerun. The isolated
prop passes the medium-prop geometry, texture and file-size budgets.

## In-engine preview

Run Godot with --path . --resolution 1600x900 --script res://experiments/rooftop_lantern/preview_ingame.gd. It temporarily places the prop at 60% scale beside the inn board, using the existing inn lighting. ingame_inn.png uses the current scene grade; ingame_pixel.png and ingame_detail.png use the existing menu pixel-finish shader at native resolution. The preview does not change Inn.tscn or persist encounter state. No emission or extra lantern light is added. The actual main-menu low-resolution presentation is not reproduced; the native-resolution constraint is retained.


## Geometry comparison

raw_vs_processed.png shows the original dense TRELLIS GLB (left, 1,954,518 triangles) and final reduced mesh (right, 2,900 triangles), with matching scale, orientation, neutral material, smooth shading, orthographic camera and studio lighting. compare_geometry.py imports the original GLB directly. Textures are intentionally excluded to isolate geometry. The comparison exposes substantial loss of crisp construction during reconstruction/reduction; passing topology checks did not preserve art quality.


## Direct simplification experiments

The original prompt already used the installed implementation's minimum supported generation resolution: structure grid 32 feeds shape_generation_512 and decodes at 32*16=512. No lower-density generation result is claimed. The installed VaeDecodeStructureTrellis2 node supports only 32 and 64; a lower-than-512 generation experiment would require a separate unsupported workflow.

Direct Blender collapse decimation was tried independently from the untouched raw mesh at targets 50K, 20K and 10K. All stopped at 221,432 triangles and visibly damaged the surface. A coincident-point weld at 1e-6 source units merged zero vertices; normal recalculation did not resolve the problem (221,421 triangle floor). These outputs are rejected, not replacements for the delivered asset.

Raw topology diagnostics: 55,942 boundary edges, 107,890 nonmanifold edges (including boundaries), and 405,753 inconsistently oriented manifold edges. Thus the raw silhouette is sharper than the processed version, but its topology is not a clean input for straightforward collapse. Scripts and rejected files are retained in artifacts/asset_harness/lantern_direct_trial and lantern_weld_trial. Gentle higher-count reductions are in lantern_gentle_trial. All comparison images use matched neutral studio lighting and smooth shading; no textures.


Gentle comparison, left to right: untouched raw (1,954,518), direct 999,998, direct 499,999, direct 249,999 triangles. All retain the overall silhouette better than the old reconstructed 2,900-triangle output, but surface artifacts worsen with reduction. None is approved as a game-ready replacement. Next investigation should distinguish TRELLIS decode/export topology defects from actual generated surface defects before any further remeshing.

## Decoder/export investigation (2026-12-06)

No source fix has been established, and no further cleanup was applied during this investigation.
The previous 2,900-triangle asset is visually rejected despite its topology checks.

`decoder_audit.json` compares captured decoder output with the actual exported GLB:
all face indices are identical, and all positions are identical after the documented
Z-up to Y-up rotation. Both contain 55,942 boundary edges, 51,948 edges with more
than two incident faces, and 405,753 inconsistently oriented two-face edges.
The exporter does not introduce these defects.

An independent NumPy reconstruction of the sparse grid finds the same four corners
for every emitted quad, no duplicate voxel coordinates, and no accepted out-of-bounds
quads. Float32 archived split weights can choose different diagonals than native
half-precision products; this check is not a bit-exact reference decoder comparison.
Replaying the captured normalized latent through the shape VAE in float32 still
produces 55,970 boundary and 52,041 overfull edges (`decoder_fp32_audit.json`).
This rules out half-precision decoding as the principal cause for this sample, but
does not test the quantized generation model against the official full-precision model.

The raw geometry workflow bypasses the reference application's postprocessing.
Microsoft's [reference exporter](https://github.com/microsoft/TRELLIS.2/blob/main/o-voxel/o_voxel/postprocess.py)
explicitly fills holes, repairs non-manifold edges, removes duplicate faces and small
components, and unifies face orientations around simplification. Raw decoded geometry
must not be described as a watertight, retopology-ready asset. The installed ComfyUI
QEM implementation has sheet-splitting helpers, but does not reproduce that entire
export sequence. Splitting vertices alone can replace overfull edges with open seams;
zero overfull edges would not prove this problem solved.

Reproduction scripts: `decoder_capture.py` is an opt-in ComfyUI custom-node diagnostic,
enabled only by `TRELLIS_DIAG_DIR`; `run_decoder_audit.py` submits the seed-42 graph;
`audit_decoder.py` checks serialization; `reference_conversion.py` checks sparse
connectivity; `replay_vae.py` tests float32 decoding. Captures are under the ignored
`artifacts/asset_harness/decoder_audit` and `decoder_fp32` directories. The diagnostic
hook does not alter the returned tensors. ComfyUI was stopped after capture; no
generation or Blender process is left running by this investigation.

Next prerequisite is a controlled comparison with the official generation/export
pipeline, retaining the original dense mesh and measuring shape preservation. There
is currently no evidence supporting a decoder code patch or an exporter serialization
patch. Do not resume aggressive reduction or claim that topology is fixed.

## Cleaner reference controlled trial (2026-12-06)

`reference_clean.png` was generated with the built-in image_gen tool using the exact
prompt in `reference_clean_prompt.txt`: a square brass lantern with opaque ivory
panels, simple posts, a pyramidal roof and one substantial handle. This changes
construction and texture complexity as well as opacity; it does not isolate which
of those changes matters most.

`run_clean_reference.py` copies the original seed-42 graph and changes only the image
and output prefix. `audit_clean_reference.py` verifies every other graph value is
identical. The new raw GLB is `artifacts/asset_harness/clean_reference/model_00001.glb`.
No cleanup, welding, normal recalculation, remeshing or decimation was applied.

`raw_reference_comparison.png` shows original-reference output on the left and
clean-reference output on the right, at equal display height with identical neutral
studio shading and camera. Reproduce with Blender `--background --factory-startup
--threads 2 --python-exit-code 1 --python experiments/rooftop_lantern/compare_clean_reference.py`.
Smooth shading is display-only; both source GLBs remain unchanged.

The new output has 2,043,284 triangles versus 1,954,518 originally. Boundary edges
fall from 55,942 to 14,830; overfull edges from 51,948 to 26,264; inconsistent
two-face edges from 405,753 to 80,616. Full checks and hashes are saved in
`clean_reference_audit.json`. Panels and handle are visibly cleaner, but roof
striping and invalid topology remain. This supports reference quality/complexity
as a contributor, not a complete solution or proof that AI-generated references
in general are unsuitable. No game-ready replacement has been approved.

## Official export geometry trial (2026-12-06)

`official_export_comparison.png`: left is the untouched cleaner-reference lantern;
right is the official TRELLIS.2 standard export geometry path, target 1,000,000,
`remesh=False`. `run_official_export.py` executes the actual upstream source between
the GPU-transfer and UV-parameterization markers, without rewriting the algorithms.
It includes hole filling, BVH creation, simplification, duplicate removal,
non-manifold repair, component removal and orientation unification. The input GLB
is rotated back to native Z-up and output back to glTF Y-up without rescaling.
UV unwrapping and texture baking are omitted because this is an untextured geometry
comparison, not a full textured `to_glb` run. Trimesh serializes the result with
`process=False`.

The export improves appearance substantially but is NOT watertight:
- Triangles: 2,043,284 -> 941,603.
- Overfull edges: 26,264 -> 0.
- Inconsistently oriented two-face edges: 80,616 -> 1.
- Boundary edges: 14,830 -> 34,215. Splitting non-manifold sheets can leave seams;
  fewer overfull edges does not establish closed topology.

`measure_official_shape.py` samples 100,000 area-weighted surface points in each
direction, fixed seed 42, and measures distance to the opposite triangle surface
using CuMesh BVHs. The 99th percentile is below 0.009% of source height in both
directions; the largest sampled distance is 0.317%. These are sampled distances,
not an exact Hausdorff bound or a self-intersection test. Small holes/blemishes
remain visible. The visual improvement does not establish game readiness.

Installed separately in `.tools/trellis_official_export`: Python 3.10.22,
PyTorch 2.6.0+cu124, CuMesh 0.0.1+cu124torch2.6, NumPy 2.2.6, Trimesh 5.2.2.
ComfyUI's environment is unchanged. CuMesh is a third-party Windows compilation of
the upstream library from
https://github.com/PozzettiAndrea/cuda-wheels/releases/download/cumesh-latest/cumesh-0.0.1%2Bcu124torch2.6-cp310-cp310-win_amd64.whl
The older Deathdadev wheel failed a one-triangle test with CUDA error 209 (missing
GPU kernel image) and was replaced before processing the lantern.

Upstream source:
https://github.com/microsoft/TRELLIS.2/blob/main/o-voxel/o_voxel/postprocess.py
SHA256: `ef51a1ba0f2748ffb4c265b47d382cee956f23c6a52d0f3587e6d8beccb7e54a`.
Local raw/processed GLBs, exact executed geometry code, stdout and reports are in
`artifacts/asset_harness/official_export`. Summary reports are retained here as
`official_export_audit.json` and `official_export_shape_distance.json`.
Reproduce processing with the isolated Python and `run_official_export.py`; render
with `compare_clean_reference.py -- --official` using the Blender command above.
CPU workers remain limited to two and heavy jobs run sequentially.

## Seam inspection and bounded 100K/30K trials (2026-12-06)

`trial_official_reduction.py` audits the official output without changing it, then
starts each reduction independently from that output. It uses CuMesh's collapse
primitive with its default weights, limiting threshold escalation to 1e-5 and
iterations to 80. This is a guard against unbounded budget chasing, not a geometric
error guarantee. No welding, reconstruction, smoothing or extra hole filling occurs.

Of 34,215 original boundary edges, 7,632 (22.3%) belong to exactly coincident edge
groups. A hypothetical exact-position weld leaves 26,534 boundary edges and creates
699 overfull edges. The remaining boundary graph has 490 components, including
long connected seam networks. Component span/perimeter does not measure gap width.
These are not all harmless duplicate-vertex seams; a blanket weld is inappropriate.
Small visible defects remain around joints and edges in the front/reverse renders.

100K target: 98,075 exported triangles (Blender imports 98,073), 8,832 boundary edges,
4 overfull edges. 30K target: 28,364 triangles, 3,860 boundary edges, zero overfull
edges. Neither is watertight. The two-face import difference is recorded rather than
treating the rendering count as the authoritative GLB count.

Area-weighted surface distance, 100K points per direction, fixed seed 42:
source-to-trial 99th percentile is 0.0416% of source height for 100K and 0.239% for
30K; sampled maxima are 1.09% and 1.22%. These are not exact worst-case bounds.
At close view the 100K trial shows modest edge waviness, while the 30K trial visibly
damages handle/frame edges and panel joints. Retain 100K as a provisional in-game
preview candidate; reject 30K as the preferred shape-preserving result. Neither
replaces the source or the game's current prop.

`official_reduction_comparison.png` and `_rear.png` show source / 100K / 30K with
identical camera and neutral smooth shading. Reproduce with the existing comparison
script's `-- --reduction` and `-- --reduction --rear` options. GLBs and detailed
reports are in `artifacts/asset_harness/official_reduction`; retained summary files
are `official_reduction_seams.json` and `official_reduction_trials.json`.

## TRELLIS texture bake on preserved 98K mesh (2026-12-06)

`lantern_98k_textured.glb` is the new experimental textured candidate, separate from
the old `lantern.glb`. It embeds 1024px base colour and packed metallic/roughness
maps generated by TRELLIS (shape seed 42, texture seed 43). No normal map, emission,
transparency, additional light or material repaint was added. Panels stay opaque.
Standalone maps are `textured_98k_base_color.png`, `_metallic.png`, `_roughness.png`.

`texture_98k.py` clones the cleaner reference graph, adds the TRELLIS texture stage,
and bakes onto the existing independent 100K-target trial. There is no decimation
node. `texture_mesh_input.py` supplies a fixed-array mesh adapter and a no-weld UV
adapter, installed as local custom nodes under ComfyUI/custom_nodes/lantern_mesh_input.
The stock UnwrapMesh's zero weld setting actually selects a default epsilon weld;
the first bake therefore failed exact geometry validation and is rejected. The
adapter uses an isolated function globals dictionary to bypass welding without
patching ComfyUI's shared function. It retains native charting and packing.

Accepted local output: `artifacts/asset_harness/lantern_98k_textured/model_00002.glb`.
Rejected automatic-weld output: `model_00001.glb`. `verify_textured_98k.py` verifies
every nonzero-area triangle's positions and winding exactly against the 98K input,
and verifies the regenerated dense texture source exactly matches the original
cleaner lantern. Both input and textured GLB contain 98,075 triangles, including
six pre-existing zero-area triangles. UVs split vertices to 63,128; this is not
surface subdivision. Verification is retained in `textured_98k_verification.json`.
Known open seams are not repaired or concealed by claiming a topology pass.

Run the existing Godot preview with `-- --textured-98k`. It places a temporary
30cm-tall lantern beside the inn board and captures the actual inn lighting,
standard scene grade and menu pixel_finish shader at native resolution. Main
screenshots are `textured_98k_ingame_lit_detail.png` and `textured_98k_ingame_pixel.png`.
The dark side is retained as `textured_98k_ingame_detail.png`. Generated dark brass
loses detail in the low light; these captures are not a final art approval.
An optional `--calibrated` preview lowers metallic strength to 0.45 without changing
the asset/maps; it did not meaningfully improve the first camera angle and is not
the main deliverable. No playable encounter scene is modified. This oversized
experimental asset has not passed game-ready scene/prop performance budgets.

ComfyUI was stopped before rendering in Godot. GPU jobs ran sequentially and CPU
workers were limited to two. Geometry verification and Godot rendering completed
successfully; `git diff --check` passed.

