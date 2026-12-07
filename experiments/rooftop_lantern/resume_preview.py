"""Render the preserved finished asset with a bounded CPU worker count."""
import sys
from pathlib import Path
import bpy
from mathutils import Vector

folder=Path(sys.argv[sys.argv.index('--')+1]).resolve()
bpy.ops.wm.open_mainfile(filepath=str(folder/'lantern.blend'))
scene=bpy.context.scene
scene.render.threads_mode='FIXED'
scene.render.threads=2
scene.cycles.device='CPU'
scene.cycles.samples=16
scene.cycles.use_denoising=False
camera=scene.camera
camera.location=(-0.65,1.0,0.58)
camera.rotation_euler=(Vector((0,0,0.25))-camera.location).to_track_quat('-Z','Y').to_euler()
scene.render.filepath=str(folder/'back.png')
bpy.ops.render.render(write_still=True)
