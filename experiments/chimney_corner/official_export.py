"""Execute upstream TRELLIS.2 geometry stages verbatim; no UV/texture baking."""
import os, sys, json, hashlib
from pathlib import Path
os.environ['OMP_NUM_THREADS']='2'
os.environ['MKL_NUM_THREADS']='2'
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'rooftop_lantern'))
import numpy as np
import torch
import cumesh
import trimesh
from audit_decoder import glb,stats
torch.set_num_threads(2)
ROOT=Path(__file__).resolve().parents[2]
out=ROOT/'artifacts/asset_harness/chimney_official'
out.mkdir(exist_ok=True,parents=True)
source=ROOT/'artifacts/asset_harness/be2c2ab62fbe/model_00001.glb'
upstream=ROOT/'artifacts/asset_harness/decoder_audit/upstream_postprocess.py'
text=upstream.read_text()
# These delimiters bound the actual upstream geometry code, including its BVH.
start=text.index('    # Move data to GPU')
end=text.index('    # --- UV Parameterization ---',start)
import textwrap
code=textwrap.dedent(text[start:end])
(out/'executed_geometry.py').write_text(code)
v,f=glb(source)
# Restore TRELLIS Z-up coordinates; apply inverse rotation only, no scaling.
vz=(v[:,[0,2,1]]*np.array([1,-1,1],dtype=np.float32)).copy()
scope=dict(vertices=torch.from_numpy(vz),faces=torch.from_numpy(f.astype(np.int32)),
           cumesh=cumesh,torch=torch,verbose=True,use_tqdm=False,remesh=False,
           decimation_target=1000000)
exec(compile(code,str(out/'executed_geometry.py'),'exec'),scope)
ov,of=scope['mesh'].read()
ov=ov.cpu().numpy();of=of.cpu().numpy()
ov=(ov[:,[0,2,1]]*np.array([1,1,-1],dtype=np.float32)).copy()
np.savez(out/'processed.npz',vertices=ov,faces=of)
trimesh.Trimesh(vertices=ov,faces=of,process=False).export(out/'processed.glb')
report={'input_sha256':hashlib.sha256(source.read_bytes()).hexdigest(),
 'upstream_source_sha256':hashlib.sha256(upstream.read_bytes()).hexdigest(),
 'source_url':'https://github.com/microsoft/TRELLIS.2/blob/main/o-voxel/o_voxel/postprocess.py',
 'scope':'Official geometry stages executed verbatim; UV unwrapping and texture baking omitted',
 'remesh':False,'target':1000000,'before':stats(v,f),'after':stats(ov,of),
 'bounds_before':[v.min(axis=0).tolist(),v.max(axis=0).tolist()],
 'bounds_after':[ov.min(axis=0).tolist(),ov.max(axis=0).tolist()]}
(out/'report.json').write_text(json.dumps(report,indent=2))
print(json.dumps(report,indent=2),flush=True)

