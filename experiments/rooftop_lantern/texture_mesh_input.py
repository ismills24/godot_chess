"""ComfyUI adapter: load fixed triangle arrays without import-side geometry cleanup."""
import numpy as np
import torch
from comfy_api.latest import Types
torch.set_num_threads(2)
class LanternMeshInput:
    @classmethod
    def INPUT_TYPES(cls):return {'required':{'path':('STRING',{'default':''})}}
    RETURN_TYPES=('MESH',)
    FUNCTION='load'
    CATEGORY='lantern experiment'
    def load(self,path):
        data=np.load(path)
        return (Types.MESH(vertices=torch.from_numpy(data['vertices'].copy()).unsqueeze(0),
                           faces=torch.from_numpy(data['faces'].astype(np.int32)).unsqueeze(0)),)
NODE_CLASS_MAPPINGS={'LanternMeshInput':LanternMeshInput}
class LanternUnwrapNoWeld:
    @classmethod
    def INPUT_TYPES(cls):return {'required':{'mesh':('MESH',)}}
    RETURN_TYPES=('MESH',)
    FUNCTION='unwrap'
    CATEGORY='lantern experiment'
    def unwrap(self,mesh):
        from types import FunctionType
        from comfy_extras import nodes_mesh_postprocess as p
        # Isolated globals: no patching shared Comfy functions or implicit epsilon weld.
        env=dict(p._uv_unwrap.__globals__)
        env['_uv_weld_vertices']=lambda v,f,d:(v,f,None)
        unwrap=FunctionType(p._uv_unwrap.__code__,env)
        v=mesh.vertices[0];f=mesh.faces[0]
        device=p.comfy.model_management.get_torch_device()
        p._prepare_gpu_mesh_processing(device,len(f)*14*1024)
        mapping,indices,uv=unwrap(v.to(device),f.to(device),'pec',1024,4,0.0)
        uv[:,1]=1-uv[:,1]
        return (Types.MESH(vertices=v[mapping].unsqueeze(0),
                           faces=torch.from_numpy(indices.astype(np.int32)).unsqueeze(0),
                           uvs=torch.from_numpy(uv.astype(np.float32)).unsqueeze(0)),)
NODE_CLASS_MAPPINGS['LanternUnwrapNoWeld']=LanternUnwrapNoWeld
