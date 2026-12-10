"""Build the forge's runtime plate from its painted backdrop.

  python experiments/forge/make_plate.py

Adds a band of mirrored cobbles below the painting, blurred and faded to dark, so forge.gd can
raise the plate (PLATE_DROP) without uncovering the bottom of the view. forge.gd's PLATE_ASPECT
and CONTENT follow these sizes.
"""
from pathlib import Path
from PIL import Image, ImageFilter, ImageOps

HERE = Path(__file__).resolve().parent / "references"
SOURCE = HERE / "forge_backdrop_grindstone.png"
OUT = HERE / "forge_backdrop_plate.png"
PAD = 110
FADE = 60
DARK = (20, 17, 22)

image = Image.open(SOURCE).convert("RGB")
w, h = image.size
band = ImageOps.flip(image.crop((0, h - PAD, w, h))).filter(ImageFilter.GaussianBlur(6))
band = Image.composite(Image.new("RGB", (w, PAD), DARK), band, Image.linear_gradient("L").resize((w, PAD)))
plate = Image.new("RGB", (w, h + PAD))
plate.paste(image, (0, 0))
plate.paste(band, (0, h))
# Shade the painting's own last rows into the band so there is no hard line.
fade = Image.linear_gradient("L").resize((w, FADE)).point(lambda v: int(v * 0.35))
plate.paste(Image.composite(Image.new("RGB", (w, FADE), DARK), plate.crop((0, h - FADE, w, h)), fade), (0, h - FADE))
plate.save(OUT)
print(f"{OUT.name}: {w}x{h + PAD} (painting {h} high)")
