"""Render untouched old/new GLBs, same display height and neutral shading."""
import bpy, json, sys, math
from pathlib import Path
from mathutils import Vector
ROOT=Path(__file__).resolve().parents[2]
out=ROOT/'experiments/rooftop_lantern'
bpy.ops.object.select_all(action='SELECT');bpy.ops.object.delete(use_global=False)
right=Vector((1,.65,0)).normalized()
report=[]
official='--official' in sys.argv
reduction='--reduction' in sys.argv
basename='official_export_comparison' if official else 'raw_reference_comparison'
models=([('Before: raw cleaner lantern',ROOT/'artifacts/asset_harness/clean_reference/model_00001.glb',-.32),
         ('After: official geometry stages',ROOT/'artifacts/asset_harness/official_export/processed.glb',.32)] if official else
        [('Original reference',ROOT/'artifacts/asset_harness/7ba20ec46891/model_00001.glb',-.32),
         ('Cleaner opaque reference',next((ROOT/'artifacts/asset_harness/clean_reference').glob('model*.glb')),.32)])
if reduction:
    basename='official_reduction_comparison'
    models=[('Official source',ROOT/'artifacts/asset_harness/official_export/processed.glb',-.62),
            ('100K trial',ROOT/'artifacts/asset_harness/official_reduction/trial_100000.glb',0),
            ('30K trial',ROOT/'artifacts/asset_harness/official_reduction/trial_30000.glb',.62)]
rear='--rear' in sys.argv
if rear:basename+='_rear'
for name,path,offset in models:
    before=set(bpy.context.scene.objects)
    bpy.ops.import_scene.gltf(filepath=str(path))
    obj=next(o for o in bpy.context.scene.objects if o not in before and o.type=='MESH')
    obj.name=name
    if rear:
        obj.rotation_mode='XYZ'
        obj.rotation_euler.rotate_axis('Z',math.pi)
        bpy.context.view_layer.update()
    points=[obj.matrix_world @ Vector(c) for c in obj.bound_box]
    lo=Vector(tuple(min(p[i] for p in points) for i in range(3)))
    hi=Vector(tuple(max(p[i] for p in points) for i in range(3)))
    scale=.65/(hi.z-lo.z)
    center=Vector(((lo.x+hi.x)/2,(lo.y+hi.y)/2,lo.z))
    obj.matrix_world.translation=(obj.matrix_world.translation-center)*scale+right*offset
    obj.scale*=scale
    for p in obj.data.polygons:p.use_smooth=True
    report.append({'label':name,'source':str(path),'triangles':sum(len(p.vertices)-2 for p in obj.data.polygons)})
scene=bpy.context.scene
scene.render.engine='BLENDER_WORKBENCH';scene.render.threads_mode='FIXED';scene.render.threads=2
shade=scene.display.shading;shade.light='STUDIO';shade.studiolight_rotate_z=.4
shade.color_type='SINGLE';shade.single_color=(.55,.55,.55);shade.show_shadows=True;shade.show_cavity=False
shade.background_type='WORLD';scene.world.color=(.045,.045,.045)
center=Vector((0,0,.33))
bpy.ops.object.camera_add(location=center+Vector((.65,-1,.33)))
cam=bpy.context.object;cam.rotation_euler=(center-cam.location).to_track_quat('-Z','Y').to_euler()
cam.data.type='ORTHO';cam.data.ortho_scale=1.44;scene.camera=cam
scene.render.resolution_x=1800;scene.render.resolution_y=1100;scene.render.resolution_percentage=100
if reduction:
    cam.data.ortho_scale=2.05
    scene.render.resolution_x=2600;scene.render.resolution_y=1200
scene.render.filepath=str(out/(basename+'.png'))
bpy.ops.render.render(write_still=True)
(out/(basename+'.json')).write_text(json.dumps({'models':report,'presentation':'Same display height, camera, studio lighting and smooth shading. Renderer applies no geometry processing; each GLB is imported as supplied.'},indent=2))
print(json.dumps(report))
