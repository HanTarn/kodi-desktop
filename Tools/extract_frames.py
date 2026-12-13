from PIL import Image; import numpy as np, json, os
from scipy import ndimage
src=np.array(Image.open('sheet.png').convert('RGBA'))
al=src[...,3]
m=al>100
m[:, :150]=False
lab,n=ndimage.label(m, structure=np.ones((3,3)))
objs=ndimage.find_objects(lab)
sizes=ndimage.sum(m,lab,range(1,n+1))
big=[i+1 for i in range(n) if sizes[i]>2500]
small=[i+1 for i in range(n) if 0<sizes[i]<=2500]
assign={b:[b] for b in big}
# merge small fragments into nearest big blob if within 6px of its bbox
for s in small:
    sl=objs[s-1]
    best=None
    for b in big:
        bl=objs[b-1]
        dy=max(bl[0].start-sl[0].stop, sl[0].start-bl[0].stop,0)
        dx=max(bl[1].start-sl[1].stop, sl[1].start-bl[1].stop,0)
        d=max(dx,dy)
        if d<=6 and (best is None or d<best[0]): best=(d,b)
    if best and not (573<=sl[0].start<672): assign[best[1]].append(s)
blobs=[]
for b,members in assign.items():
    mask=np.isin(lab,members)
    ys,xs=np.where(mask)
    blobs.append(dict(mask=mask,y0=ys.min(),y1=ys.max()+1,x0=xs.min(),x1=xs.max()+1,cy=ys.mean(),cx=xs.mean()))
# group into rows by bottom y
bounds=[0,126,250,358,458,571,672,783,889,1024]
names=['idle','blink','walk','run','sit','sleep','jump','play','stretch']
rows={k:[] for k in names}
for b in blobs:
    for i in range(9):
        if bounds[i]<=b['cy']<bounds[i+1]: rows[names[i]].append(b)
for k in names:
    rows[k].sort(key=lambda b:b['x0'])
    print(k,len(rows[k]),[ (b['x0'],b['y0'],b['x1']-b['x0'],b['y1']-b['y0']) for b in rows[k]])
# keep soft alpha pixels near the dog (antialiased edges) but drop shadows: use alpha where dilated(mask) else 0
maxw=max(b['x1']-b['x0'] for k in names for b in rows[k]); maxh=max(b['y1']-b['y0'] for k in names for b in rows[k])
print('max',maxw,maxh)
SCALE=dict(idle=0.85,blink=0.86,sit=0.93,walk=1.0,run=1.0,jump=1.0,play=1.0,stretch=0.86,sleep=0.92)
W,H=160,128
import shutil; shutil.rmtree('frames',ignore_errors=True); os.makedirs('frames')
meta={}
for k in names:
    meta[k]=len(rows[k])
    for i,b in enumerate(rows[k]):
        keep=ndimage.binary_dilation(b['mask'],iterations=1)
        y0,y1,x0,x1=b['y0']-1,b['y1']+1,b['x0']-1,b['x1']+1
        crop=src[y0:y1,x0:x1].copy()
        km=keep[y0:y1,x0:x1]
        crop[~km]=0
        cm=b['mask'][y0:y1,x0:x1]
        ys,xs=np.where(cm)
        cx=xs.mean()
        sc=SCALE[k]
        im=Image.fromarray(crop)
        if sc!=1.0:
            im=im.resize((round(im.width*sc),round(im.height*sc)),Image.LANCZOS)
            cx*=sc
        a=np.array(im); a[a[...,3]<8]=0; im=Image.fromarray(a)
        canvas=Image.new('RGBA',(W,H),(0,0,0,0))
        ox=int(round(W/2-cx)); oy=H-3-im.height
        assert ox>=0 and ox+im.width<=W and oy>=0, (k,i,ox,oy,im.size)
        canvas.paste(im,(ox,oy))
        canvas.save(f'frames/{k}_{i}.png')
json.dump(meta,open('frames/meta.json','w'))
