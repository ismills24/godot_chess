"""Nonadjacent triangle penetration checks; BVH overlap alone includes near contacts."""
from mathutils.bvhtree import BVHTree
from mathutils.geometry import intersect_ray_tri

def intersections(bm, tolerance=1e-7):
    bm.faces.ensure_lookup_table()
    tree=BVHTree.FromBMesh(bm,epsilon=0.0)
    result=[]
    for a,b in tree.overlap(tree):
        if a>=b: continue
        fa,fb=bm.faces[a],bm.faces[b]
        if set(fa.verts).intersection(fb.verts): continue
        crosses=False
        for start,end in [(fa,fb),(fb,fa)]:
            t=[v.co for v in end.verts]
            for edge in start.edges:
                origin=edge.verts[0].co; delta=edge.verts[1].co-origin
                length=delta.length
                if length<=tolerance: continue
                hit=intersect_ray_tri(t[0],t[1],t[2],delta/length,origin,True)
                if hit is not None:
                    distance=(hit-origin).dot(delta/length)
                    if tolerance<distance<length-tolerance:
                        crosses=True; break
            if crosses: break
        if crosses: result.append((a,b))
    return result
