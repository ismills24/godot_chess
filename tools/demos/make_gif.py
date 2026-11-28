"""Turn a folder of PNG frames (e.g. Godot's --write-movie output) into a looping demo GIF.

Usage: python tools/demos/make_gif.py <frames_dir> <out.gif> [--width 480] [--step 2] [--fps 15]

--step keeps every Nth frame (Godot renders at 30 fps; step 2 at fps 15 keeps real-time speed).
Writes atomically (temp file, then rename) so a viewer polling the GIF never reads half a file.
Needs Pillow (pip install pillow).
"""
import argparse
import os
import sys
from pathlib import Path

from PIL import Image

MAX_BYTES = 10 * 1024 * 1024


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("frames_dir", type=Path)
    ap.add_argument("out", type=Path)
    ap.add_argument("--width", type=int, default=480)
    ap.add_argument("--step", type=int, default=2)
    ap.add_argument("--fps", type=float, default=15)
    args = ap.parse_args()

    paths = sorted(args.frames_dir.glob("*.png"))[:: max(1, args.step)]
    if not paths:
        print(f"no PNG frames in {args.frames_dir}", file=sys.stderr)
        return 1

    frames = []
    for p in paths:
        im = Image.open(p).convert("RGB")
        if im.width > args.width:
            im = im.resize((args.width, round(im.height * args.width / im.width)), Image.LANCZOS)
        frames.append(im.quantize(colors=255, method=Image.MEDIANCUT, dither=Image.FLOYDSTEINBERG))

    args.out.parent.mkdir(parents=True, exist_ok=True)
    tmp = args.out.with_suffix(".tmp.gif")
    frames[0].save(tmp, save_all=True, append_images=frames[1:], loop=0,
                   duration=round(1000 / args.fps), optimize=True, disposal=1)
    os.replace(tmp, args.out)

    size = args.out.stat().st_size
    print(f"{args.out}: {len(frames)} frames, {size / 1e6:.1f} MB")
    if size > MAX_BYTES:
        print("warning: over 10 MB; lower --width or raise --step", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
