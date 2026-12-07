---
name: trellis-game-assets
description: Generate and inspect 3D props using the tested local TRELLIS.2, ComfyUI and Blender harness in godot_chess. Use for asset generation, official geometry export and targeted pipeline troubleshooting.
---

# TRELLIS game assets

Repository: `C:/Users/isaac/Documents/git/godot_chess`. Run commands there.
Use this short workflow for routine work; execute existing scripts without loading
their implementations. Read repository instructions relevant to the requested task.

## Routine generation

1. Inspect the supplied reference. Generate a new reference only when requested or
   needed for the brief; keep design changes separate from pipeline comparisons.
2. Use `.tools/ComfyUI_windows_portable/python_embeded/python.exe` as Python.
   Start `tools/asset_harness/start_comfy.ps1`, then run
   `tools/asset_harness/harness.py generate REFERENCE --seed 42`.
   Retain returned job path; retrieve with `harness.py status JOB/job.json`.
   Keep the requested seed when specified. Preserve raw sources and manifests.
3. Run heavy jobs sequentially with two CPU workers. Release ComfyUI GPU memory
   before export/Blender/Godot. Stop only a service started for this task, after
   confirming the queue is idle; never stop an unrelated service.
4. Run `harness.py export-official RAW.glb NEW_OUTPUT --grid-size 512`.
   This invokes the installed isolated exporter. Keep grid size consistent with
   generation. Defaults: official remesh, band 1, projection 0, target 500K.
   Preserve this high-detail inspection output before requested budget reduction.
5. Render with configured Blender (`harness_config.py blender`), using
   `--background --factory-startup --threads 2 --python-exit-code 1
   --python tools/asset_harness/render_preview.py -- MODEL.glb FRONT.png`.
   Repeat with a new output filename and `--rear` for the rear view.
   Inspect the two previews and `NEW_OUTPUT/report.json`. Save demos according to
   CLAUDE.md. Report visible quality separately from topology statistics.

## Keep routine runs economical

- Reuse existing matching outputs when reference, seed, workflow and requested
  stage match. Check job/prompt/report provenance; do not silently reuse stale work.
- Default to one requested candidate and front/rear previews. Add variants or
  diagnostic comparisons only when requested or a specific defect warrants them.
- Redirect verbose GPU/Blender logs to artifact files. Read the exit status and
  short report; inspect relevant log tails only on failure. Avoid repeated image
  loading and short-interval polling. Keep progress updates concise.
- Do not repeat upstream/Reddit research, environment setup, sampler audits or
  broad gameplay tests for ordinary asset generation. Revalidate sampling after
  relevant changes using `tools/asset_harness/verify_official_sampling.py`.
- Fix routine tooling failures. If retries reveal a fundamental blocker, explain
  the evidence instead of launching an open-ended investigation.

## Boundaries and targeted references

The standard geometry graph already contains verified official 12-step shifted
Euler schedules and guidance [.6,1]. Legacy `--textured` is refused because it
forces 25K triangles. Do not re-enable it or substitute procedural assets.

Official geometry export greatly improved visible coherence in the matched tests;
sampling alone was not a clear visual win. Remaining nonmanifold counts do not
automatically mean visible failure. Native INT8/512 is not complete official
BF16/1024-cascade parity. No final PBR bake is implied by geometry export.

For textures, reduction, or a concrete regression, search only relevant sections
of `docs/ASSET_GENERATION_PIPELINE.md` (terms: no-weld, texture, reduction, audit).
For matched-test evidence use
`experiments/chimney_corner/evidence/corrected_sampling/README.md`.
For installation/CLI problems read the relevant section of
`tools/asset_harness/README.md`. Do not load the entire historical investigation
for routine runs. Scene integration follows the repository encounter contracts.
