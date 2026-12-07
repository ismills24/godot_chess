"""Replay captured normalized shape latent through VAE only, full precision."""
import sys,os
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
COMFY=ROOT/'.tools/ComfyUI_windows_portable/ComfyUI'
sys.path.insert(0,str(COMFY));sys.path.insert(0,str(Path(__file__).resolve().parent))
sys.argv=[sys.argv[0]]
import torch,numpy as np
from safetensors.torch import load_file
torch.set_num_threads(2)
from comfy.ldm.trellis2.vae import ShapeVae,SparseTensor
from audit_decoder import stats
import json
out=ROOT/'artifacts/asset_harness/decoder_fp32';out.mkdir(exist_ok=True)
latent=np.load(ROOT/'artifacts/asset_harness/decoder_audit/shape_latent.npz')
model=ShapeVae()
weights=load_file(str(COMFY/'models/vae/trellis_2_shape_vae_bf16.safetensors'))
result=model.load_state_dict(weights,strict=True);del weights
model=model.to(device='cuda',dtype=torch.float32).eval()
x=SparseTensor(torch.from_numpy(latent['feats']).cuda(),torch.from_numpy(latent['coords']).cuda())
with torch.inference_mode():
    meshes,_=model.decode_shape_slat(x,int(latent['resolution']))
v,f=meshes[0];v=v.float().cpu().numpy();f=f.cpu().numpy()
np.savez(out/'mesh.npz',vertices=v,faces=f)
report=stats(v,f);(out/'report.json').write_text(json.dumps(report,indent=2));print(json.dumps(report),flush=True)
