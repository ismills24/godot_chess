from pathlib import Path
import json
import bpy
from mathutils import Vector

root=Path(__file__).resolve().parents[2]
folder=root/'artifacts/asset_harness/7ba20ec46891/reconstruction'
spec=json.loads((folder/'report.json').read_text())
bpy.ops.object.select_all(action='SELECT'); bpy.ops.object.delete(use_global=False)
bpy.ops.import_scene.gltf(filepath=spec['source'])
for obj in list(bpy.context.scene.objects):
    obj.matrix_world.translation=(obj.matrix_world.translation-Vector(spec['center']))*spec['scale']
    obj.scale*=spec['scale']
    obj.hide_render=True; obj.hide_set(True)
verts=[]; faces=[]
for line in (folder/'surface.obj').read_text().splitlines():
    parts=line.split()
    if parts[0]=='v': verts.append(tuple(map(float,parts[1:])))
    elif parts[0]=='f': faces.append(tuple(int(x)-1 for x in parts[1:]))
mesh=bpy.data.meshes.new('Reconstructed TRELLIS surface'); mesh.from_pydata(verts,[],faces); mesh.update()
obj=bpy.data.objects.new('GameAsset',mesh); bpy.context.collection.objects.link(obj)
bpy.ops.wm.save_as_mainfile(filepath=str(folder/'asset.blend'))
