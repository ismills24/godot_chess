"""Verify the two corrected bakes preserve oriented triangles and seeded source geometry."""
import sys,json,hashlib
from pathlib import Path
import numpy as np
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'experiments/rooftop_lantern'))
from audit_decoder import glb
def keys(v,f):
    t=v[f]
    t=t[np.linalg.norm(np.cross(t[:,1]-t[:,0],t[:,2]-t[:,0]),axis=1)>0]
    result=[]
    for triangle in t:
        parts=[tuple(p) for p in triangle]
        i=min(range(3),key=lambda i:parts[i])
        result.append(tuple(parts[i:]+parts[:i]))
    return sorted(result)
for name,job in ([('roof','c223df0db7ad')] if '--roof' in sys.argv else [('chimney','c830223c183e'),('oil','cdeddf5dfdb2')]):
    out=ROOT/f'artifacts/asset_harness/corrected_{name}_textured'
    target=sorted(out.glob('model*.glb'))[-1]
    folder='left_roof_runtime' if name=='roof' else 'rooftop_corrected_runtime'
    v,f=glb(ROOT/f'artifacts/asset_harness/{folder}/{name}_reduced.glb')
    tv,tf=glb(target)
    assert keys(v,f)==keys(tv,tf), 'Texture bake changed geometry'
    rv,rf=glb(sorted(out.glob('source*.glb'))[-1])
    ov,of=glb(ROOT/f'artifacts/asset_harness/{job}/model_00001.glb')
    assert np.array_equal(rv,ov) and np.array_equal(rf,of), 'Regenerated source differs'
    report={'asset':name,'triangles':len(tf),'triangle_positions_and_winding_exact':True,'seeded_source_exact':True,'sha256':hashlib.sha256(target.read_bytes()).hexdigest()}
    (out/'verification.json').write_text(json.dumps(report,indent=2))
    print(json.dumps(report))
