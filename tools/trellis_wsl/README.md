# TRELLIS.2 on this PC (AMD RX 7900 XT, WSL2)

Isaac's TRELLIS.2 runs on CUDA (RTX 3080 Ti, see `docs/ASSET_GENERATION_PIPELINE.md`). This folder
is the AMD equivalent: ComfyUI with TRELLIS.2 on ROCm 7.2, inside WSL2 Ubuntu 24.04. It follows
[toastmanAu/trellis-2-rocm-comfyui](https://github.com/toastmanAu/trellis-2-rocm-comfyui) plus the
fixes listed at the end.

## Daily use (Git Bash)

1. Start the server in its own Git Bash window and leave it open:
   ```sh
   trellis
   ```
   It is ready when it prints `To see the GUI go to: http://0.0.0.0:8189`.
2. Generate from a reference image (front three-quarter view of one object, plain background):
   ```sh
   trellis-gen path/to/reference.png --out path/to/folder
   ```
   It takes about 5 minutes at the default `1024_cascade` and writes `<name>_1024_cascade_s42_00001_.glb`.
   Options:
   - `--seed N`: another variation.
   - `--res 512`: a quick draft in about 2 minutes. `1536_cascade` is the most detailed and untested here.
   - `--faces N`: target triangle count, default 200000. Reduce it to fit `docs/PERFORMANCE.md` budgets.
   - `--texture 1024|2048|4096`: texture size.
   - `--keep-background`: the image is already a cut-out PNG.
3. Stop the server with Ctrl+C in its window, or `trellis stop` from another window.

To build a workflow by hand, open http://localhost:8189. Use the nodes from `workflow_api.json`
(load image → load model → preprocess → MeshWithVoxelGenerator → PostProcessAndUnWrapAndRasterizer →
ExportMesh). Files live in WSL:
- Inputs: `\\wsl$\Ubuntu-24.04\home\natha\ComfyUI\input\`
- Outputs: `\\wsl$\Ubuntu-24.04\home\natha\ComfyUI\output\3D\`

Then follow the existing Blender → Godot steps in `docs/ASSET_GENERATION_PIPELINE.md` and
`AGENTS.md`. Keep the reference image, seed, settings and raw GLB with the asset.

## Settings that matter

- **Weights: `GGUF Q8_0`.** Q4_K_M produces correct geometry with random-noise textures on this
  setup. `GGUF BF16` should also work, but it is untested and needs more RAM.
- **Model loader:** `backend: sdpa`, `device: cuda` (ROCm presents itself as CUDA), `low_vram: true`.
- **Memory:** `%USERPROFILE%\.wslconfig` gives WSL `memory=24GB` and `swap=16GB`. With the default
  16 GB cap, `1024_cascade` is killed for running out of memory.

## Rebuilding from scratch

About 45 GB inside the WSL disk image, so check that C: has room. In PowerShell:

```powershell
wsl --install -d Ubuntu-24.04 --no-launch
wsl -d Ubuntu-24.04 -u root -- bash -c "useradd -m -s /bin/bash natha; groupadd -f render; usermod -aG sudo,video,render natha; echo 'natha ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/natha; printf '[user]\ndefault=natha\n' > /etc/wsl.conf"
wsl --terminate Ubuntu-24.04
```

Then in Git Bash, from the repo root (about an hour in total):

```sh
MSYS_NO_PATHCONV=1 wsl.exe -d Ubuntu-24.04 -- bash -l /mnt/c/Users/natha/ProgrammingShit/godot_chess/tools/trellis_wsl/setup_1_rocm.sh
MSYS_NO_PATHCONV=1 wsl.exe -d Ubuntu-24.04 -- bash -l /mnt/c/Users/natha/ProgrammingShit/godot_chess/tools/trellis_wsl/setup_2_build.sh
cp tools/trellis_wsl/trellis ~/.local/bin/trellis
printf '#!/usr/bin/env bash\nexec python %s/tools/trellis_wsl/trellis_gen.py "$@"\n' "$(pwd)" > ~/.local/bin/trellis-gen
chmod +x ~/.local/bin/trellis ~/.local/bin/trellis-gen
```

`setup_2_build.sh` must end with every module `OK`, including `RasterizeGLContext`.

## Fixes on top of the guide (2026-12-09)

| Problem | Fix |
|---|---|
| Ubuntu 22.04's WSL Mesa (23.2) only offers OpenGL 4.2, and nvdiffrast needs 4.4 (`eglCreateContext() failed (error 0x3009)`). The ROCm nvdiffrast build has no CUDA rasterizer to fall back on. | Ubuntu 24.04: Mesa 25 on d3d12 gives OpenGL 4.6. Set `LD_LIBRARY_PATH=/usr/lib/wsl/lib` and `GALLIUM_DRIVER=d3d12`. |
| CuMesh asks clang for `--offload-arch=native`, and WSL has no `/sys/class/kfd` to detect the GPU. | `GPU_ARCHS=gfx1100`. |
| PyTorch 2.14 headers need C++20, and FlexGEMM builds with `-std=c++17`. | Pin `torch==2.11.*` (the guide's version). |
| The PyTorch wheel bundles a HSA runtime that does not work under legacy WSL ROCm. | Replace `torch/lib/libhsa-runtime64.so*` with `/opt/rocm/lib`'s copy (AMD WSL docs). |
| GGUF weights load as raw packed bytes (`size of tensor a (1536) must match ... (864)`). | Install city96/ComfyUI-GGUF next to the node pack. |
| The install script uses `--no-deps`, which leaves out xatlas, onnxruntime (rembg), pygltflib and others. | Installed explicitly (step 9). |
| `kernels` 0.19 breaks `transformers` 5.2 imports, so the node pack fails to import. | Uninstall `kernels`. |
| `eglGetDisplay() failed` at Mesh Texturing (guide issue #5). | Create the GL context at the top of `~/ComfyUI/main.py` (step 10). |
| Q4_K_M textures are noise. | Use Q8_0. |
