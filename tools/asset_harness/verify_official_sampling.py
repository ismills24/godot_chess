"""Check the generated graph against official timestep/guidance behavior on CPU."""
import ast, math, re, sys
from pathlib import Path
import torch, numpy as np
sys.path.insert(0,str(Path(__file__).resolve().parent))
from build_workflows import build
ROOT=Path(__file__).resolve().parents[2]
scope={'torch':torch,'math':math}
path=ROOT/'.tools/ComfyUI_windows_portable/ComfyUI/comfy/model_sampling.py'
tree=ast.parse(path.read_text())
exec(compile(ast.Module(body=[n for n in tree.body if getattr(n,'name',None) in
    {'time_snr_shift','ModelSamplingDiscreteFlow'}],type_ignores=[]),str(path),'exec'),scope)
graph=build(False)
for shift,override,schedule,model_id in [(5,'9','41','11'),(3,'16','42','50')]:
    model=scope['ModelSamplingDiscreteFlow']();model.set_parameters(shift=shift)
    assert graph[override]['inputs']['model']==[model_id,0]
    values=torch.tensor([float(v) for v in re.findall(r'[-+]?(?:\d*\.*\d+)',graph[schedule]['inputs']['sigmas'])])
    t=np.linspace(1,0,13);official=torch.tensor(shift*t/(1+(shift-1)*t),dtype=torch.float32)
    assert torch.equal(values,official), (shift,values,official)
    cutoff=model.percent_to_sigma(graph[override]['inputs']['start_percent'])
    for sigma in values[:-1]:
        assert (float(sigma)>cutoff)==(float(sigma)>=.6), (shift,sigma,cutoff)
    assert len(values)==13 and values[-1]==0
assert not any(n['class_type'] in {'KSampler','DecimateMesh'} for n in graph.values())
print('PASS: both schedules match official float32 timesteps exactly; all guidance decisions match [0.6,1]; no implicit reduction')
