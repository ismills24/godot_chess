"""Blender background: --python finish_lantern.py -- processed/asset.blend output_dir

Rebake TRELLIS colors onto the repaired low-poly mesh; export and render.
The high resolution source stays in the working blend, never in the runtime GLB.
"""
import json
import math
from pathlib import Path
import sys

import bpy
from mathutils import Vector

source, destination, *texture_source = sys.argv[sys.argv.index('--') + 1:]
out = Path(destination).resolve()
out.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.open_mainfile(filepath=str(Path(source).resolve()))
target = bpy.data.objects['GameAsset']
sources = [o for o in bpy.context.scene.objects if o.type == 'MESH' and o != target]
assert sources, 'Preserved TRELLIS source required for texture projection'
if texture_source:
    # Geometry-only TRELLIS export avoids destructive early simplification.
    # Its matching textured job supplies appearance at the same source coordinates.
    transform = sources[0].matrix_world.copy()
    previous = set(bpy.context.scene.objects)
    bpy.ops.import_scene.gltf(filepath=str(Path(texture_source[0]).resolve()))
    sources = [o for o in bpy.context.scene.objects if o not in previous and o.type == 'MESH']
    for obj in sources:
        obj.matrix_world = transform
scene = bpy.context.scene
scene.render.threads_mode = 'FIXED'
scene.render.threads = 2
scene.render.engine = 'CYCLES'
scene.cycles.device = 'CPU'
scene.cycles.samples = 16
scene.render.bake.use_selected_to_active = True
scene.render.bake.cage_extrusion = 0.008
scene.render.bake.max_ray_distance = 0.04

bpy.ops.object.select_all(action='DESELECT')
for obj in sources:
    obj.hide_set(False)
    obj.hide_render = False
    obj.select_set(False)
target.hide_set(False)
target.select_set(True)
bpy.context.view_layer.objects.active = target
bpy.ops.object.mode_set(mode='EDIT')
bpy.ops.mesh.select_all(action='SELECT')
bpy.ops.uv.smart_project(island_margin=0.025)
bpy.ops.object.mode_set(mode='OBJECT')
for obj in sources: obj.select_set(True)

material = bpy.data.materials.new('Weathered brass and cloudy glass')
material.use_nodes = True
target.data.materials.clear()
target.data.materials.append(material)
nodes = material.node_tree.nodes
bsdf = nodes.get('Principled BSDF')
source_materials = {slot.material for obj in sources for slot in obj.material_slots if slot.material}
# The PaintMesh export retains generated color, not the texture field's PBR channels.
# Author a restrained aged-metal response for this rigid prop, explicitly recorded below.
for src in source_materials:
    p=next(n for n in src.node_tree.nodes if n.type == 'BSDF_PRINCIPLED')
    p.inputs['Metallic'].default_value=0.35
    p.inputs['Roughness'].default_value=0.65
textures = {}
for channel, socket in [('albedo', 'Base Color'), ('roughness', 'Roughness'), ('metallic', 'Metallic')]:
    image = bpy.data.images.new('Lantern_' + channel, width=512, height=512, alpha=False)
    image.colorspace_settings.name = 'sRGB' if channel == 'albedo' else 'Non-Color'
    tex = nodes.new('ShaderNodeTexImage')
    tex.image = image
    nodes.active = tex
    saved = []
    for src in source_materials:
        tree = src.node_tree
        principled = next(n for n in tree.nodes if n.type == 'BSDF_PRINCIPLED')
        output = next(n for n in tree.nodes if n.type == 'OUTPUT_MATERIAL' and n.is_active_output)
        original = output.inputs['Surface'].links[0].from_socket
        emission = tree.nodes.new('ShaderNodeEmission')
        inp = principled.inputs[socket]
        if inp.is_linked:
            tree.links.new(inp.links[0].from_socket, emission.inputs['Color'])
        else:
            value = inp.default_value
            emission.inputs['Color'].default_value = value if socket == 'Base Color' else (value, value, value, 1)
        tree.links.new(emission.outputs[0], output.inputs['Surface'])
        saved.append((tree, emission, original, output))
    bpy.ops.object.bake(type='EMIT', margin=8)
    for tree, emission, original, output in saved:
        tree.links.new(original, output.inputs['Surface'])
        tree.nodes.remove(emission)
    image.filepath_raw = str(out / (channel + '.png'))
    image.file_format = 'PNG'
    image.save()
    textures[socket] = tex

for socket, tex in textures.items():
    material.node_tree.links.new(tex.outputs['Color'], bsdf.inputs[socket])
for obj in sources:
    obj.hide_render = True
    obj.hide_set(True)
    obj.select_set(False)
target.select_set(True)
bpy.context.view_layer.objects.active = target
# Smooth curved forms; angle-based sharp edges retain the worn, faceted profile.
for face in target.data.polygons:
    face.use_smooth = True
target.data.set_sharp_from_angle(angle=math.radians(45))
bpy.ops.export_scene.gltf(filepath=str(out / 'lantern.glb'), export_format='GLB', use_selection=True, export_apply=True)

scene.render.bake.use_selected_to_active = False
scene.world.use_nodes = True
scene.world.node_tree.nodes['Background'].inputs['Color'].default_value = (0.15, 0.18, 0.21, 1)
scene.world.node_tree.nodes['Background'].inputs['Strength'].default_value = 0.35
center = Vector((0, 0, 0.25))
for name, loc, power, color, size in [
    ('Warm key', (0.7, -0.8, 1.0), 65, (1.0, 0.83, 0.66), 0.65),
    ('Cool fill', (-0.7, -0.3, 0.6), 35, (0.66, 0.8, 1.0), 0.7),
    ('Rim', (0.1, 0.7, 0.9), 70, (1.0, 0.9, 0.76), 0.5),
]:
    data = bpy.data.lights.new(name, 'AREA')
    data.energy, data.color, data.shape, data.size = power, color, 'DISK', size
    obj = bpy.data.objects.new(name, data)
    scene.collection.objects.link(obj)
    obj.location = loc
    obj.rotation_euler = (center - obj.location).to_track_quat('-Z', 'Y').to_euler()
bpy.ops.object.camera_add(location=(0.65, -1.0, 0.58))
camera = bpy.context.object
camera.rotation_euler = (center - camera.location).to_track_quat('-Z', 'Y').to_euler()
camera.data.type = 'ORTHO'
camera.data.ortho_scale = 0.63
scene.camera = camera
scene.render.resolution_x = 900
scene.render.resolution_y = 1000
scene.render.resolution_percentage = 100
scene.render.image_settings.file_format = 'PNG'
scene.cycles.samples = 16
scene.cycles.use_denoising = False
scene.view_settings.view_transform = 'AgX'
scene.view_settings.look = 'AgX - Medium High Contrast'
scene.view_settings.exposure = -1.2
for image in bpy.data.images:
    if image.source == 'FILE' and image.has_data:
        image.pack()
bpy.ops.wm.save_as_mainfile(filepath=str(out / 'lantern.blend'))
for name, loc in [('preview', (0.65, -1.0, 0.58)), ('back', (-0.65, 1.0, 0.58))]:
    camera.location = loc
    camera.rotation_euler = (center - camera.location).to_track_quat('-Z', 'Y').to_euler()
    scene.render.filepath = str(out / (name + '.png'))
    bpy.ops.render.render(write_still=True)
triangles = sum(len(p.vertices) - 2 for p in target.data.polygons)
(out / 'finish_report.json').write_text(json.dumps({
    'source_blend': str(Path(source).resolve()), 'triangles': triangles,
    'texture_size': 512, 'materials': len(target.data.materials),
    'glb_bytes': (out / 'lantern.glb').stat().st_size,
    'texture_rebake_required': False, 'rig': 'none: rigid prop',
    'texture_source': texture_source,
    'material_provenance': 'TRELLIS vertex color rebaked to albedo; Blender-authored uniform metallic 0.35 and roughness 0.65; cloudy glass remains opaque',
}, indent=2))
