"""Compare untouched GLB topology and assert generation settings match."""
import sys,json,hashlib
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
from audit_decoder import glb,stats
ROOT=Path(__file__).resolve().parents[2]
old=ROOT/'artifacts/asset_harness/7ba20ec46891'
new=ROOT/'artifacts/asset_harness/clean_reference'
a=json.loads((old/'prompt.json').read_text());b=json.loads((new/'prompt.json').read_text())
for graph in (a,b):
    graph['1']['inputs']['image']='<reference>'
    graph['31']['inputs']['filename_prefix']='<output>'
assert a==b, 'Generation parameters changed'
result={'generation_settings_identical':True,'seed':42,'cleanup_applied':False}
for name,folder in [('original',old),('clean_reference',new)]:
    path=next(folder.glob('model*.glb'));v,f=glb(path)
    result[name]={'file':str(path),'sha256':hashlib.sha256(path.read_bytes()).hexdigest(),**stats(v,f)}
(ROOT/'experiments/rooftop_lantern/clean_reference_audit.json').write_text(json.dumps(result,indent=2))
print(json.dumps(result,indent=2))
