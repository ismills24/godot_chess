"""Export dense TRELLIS vertex color without destructive early decimation/UV unwrap."""
import json
from pathlib import Path
import sys
import uuid
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'tools/asset_harness'))
import harness

graph=json.loads((ROOT/'artifacts/asset_harness/17288132c771/prompt.json').read_text())
for node in ['24','25','27']: graph.pop(node)
graph['26']={'class_type':'PaintMesh','inputs':{'mesh':['19',0],'voxel_colors':['23',0]}}
job=uuid.uuid4().hex[:12]
graph['31']['inputs']['filename_prefix']=f'asset_harness/{job}/model'
directory=ROOT/'artifacts/asset_harness'/job
directory.mkdir()
(directory/'prompt.json').write_text(json.dumps(graph,indent=2))
reply=harness.request('/prompt',{'prompt':graph,'client_id':f'lantern-{job}'})
manifest={'job':job,'prompt_id':reply['prompt_id'],
    'reference':str(ROOT/'experiments/rooftop_lantern/reference.png'),
    'workflow':'TRELLIS.2 dense shape + texture voxel field -> PaintMesh -> GLB',
    'seed':42,'directory':str(directory)}
(directory/'job.json').write_text(json.dumps(manifest,indent=2))
print(json.dumps(manifest,indent=2))
