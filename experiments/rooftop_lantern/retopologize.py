"""Resume the preserved TRELLIS repair, diagnose QuadriFlow's scale-sensitive gate.
Blender --background --python retopologize.py -- input.blend output_directory
"""
import json
from pathlib import Path
import sys
import bpy
import bmesh
from mathutils.bvhtree import BVHTree
sys.path.insert(0,str(Path(__file__).resolve().parent))
from geometry_checks import intersections

source, destination = sys.argv[sys.argv.index('--') + 1:]
out = Path(destination).resolve()
out.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.open_mainfile(filepath=str(Path(source).resolve()))
obj = bpy.data.objects['GameAsset']
bpy.ops.object.select_all(action='DESELECT')
obj.hide_set(False)
obj.select_set(True)
bpy.context.view_layer.objects.active = obj

def inspect():
    bm = bmesh.new(); bm.from_mesh(obj.data)
    stats = dict(vertices=len(bm.verts), faces=len(bm.faces),
        triangles=sum(len(f.verts)-2 for f in bm.faces),
        boundary_edges=sum(e.is_boundary for e in bm.edges),
        nonmanifold_edges=sum(not e.is_manifold for e in bm.edges),
        nonmanifold_vertices=sum(not v.is_manifold for v in bm.verts),
        inconsistent_edges=sum(e.is_manifold and not e.is_contiguous for e in bm.edges),
        degenerate_faces=sum(f.calc_area()<1e-12 for f in bm.faces),
        signed_volume=bm.calc_volume(signed=True),
        quadriflow_short_edges=sum(max(abs(c) for c in (e.verts[0].co-e.verts[1].co)) < 1e-4 for e in bm.edges))
    bm.free()
    return stats

report = {'source_blend': str(Path(source).resolve()), 'before': inspect(),
    'diagnosis': 'QuadriFlow rejects edges whose componentwise coordinate difference is below 1e-4; topological manifold checks alone miss this.',
    'blender_source': 'https://github.com/blender/blender/blob/main/source/blender/editors/object/object_remesh.cc'}
bm=bmesh.new(); bm.from_mesh(obj.data)
bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=1e-6)
bmesh.ops.dissolve_degenerate(bm, edges=list(bm.edges), dist=1e-6)
bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
remaining=set(bm.verts); components=[]
while remaining:
    seed=remaining.pop(); component={seed}; pending=[seed]
    while pending:
        vertex=pending.pop()
        for edge in vertex.link_edges:
            other=edge.other_vert(vertex)
            if other in remaining:
                remaining.remove(other); component.add(other); pending.append(other)
    components.append(component)
components.sort(key=len, reverse=True)
report['component_vertices']=[len(c) for c in components]
discard=[v for c in components[1:] if len(c)<len(components[0])*0.01 for v in c]
report['discarded_fragment_vertices']=len(discard)
if discard: bmesh.ops.delete(bm, geom=discard, context='VERTS')
bm.to_mesh(obj.data); bm.free(); obj.data.update()
clean_input=obj.data.copy()
minimum_edge=max(1e-12,min(max(abs(c) for c in (obj.data.vertices[e.vertices[0]].co-
    obj.data.vertices[e.vertices[1]].co)) for e in obj.data.edges))
factor = max(100.0,0.001/minimum_edge)
for v in obj.data.vertices: v.co *= factor
obj.data.update()
report['working_scale'] = factor
report['scaled_input'] = inspect()
assert report['scaled_input']['quadriflow_short_edges'] == 0
result = bpy.ops.object.quadriflow_remesh(target_faces=1400, use_mesh_symmetry=False,
    use_preserve_sharp=True, use_preserve_boundary=True, seed=42)
report['quad_result'] = list(result)
for v in obj.data.vertices: v.co /= factor
obj.data.update()
report['raw_quad_output']=inspect()
bm=bmesh.new(); bm.from_mesh(obj.data)
bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=0.00002)
bmesh.ops.dissolve_degenerate(bm, edges=list(bm.edges), dist=0.00001)
filled=bmesh.ops.holes_fill(bm, edges=[e for e in bm.edges if e.is_boundary], sides=12)
report['quad_holes_closed']=len(filled['faces'])
bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
bm.to_mesh(obj.data); bm.free(); obj.data.update()
report['after'] = inspect()
report['passed'] = ('FINISHED' in result and all(report['after'][k] == 0 for k in
    ['boundary_edges','nonmanifold_edges','nonmanifold_vertices','inconsistent_edges','degenerate_faces']))
report['method']='QuadriFlow plus local cleanup'
if not report['passed']:
    report['rejected_quad_output']=report['after']
    obj.data=clean_input
    modifier=obj.modifiers.new('Manifold triangle reduction','DECIMATE')
    modifier.ratio=2900/sum(len(p.vertices)-2 for p in obj.data.polygons)
    modifier.use_collapse_triangulate=True
    bpy.ops.object.modifier_apply(modifier=modifier.name)
    # Collapse can fold a handful of triangles around the thin lantern guards.
    # Relax just those local neighborhoods; keep the rest of the source silhouette.
    bm=bmesh.new(); bm.from_mesh(obj.data)
    history=[]
    for iteration in range(100):
        bm.faces.ensure_lookup_table()
        pairs=intersections(bm)
        history.append(len(pairs))
        if not pairs: break
        affected={v for a,b in pairs for face in [bm.faces[a],bm.faces[b]] for v in face.verts}
        affected.update({e.other_vert(v) for v in list(affected) for e in v.link_edges})
        bmesh.ops.smooth_vert(bm,verts=list(affected),factor=0.3,use_axis_x=True,use_axis_y=True,use_axis_z=True)
        bm.normal_update()
    report['local_intersection_repair_counts']=history
    assert history[-1]==0, f'Local surface folds remain: {history}'
    bm.to_mesh(obj.data); bm.free(); obj.data.update()
    report['method']='TRELLIS surface -> voxel reconstruction -> remove tiny fragments -> Blender triangle decimation'
    report['after']=inspect()
    report['passed']=all(report['after'][k] == 0 for k in
        ['boundary_edges','nonmanifold_edges','nonmanifold_vertices','inconsistent_edges','degenerate_faces'])
(out/'retopology_report.json').write_text(json.dumps(report, indent=2))
bpy.ops.wm.save_as_mainfile(filepath=str(out/'asset.blend'))
assert report['passed'], report
bpy.ops.export_scene.gltf(filepath=str(out/'asset.glb'), export_format='GLB', use_selection=True)
print('RETOPOLOGY_RESULT', json.dumps(report), flush=True)
