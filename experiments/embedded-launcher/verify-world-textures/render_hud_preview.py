"""Render exact Lua-test draw commands. Fixture layout, NOT a device capture."""
from pathlib import Path
import json, argparse
from PIL import Image, ImageDraw, ImageFont, ImageChops

p=argparse.ArgumentParser()
p.add_argument('commands',type=Path);p.add_argument('font',type=Path);p.add_argument('output',type=Path)
a=p.parse_args()
assets=Path(__file__).resolve().parents[1]/'Resources/HUD'
canvas=Image.new('RGBA',(1280,591),'#617282')
def rgba(c):return c&255,(c>>8)&255,(c>>16)&255,(c>>24)&255
def xy(p):return p['x'],p['y']
for c in json.loads(a.commands.read_text(encoding='utf-8')):
    layer=Image.new('RGBA',canvas.size);d=ImageDraw.Draw(layer);k=c[0]
    if k in ['AddRectFilled','AddRect']:
        pts=(*xy(c[1]),*xy(c[2]));r=c[4] if len(c)>4 and c[4] is not None else 0
        if k=='AddRectFilled':d.rounded_rectangle(pts,radius=r,fill=rgba(c[3]))
        else:d.rounded_rectangle(pts,radius=r,outline=rgba(c[3]),width=max(1,round(c[6] if len(c)>6 else 1)))
    elif k in ['AddCircleFilled','AddCircle']:
        x,y=xy(c[1]);r=c[2];pts=x-r,y-r,x+r,y+r
        if k=='AddCircleFilled':d.ellipse(pts,fill=rgba(c[3]))
        else:d.ellipse(pts,outline=rgba(c[3]),width=max(1,round(c[5] if len(c)>5 else 1)))
    elif k=='AddLine':d.line([xy(c[1]),xy(c[2])],fill=rgba(c[3]),width=max(1,round(c[4])))
    elif k=='AddTriangleFilled':d.polygon([xy(v) for v in c[1:4]],fill=rgba(c[4]))
    elif k=='Text':d.text(xy(c[2]),c[4],font=ImageFont.truetype(str(a.font),max(1,round(c[1]))),fill=rgba(c[3]),anchor='lt')
    elif k in ['AddImage','AddImageRounded']:
        im=Image.open(assets/(c[1]+'.png')).convert('RGBA')
        x,y=xy(c[2]);x2,y2=xy(c[3]);u,v=xy(c[4]);u2,v2=xy(c[5])
        im=im.crop((round(u*im.width),round(v*im.height),round(u2*im.width),round(v2*im.height))).resize((max(1,round(x2-x)),max(1,round(y2-y))),Image.Resampling.LANCZOS)
        im=ImageChops.multiply(im,Image.new('RGBA',im.size,rgba(c[6])))
        if k=='AddImageRounded':
            mask=Image.new('L',im.size)
            ImageDraw.Draw(mask).rounded_rectangle((0,0,im.width,im.height),radius=c[7],fill=255)
            im.putalpha(ImageChops.multiply(im.getchannel('A'),mask))
        layer.paste(im,(round(x),round(y)))
    canvas=Image.alpha_composite(canvas,layer)
a.output.parent.mkdir(parents=True,exist_ok=True)
canvas.convert('RGB').save(a.output)
print('Saved fixture layout preview, not an iPhone capture:',a.output)
