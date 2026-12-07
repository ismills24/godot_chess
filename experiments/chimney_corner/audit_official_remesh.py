"""Isolate official demo export geometry from generation; never change source meshes."""
import os, sys, json, hashlib, time, textwrap
from pathlib import Path
os.environ['OMP_NUM_THREADS'] = '2'
os.environ['MKL_NUM_THREADS'] = '2'
ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT/'experiments/rooftop_lantern'))
import numpy as np
import torch, cumesh, trimesh
from audit_decoder import glb, stats
torch.set_num_threads(2)
out = ROOT/'artifacts/asset_harness/official_remesh_audit'
out.mkdir(parents=True, exist_ok=True)
upstream = ROOT/'artifacts/asset_harness/decoder_audit/upstream_postprocess.py'
source_code = upstream.read_text()
start = source_code.index('    # Move data to GPU')
end = source_code.index('    # --- UV Parameterization ---', start)
code = textwrap.dedent(source_code[start:end])
(out/'executed_geometry.py').write_text(code)
records = []
for name, source in [('chimney', 'be2c2ab62fbe/model_00001.glb'), ('lantern', 'clean_reference/model_00001.glb')]:
    path = ROOT/'artifacts/asset_harness'/source
    v, f = glb(path)
    zup = (v[:,[0,2,1]] * np.array([1,-1,1], dtype=np.float32)).copy()
    scope = dict(vertices=torch.from_numpy(zup), faces=torch.from_numpy(f.astype(np.int32)),
        torch=torch, cumesh=cumesh, verbose=True, use_tqdm=False, remesh=True,
        decimation_target=500000, aabb=torch.tensor([[-.5,-.5,-.5],[.5,.5,.5]],device='cuda'),
        grid_size=torch.tensor([512,512,512],device='cuda'), remesh_band=1, remesh_project=0)
    began = time.monotonic()
    exec(compile(code, str(upstream), 'exec'), scope)
    ov, of = scope['mesh'].read()
    ov = (ov.cpu().numpy()[:,[0,2,1]] * np.array([1,1,-1],dtype=np.float32)).copy()
    of = of.cpu().numpy()
    trimesh.Trimesh(ov,of,process=False).export(out/f'{name}_official_demo.glb')
    record = dict(asset=name, source_sha256=hashlib.sha256(path.read_bytes()).hexdigest(),
        upstream_sha256=hashlib.sha256(upstream.read_bytes()).hexdigest(),
        remesh=True, remesh_band=1, remesh_project=0, grid_size=512, decimation_target=500000,
        before=stats(v,f), after=stats(ov,of), elapsed_seconds=time.monotonic()-began,
        scope='Official demo geometry settings on preserved native-ComfyUI decoder output; not official inference or full texture export',
        caveat='Open surfaces and nonmanifold topology are supported by O-Voxel; counts alone do not prove visual defects.')
    records.append(record)
    (out/'report.json').write_text(json.dumps(records, indent=2))
    print(json.dumps(record), flush=True)
    del scope
    torch.cuda.empty_cache()
