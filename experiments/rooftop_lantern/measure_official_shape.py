"""Deterministic area-weighted surface samples, bidirectional distance to triangles."""
import os,sys,json
from pathlib import Path
os.environ['OMP_NUM_THREADS']='2'
sys.path.insert(0,str(Path(__file__).resolve().parent))
import numpy as np,torch,cumesh
from audit_decoder import glb
torch.set_num_threads(2)
ROOT=Path(__file__).resolve().parents[2]
out=ROOT/'artifacts/asset_harness/official_export'
a=glb(ROOT/'artifacts/asset_harness/clean_reference/model_00001.glb')
b=glb(out/'processed.glb')
rng=np.random.default_rng(42)
def sample(v,f,n=100000):
    t=v[f];area=np.linalg.norm(np.cross(t[:,1]-t[:,0],t[:,2]-t[:,0]),axis=1)
    selected=rng.choice(len(f),size=n,p=area/area.sum())
    uv=rng.random((n,2));uv[uv.sum(axis=1)>1]=1-uv[uv.sum(axis=1)>1]
    t=t[selected]
    return (t[:,0]+uv[:,0,None]*(t[:,1]-t[:,0])+uv[:,1,None]*(t[:,2]-t[:,0])).astype(np.float32)
height=float(np.ptp(a[0][:,1]))
result={'sample_count_each_direction':100000,'seed':42,'units':'fraction of original height','not_exact_hausdorff':True}
for name,src,dst in [('raw_to_processed',a,b),('processed_to_raw',b,a)]:
    tree=cumesh.cuBVH(dst[0],dst[1].astype(np.int32))
    distances=tree.unsigned_distance(torch.from_numpy(sample(*src)).cuda())[0].cpu().numpy()/height
    result[name]={'mean':float(distances.mean()),'p95':float(np.quantile(distances,.95)),
                  'p99':float(np.quantile(distances,.99)),'max_sampled':float(distances.max())}
(out/'shape_distance.json').write_text(json.dumps(result,indent=2));print(json.dumps(result,indent=2))
