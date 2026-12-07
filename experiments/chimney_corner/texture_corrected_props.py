"""Reuse corrected seeded shape graphs; bake textures onto selected geometry without welding."""
import json, sys
from pathlib import Path
import numpy as np
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'experiments/rooftop_lantern'))
sys.path.insert(0,str(ROOT/'tools/asset_harness'))
from audit_decoder import glb
import harness
name=sys.argv[1]
job={'chimney':'c830223c183e','oil':'cdeddf5dfdb2','roof':'c223df0db7ad'}[name]
out=ROOT/f'artifacts/asset_harness/corrected_{name}_textured'
out.mkdir(exist_ok=True,parents=True)
target_folder='left_roof_runtime' if name=='roof' else 'rooftop_corrected_runtime'
v,f=glb(ROOT/f'artifacts/asset_harness/{target_folder}/{name}_reduced.glb')
np.savez(out/'target.npz',vertices=v,faces=f)
graph=json.loads((ROOT/f'artifacts/asset_harness/{job}/prompt.json').read_text())
def node(i,t,**inputs):graph[str(i)]={'class_type':t,'inputs':inputs}
node(20,'VAELoader',vae_name='trellis_2_texture_vae_bf16.safetensors')
node(21,'Trellis2TextureStage',positive=['15',0],negative=['15',1],shape_latent=['18',0])
node(22,'SamplerCustom',model=['50',0],positive=['21',0],negative=['21',1],latent_image=['21',2],noise_seed=43,cfg=1,sampler=['40',0],sigmas=['42',0],add_noise=True)
node(23,'VaeDecodeTextureTrellis',samples=['22',0],vae=['20',0],shape_subdivides=['19',1])
node(27,'LanternMeshInput',path=str(out/'target.npz'))
node(24,'LanternUnwrapNoWeld',mesh=['27',0])
node(25,'BakeTextureFromVoxel',mesh=['24',0],voxel_colors=['23',0],texture_size=512 if name=='oil' else 1024,reference_mesh=['19',0])
node(26,'ApplyTextureToMesh',mesh=['24',0],base_color=['25',0],metallic=['25',1],roughness=['25',2])
graph['30']['inputs']['mesh']=['26',0]
graph['31']['inputs']['filename_prefix']=f'asset_harness/corrected_{name}_textured/model'
node(32,'MeshToFile3D',mesh=['19',0])
node(33,'Save3DAdvanced',model_3d=['32',0],filename_prefix=f'asset_harness/corrected_{name}_textured/source',viewport_state='',width=1024,height=1024)
for i,label in enumerate(['base_color','metallic','roughness']):
    node(60+i,'SaveImage',images=['25',i],filename_prefix=f'asset_harness/corrected_{name}_textured/{label}')
(out/'prompt.json').write_text(json.dumps(graph,indent=2))
result=harness.request('/prompt',{'prompt':graph,'client_id':'corrected-rooftop-textures'})
if result.get('node_errors'):raise RuntimeError(result['node_errors'])
manifest={'job':f'corrected_{name}_textured','prompt_id':result['prompt_id'],'directory':str(out),'shape_seed':42,'texture_seed':43,'source_job':job}
(out/'job.json').write_text(json.dumps(manifest,indent=2))
print(json.dumps(manifest))
