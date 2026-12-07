import sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
from audit_decoder import *
x=np.load(out/'decoder_fields.npz');c=x['coords'].astype(np.int64);g=int(x['grid']);w=x['weights'];mesh=np.load(out/'decoder_mesh.npz')
offsets=np.array([[[0,0,0],[0,0,1],[0,1,1],[0,1,0]],[[0,0,0],[1,0,0],[1,0,1],[0,0,1]],[[0,0,0],[0,1,0],[1,1,0],[1,0,0]]])
n,axis=np.nonzero(x['flags']);neighbors=c[n,None,:]+offsets[axis]
keys=(c[:,0]*g+c[:,1])*g+c[:,2];order=np.argsort(keys);sortedkeys=keys[order]
k=(neighbors[...,0]*g+neighbors[...,1])*g+neighbors[...,2]
pos=np.searchsorted(sortedkeys,k);safe=np.minimum(pos,len(c)-1)
found=(pos<len(c))&(sortedkeys[safe]==k)
valid=found.all(axis=1);q=order[safe[valid]]
a=np.array([0,1,2,0,2,3]);b=np.array([0,1,3,3,1,2])
ww=w[q];f=np.where(ww[:,0]*ww[:,2]>ww[:,1]*ww[:,3],q[:,a],q[:,b]).reshape(-1,3)
bounds=((neighbors>=0)&(neighbors<g)).all(axis=(1,2))
print('REFERENCE',json.dumps({'faces_exact':bool(np.array_equal(f,mesh['faces'])),'out_of_bounds_quads_accepted':int(np.sum(valid&~bounds)),'total_quads':len(q),'vertex_rotation_exact':bool(np.array_equal(glb(next(out.glob('model*.glb')))[0],mesh['vertices'][:,[0,2,1]]*np.array([1,1,-1])))}))
actual=mesh['faces'].reshape(-1,6)
print('QUAD_MATCH',np.mean(np.all(np.sort(q,axis=1)==np.sort(actual[:,[0,1,2,5]],axis=1),axis=1)))
# Each output pair must use only the four expected corners, independent of diagonal.
membership=(actual[:,:,None]==q[:,None,:]).any(axis=2)
print('CORNER_MEMBERSHIP',np.mean(membership.all(axis=1)), 'BAD',int(np.sum(~membership.all(axis=1))))
print('SAMPLE',q[:3],actual[:3])
print('REF_STATS',stats(mesh['vertices'],f))
