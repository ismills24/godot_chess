"""Read-only seam audit, then independent bounded CuMesh reduction trials."""
import os,sys,json,hashlib
from pathlib import Path
os.environ['OMP_NUM_THREADS']='2';os.environ['MKL_NUM_THREADS']='2'
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'rooftop_lantern'))
import numpy as np,torch,cumesh,trimesh
from audit_decoder import glb,stats
torch.set_num_threads(2)
ROOT=Path(__file__).resolve().parents[2]
out=ROOT/'artifacts/asset_harness/chimney_reduction';out.mkdir(exist_ok=True,parents=True)
source=ROOT/'artifacts/asset_harness/chimney_official/processed.glb'
v,f=glb(source);height=float(np.ptp(v[:,1]))
def edges(f):
    e=np.sort(np.concatenate([f[:,[0,1]],f[:,[1,2]],f[:,[2,0]]]),axis=1)
    return np.unique(e,axis=0,return_counts=True)
e,c=edges(f);boundary=e[c==1]
unique,remap=np.unique(v,axis=0,return_inverse=True)
ge,counts=edges(remap[f]);gb=ge[counts==1]
# Exact-position welding is diagnostic only; never write it to the source/candidates.
mapped=np.sort(remap[boundary],axis=1)
_,coincident_counts=np.unique(mapped,axis=0,return_counts=True)
lengths=np.linalg.norm(unique[gb[:,0]]-unique[gb[:,1]],axis=1)/height
parent=np.arange(len(unique))
def find(x):
    while parent[x]!=x:parent[x]=parent[parent[x]];x=parent[x]
    return x
for a,b in gb:
    a,b=find(a),find(b)
    if a!=b:parent[b]=a
groups={}
for i,(a,b) in enumerate(gb):groups.setdefault(int(find(a)),[]).append(i)
components=[]
for ids in groups.values():
    points=unique[np.unique(gb[ids])]
    components.append({'edges':len(ids),'perimeter_height':float(lengths[ids].sum()),
                       'span_height':float(np.linalg.norm(np.ptp(points,axis=0))/height),
                       'center':points.mean(axis=0).tolist()})
components.sort(key=lambda x:x['span_height'],reverse=True)
audit={'source_sha256':hashlib.sha256(source.read_bytes()).hexdigest(),'source':stats(v,f),
 'exact_duplicate_vertices':len(v)-len(unique),
 'boundary_edges_on_coincident_edge_groups':int(coincident_counts[coincident_counts>1].sum()),
 'hypothetical_exact_weld':stats(unique,remap[f]),
 'remaining_boundary_components':len(components),'largest_boundary_components':components[:20],
 'remaining_boundary_length_height':float(lengths.sum()),
 'note':'Exact coordinate audit only, not proof of gap width or self-intersection freedom. No welding applied.'}
(out/'seams.json').write_text(json.dumps(audit,indent=2))
print('SEAMS',json.dumps(audit),flush=True)
def sample(v,f):
    rng=np.random.default_rng(42);t=v[f]
    area=np.linalg.norm(np.cross(t[:,1]-t[:,0],t[:,2]-t[:,0]),axis=1).astype(np.float64)
    t=t[rng.choice(len(f),100000,p=area/area.sum())]
    uv=rng.random((len(t),2));flip=uv.sum(axis=1)>1;uv[flip]=1-uv[flip]
    return (t[:,0]+uv[:,0,None]*(t[:,1]-t[:,0])+uv[:,1,None]*(t[:,2]-t[:,0])).astype(np.float32)
source_tree=cumesh.cuBVH(v,f.astype(np.int32));source_samples=sample(v,f)
trials=[]
for target in [15000]:
    mesh=cumesh.CuMesh();mesh.init(torch.from_numpy(v.copy()).cuda(),torch.from_numpy(f.astype(np.int32)).cuda())
    threshold=1e-8;previous=len(f);steps=0
    # Same CuMesh collapse primitive/weights, but don't escalate indefinitely to force a budget.
    while previous>target and steps<80:
        _,current=mesh.cu_mesh.simplify_step(1e-2,1e-3,threshold,False)
        steps+=1
        if current<=target:break
        if (previous-current)/previous<.01:
            if threshold>=1e-5:break
            threshold=min(1e-5,threshold*10)
        previous=current
    ov,of=mesh.read();ov=ov.cpu().numpy();of=of.cpu().numpy()
    trimesh.Trimesh(ov,of,process=False).export(out/f'trial_{target}.glb')
    tree=cumesh.cuBVH(ov,of.astype(np.int32))
    distance={}
    for name,points,bvh in [('source_to_trial',source_samples,tree),('trial_to_source',sample(ov,of),source_tree)]:
        d=bvh.unsigned_distance(torch.from_numpy(points).cuda())[0].cpu().numpy()/height
        distance[name]={'p99_height':float(np.quantile(d,.99)),'max_sampled_height':float(d.max())}
    record={'target':target,'actual':stats(ov,of),'steps':steps,'final_threshold':threshold,
            'stopped_above_target':len(of)>target,'surface_distance':distance,
            'method':'Independent CuMesh collapse from official output; no weld, smoothing, remesh or extra hole filling; threshold capped at 1e-5',
            'visual_review_required':True}
    trials.append(record);print('TRIAL',json.dumps(record),flush=True)
(out/'trials.json').write_text(json.dumps(trials,indent=2))

