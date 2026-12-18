# Sprite with a pixel grid (labels every 20 px, x2 scale) for picking layer outlines and bone points.
# usage: python grid.py sprite.png out.png
import sys
from PIL import Image, ImageDraw
src,out=sys.argv[1],sys.argv[2]
im=Image.open(src).convert('RGBA'); S=2
im=im.resize((im.width*S,im.height*S))
bg=Image.new('RGBA',im.size,(200,200,210,255)); bg.alpha_composite(im)
d=ImageDraw.Draw(bg)
for x in range(0,im.width,20*S):
    d.line([(x,0),(x,im.height)],fill=(255,0,0,120) if x%(100*S)==0 else (0,120,255,90))
    d.text((x+2,2),str(x//S),fill=(255,0,0,255))
for y in range(0,im.height,20*S):
    d.line([(0,y),(im.width,y)],fill=(255,0,0,120) if y%(100*S)==0 else (0,120,255,90))
    d.text((2,y+2),str(y//S),fill=(255,0,0,255))
bg.convert('RGB').save(out)
