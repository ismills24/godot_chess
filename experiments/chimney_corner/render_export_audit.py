"""Matched neutral front/rear renders: raw | official demo remesh | previous reduced."""
import bpy, sys
from pathlib import Path
from mathutils import Vector
ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT/'experiments/chimney_corner/evidence/official_audit'
cases = {
 'chimney': ['be2c2ab62fbe/model_00001.glb', 'official_remesh_audit/chimney_official_demo.glb', 'chimney_reduction/trial_15000.glb'],
 'lantern': ['clean_reference/model_00001.glb', 'official_remesh_audit/lantern_official_demo.glb', 'official_reduction/trial_100000.glb'],
}
suffix = ''
if '--budget' in sys.argv:
    suffix = '_budget'
    cases = {
      'chimney': ['chimney_reduction/trial_15000.glb', 'official_remesh_audit/chimney_official_demo.glb', 'official_remesh_audit/chimney_budget_15000.glb'],
      'lantern': ['official_reduction/trial_100000.glb', 'official_remesh_audit/lantern_budget_100000.glb', 'official_remesh_audit/lantern_budget_1500.glb'],
    }
for name, paths in cases.items():
 for rear in [False, True]:
    bpy.ops.object.select_all(action='SELECT'); bpy.ops.object.delete(use_global=False)
    scene=bpy.context.scene
    view=Vector((1.8,-3,1.5))
    if rear: view=Vector((-1.8,3,1.5))
    right=Vector((-view.y,view.x,0)).normalized()
    for i,path in enumerate(paths):
        before=set(scene.objects)
        bpy.ops.import_scene.gltf(filepath=str(ROOT/'artifacts/asset_harness'/path))
        for obj in set(scene.objects)-before:
            if obj.parent is None: obj.location += right*((i-1)*.8)
            if obj.type=='MESH':
                for p in obj.data.polygons: p.use_smooth=True
    center=Vector((0,0,0))
    bpy.ops.object.camera_add(location=view*2)
    camera=bpy.context.object
    camera.rotation_euler=(center-camera.location).to_track_quat('-Z','Y').to_euler()
    camera.data.type='ORTHO'; camera.data.ortho_scale=2.65
    scene.camera=camera; scene.render.engine='BLENDER_WORKBENCH'
    scene.render.threads_mode='FIXED'; scene.render.threads=2
    shade=scene.display.shading
    shade.light='STUDIO'; shade.color_type='SINGLE'; shade.single_color=(.48,.48,.48)
    shade.show_cavity=False; shade.show_shadows=True
    shade.background_type='WORLD'; scene.world.color=(.035,.035,.035)
    scene.render.resolution_x=1600; scene.render.resolution_y=800; scene.render.resolution_percentage=100
    scene.render.image_settings.file_format='PNG'
    scene.render.filepath=str(OUT/f'{name}{suffix}_{"rear" if rear else "front"}.png')
    bpy.ops.render.render(write_still=True)
