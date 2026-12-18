# Contact sheet of rendered frames. usage: python contact.py out/<id>/frames/walk sheet.png [step]
import sys, glob, os
from PIL import Image
d = sys.argv[1]; out = sys.argv[2]; step = int(sys.argv[3]) if len(sys.argv) > 3 else 1
fs = sorted(glob.glob(d + "/*.png"))[::step]
ims = [Image.open(f).convert("RGBA") for f in fs]
w, h = ims[0].size
cols = min(len(ims), 8); rows = (len(ims) + cols - 1) // cols
c = Image.new("RGBA", (w * cols, h * rows), (95, 100, 110, 255))
for i, im in enumerate(ims):
    c.alpha_composite(im, ((i % cols) * w, (i // cols) * h))
c.convert("RGB").save(out)
