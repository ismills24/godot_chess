"""Change only reference and output destination in the original seed-42 graph."""
import json, shutil, sys
from pathlib import Path
ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT/'tools/asset_harness'))
import harness
out = ROOT/'artifacts/asset_harness/clean_reference'
out.mkdir(exist_ok=True, parents=True)
original = json.loads((ROOT/'artifacts/asset_harness/7ba20ec46891/prompt.json').read_text())
graph = json.loads(json.dumps(original))
shutil.copy2(ROOT/'experiments/rooftop_lantern/reference_clean.png', harness.COMFY/'input/lantern_reference_clean.png')
graph['1']['inputs']['image'] = 'lantern_reference_clean.png'
graph['31']['inputs']['filename_prefix'] = 'asset_harness/clean_reference/model'
assert all(graph[k] == v for k,v in original.items() if k not in ('1','31'))
(out/'prompt.json').write_text(json.dumps(graph, indent=2))
r = harness.request('/prompt', {'prompt':graph, 'client_id':'lantern-clean-reference'})
if r.get('node_errors'): raise RuntimeError(r['node_errors'])
manifest = {'job':'clean_reference', 'prompt_id':r['prompt_id'], 'directory':str(out), 'seed':42,
            'changed_inputs':['1.image', '31.filename_prefix']}
(out/'job.json').write_text(json.dumps(manifest, indent=2))
print(json.dumps(manifest, indent=2))
