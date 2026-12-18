import sys, os, glob, subprocess
from PIL import Image, ImageDraw, ImageFont
hero, name, outmp4 = sys.argv[1], sys.argv[2], sys.argv[3]
F = ImageFont.truetype('/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc', 26)
FB = ImageFont.truetype('/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc', 34)
labels = [('idle','站立'),('walk','走路'),('attack','普攻'),('cast','技能')]
seqs = {a: [Image.open(p).convert('RGBA') for p in sorted(glob.glob(f'out/{hero}/frames/{a}/*.png'))] for a,_ in labels}
cw = max(s[0].width for s in seqs.values()); ch = max(s[0].height for s in seqs.values())
S = 1.6
cw2, ch2 = int(cw*S), int(ch*S)
W, H = cw2*4, ch2+110
fps = 15; total = fps*8
tmp = f'/tmp/prev_{hero}'; os.makedirs(tmp, exist_ok=True)
for f in glob.glob(tmp+'/*.png'): os.remove(f)
def rate(a):  # playback frames per output frame
    return {'idle':10/15}.get(a, 1.0)
for t in range(total):
    im = Image.new('RGB', (W, H), (34, 38, 44))
    d = ImageDraw.Draw(im)
    d.text((20, 14), name, font=FB, fill=(235, 225, 200))
    for i,(a,lab) in enumerate(labels):
        s = seqs[a]; n = len(s)
        k = int(t*rate(a))
        if a in ('attack','cast'):
            per = n + 8  # hold a few frames between plays
            k = k % per; k = min(k, n-1)
        else:
            k = k % n
        fr = s[k].resize((cw2, ch2), Image.LANCZOS)
        x = i*cw2; y = 70
        d.ellipse((x+cw2*0.25, y+ch2*0.86, x+cw2*0.75, y+ch2*0.96), fill=(44, 49, 56))
        im.paste(fr, (x, y), fr)
        d.text((x+cw2//2-26, H-36), lab, font=F, fill=(200, 200, 200))
    im.save(f'{tmp}/{t:04d}.png')
subprocess.run(['ffmpeg','-y','-loglevel','error','-framerate',str(fps),'-i',f'{tmp}/%04d.png','-vf','pad=ceil(iw/2)*2:ceil(ih/2)*2','-c:v','libx264','-pix_fmt','yuv420p','-crf','18',outmp4], check=True)
im.save(outmp4.replace('.mp4','_frame.png'))
print('ok', W, H)
