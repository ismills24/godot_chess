"""Verify texture/UV operations preserve every nondegenerate input triangle."""
import sys,json,struct,hashlib
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'rooftop_lantern'))
import numpy as np
from audit_decoder import glb
ROOT=Path(__file__).resolve().parents[2]
out=ROOT/'artifacts/asset_harness/chimney_textured'
source=ROOT/'artifacts/asset_harness/chimney_reduction/trial_15000.glb'
target=sorted(out.glob('model*.glb'))[-1]
v,f=glb(source);tv,tf=glb(target)
def triangle_keys(v,f):
    t=v[f];nonzero=np.linalg.norm(np.cross(t[:,1]-t[:,0],t[:,2]-t[:,0]),axis=1)>0
    # Exact coordinates and oriented triangle corner order, allowing cyclic rotations.
    t=t[nonzero]
    keys=[]
    for corners in t:
        parts=[tuple(x) for x in corners]
        i=min(range(3),key=lambda i:parts[i])
        keys.append(tuple(parts[i:]+parts[:i]))
    return sorted(keys),int((~nonzero).sum())
a,az=triangle_keys(v,f);b,bz=triangle_keys(tv,tf)
assert a==b,'Visible triangle positions or orientations changed during texture operations'
rv,rf=glb(sorted(out.glob('source*.glb'))[-1])
ov,of=glb(ROOT/'artifacts/asset_harness/be2c2ab62fbe/model_00001.glb')
assert np.array_equal(rv,ov) and np.array_equal(rf,of),'Regenerated texture source shape differs'
raw=target.read_bytes();size=struct.unpack_from('<I',raw,12)[0];doc=json.loads(raw[20:20+size])
assert 'TEXCOORD_0' in doc['meshes'][0]['primitives'][0]['attributes']
assert doc['materials'][0]['pbrMetallicRoughness'].get('baseColorTexture')
assert doc['materials'][0]['pbrMetallicRoughness'].get('metallicRoughnessTexture')
report={'visible_triangle_coordinates_and_winding_exact':True,'regenerated_shape_exact':True,
 'source_triangles':len(f),'textured_triangles':len(tf),'source_zero_area_triangles':az,
 'textured_zero_area_triangles':bz,'uv_vertex_count':len(tv),'texture_images':len(doc.get('images',[])),
 'materials':doc['materials'],'source_sha256':hashlib.sha256(source.read_bytes()).hexdigest(),
 'textured_sha256':hashlib.sha256(raw).hexdigest(),'bytes':len(raw)}
(out/'verification.json').write_text(json.dumps(report,indent=2));print(json.dumps(report,indent=2))

