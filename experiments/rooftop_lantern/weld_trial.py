"""Direct reduction trial. Every candidate starts from untouched TRELLIS geometry."""
import bpy,json,bmesh
from pathlib import Path
from mathutils import Vector
ROOT=Path(__file__).resolve().parents[2]
out=ROOT/'artifacts/asset_harness/lantern_weld_trial'; out.mkdir(exist_ok=True)
spec=json.loads((ROOT/'artifacts/asset_harness/7ba20ec46891/reconstruction/report.json').read_text())
bpy.ops.object.select_all(action='SELECT'); bpy.ops.object.delete(use_global=False)
bpy.ops.import_scene.gltf(filepath=str(ROOT/'artifacts/asset_harness/7ba20ec46891/model_00001.glb'))
raw=next(o for o in bpy.context.scene.objects if o.type=='MESH')
raw.matrix_world.translation=(raw.matrix_world.translation-Vector(spec['center']))*spec['scale'];raw.scale*=spec['scale']
count=sum(len(p.vertices)-2 for p in raw.data.polygons)
clean=raw.data.copy()
bm=bmesh.new();bm.from_mesh(clean)
before=len(bm.verts)
bmesh.ops.remove_doubles(bm,verts=list(bm.verts),dist=0.000001)
bmesh.ops.recalc_face_normals(bm,faces=list(bm.faces))
print('WELD',before,len(bm.verts),flush=True)
bm.to_mesh(clean);bm.free()
count=sum(len(p.vertices)-2 for p in clean.polygons)
objects=[raw]; report=[]
for budget in [50000,20000,10000]:
    obj=raw.copy(); obj.data=clean.copy(); bpy.context.collection.objects.link(obj)
    bpy.ops.object.select_all(action='DESELECT'); obj.select_set(True); bpy.context.view_layer.objects.active=obj
    mod=obj.modifiers.new('Direct collapse only','DECIMATE'); mod.ratio=budget/count; mod.use_collapse_triangulate=True
    bpy.ops.object.modifier_apply(modifier=mod.name)
    tris=sum(len(p.vertices)-2 for p in obj.data.polygons)
    obj.name=f'Direct_{tris}'
    bpy.ops.export_scene.gltf(filepath=str(out/f'direct_{budget}.glb'),export_format='GLB',use_selection=True)
    report.append({'target':budget,'triangles':tris,'method':'Blender collapse decimation directly from raw; coincident-point weld 1e-6 source units and normal recalculation only; no reconstruction, smoothing or hole filling'})
    objects.append(obj)
    print('CANDIDATE',tris,flush=True)
right=Vector((1,.65,0)).normalized()
for obj,offset in zip(objects,[-.69,-.23,.23,.69]):
    obj.location+=right*offset
    for p in obj.data.polygons:p.use_smooth=True
scene=bpy.context.scene
scene.render.engine='BLENDER_WORKBENCH';scene.render.threads_mode='FIXED';scene.render.threads=2
shade=scene.display.shading;shade.light='STUDIO';shade.studiolight_rotate_z=.4
shade.color_type='SINGLE';shade.single_color=(.55,.55,.55);shade.show_shadows=True;shade.show_cavity=False
shade.background_type='WORLD';scene.world.color=(.045,.045,.045)
center=Vector((0,0,.25))
bpy.ops.object.camera_add(location=center+Vector((.65,-1,.33)))
cam=bpy.context.object;cam.rotation_euler=(center-cam.location).to_track_quat('-Z','Y').to_euler()
cam.data.type='ORTHO';cam.data.ortho_scale=1.95;scene.camera=cam
scene.render.resolution_x=2400;scene.render.resolution_y=900;scene.render.resolution_percentage=100
scene.render.filepath=str(ROOT/'experiments/rooftop_lantern/weld_comparison.png')
bpy.ops.render.render(write_still=True)
(out/'report.json').write_text(json.dumps({'raw_triangles':count,'candidates':report,'lower_generation':'Unavailable: original already uses lowest supported 512 generation resolution'},indent=2))
bpy.ops.wm.save_as_mainfile(filepath=str(out/'comparison.blend'))

