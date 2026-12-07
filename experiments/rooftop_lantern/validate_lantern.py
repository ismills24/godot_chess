"""Verify the actual exported GLB after reimport, including UV seam welding."""
import json
from pathlib import Path
import sys
import bpy
import bmesh
from mathutils.bvhtree import BVHTree
sys.path.insert(0,str(Path(__file__).resolve().parent))
from geometry_checks import intersections

source,destination=sys.argv[sys.argv.index('--')+1:]
bpy.ops.object.select_all(action='SELECT'); bpy.ops.object.delete(use_global=False)
bpy.ops.import_scene.gltf(filepath=str(Path(source).resolve()))
objects=[o for o in bpy.context.scene.objects if o.type=='MESH']
assert len(objects)==1
obj=objects[0]
bm=bmesh.new(); bm.from_mesh(obj.data)
bmesh.ops.remove_doubles(bm,verts=list(bm.verts),dist=1e-6)
stats={'vertices_after_uv_seam_weld':len(bm.verts),'triangles':len(bm.faces),
    'boundary_edges':sum(e.is_boundary for e in bm.edges),
    'nonmanifold_edges':sum(not e.is_manifold for e in bm.edges),
    'nonmanifold_vertices':sum(not v.is_manifold for v in bm.verts),
    'inconsistent_edges':sum(e.is_manifold and not e.is_contiguous for e in bm.edges),
    'degenerate_faces':sum(f.calc_area()<1e-12 for f in bm.faces),
    'volume':bm.calc_volume(signed=True)}
bm.faces.ensure_lookup_table(); bm.verts.ensure_lookup_table()
tree=BVHTree.FromBMesh(bm,epsilon=0.0)
overlaps=[]
for a,b in tree.overlap(tree):
    if a>=b: continue
    if set(bm.faces[a].verts).intersection(bm.faces[b].verts): continue
    overlaps.append((a,b))
stats['bvh_candidate_pairs']=len(overlaps)
overlaps=intersections(bm)
stats['nonadjacent_triangle_intersections']=len(overlaps)
stats['intersection_pairs']=overlaps[:20]
bm.free()
stats.update({'materials':len(obj.data.materials),'texture_dimensions':
    [list(node.image.size) for material in obj.data.materials for node in material.node_tree.nodes
     if node.type=='TEX_IMAGE' and node.image],
    'glb_bytes':Path(source).stat().st_size,'height_m':float(obj.dimensions.z)})
stats['passed']=all(stats[k]==0 for k in ['boundary_edges','nonmanifold_edges',
    'nonmanifold_vertices','inconsistent_edges','degenerate_faces','nonadjacent_triangle_intersections'])
stats['passed'] &= stats['triangles']<=3000 and stats['materials']==1 and stats['glb_bytes']<1000000
stats['passed'] &= bool(stats['texture_dimensions']) and all(size == [512,512] for size in stats['texture_dimensions'])
Path(destination).write_text(json.dumps(stats,indent=2))
print('VALIDATION',json.dumps(stats),flush=True)
assert stats['passed'],stats
