"""Render translated labels into the original sprite rectangles.

Usage: python scripts/Build-InterfaceTextures.py SOURCE_MOTION OUTPUT_MOTION
Requires Pillow. Source resources remain unchanged; only atlas pixels are edited.
"""
import argparse,collections,json,pathlib,shutil
from PIL import Image,ImageDraw,ImageFont,ImageColor

def render(text,size,original,font_path,style=None):
    style=style or {}
    w,h=size;scale=3
    colors=collections.Counter(tuple(px[:3]) for px in original.getdata() if px[3]>220)
    dark=collections.Counter({c:n for c,n in colors.items() if min(c)<180})
    white=not dark
    color=(255,255,255) if white else dark.most_common(1)[0][0]
    if 'color' in style:color=ImageColor.getrgb(style['color'])
    # Keep headings and character colors; ordinary labels use the original dark brown.
    stroke=0 if white else max(1,min(3,round(h/22)))
    stroke=style.get('stroke',stroke)
    lines=text.split('\n');font_size=max(8,int((h-2)/(len(lines)*1.12)))
    font_size=min(font_size,style.get('fontSize',font_size))
    for sz in range(font_size,5,-1):
        font=ImageFont.truetype(font_path,sz*scale)
        boxes=[font.getbbox(line,stroke_width=stroke*scale) for line in lines]
        widths=[b[2]-b[0] for b in boxes];heights=[b[3]-b[1] for b in boxes]
        gap=max(1,int(sz*.18))*scale
        if max(widths)<=max(1,w-2)*scale and sum(heights)+gap*(len(lines)-1)<=max(1,h-2)*scale:break
    canvas=Image.new('RGBA',(w*scale,h*scale),style.get('background',(0,0,0,0)));draw=ImageDraw.Draw(canvas)
    if 'bandTop' in style:
        band_top=style['bandTop']*scale
        draw.rectangle((0,band_top,w*scale-1,h*scale-1),fill=style['bandColor'])
        if 'bandStripe' in style:
            stripe_top=band_top+2*scale
            stripe_height=h*scale-1-stripe_top
            for start in range(0,w*scale+stripe_height,7*scale):
                draw.line((start,stripe_top,start-stripe_height,h*scale-1),fill=style['bandStripe'],width=3*scale)
        if 'bandEdge' in style:
            draw.rectangle((0,band_top,w*scale-1,band_top+2*scale-1),fill=style['bandEdge'])
    y=(h*scale-sum(heights)-gap*(len(lines)-1))//2
    for line,box,ww,hh in zip(lines,boxes,widths,heights):
        align=style.get('align','center')
        inset=style.get('inset',1)*scale
        x={'left':inset,'center':(w*scale-ww)//2,'right':w*scale-ww-inset}[align]-box[0]
        draw.text((x,y-box[1]),line,font=font,fill=color+(255,),stroke_width=stroke*scale,stroke_fill=(255,255,255,255))
        y+=hh+gap
    return canvas.resize((w,h),Image.Resampling.LANCZOS),sz

def main():
    parser=argparse.ArgumentParser();parser.add_argument('source',type=pathlib.Path);parser.add_argument('output',type=pathlib.Path);parser.add_argument('--font',default='C:/Windows/Fonts/arialbd.ttf');args=parser.parse_args()
    if args.source.resolve()==args.output.resolve():raise ValueError('Use a separate output directory')
    shutil.copytree(args.source,args.output,dirs_exist_ok=True)
    repo=pathlib.Path(__file__).resolve().parents[1]
    rows=json.loads((repo/'translation/goto01-ui-text.json').read_text(encoding='utf8'))
    docs={};images={};stats=[]
    for r in rows:
        file=r['file']
        if file not in docs:docs[file]=json.loads((args.source/file).read_text(encoding='utf-8-sig'))
        icon=docs[file]['source'][r['source']]['icon'][r['icon']]
        image_path=pathlib.Path(file.removesuffix('.json'))/(r['source']+'-texture.png')
        if image_path not in images:images[image_path]=Image.open(args.source/image_path).convert('RGBA')
        atlas=images[image_path];x,y,w,h=[round(icon[k]) for k in ['left','top','width','height']]
        if 'region' in r:
            dx,dy,w,h=r['region'];x+=dx;y+=dy
        old=atlas.crop((x,y,x+w,y+h));new,sz=render(r['text'],(w,h),old,args.font,r)
        # Clear the atlas's one-pixel extrusion, otherwise old letter edges bleed into the sprite.
        if 'region' not in r:ImageDraw.Draw(atlas).rectangle((max(0,x-1),max(0,y-1),min(atlas.width-1,x+w),min(atlas.height-1,y+h)),fill=(0,0,0,0))
        atlas.paste(new,(x,y));stats.append({'file':file,'icon':r['icon'],'fontSize':sz,'width':w,'height':h})
    for file,im in images.items():im.save(args.output/file)
    # This sample is rendered dynamically by the engine, rather than stored in an atlas.
    option=args.output/'option.psb.m.json';doc=json.loads(option.read_text(encoding='utf-8-sig'))
    for row in doc.get('motioninfo',[]):
        if isinstance(row,dict) and row.get('type')=='text' and row.get('name')=='text':row['text'][0][1]='Пример отображения текста'
    option.write_text(json.dumps(doc,ensure_ascii=False,indent=2)+'\n',encoding='utf8')
    (args.output.parent/'interface-render-report.json').write_text(json.dumps(stats,ensure_ascii=False,indent=2),encoding='utf8')
    print(f'Rendered {len(rows)} labels in {len(images)} atlases')
if __name__=='__main__':main()
