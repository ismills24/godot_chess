# Matched sampling and export comparisons

2026-12-06. These are geometry studies, not approved production assets.

For `chimney_*` and `lantern_*` images, **left is old sampling, right is corrected**.
`raw` preserves the decoder mesh; `export` applies the same official demo geometry
block to both. Front and rear cameras, scale, studio lighting, material and smooth
shading are identical for every pair. No per-object fitting or artistic cleanup.
For `oil_raw_export_*`, **left is corrected raw, right is official export**; this is
a separate design test, not evidence of improvement from the sampling change.

## Controls and outputs

- Original chimney: `artifacts/asset_harness/be2c2ab62fbe/model_00001.glb`.
  Corrected: `artifacts/asset_harness/c830223c183e/model_00001.glb`.
- Original box lantern: `artifacts/asset_harness/clean_reference/model_00001.glb`.
  Corrected: `artifacts/asset_harness/d1eb90829136/model_00001.glb`.
  Original ComfyUI input and current reference SHA256 match exactly.
- New oil reference: `experiments/rooftop_lantern/reference_oil.png`.
  Corrected: `artifacts/asset_harness/cdeddf5dfdb2/model_00001.glb`.
- Old-sampling official exports: `artifacts/asset_harness/official_remesh_audit/`.
- Corrected exports: `artifacts/asset_harness/corrected_chimney/`,
  `corrected_lantern/`, `corrected_oil/`. Each contains `geometry.glb`, exact
  `executed_geometry.py` and `report.json` with source/output hashes.
- Input/job/prompt/report copies accompany this README; full raw meshes remain
  preserved in ignored artifact directories. All runs seed 42, resolution 512.

The standard graph uses explicit ManualSigmas and SamplerCustom Euler: 12 steps,
structure shift 5, shape shift 3, CFG 7.5, rescale .7/.5 and guidance [.6,1].
The CPU verification checks exact float32 official schedules and every guidance
decision against the installed model sampling implementation. Official geometry
block SHA256: ef51a1ba0f2748ffb4c265b47d382cee956f23c6a52d0f3587e6d8beccb7e54a.
Export: remesh enabled, band 1, projection 0, actual grid512, target500K. No further
reduction, texture bake, scene integration or manual mesh repair was performed.

Chimney: 1,367,582 raw triangles -> 492,528. Box lantern: 2,678,918 -> 474,348.
Oil lantern: 1,541,912 -> 483,874. All exports have zero boundary/inconsistent edges,
but respectively 126, 26 and 389 edges have more than two incident faces. This is
not a watertight/manifold production certification or a self-intersection test.

## Observations and limits

Remeshing removes the severe raw surface breakup. Corrected sampling changes
details but is not a clear visual improvement over old sampling after equal export.
The chimney still has imperfect brick joints and invented damage. The redesigned
oil lantern retains its handle, guards, vents and rounded body from both views;
surfaces remain uneven and no glass/material separation has been authored.
Native INT8 weights, preprocessing/RNG and 512 resolution still differ from a full
official BF16/1024-cascade run. This does not isolate all remaining model/port effects.

Render reproduction: run Blender with `--threads 2 --background --factory-startup
--python experiments/chimney_corner/render_sampling_comparison.py` after releasing
ComfyUI GPU memory. Renders use neutral Workbench shading to expose geometry.
