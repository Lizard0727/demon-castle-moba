# Paints the four mode-picker card scenes (灯塔守夜 style). Usage: python3 tools/mode_art_gen.py assets/ui/modes
import numpy as np, sys
from PIL import Image, ImageDraw, ImageFilter
W,H=672,540
OUT=sys.argv[1]
yy,xx=np.mgrid[0:H,0:W].astype(np.float32); U=xx/W; V=yy/H
def hash2(ix,iy,s=0.0):
    p=np.stack([ix,iy],-1)*np.array([123.34,456.21])+s
    p=p-np.floor(p); d=(p*(p+45.32)).sum(-1,keepdims=True); p=p+d
    v=p[...,0]*p[...,1]; return v-np.floor(v)
def noise(x,y,s=0.0):
    ix=np.floor(x); iy=np.floor(y); fx=x-ix; fy=y-iy
    fx=fx*fx*(3-2*fx); fy=fy*fy*(3-2*fy)
    a=hash2(ix,iy,s);b=hash2(ix+1,iy,s);c=hash2(ix,iy+1,s);d=hash2(ix+1,iy+1,s)
    return (a+(b-a)*fx)+((c+(d-c)*fx)-(a+(b-a)*fx))*fy
def fbm(x,y,o=5,s=0.0):
    v=0;a=0.5
    for i in range(o):
        v=v+a*noise(x,y,s); x=x*2.03+7.1; y=y*2.03+3.7; a*=0.5
    return v
def ss(e0,e1,x):
    t=np.clip((x-e0)/(e1-e0),0,1); return t*t*(3-2*t)
C=lambda *c: np.array(c,np.float32)/255.0
GOLD=C(255,196,110); GOLD_HI=C(255,232,170); RED=C(220,70,70); BLUE=C(120,170,255); VIOLET=C(150,110,210)
def mask(): 
    m=Image.new('L',(W,H),0); return m, ImageDraw.Draw(m)
def arr(m,blur=0):
    if blur: m=m.filter(ImageFilter.GaussianBlur(blur))
    return np.asarray(m,np.float32)[...,None]/255.0
def sky(horizon, seed=0.0, tint=C(46,30,78)):
    top=C(10,8,22); mid=tint
    t=ss(0,horizon,V)[...,None]
    col=top*(1-t)+mid*t*0.75+top*t*0.25
    f=fbm(U*3+seed,V*6,5,seed)[...,None]
    col=col+(f-0.45)*0.07*C(120,90,180)/0.7
    # stars
    st=hash2(np.floor(xx/2),np.floor(yy/2),seed+3.0)
    stars=(st>0.9965)&(V<horizon*0.8)
    col=col+stars[...,None]*0.5*ss(horizon*0.8,0,V)[...,None]*C(230,220,255)
    return col
def sea(col,horizon,refl_x=None,refl_col=GOLD,refl_w=0.08,amt=0.6):
    below=(V>horizon)[...,None]
    d=(V-horizon)/(1-horizon)
    water=C(8,10,22)*(1-d[...,None])+C(4,4,12)*d[...,None]
    w=noise(U*40,(V-horizon)*120)
    ripple=np.clip(w-0.55,0,1)*2
    water=water+ripple[...,None]*0.05*C(140,120,200)
    if refl_x is not None:
        for rx in (refl_x if isinstance(refl_x,(list,tuple)) else [refl_x]):
            band=np.exp(-((U-rx+ (noise(V*90,U*3)-0.5)*0.02)/refl_w)**2)
            stripe=ss(0.45,0.8,noise(U*30,(V-horizon)*160))
            water=water+(band*stripe*amt*ss(0,0.15,d)*0+band*stripe*amt)[...,None]*refl_col*0.6
    return np.where(below,water,col)
def fog(col,y0,y1,amt=0.35,c=C(70,55,110),seed=1.0):
    f=fbm(U*4+seed,V*10,5,seed)
    band=ss(y0,(y0+y1)/2,V)*ss(y1,(y0+y1)/2,V)
    return col+(band*f*amt)[...,None]*c
def add_glow(col,m,c,blur,amt):
    return col+arr(m,blur)*c*amt
def sil(col,m,c=C(5,4,10),blur=0,tex=1.0):
    a=arr(m,blur)
    t=(fbm(U*14,V*14,4,2.0)-0.5)[...,None]*0.05*tex
    return col*(1-a)+np.clip(c+t*C(160,130,200)/0.6,0,1)*a
def beam(col,ox,oy,ang,spread,length,c=GOLD,amt=0.5):
    dx=xx-ox; dy=yy-oy
    a=np.arctan2(dy,dx); r=np.hypot(dx,dy)
    da=np.angle(np.exp(1j*(a-ang)))
    b=np.exp(-(da/spread)**2)*np.exp(-r/length)*ss(0,30,r)
    b=b*(0.75+0.5*fbm(r/120,da*8,3))
    return col+(b*amt)[...,None]*c
def vignette(col,k=0.55):
    d=np.hypot(U-0.5,(V-0.5)*0.9)
    return col*(1-k*ss(0.3,0.75,d))[...,None]
def finish(col,name):
    col=vignette(col)
    g=(hash2(xx,yy,9.0)-0.5)*0.025
    col=np.clip(col+g[...,None],0,1)
    Image.fromarray((col*255).astype(np.uint8),'RGB').save(OUT+'/'+name+'.png')
def lighthouse(d,x,base,h,w):
    d.polygon([(x-w*0.5,base),(x-w*0.32,base-h),(x+w*0.32,base-h),(x+w*0.5,base)],fill=255)
    d.rectangle([x-w*0.42,base-h-w*0.12,x+w*0.42,base-h],fill=255)
    d.rectangle([x-w*0.26,base-h-w*0.62,x+w*0.26,base-h-w*0.12],fill=255)
    d.polygon([(x-w*0.34,base-h-w*0.62),(x,base-h-w*1.05),(x+w*0.34,base-h-w*0.62)],fill=255)
    return (x, base-h-w*0.37)
def castle(d,cx,base,s):
    for ox,h,w in [(0,1.0,0.075),(-0.11,0.72,0.05),(0.11,0.74,0.05),(-0.2,0.5,0.045),(0.21,0.52,0.045),(-0.05,0.6,0.03),(0.06,0.62,0.03)]:
        x=cx+ox*s; top=base-h*s*0.9; ww=w*s
        d.rectangle([x-ww/2,top,x+ww/2,base],fill=255)
        d.polygon([(x-ww*0.62,top),(x,top-ww*1.9),(x+ww*0.62,top)],fill=255)
    d.rectangle([cx-0.3*s,base-0.16*s,cx+0.3*s,base],fill=255)
def lights(col,pts,c,r=2,blur=6,amt=1.0):
    m,d=mask()
    for x,y in pts: d.ellipse([x-r,y-r,x+r,y+r],fill=255)
    core,dc=mask()
    for x,y in pts: dc.ellipse([x-r*0.6,y-r*0.6,x+r*0.6,y+r*0.6],fill=255)
    col=add_glow(col,m,c,blur,amt*1.4)
    col=add_glow(col,m,c,blur*3,amt*0.6)
    return col+arr(core)*GOLD_HI*0.8
def ridge(d,y0,amp,freq,seed,closed_to=H):
    pts=[(0,closed_to)]
    for x in range(0,W+8,8):
        y=y0+amp*(fbm(np.array([x/W*freq+seed]),np.array([seed]),4)[0]-0.5)*2
        pts.append((x,y))
    pts.append((W,closed_to)); d.polygon(pts,fill=255)

rng=np.random.default_rng(7)

# ---------- 1. 5v5 匹配: two watchtowers, three lanes to the distant castle
def scene_5v5():
    hz=0.56
    col=sky(hz,1.0,C(52,30,70))
    col=add_glow(col,(lambda m: (ImageDraw.Draw(m).ellipse([W*0.38,H*0.22,W*0.62,H*0.6],fill=255),m)[1])(Image.new('L',(W,H),0)),C(200,140,90),60,0.35)
    m,d=mask(); castle(d,W*0.5,H*hz,150)
    col=fog(col,0.4,0.62,0.35,C(80,60,110))
    col=sil(col,m,C(14,10,22))
    win=[(W*0.5+rng.uniform(-40,40),H*hz-rng.uniform(8,110)) for _ in range(18)]
    win=[p for p in win if abs(p[0]-W*0.5)<45-(H*hz-p[1])*0.25]
    col=lights(col,win,GOLD,1.2,3,0.6)
    # ground plain
    m,d=mask(); ridge(d,H*hz+6,6,3,2.0); col=sil(col,m,C(12,9,18))
    # three lanes (gold paths) from the bottom to the castle gate
    gx,gy=W*0.5,H*hz+4
    for bx,cxp in ((W*0.24,W*0.02),(W*0.5,W*0.5),(W*0.76,W*0.98)):
        lm,ld=mask()
        for t in np.linspace(0,1,120):
            x=(1-t)**2*bx+2*(1-t)*t*cxp+t*t*gx
            y=(1-t)**2*H+2*(1-t)*t*(H*0.74)+t*t*gy
            wd=(1-t)*12+1.2
            ld.ellipse([x-wd,y-wd*0.4,x+wd,y+wd*0.4],fill=255)
        col=add_glow(col,lm,C(150,108,64),2,0.5)
        col=add_glow(col,lm,GOLD,12,0.22)
    # jungle between lanes: clusters of dark trees
    tm,td=mask()
    for cx0,cy0 in ((W*0.33,H*0.74),(W*0.67,H*0.74),(W*0.4,H*0.64),(W*0.6,H*0.64)):
        for k in range(7):
            x=cx0+rng.uniform(-38,38); y=cy0+rng.uniform(-10,14); h=rng.uniform(18,34)*(y/H)
            td.polygon([(x-h*0.35,y),(x,y-h),(x+h*0.35,y)],fill=255)
    col=sil(col,tm,C(9,7,15))
    col=fog(col,0.62,0.9,0.18,C(60,45,90),3.0)
    # two towers: left gold, right crimson
    for x,c in ((W*0.09,GOLD),(W*0.91,RED)):
        m,d=mask()
        d.polygon([(x-30,H),(x-19,H*0.34),(x+19,H*0.34),(x+30,H)],fill=255)
        for k in range(-2,3): d.rectangle([x+k*9-3,H*0.3,x+k*9+3,H*0.34],fill=255)
        col=sil(col,m,C(6,5,11))
        col=beam(col,x,H*0.27,np.pi*0.5 if False else (0.15 if x<W/2 else np.pi-0.15),0.12,500,c,0.28)
        col=lights(col,[(x,H*0.27)],c,6,10,1.0)
        col=lights(col,[(x+dx,H*0.5+dy) for dx,dy in ((-8,0),(8,0),(-8,40),(8,40),(0,80))],c,1.6,4,0.55)
    finish(col,'mode_5v5')

# ---------- 2. 排位赛: stairs rising to a crowned spire
def scene_ranked():
    col=sky(0.9,4.0,C(40,26,74))
    # light from above
    col=beam(col,W*0.5,-40,np.pi/2,0.22,700,C(240,190,120),0.35)
    col=fog(col,0.55,1.0,0.25,C(70,55,110),5.0)
    # spire on top
    m,d=mask()
    sx,sy=W*0.5,H*0.2
    d.polygon([(sx-22,H*0.52),(sx-14,sy+40),(sx,sy-10),(sx+14,sy+40),(sx+22,H*0.52)],fill=255)
    d.rectangle([sx-70,H*0.5,sx+70,H*0.56],fill=255)
    for k in (-1,1):
        d.polygon([(sx+k*48-10,H*0.5),(sx+k*48,H*0.33),(sx+k*48+10,H*0.5)],fill=255)
    # stairs: trapezoid stack widening downward
    n=11
    for i in range(n):
        t=i/(n-1)
        y0=H*0.56+t*H*0.44; y1=y0+H*0.44/(n-1)+1
        hw=70+t*260
        d.rectangle([sx-hw,y0,sx+hw,y1],fill=255)
    col=sil(col,m,C(10,8,18))
    # step edges catching light
    em,ed=mask()
    for i in range(n):
        t=i/(n-1); y0=H*0.56+t*H*0.44; hw=70+t*260
        ed.line([(sx-hw,y0),(sx+hw,y0)],fill=int(255*(1-t*0.7)),width=2)
    col=add_glow(col,em,C(200,150,90),1,0.6)
    # crest: crown + star at the spire tip
    cm,cd=mask()
    cy=sy-34
    cd.polygon([(sx-22,cy+12),(sx-22,cy-6),(sx-11,cy+3),(sx,cy-14),(sx+11,cy+3),(sx+22,cy-6),(sx+22,cy+12)],fill=255)
    col=add_glow(col,cm,GOLD,18,0.8); col=add_glow(col,cm,GOLD,4,0.6); col=col+arr(cm)*GOLD_HI*0.6
    # five rank stars in an arc
    pts=[(sx+np.cos(a)*120,cy+30-np.sin(a)*70) for a in np.linspace(np.pi*0.15,np.pi*0.85,5)]
    col=lights(col,pts,GOLD,2.5,8,0.9)
    # side pillars with braziers
    for k in (-1,1):
        x=sx+k*250
        pm,pd=mask(); pd.rectangle([x-14,H*0.45,x+14,H],fill=255); pd.rectangle([x-22,H*0.43,x+22,H*0.46],fill=255)
        col=sil(col,pm,C(6,5,11))
        col=lights(col,[(x,H*0.41)],C(255,170,90),6,14,1.0)
    finish(col,'mode_ranked')

# ---------- 3. 练习模式: cliff lighthouse, training dummy and target
def scene_practice():
    hz=0.6
    col=sky(hz,7.0,C(48,32,80))
    col=sea(col,hz,0.62,GOLD,0.06,0.45)
    m,d=mask()
    cl=[(0,H*0.40)]
    for i in range(0,41):
        t=i/40; x=W*0.36*t
        y=H*0.40+H*0.24*ss(0.35,1.0,t)+ (noise(np.array([t*9]),np.array([1.3]))[0]-0.5)*26*(0.3+t)
        cl.append((x,y))
    cl+= [(W*0.38,H*0.64),(W*0.38,H),(0,H)]
    d.polygon(cl,fill=255)
    lx,ly=lighthouse(d,W*0.1,H*0.4,120,40)
    # foreground grass line
    col=fog(col,0.45,0.62,0.25,C(80,60,120),2.0)
    col=sil(col,m,C(8,7,14))
    col=beam(col,lx,ly,0.08,0.09,800,GOLD,0.55)
    col=lights(col,[(lx,ly)],GOLD,7,14,1.1)
    fm,fd=mask()
    fd.polygon([(0,H*0.86)]+[(x,H*0.84+6*np.sin(x/37)+4*np.sin(x/13)) for x in range(0,W+8,8)]+[(W,H),(0,H)],fill=255)
    gm,gd=mask(); gd.ellipse([W*0.48,H*0.3,W*0.98,H*0.72],fill=255)
    col=add_glow(col,gm,C(110,80,150),50,0.28)
    # training dummy
    x=W*0.58; base=H*0.86
    fd.rectangle([x-4,base-150,x+4,base],fill=255)
    fd.polygon([(x-62,base-126),(x-58,base-133),(x+58,base-133),(x+62,base-126)],fill=255)
    for k in (-1,1):   # ragged sleeves hanging from the crossbar
        fd.polygon([(x+k*30,base-128),(x+k*58,base-128),(x+k*54,base-104),(x+k*48,base-110),(x+k*42,base-98),(x+k*34,base-108)],fill=255)
    fd.polygon([(x-22,base-130),(x+22,base-130),(x+28,base-66),(x+18,base-60),(x+6,base-66),(x-8,base-58),(x-20,base-64),(x-28,base-68)],fill=255)
    fd.ellipse([x-17,base-170,x+17,base-134],fill=255)
    fd.line([(x-20,base-96),(x+20,base-92)],fill=0,width=2)   # rope tie
    # target on a stand
    tx=W*0.84; tb=H*0.87
    fd.line([(tx-32,tb),(tx,tb-120)],fill=255,width=6); fd.line([(tx+32,tb),(tx,tb-120)],fill=255,width=6)
    fd.ellipse([tx-44,tb-150,tx+44,tb-62],fill=255)
    # lantern post
    px=W*0.44
    fd.rectangle([px-3,H*0.88-120,px+3,H*0.88],fill=255); fd.line([(px,H*0.88-118),(px+24,H*0.88-118)],fill=255,width=4)
    col=sil(col,fm,C(5,4,10))
    # target rings lit by the lantern
    rm,rd=mask()
    for r in (40,27,14): rd.ellipse([tx-r,tb-106-r,tx+r,tb-106+r],outline=200,width=2)
    rd.ellipse([tx-5,tb-111,tx+5,tb-101],fill=255)
    col=add_glow(col,rm,C(220,110,80),1,0.55)
    # rim light on dummy from lantern
    rimm,rimd=mask(); rimd.line([(x-22,H*0.86-128),(x-28,H*0.86-68)],fill=255,width=2); rimd.arc([x-17,H*0.86-170,x+17,H*0.86-134],150,260,fill=255,width=2)
    col=add_glow(col,rimm,GOLD,1,0.5)
    pm,pd=mask(); pd.ellipse([px-120,H*0.85,px+160,H*0.95],fill=255)
    col=add_glow(col,pm,C(200,130,70),30,0.25)
    col=lights(col,[(px+24,H*0.88-104)],C(255,180,100),5,16,1.1)
    finish(col,'mode_practice')

# ---------- 4. 联机对战: two lighthouses whose beams meet over the sea
def scene_online():
    hz=0.62
    col=sky(hz,11.0,C(40,30,86))
    col=sea(col,hz,[0.5],GOLD,0.05,0.8)
    col=fog(col,0.48,0.66,0.3,C(80,60,120),8.0)
    m,d=mask()
    pts=[]
    for side in (0,1):
        x0=W*0.14 if side==0 else W*0.86
        d.ellipse([x0-110,H*hz-26,x0+110,H*hz+40],fill=255)
        d.polygon([(x0-90,H*hz+10),(x0-62,H*hz-22),(x0-40,H*hz-38),(x0-12,H*hz-30),(x0+30,H*hz-44),(x0+58,H*hz-20),(x0+95,H*hz+10)],fill=255)
        pts.append(lighthouse(d,x0+(10 if side==0 else -10),H*hz-34,118,38))
    col=sil(col,m,C(6,5,11))
    meet=(W*0.5,H*0.36)
    for (x,y),c in zip(pts,(GOLD,C(160,190,255))):
        ang=np.arctan2(meet[1]-y,meet[0]-x)
        col=beam(col,x,y,ang,0.07,600,c,0.6)
        col=lights(col,[(x,y)],c,7,14,1.1)
    # bright knot where the beams meet, with a thin ring
    km,kd=mask(); kd.ellipse([meet[0]-10,meet[1]-10,meet[0]+10,meet[1]+10],fill=255)
    col=add_glow(col,km,GOLD_HI,26,0.9); col=add_glow(col,km,GOLD_HI,6,0.8)
    rm,rd=mask(); rd.ellipse([meet[0]-46,meet[1]-46,meet[0]+46,meet[1]+46],outline=255,width=2)
    for a in np.linspace(0,2*np.pi,12,endpoint=False):
        rd.line([(meet[0]+np.cos(a)*52,meet[1]+np.sin(a)*52),(meet[0]+np.cos(a)*60,meet[1]+np.sin(a)*60)],fill=255,width=2)
    col=add_glow(col,rm,GOLD,1,0.55); col=add_glow(col,rm,GOLD,8,0.3)
    finish(col,'mode_online')

for f in (scene_5v5,scene_ranked,scene_practice,scene_online): f()
