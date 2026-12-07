"""Same cleaner shape generation, TRELLIS texture generation, fixed 98K bake target."""
import json,sys
from pathlib import Path
import numpy as np
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(Path(__file__).resolve().parent));sys.path.insert(0,str(ROOT/'tools/asset_harness'))
from audit_decoder import glb
import harness
out=ROOT/'artifacts/asset_harness/lantern_98k_textured';out.mkdir(exist_ok=True,parents=True)
v,f=glb(ROOT/'artifacts/asset_harness/official_reduction/trial_100000.glb')
np.savez(out/'target.npz',vertices=v,faces=f)
graph=json.loads((ROOT/'artifacts/asset_harness/clean_reference/prompt.json').read_text())
def node(i,t,**inputs):graph[str(i)]={'class_type':t,'inputs':inputs}
node(20,'VAELoader',vae_name='trellis_2_texture_vae_bf16.safetensors')
node(21,'Trellis2TextureStage',positive=['15',0],negative=['15',1],shape_latent=['18',0])
node(22,'KSampler',model=['7',0],positive=['21',0],negative=['21',1],latent_image=['21',2],seed=43,steps=12,cfg=1,sampler_name='euler',scheduler='normal',denoise=1)
node(23,'VaeDecodeTextureTrellis',samples=['22',0],vae=['20',0],shape_subdivides=['19',1])
node(27,'LanternMeshInput',path=str(out/'target.npz'))
node(24,'LanternUnwrapNoWeld',mesh=['27',0])
node(25,'BakeTextureFromVoxel',mesh=['24',0],voxel_colors=['23',0],texture_size=1024,reference_mesh=['19',0])
node(26,'ApplyTextureToMesh',mesh=['24',0],base_color=['25',0],metallic=['25',1],roughness=['25',2])
graph['30']['inputs']['mesh']=['26',0]
graph['31']['inputs']['filename_prefix']='asset_harness/lantern_98k_textured/model'
node(32,'MeshToFile3D',mesh=['19',0])
node(33,'Save3DAdvanced',model_3d=['32',0],filename_prefix='asset_harness/lantern_98k_textured/source',viewport_state='',width=1024,height=1024)
for i,name in enumerate(['base_color','metallic','roughness']):
    node(40+i,'SaveImage',images=['25',i],filename_prefix='asset_harness/lantern_98k_textured/'+name)
(out/'prompt.json').write_text(json.dumps(graph,indent=2))
result=harness.request('/prompt',{'prompt':graph,'client_id':'lantern-98k-texture'})
if result.get('node_errors'):raise RuntimeError(result['node_errors'])
manifest={'job':'lantern_98k_textured','prompt_id':result['prompt_id'],'directory':str(out),'shape_seed':42,'texture_seed':43}
(out/'job.json').write_text(json.dumps(manifest,indent=2));print(json.dumps(manifest,indent=2))
