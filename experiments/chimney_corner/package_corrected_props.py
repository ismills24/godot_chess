"""Preserve baked geometry, transfer dense normals, bake localized lamp emission, foot-center exports."""
import bpy, json, math
from pathlib import Path
from mathutils import Vector
ROOT=Path(__file__).resolve().parents[2]
DEST=ROOT/'experiments/chimney_corner/props'
DEST.mkdir(exist_ok=True)
reports=[]
for name in ['chimney','oil']:
    bpy.ops.object.select_all(action='SELECT'); bpy.ops.object.delete(use_global=False)
    out=ROOT/f'artifacts/asset_harness/corrected_{name}_textured'
    bpy.ops.import_scene.gltf(filepath=str(out/'model_00001.glb'))
    obj=next(o for o in bpy.context.scene.objects if o.type=='MESH')
    obj.name='CorrectedChimney' if name=='chimney' else 'OilLantern'
    previous=set(bpy.context.scene.objects)
    bpy.ops.import_scene.gltf(filepath=str(ROOT/f'artifacts/asset_harness/corrected_{name}/geometry.glb'))
    dense=next(o for o in bpy.context.scene.objects if o not in previous and o.type=='MESH')
    for mesh in [obj,dense]:
        for p in mesh.data.polygons:p.use_smooth=True
    bpy.context.view_layer.objects.active=obj
    normal=obj.modifiers.new('Source normals','DATA_TRANSFER'); normal.object=dense
    normal.use_loop_data=True; normal.data_types_loops={'CUSTOM_NORMAL'}; normal.loop_mapping='POLYINTERP_NEAREST'
    bpy.ops.object.modifier_apply(modifier=normal.name)
    bpy.data.objects.remove(dense,do_unlink=True)
    points=[obj.matrix_world @ v.co for v in obj.data.vertices]
    low=Vector(tuple(min(p[i] for p in points) for i in range(3)))
    high=Vector(tuple(max(p[i] for p in points) for i in range(3)))
    material=obj.data.materials[0]; nodes=material.node_tree.nodes; links=material.node_tree.links
    bsdf=next(n for n in nodes if n.type=='BSDF_PRINCIPLED')
    # Generated metallic maps may be overly dark; retain texture detail, soften its strength.
    if name=='oil':
        mask=obj.data.color_attributes.new(name='GlobeEmissionMask',type='FLOAT_COLOR',domain='CORNER')
        for loop in obj.data.loops:
            p=points[loop.vertex_index]
            h=(p.z-low.z)/(high.z-low.z)
            radius=math.hypot(p.x,p.y)
            # Glass body only; guards and supports are farther from the central axis.
            amount=max(0,min(1,(h-.31)/.035,(.615-h)/.035)) * max(0,min(1,(.178-radius)/.012))
            mask.data[loop.index].color=(amount,amount,amount,1)
        attr=nodes.new('ShaderNodeVertexColor'); attr.layer_name=mask.name
        base_link=bsdf.inputs['Base Color'].links[0].from_socket
        luminance=nodes.new('ShaderNodeRGBToBW'); links.new(base_link,luminance.inputs[0])
        remap=nodes.new('ShaderNodeMapRange'); remap.inputs['From Min'].default_value=.16; remap.inputs['From Max'].default_value=.42
        links.new(luminance.outputs[0],remap.inputs['Value'])
        multiply=nodes.new('ShaderNodeMath'); multiply.operation='MULTIPLY'
        links.new(attr.outputs['Color'],multiply.inputs[0]); links.new(remap.outputs[0],multiply.inputs[1])
        tint=nodes.new('ShaderNodeMixRGB'); tint.blend_type='MULTIPLY'; tint.inputs[0].default_value=1
        tint.inputs[2].default_value=(1.0,.38,.075,1); links.new(multiply.outputs[0],tint.inputs[1])
        emission=nodes.new('ShaderNodeEmission'); links.new(tint.outputs[0],emission.inputs['Color'])
        output=next(n for n in nodes if n.type=='OUTPUT_MATERIAL')
        links.new(emission.outputs[0],output.inputs['Surface'])
        image=bpy.data.images.new('OilGlobeEmission',width=512,height=512,alpha=False)
        image.colorspace_settings.name='sRGB'
        tex=nodes.new('ShaderNodeTexImage'); tex.image=image; nodes.active=tex
        bpy.ops.object.select_all(action='DESELECT'); obj.select_set(True)
        scene=bpy.context.scene; scene.render.engine='CYCLES'; scene.cycles.device='CPU'; scene.cycles.samples=1
        scene.render.threads_mode='FIXED'; scene.render.threads=2; scene.render.bake.margin=4
        bpy.ops.object.bake(type='EMIT')
        image.filepath_raw=str(out/'oil_emission.png'); image.file_format='PNG'; image.save()
        links.new(bsdf.outputs[0],output.inputs['Surface'])
        links.new(tex.outputs['Color'],bsdf.inputs['Emission Color']); bsdf.inputs['Emission Strength'].default_value=1.8
        # Don't export authoring-only vertex masks as visible vertex colors.
        obj.data.color_attributes.remove(mask)
    offset=Vector(((low.x+high.x)/2,(low.y+high.y)/2,low.z))
    obj.location-=offset
    bpy.ops.object.select_all(action='DESELECT'); obj.select_set(True)
    bpy.ops.wm.save_as_mainfile(filepath=str(out/f'{name}_runtime.blend'))
    path=DEST/f'{name}_corrected.glb'
    bpy.ops.export_scene.gltf(filepath=str(path),export_format='GLB',use_selection=True)
    reports.append({'asset':name,'triangles':len(obj.data.polygons),'dimensions':list(high-low),'path':str(path),'bytes':path.stat().st_size})
(DEST/'packaging.json').write_text(json.dumps(reports,indent=2))
print(json.dumps(reports))
