"""Audit exact arrays before/after serialization and mesh edge incidence."""
import json,struct,sys
from pathlib import Path
import numpy as np
ROOT=Path(__file__).resolve().parents[2]
out=ROOT/'artifacts/asset_harness/decoder_audit'
def glb(path):
    data=path.read_bytes(); size=struct.unpack_from('<I',data,12)[0]
    doc=json.loads(data[20:20+size]); binary=data[28+size:]
    p=doc['meshes'][0]['primitives'][0]
    def read(index):
        a=doc['accessors'][index];v=doc['bufferViews'][a['bufferView']]
        dims={'SCALAR':1,'VEC3':3}[a['type']];dtype={5126:'<f4',5125:'<u4',5123:'<u2'}[a['componentType']]
        return np.ndarray((a['count'],dims),dtype=dtype,buffer=binary,offset=v.get('byteOffset',0)+a.get('byteOffset',0),strides=(v.get('byteStride',np.dtype(dtype).itemsize*dims),np.dtype(dtype).itemsize)).copy()
    return read(p['attributes']['POSITION']),read(p['indices']).reshape(-1,3)
def stats(v,f):
    f=f.astype(np.int64);e=np.concatenate([f[:,[0,1]],f[:,[1,2]],f[:,[2,0]]]);direction=e[:,0]<e[:,1]
    keys=np.minimum(e[:,0],e[:,1])*len(v)+np.maximum(e[:,0],e[:,1])
    order=np.argsort(keys);keys=keys[order];direction=direction[order]
    _,start,counts=np.unique(keys,return_index=True,return_counts=True)
    sums=np.add.reduceat(direction.astype(np.int32),start)
    return {'vertices':len(v),'triangles':len(f),'boundary_edges':int(np.sum(counts==1)),'overfull_edges':int(np.sum(counts>2)),'inconsistent_edges':int(np.sum((counts==2)&((sums==0)|(sums==2))))}
if __name__=='__main__':
    exported=next(out.glob('model*.glb'));v,f=glb(exported)
    decoded=np.load(out/'decoder_mesh.npz')
    result={'decoder_to_glb_vertices_exact_after_axis_rotation':bool(np.array_equal(v,decoded['vertices'][:,[0,2,1]]*np.array([1,1,-1]))),'decoder_to_glb_faces_exact':bool(np.array_equal(f,decoded['faces'])),'decoder':stats(decoded['vertices'],decoded['faces']),'glb':stats(v,f)}
    fields=np.load(out/'decoder_fields.npz');coords=fields['coords'];grid=int(fields['grid'])
    result['fields']={'grid':grid,'coordinate_min':coords.min(axis=0).tolist(),'coordinate_max':coords.max(axis=0).tolist(),'duplicate_coords':len(coords)-len(np.unique(coords,axis=0))}
    (out/'audit.json').write_text(json.dumps(result,indent=2));print(json.dumps(result,indent=2))


