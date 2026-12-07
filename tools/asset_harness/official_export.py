"""Official TRELLIS.2 demo geometry export, isolated from ComfyUI's environment.

Run with .tools/trellis_official_export/Scripts/python.exe. Does not bake textures.
The preserved upstream postprocess.py is hash-pinned and its geometry block runs verbatim.
"""
import os, sys, json, hashlib, textwrap, argparse
from pathlib import Path
os.environ['OMP_NUM_THREADS']='2'; os.environ['MKL_NUM_THREADS']='2'
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'experiments/rooftop_lantern'))
import numpy as np, torch, cumesh, trimesh
from audit_decoder import glb, stats
torch.set_num_threads(2)

def export(source, destination, grid_size=512, target=500000):
    source=Path(source).resolve(strict=True); destination=Path(destination).resolve()
    if destination.exists() and any(destination.iterdir()):
        raise ValueError('Choose an empty output directory; previous exports are preserved')
    upstream=ROOT/'experiments/chimney_corner/evidence/official_audit/upstream_postprocess.py'
    digest=hashlib.sha256(upstream.read_bytes()).hexdigest()
    if digest!='ef51a1ba0f2748ffb4c265b47d382cee956f23c6a52d0f3587e6d8beccb7e54a':
        raise ValueError('Upstream exporter changed; review and deliberately update the pinned source')
    text=upstream.read_text()
    start=text.index('    # Move data to GPU')
    end=text.index('    # --- UV Parameterization ---',start)
    code=textwrap.dedent(text[start:end])
    destination.mkdir(parents=True,exist_ok=True)
    (destination/'executed_geometry.py').write_text(code)
    v,f=glb(source)
    zup=(v[:,[0,2,1]]*np.array([1,-1,1],dtype=np.float32)).copy()
    scope=dict(vertices=torch.from_numpy(zup),faces=torch.from_numpy(f.astype(np.int32)),
        torch=torch,cumesh=cumesh,verbose=True,use_tqdm=False,remesh=True,
        decimation_target=target,grid_size=torch.tensor([grid_size]*3,device='cuda'),
        aabb=torch.tensor([[-.5,-.5,-.5],[.5,.5,.5]],device='cuda'),remesh_band=1,remesh_project=0)
    exec(compile(code,str(upstream),'exec'),scope)
    ov,of=scope['mesh'].read();of=of.cpu().numpy()
    ov=(ov.cpu().numpy()[:,[0,2,1]]*np.array([1,1,-1],dtype=np.float32)).copy()
    trimesh.Trimesh(ov,of,process=False).export(destination/'geometry.glb')
    report=dict(source=str(source),source_sha256=hashlib.sha256(source.read_bytes()).hexdigest(),
        upstream_sha256=digest,grid_size=grid_size,decimation_target=target,
        remesh=True,remesh_band=1,remesh_project=0,before=stats(v,f),after=stats(ov,of),
        scope='Official demo geometry settings; no UV/texture export or additional game-budget reduction',
        output_sha256=hashlib.sha256((destination/'geometry.glb').read_bytes()).hexdigest())
    (destination/'report.json').write_text(json.dumps(report,indent=2))
    print(json.dumps(report,indent=2),flush=True)

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source');parser.add_argument('destination')
    parser.add_argument('--grid-size',type=int,choices=[512,1024,1536],default=512)
    parser.add_argument('--target',type=int,default=500000)
    args=parser.parse_args()
    if args.target<100000: parser.error('This reference exporter intentionally excludes aggressive game-budget reduction')
    export(args.source,args.destination,args.grid_size,args.target)
