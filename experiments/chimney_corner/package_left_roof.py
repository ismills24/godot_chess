"""Package the generated roof, preserve source normals, and isolate warm window emission."""
import bpy,json
import numpy as np
from pathlib import Path
from mathutils import Vector
ROOT=Path(__file__).resolve().parents[2]
OUT=ROOT/'artifacts/asset_harness/corrected_roof_textured'
DEST=ROOT/'experiments/chimney_corner/props'
bpy.ops.object.select_all(action='SELECT');bpy.ops.object.delete(use_global=False)
bpy.ops.import_scene.gltf(filepath=str(sorted(OUT.glob('model*.glb'))[-1]))
obj=next(o for o in bpy.context.scene.objects if o.type=='MESH');obj.name='LeftRooftop'
before=set(bpy.context.scene.objects)
bpy.ops.import_scene.gltf(filepath=str(ROOT/'artifacts/asset_harness/left_roof_official/geometry.glb'))
dense=next(o for o in bpy.context.scene.objects if o not in before and o.type=='MESH')
for mesh in [obj,dense]:
    for p in mesh.data.polygons:p.use_smooth=True
bpy.context.view_layer.objects.active=obj
normal=obj.modifiers.new('Dense source normals','DATA_TRANSFER');normal.object=dense
normal.use_loop_data=True;normal.data_types_loops={'CUSTOM_NORMAL'};normal.loop_mapping='POLYINTERP_NEAREST'
bpy.ops.object.modifier_apply(modifier=normal.name)
bpy.data.objects.remove(dense,do_unlink=True)
mat=obj.data.materials[0];nodes=mat.node_tree.nodes;links=mat.node_tree.links
bsdf=next(n for n in nodes if n.type=='BSDF_PRINCIPLED')
base=bsdf.inputs['Base Color'].links[0].from_node.image
pixels=np.array(base.pixels[:],dtype=np.float32).reshape(-1,4)
# Technical emission-map bake from generated PBR albedo, keeping only amber window pixels.
r,g,b=pixels[:,:3].T
mask=np.clip((r-b*1.8)*8,0,1)*np.clip((g-b*1.4)*10,0,1)*np.clip((r-.14)*8,0,1)
pixels[:,:3]*=mask[:,None];pixels[:,3]=1
emission=bpy.data.images.new('RoofWindowEmission',width=base.size[0],height=base.size[1],alpha=False)
emission.pixels.foreach_set(pixels.ravel());emission.filepath_raw=str(OUT/'window_emission.png');emission.file_format='PNG';emission.save()
tex=nodes.new('ShaderNodeTexImage');tex.image=emission
links.new(tex.outputs['Color'],bsdf.inputs['Emission Color']);bsdf.inputs['Emission Strength'].default_value=1.2
points=[obj.matrix_world @ v.co for v in obj.data.vertices]
lo=Vector(tuple(min(p[i] for p in points) for i in range(3)));hi=Vector(tuple(max(p[i] for p in points) for i in range(3)))
obj.location-=Vector(((lo.x+hi.x)/2,(lo.y+hi.y)/2,lo.z))
bpy.ops.object.select_all(action='DESELECT');obj.select_set(True)
bpy.ops.wm.save_as_mainfile(filepath=str(OUT/'left_roof.blend'))
dest=DEST/'left_roof.glb'
bpy.ops.export_scene.gltf(filepath=str(dest),export_format='GLB',use_selection=True)
report={'triangles':len(obj.data.polygons),'dimensions':list(hi-lo),'bytes':dest.stat().st_size,'source':'left_roof_official/geometry.glb','runtime_budget_exception':True}
(OUT/'packaging.json').write_text(json.dumps(report,indent=2));print(json.dumps(report))
