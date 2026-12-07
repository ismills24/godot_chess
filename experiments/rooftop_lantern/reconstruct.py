"""Reconstruct a closed surface from dense TRELLIS samples, not a substitute model.
Run with portable Python; isolated dependencies live under .tools/lantern_python.
"""
from pathlib import Path
import sys, json, struct
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'.tools/lantern_python'))
import numpy as np
from scipy import ndimage as ndi
from skimage.measure import marching_cubes

source=ROOT/'artifacts/asset_harness/7ba20ec46891/model_00001.glb'
out=ROOT/'artifacts/asset_harness/7ba20ec46891/reconstruction'
out.mkdir(exist_ok=True)
raw=source.read_bytes(); length=struct.unpack_from('<I',raw,12)[0]
doc=json.loads(raw[20:20+length]); binary=raw[28+length:]
acc=doc['accessors'][doc['meshes'][0]['primitives'][0]['attributes']['POSITION']]
view=doc['bufferViews'][acc['bufferView']]
points=np.ndarray((acc['count'],3),dtype='<f4',buffer=binary,
    offset=view.get('byteOffset',0)+acc.get('byteOffset',0),strides=(view.get('byteStride',12),4)).copy()
# glTF Y-up to Blender Z-up, same conversion as Blender's importer.
points=points[:,[0,2,1]]*np.array([1,-1,1])
lo=points.min(axis=0); hi=points.max(axis=0)
center=np.array([(lo[0]+hi[0])/2,(lo[1]+hi[1])/2,lo[2]])
scale=0.5/(hi[2]-lo[2]); points=(points-center)*scale
pitch=0.5/256
origin=points.min(axis=0)-pitch*6
indices=np.rint((points-origin)/pitch).astype(int)
shape=indices.max(axis=0)+7
surface=np.zeros(shape,dtype=bool); surface[tuple(indices.T)]=True
# Seal only voxel-scale gaps in the sampled shell, flood-fill its interior,
# then remove the temporary one-voxel dilation to retain source dimensions.
surface=ndi.binary_closing(surface,iterations=2)
surface=ndi.binary_dilation(surface,iterations=1)
solid=ndi.binary_fill_holes(surface)
solid=ndi.binary_erosion(solid,iterations=1)
labels,count=ndi.label(solid)
sizes=np.bincount(labels.ravel()); sizes[0]=0
solid=labels==sizes.argmax()
field=ndi.gaussian_filter(solid.astype(np.float32),sigma=1.25)
verts,faces,_,_=marching_cubes(field,level=0.5,spacing=(pitch,)*3,allow_degenerate=False)
verts+=origin
with (out/'surface.obj').open('w') as f:
    for v in verts: f.write('v %.8f %.8f %.8f\n'%tuple(v))
    for face in faces: f.write('f %d %d %d\n'%tuple(face+1))
(out/'report.json').write_text(json.dumps({'source':str(source),'source_points':len(points),
    'voxel_pitch':pitch,'grid':shape.tolist(),'surface_triangles':len(faces),
    'center':center.tolist(),'scale':scale,'method':'sampled TRELLIS surface, local morphological closure, interior flood fill, marching cubes'},indent=2))
print('RECONSTRUCTED',len(verts),len(faces),flush=True)
