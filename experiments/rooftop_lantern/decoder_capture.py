"""Opt-in capture only; leaves generated tensors and GLB bytes unchanged."""
import os
from pathlib import Path
NODE_CLASS_MAPPINGS={}
if os.environ.get('TRELLIS_DIAG_DIR'):
    import numpy as np
    import torch
    torch.set_num_threads(2)
    import comfy.ldm.trellis2.vae as vae
    destination=Path(os.environ['TRELLIS_DIAG_DIR']);destination.mkdir(exist_ok=True,parents=True)
    original_mesh=vae.flexible_dual_grid_to_mesh
    def capture_mesh(coords, dual_vertices, intersected_flag, split_weight, *args, **kwargs):
        def array(t):return t.detach().float().cpu().numpy() if t.is_floating_point() else t.detach().cpu().numpy()
        np.savez(destination/'decoder_fields.npz',coords=array(coords),dual=array(dual_vertices),flags=array(intersected_flag),weights=array(split_weight),grid=kwargs.get('grid_size'))
        result=original_mesh(coords,dual_vertices,intersected_flag,split_weight,*args,**kwargs)
        np.savez(destination/'decoder_mesh.npz',vertices=array(result[0]),faces=array(result[1]))
        return result
    vae.flexible_dual_grid_to_mesh=capture_mesh
    original_decode=vae.ShapeVae.decode_shape_slat
    def capture_latent(self,slat,resolution):
        np.savez(destination/'shape_latent.npz',feats=slat.feats.detach().float().cpu().numpy(),coords=slat.coords.detach().cpu().numpy(),resolution=resolution)
        return original_decode(self,slat,resolution)
    vae.ShapeVae.decode_shape_slat=capture_latent
