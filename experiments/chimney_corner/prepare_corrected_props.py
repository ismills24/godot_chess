"""Bounded Blender reduction of preserved official exports; paired front/rear QA."""
import bpy, json, sys
from pathlib import Path
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
roof_only = '--roof' in sys.argv
OUT = ROOT / ('artifacts/asset_harness/left_roof_runtime' if roof_only else 'artifacts/asset_harness/rooftop_corrected_runtime')
OUT.mkdir(parents=True, exist_ok=True)
records = []
for name, target in ([('roof', 100000)] if roof_only else [('chimney', 15000), ('oil', 30000)]):
    bpy.ops.object.select_all(action='SELECT'); bpy.ops.object.delete(use_global=False)
    source = ROOT / ('artifacts/asset_harness/left_roof_official/geometry.glb' if roof_only else f'artifacts/asset_harness/corrected_{name}/geometry.glb')
    bpy.ops.import_scene.gltf(filepath=str(source))
    obj = next(o for o in bpy.context.scene.objects if o.type == 'MESH')
    dense = obj.copy(); dense.data = obj.data.copy(); bpy.context.collection.objects.link(dense)
    bpy.context.view_layer.objects.active = obj
    modifier = obj.modifiers.new('Runtime reduction', 'DECIMATE')
    modifier.ratio = target / len(obj.data.polygons)
    bpy.ops.object.modifier_apply(modifier=modifier.name)
    for p in obj.data.polygons: p.use_smooth = True
    for p in dense.data.polygons: p.use_smooth = True
    normals = obj.modifiers.new('Preserve source shading', 'DATA_TRANSFER')
    normals.object = dense
    normals.use_loop_data = True
    normals.data_types_loops = {'CUSTOM_NORMAL'}
    normals.loop_mapping = 'POLYINTERP_NEAREST'
    bpy.ops.object.modifier_apply(modifier=normals.name)
    bpy.ops.object.select_all(action='DESELECT'); obj.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(OUT/f'{name}_reduced.glb'), export_format='GLB', use_selection=True)
    records.append({'asset':name, 'source':str(source), 'source_triangles':len(dense.data.polygons), 'triangles':len(obj.data.polygons), 'method':'Blender collapse only; no weld, remesh, smoothing or hole fill'})
    for rear in [False, True]:
        view = Vector((-1.8,3,1.5) if rear else (1.8,-3,1.5))
        right = Vector((-view.y,view.x,0)).normalized()
        dense.location = -right*.47; obj.location = right*.47
        for p in dense.data.polygons: p.use_smooth = True
        bpy.ops.object.camera_add(location=view*2)
        camera=bpy.context.object; camera.rotation_euler=(-camera.location).to_track_quat('-Z','Y').to_euler()
        camera.data.type='ORTHO'; camera.data.ortho_scale=2.0
        scene=bpy.context.scene; scene.camera=camera; scene.render.engine='BLENDER_WORKBENCH'
        scene.render.threads_mode='FIXED'; scene.render.threads=2
        shade=scene.display.shading; shade.light='STUDIO'; shade.color_type='SINGLE'; shade.single_color=(.48,.48,.48)
        shade.show_cavity=False; shade.show_shadows=True; shade.background_type='WORLD'; scene.world.color=(.035,.035,.035)
        scene.render.resolution_x=1400; scene.render.resolution_y=900; scene.render.resolution_percentage=100
        scene.render.filepath=str(OUT/f'{name}_{"rear" if rear else "front"}.png')
        bpy.ops.render.render(write_still=True)
        bpy.data.objects.remove(camera, do_unlink=True)
(OUT/'reduction.json').write_text(json.dumps(records,indent=2))
print(json.dumps(records))


