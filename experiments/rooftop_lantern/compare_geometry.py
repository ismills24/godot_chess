"""Matched geometry comparison; unmodified dense source and final reduced mesh."""
import bpy, json
from pathlib import Path
from mathutils import Vector
root=Path(__file__).resolve().parents[2]
bpy.ops.wm.open_mainfile(filepath=str(root/'artifacts/asset_harness/7ba20ec46891/reconstruction_smooth/asset.blend'))
scene=bpy.context.scene
processed=bpy.data.objects['GameAsset']
raw=[o for o in scene.objects if o.type=='MESH' and o!=processed]
assert len(raw)==1
for old in raw: bpy.data.objects.remove(old,do_unlink=True)
spec=json.loads((root/'artifacts/asset_harness/7ba20ec46891/reconstruction/report.json').read_text())
previous=set(scene.objects)
bpy.ops.import_scene.gltf(filepath=str(root/'artifacts/asset_harness/7ba20ec46891/model_00001.glb'))
raw=next(o for o in scene.objects if o not in previous and o.type=='MESH')
raw.matrix_world.translation=(raw.matrix_world.translation-Vector(spec['center']))*spec['scale']
raw.scale*=spec['scale']
right=Vector((1.0,0.65,0)).normalized()
for obj,offset in [(raw,-0.235),(processed,0.235)]:
    obj.hide_set(False); obj.hide_render=False
    obj.location+=right*offset
    obj.color=(0.48,0.48,0.48,1)
    # Equal smooth shading isolates geometric surface changes from material treatment.
    for polygon in obj.data.polygons: polygon.use_smooth=True
scene.render.engine='BLENDER_WORKBENCH'
scene.render.threads_mode='FIXED'; scene.render.threads=2
shade=scene.display.shading
shade.light='STUDIO'; shade.studiolight_rotate_z=0.4
shade.color_type='SINGLE'; shade.single_color=(0.48,0.48,0.48)
shade.show_shadows=True; shade.show_cavity=False; shade.show_specular_highlight=True
shade.background_type='WORLD'; scene.world.color=(0.035,0.035,0.035)
center=Vector((0,0,0.25))
bpy.ops.object.camera_add(location=center+Vector((0.65,-1,0.33)))
camera=bpy.context.object
camera.rotation_euler=(center-camera.location).to_track_quat('-Z','Y').to_euler()
camera.data.type='ORTHO'; camera.data.ortho_scale=1.02
scene.camera=camera
scene.render.resolution_x=1600; scene.render.resolution_y=1000; scene.render.resolution_percentage=100
scene.render.image_settings.file_format='PNG'
scene.render.filepath=str(root/'experiments/rooftop_lantern/raw_vs_processed.png')
bpy.ops.render.render(write_still=True)
counts={'left_raw_triangles':sum(len(p.vertices)-2 for p in raw.data.polygons),
        'right_processed_triangles':sum(len(p.vertices)-2 for p in processed.data.polygons),
        'comparison':'Identical neutral material, smooth shading, orthographic camera and studio lighting. No mesh modifiers applied.'}
(root/'experiments/rooftop_lantern/comparison.json').write_text(json.dumps(counts,indent=2))
print(json.dumps(counts))

