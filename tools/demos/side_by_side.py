"""Put two stills side by side (before | after), each optionally cropped to the same box, with a
caption under each. For demos comparing a look against its variant (e.g. the wood board and the
gilded wood board).

Usage: python tools/demos/side_by_side.py <left.png> <right.png> <out.png>
           [--crop x0,y0,x1,y1] [--labels "Left,Right"]
Needs Pillow (pip install pillow).
"""
import argparse

from PIL import Image, ImageDraw, ImageFont


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("left")
    parser.add_argument("right")
    parser.add_argument("out")
    parser.add_argument("--crop", default="")
    parser.add_argument("--labels", default="")
    args = parser.parse_args()
    images = [Image.open(path).convert("RGB") for path in (args.left, args.right)]
    if args.crop:
        box = tuple(int(v) for v in args.crop.split(","))
        images = [image.crop(box) for image in images]
    width, height = images[0].size
    gap, band = 8, 44 if args.labels else 0
    sheet = Image.new("RGB", (width * 2 + gap, height + band), (16, 14, 16))
    for i, image in enumerate(images):
        sheet.paste(image.resize((width, height)), (i * (width + gap), 0))
    if args.labels:
        draw = ImageDraw.Draw(sheet)
        try:
            font = ImageFont.truetype("arial.ttf", 24)
        except OSError:
            font = ImageFont.load_default()
        for i, label in enumerate(args.labels.split(",")[:2]):
            x = i * (width + gap) + width // 2
            draw.text((x, height + band // 2), label.strip(), fill=(232, 224, 200), font=font, anchor="mm")
    sheet.save(args.out)


if __name__ == "__main__":
    main()
