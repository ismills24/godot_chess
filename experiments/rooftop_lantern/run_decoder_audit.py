import sys,json
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'tools/asset_harness'))
import harness
out=ROOT/'artifacts/asset_harness/decoder_audit'
graph=json.loads((ROOT/'artifacts/asset_harness/7ba20ec46891/prompt.json').read_text())
graph['31']['inputs']['filename_prefix']='asset_harness/decoder_audit/model'
(out/'prompt.json').write_text(json.dumps(graph,indent=2))
r=harness.request('/prompt',{'prompt':graph,'client_id':'lantern-decoder-audit'})
m={'job':'decoder_audit','prompt_id':r['prompt_id'],'directory':str(out),'seed':42}
(out/'job.json').write_text(json.dumps(m,indent=2));print(m)
