"""Read-only arithmetic audit of installed graph versus official flow schedule."""
import json, ast, math
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
graph=json.loads((ROOT/'experiments/chimney_corner/evidence/geometry_prompt.json').read_text())
shift=lambda s,t:s*t/(1+(s-1)*t)
report={
 'source':'Installed ModelSamplingDiscreteFlow, normal_scheduler and CFGOverride; official pipeline.json and flow_euler.py',
 'structure': {'steps':graph['13']['inputs']['steps'], 'sampling_shift':5,
   'override_captures_shift':3, 'cutoff_sigma':shift(3,1-graph['9']['inputs']['start_percent']), 'official_cutoff_sigma':.6},
 'shape': {'steps':graph['18']['inputs']['steps'], 'official_steps':12, 'sampling_shift':3,
   'override_captures_shift':3, 'cutoff_sigma':shift(3,1-graph['16']['inputs']['start_percent']), 'official_cutoff_sigma':.6},
 'precision': 'Local int8 convrot model and bf16 VAE versus official bf16 flow/fp16 decoder checkpoint names; parity not established',
 'resolution':'Local 512; official default 1024_cascade; 512 is also an official supported mode',
 'seed':'Local seeds each KSampler separately; official seeds a shared Torch RNG once. Equal numeric seeds are not identical initial noise across implementations.',
 'schedule':[]
}
for s,n in [(5,12),(3,12),(3,20)]:
    # The installed flow timestep() is sigma*1000, not inverse-shift.
    end=shift(s,.001)
    local=[shift(s,1+(end-1)*i/(n-1)) for i in range(n)]+[0]
    official=[shift(s,1-i/n) for i in range(n+1)]
    report['schedule'].append(dict(shift=s,steps=n,local_normal=local,official=official,
        max_abs_difference=max(abs(a-b) for a,b in zip(local,official))))
# Execute the installed definitions on CPU to verify the arithmetic, not just prose.
import torch
torch.set_num_threads(2)
scope={'torch':torch,'math':math}
comfy=ROOT/'.tools/ComfyUI_windows_portable/ComfyUI/comfy'
for path,names in [(comfy/'model_sampling.py',{'time_snr_shift','ModelSamplingDiscreteFlow'}),
                   (comfy/'samplers.py',{'normal_scheduler'})]:
    tree=ast.parse(path.read_text(encoding='utf-8'))
    module=ast.Module(body=[node for node in tree.body if getattr(node,'name',None) in names],type_ignores=[])
    exec(compile(module,str(path),'exec'),scope)
for row in report['schedule']:
    model=scope['ModelSamplingDiscreteFlow']()
    model.set_parameters(shift=row['shift'])
    actual=scope['normal_scheduler'](model,row['steps'])
    assert torch.allclose(actual,torch.tensor(row['local_normal']),atol=1e-6)
    row['verified_against_installed_function']=True
model=scope['ModelSamplingDiscreteFlow']()
model.set_parameters(shift=3)
assert abs(model.percent_to_sigma(.769)-report['shape']['cutoff_sigma'])<1e-6
report['runtime_check']='Installed schedule and threshold functions executed on CPU; all arithmetic assertions passed.'
out=ROOT/'experiments/chimney_corner/evidence/official_audit/sampling.json'
out.write_text(json.dumps(report,indent=2))
print(json.dumps({k:v for k,v in report.items() if k!='schedule'},indent=2))
print('Schedule max errors:',[(x['shift'],x['steps'],x['max_abs_difference']) for x in report['schedule']])
