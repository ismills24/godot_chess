"""Separate budget trials from official high-density export; geometry only."""
import os,sys,json
from pathlib import Path
os.environ['OMP_NUM_THREADS']='2';os.environ['MKL_NUM_THREADS']='2'
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'experiments/rooftop_lantern'))
import numpy as np,torch,cumesh,trimesh
from audit_decoder import glb,stats
torch.set_num_threads(2)
out=ROOT/'artifacts/asset_harness/official_remesh_audit'
records=[]
for name,target in [('chimney',15000),('lantern',100000),('lantern',1500)]:
    v,f=glb(out/f'{name}_official_demo.glb')
    mesh=cumesh.CuMesh()
    mesh.init(torch.from_numpy(v).cuda(),torch.from_numpy(f.astype(np.int32)).cuda())
    mesh.simplify(target,verbose=False)
    ov,of=mesh.read();ov=ov.cpu().numpy();of=of.cpu().numpy()
    trimesh.Trimesh(ov,of,process=False).export(out/f'{name}_budget_{target}.glb')
    records.append(dict(asset=name,target=target,actual=stats(ov,of),
        scope='Additional CuMesh reduction from official demo remesh; not official demo default, no textures, visual review required'))
(out/'budget_trials.json').write_text(json.dumps(records,indent=2))
print(json.dumps(records,indent=2))
