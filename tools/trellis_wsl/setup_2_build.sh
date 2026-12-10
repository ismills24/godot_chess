set -e
# TRELLIS.2 on ROCm in WSL Ubuntu-24.04: everything after ROCm. See README.md. Run after setup_1_rocm.sh.
# ---- environment (also persisted to ~/.bashrc) ----
ENVLINES='export PATH="$HOME/.local/bin:$PATH"
export PIP_BREAK_SYSTEM_PACKAGES=1 PIP_NO_CACHE_DIR=1
export GPU_ARCHS=gfx1100 PYTORCH_ROCM_ARCH=gfx1100 AMDGPU_TARGETS=gfx1100 HCC_AMDGPU_TARGET=gfx1100
export LD_LIBRARY_PATH=/usr/lib/wsl/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH} GALLIUM_DRIVER=d3d12'
grep -q GPU_ARCHS ~/.bashrc || printf '\n# TRELLIS / ROCm on WSL\n%s\n' "$ENVLINES" >> ~/.bashrc
eval "$ENVLINES"
PIP="python3 -m pip install --user -q"

echo "== 1. system packages"
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq python3-pip python3-dev python3-venv git build-essential cmake ninja-build lsof wget curl \
  libegl1-mesa-dev libgl1-mesa-dev libgles2-mesa-dev libglm-dev mesa-utils >/dev/null
sudo apt-get clean
glxinfo -B 2>&1 | grep -E "Device|Max core"

echo "== 2. PyTorch 2.11 (ROCm 7.2) with the WSL HSA runtime"
$PIP "torch==2.11.*" torchvision torchaudio --index-url https://download.pytorch.org/whl/rocm7.2
TL=$(python3 -c "import torch,os;print(os.path.join(os.path.dirname(torch.__file__),'lib'))")
rm -f "$TL"/libhsa-runtime64.so*
cp /opt/rocm/lib/libhsa-runtime64.so* "$TL"/
python3 -c "import torch; print('torch:', torch.__version__, torch.cuda.is_available(), torch.cuda.get_device_name(0))"

echo "== 3. ComfyUI"
[ -d ~/ComfyUI ] || git clone -q https://github.com/comfyanonymous/ComfyUI.git ~/ComfyUI
cd ~/ComfyUI && $PIP -r requirements.txt

echo "== 4. TRELLIS wrapper + guide patches 01-04"
cd ~/ComfyUI/custom_nodes
[ -d comfyui-trellis2-gguf-rocm ] || git clone -q https://github.com/egore/comfyui-trellis2-gguf-rocm.git
cd comfyui-trellis2-gguf-rocm && git checkout -q -f 0afa00c9
printf '%s\n' '# This directory is the install script (not a custom node).' 'NODE_CLASS_MAPPINGS = {}' 'NODE_DISPLAY_NAME_MAPPINGS = {}' > __init__.py
rm -rf /tmp/trellis-2-rocm-comfyui
git clone -q https://github.com/toastmanAu/trellis-2-rocm-comfyui.git /tmp/trellis-2-rocm-comfyui
for p in 01-gfx-arch 02-comfy-root-home 03-pip-user-flag 04-site-packages-user; do
  git apply /tmp/trellis-2-rocm-comfyui/patches/$p.patch && echo "applied $p"
done

echo "== 5. build (CuMesh, FlexGEMM, nvdiffrast, nvdiffrec, o_voxel, node pack)"
bash ./install-trellis2-gguf-rocm.sh

echo "== 6. node-pack patches 05-06"
cd ~/ComfyUI/custom_nodes/ComfyUI-Trellis2-GGUF
git apply /tmp/trellis-2-rocm-comfyui/patches/05-model-manager-bf16.patch && echo "applied 05"
git apply /tmp/trellis-2-rocm-comfyui/patches/06-postprocess-infinite-vertices.patch && echo "applied 06"

echo "== 7. ComfyUI-GGUF (needed to dequantize the GGUF weights)"
cd ~/ComfyUI/custom_nodes
[ -d ComfyUI-GGUF ] || git clone -q https://github.com/city96/ComfyUI-GGUF.git
$PIP -r ComfyUI-GGUF/requirements.txt

echo "== 8. custom_rasterizer"
[ -d ComfyUI-Hunyuan3DWrapper ] || git clone -q https://github.com/kijai/ComfyUI-Hunyuan3DWrapper.git
cd ComfyUI-Hunyuan3DWrapper/hy3dgen/texgen/custom_rasterizer
ROCM_HOME=/opt/rocm HIP_HOME=/opt/rocm CUDA_HOME=/opt/rocm FORCE_CUDA=1 $PIP --no-build-isolation .

echo "== 9. dependencies the script installs with --no-deps"
$PIP pygltflib xatlas onnxruntime accelerate diffusers "tokenizers>=0.22.0,<=0.23.0" typer-slim meshlib-core \
  configargparse dash flask ipywidgets nbformat werkzeug narwhals platformdirs opencv-python-headless pymatting scikit-image moderngl
# Ubuntu's jsonschema is too old for rembg; kernels>=0.19 breaks transformers 5.2 imports.
$PIP "jsonschema>=4.25.1,<5"
python3 -m pip uninstall -y -q kernels || true
python3 -m pip check 2>&1 | grep -v -E "pygobject|pycairo" || true

echo "== 10. early GL context (WSL + gfx1100: eglGetDisplay() aborts at Mesh Texturing otherwise)"
cd ~/ComfyUI
if ! grep -q "EARLY WARMUP" main.py; then
  cp main.py main.py.orig
  { cat <<'PY'
# WSL + gfx1100 (trellis-2-rocm-comfyui issue #5): create the nvdiffrast GL context before any other
# library can load its own EGL/GL, or eglGetDisplay() aborts at Mesh Texturing.
import os
os.environ.setdefault("EGL_PLATFORM", "surfaceless")
try:
    import nvdiffrast.torch as _early_dr
    _EARLY_GLCTX = _early_dr.RasterizeGLContext()
    print("[EARLY WARMUP] GL context created successfully")
except Exception as _e:
    print(f"[EARLY WARMUP] GL context failed: {_e}")
PY
  cat main.py.orig; } > main.py
fi

echo "== 11. verify"
cd ~
cat > /tmp/verify.py <<'PY'
import torch
for m in ["cumesh","flex_gemm","o_voxel","nvdiffrast.torch","nvdiffrec_render","custom_rasterizer","xatlas","rembg","onnxruntime"]:
    try:
        __import__(m); print("OK  ", m)
    except Exception as e:
        print("FAIL", m, repr(e)[:200])
import nvdiffrast.torch as dr
dr.RasterizeGLContext(); print("OK   RasterizeGLContext")
print(torch.__version__, torch.cuda.is_available())
PY
python3 /tmp/verify.py
rm -rf ~/.cache/pip
df -h / | tail -1
echo BUILD_DONE
