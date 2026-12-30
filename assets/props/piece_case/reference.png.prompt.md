# reference.png

Generated 2026-12-30 with Codex CLI built-in image generation.

Source: `C:\Users\natha\.codex\generated_images\01a2c8b0-86fe-7a13-921d-f3a9c94c1840\exec-bdf330ae-f47e-4b56-8f9f-e2d696c5e724.png`

Prompt:

open wooden chess piece case, dark walnut, hinged lid, green felt interior with a 2 by 5 grid of round piece slots, empty, three-quarter view, plain background

## Image to 3D

TRELLIS.2 in WSL (tools/trellis_wsl), `trellis-gen assets/props/piece_case/reference.png --out artifacts/asset_harness/piece_case --texture 2048`:
1024_cascade, seed 42, GGUF Q8_0, 200000 faces, 2048 textures. Raw output (not committed, 12.8 MB):
`artifacts/asset_harness/piece_case/reference_1024_cascade_s42_00001_.glb`, sha256 `bfedfb9fd03e305e8b99e5ae25c42058fcefe4249db46d64ad9317d42888e255`,
190,942 triangles, one material (base colour + metal-roughness).

Then `blender -b --factory-startup --python-exit-code 1 -P tools/asset_harness/export_piece_case.py -- <raw glb> assets/props/piece_case/piece_case.glb`.
