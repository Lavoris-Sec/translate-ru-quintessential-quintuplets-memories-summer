"""Build text-only overlays. Requires locally extracted originals and Pillow.

No source pixels are written to assets: original artwork stays on the player's PC.
"""
import argparse, hashlib, importlib.util, json, math, pathlib
from PIL import Image, ImageDraw, ImageFont

ROOT = pathlib.Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('labels', ROOT/'scripts/Build-InterfaceTextures.py')
labels = importlib.util.module_from_spec(spec)
spec.loader.exec_module(labels)
FONT = 'C:/Windows/Fonts/arial.ttf'
BOLD = 'C:/Windows/Fonts/arialbd.ttf'

def read(p):
    return json.loads(p.read_text(encoding='utf-8-sig'))

def pixel_digest(im):
    normalized=Image.new('RGBA',im.size)
    normalized.paste(im,mask=im.getchannel('A').point(lambda a:255 if a else 0))
    return hashlib.sha256(normalized.tobytes()).hexdigest()

def startup_credit(screen):
    """Place the same byline inside both 1920x1080 warning frames."""
    if screen.size != (1920,1080):
        raise ValueError('Unexpected warning frame dimensions')
    draw=ImageDraw.Draw(screen)
    label='Русский перевод - Lavoris-Sec'
    font=ImageFont.truetype(FONT,40)
    pos=(960,925)
    bounds=draw.textbbox(pos,label,font=font,anchor='mm')
    if bounds[0]<100 or bounds[2]>1820 or bounds[1]<860 or bounds[3]>980:
        raise ValueError('Startup credit outside safe area')
    if screen.crop(bounds).convert('RGB').getbbox():
        raise ValueError('Startup credit overlaps warning')
    draw.text(pos,label,font=font,anchor='mm',fill='#a8a8a8')

def wrapped(draw, text, font, width):
    lines = []
    for paragraph in text.split('\n'):
        line = ''
        for word in paragraph.split():
            trial = (line+' '+word).strip()
            if line and draw.textlength(trial, font=font)>width:
                lines.append(line); line = word
            else:
                line = trial
        lines.append(line)
    return lines

def page(title, paragraphs, size=(1920,1080), number=None):
    w,h=size
    im=Image.new('RGBA',size,'#f8fbff');d=ImageDraw.Draw(im)
    d.rounded_rectangle((40,40,w-40,h-40),radius=36,fill='white',outline='#c6def2',width=4)
    d.rounded_rectangle((70,70,w-70,190),radius=24,fill='#d95591')
    d.text((110,95),title,font=ImageFont.truetype(BOLD,54),fill='white')
    for i,c in enumerate(['#ffd77b','#d29dd5','#92c6f0','#b6d675','#f0a3b2']):
        d.ellipse((w-270+i*34,118,w-246+i*34,142),fill=c)
    for sz in range(35,21,-1):
        font=ImageFont.truetype(FONT,sz)
        blocks=[wrapped(d,p,font,w-240) for p in paragraphs]
        total=sum(len(b)*(sz+12)+26 for b in blocks)
        if total<h-340:break
    if total>=h-320:raise ValueError('Page overflows: '+title)
    y=235
    for block in blocks:
        for line in block:
            d.text((120,y),line,font=font,fill='#343448');y+=sz+12
        y+=26
    footer='Назад: Backspace     Страницы: Q / E'
    if number is not None:footer+=f'                         {number:02}'
    d.text((110,h-100),footer,font=ImageFont.truetype(FONT,26),fill='#687a90')
    return im

def main():
    ap=argparse.ArgumentParser();ap.add_argument('motion',type=pathlib.Path);ap.add_argument('images',type=pathlib.Path);ap.add_argument('--preview',type=pathlib.Path,default=ROOT/'build/graphics-preview');args=ap.parse_args()
    assets=ROOT/'assets/graphics';assets.mkdir(parents=True,exist_ok=True)
    args.preview.mkdir(parents=True,exist_ok=True)
    textures={};canvases={};fonts=[]
    def emit(archive,resource,rect,overlay):
        key=(archive,resource);base=args.motion if archive=='motion' else args.images
        if key not in textures:
            raw=Image.open(base/resource).convert('RGBA');canvases[key]=raw
            textures[key]={'archive':archive,'resource':resource,'size':list(raw.size),'sourcePixelSha256':pixel_digest(raw),'operations':[]}
        digest=hashlib.sha256(overlay.tobytes()+str(overlay.size).encode()).hexdigest()[:24]
        asset='assets/graphics/'+digest+'.png'
        overlay.save(ROOT/asset)
        textures[key]['operations'].append({'rect':rect,'asset':asset})
        canvases[key].paste(overlay,(rect[0],rect[1]))
    docs={}
    for r in read(ROOT/'translation/goto01-ui-text.json'):
        file=r['file']
        if file not in docs:docs[file]=read(args.motion/file)
        icon=docs[file]['source'][r['source']]['icon'][r['icon']]
        resource=file.removesuffix('.json')+'/'+r['source']+'-texture.png'
        original=Image.open(args.motion/resource).convert('RGBA')
        x,y,w,h=[round(icon[k]) for k in ['left','top','width','height']]
        if 'region' in r:
            dx,dy,w,h=r['region'];x+=dx;y+=dy
        new,sz=labels.render(r['text'],(w,h),original.crop((x,y,x+w,y+h)),BOLD,r)
        if file=='logo.psb.m.json' and r['icon']=='warning_en':
            startup_credit(new)
        fonts.append({'file':file,'icon':r['icon'],'fontSize':sz})
        if 'region' not in r:
            xx=max(0,x-1);yy=max(0,y-1);ww=min(original.width,x+w+1)-xx;hh=min(original.height,y+h+1)-yy
            padded=Image.new('RGBA',(ww,hh));padded.paste(new,(x-xx,y-yy));x,y,w,h=xx,yy,ww,hh;new=padded
        emit('motion',resource,[x,y,w,h],new)
    pages=read(ROOT/'translation/goto01-pages.json')
    for group in ['manual','tutorial']:
        for i,r in enumerate(pages[group],1):
            resource=r['file']+'.psb.m/'+r['file']+'.png'
            im=page(r['title'],r['paragraphs'],number=i-1 if group=='manual' else None)
            emit('image',resource,[0,0,*im.size],im)
    for r in pages['profiles']:
        resource=r['file']+'.psb.m/'+r['file']+'.png'
        # A separate name panel avoids touching the portrait on the right.
        im=Image.new('RGBA',(940,700),'white');d=ImageDraw.Draw(im)
        d.ellipse((170,75,820,650),fill=r['color'])
        first,last=r['name'].split(' ')
        for y,t in [(230,first),(390,last)]:
            font=ImageFont.truetype(BOLD,100)
            d.text(((960-d.textlength(t,font=font))/2,y),t,font=font,fill='white',stroke_width=2)
        emit('image',resource,[0,0,940,700],im)
        # Cover the original facts only, leaving the character silhouette intact.
        # These facts occupy the same left-hand rows in all seven profiles.
        for rect in r['eraseFacts']:
            emit('image',resource,rect,Image.new('RGBA',tuple(rect[2:]),'white'))
        for i,text in enumerate(r['details']):
            y=700+i*68
            im=Image.new('RGBA',(800,60),'white');d=ImageDraw.Draw(im)
            sz=38
            while d.textlength(text,font=ImageFont.truetype(FONT,sz))>775:sz-=1
            d.text((15,9),text,font=ImageFont.truetype(FONT,sz),fill=r['color'])
            emit('image',resource,[40,y,800,60],im)
    for r in pages['routes']:
        resource=r['file']+'.psb.m/'+r['file']+'.png'
        original=Image.open(args.images/resource).convert('RGBA')
        im=Image.new('RGBA',(690,104));d=ImageDraw.Draw(im);font=ImageFont.truetype(BOLD,48)
        # Reconstruct the flat vertical bands, without copying artwork or letters.
        for x in range(690):d.line((x,0,x,103),fill=original.getpixel((x+210,800)))
        d.text(((690-d.textlength(r['text'],font=font))/2,21),r['text'],font=font,fill='#453b44',stroke_width=2,stroke_fill='white')
        emit('image',resource,[210,802,690,104],im)
    # Chapter and character-scene thumbnails have titles baked into the image.
    scene_titles=[r['text'] for r in read(ROOT/'translation/goto01-ui-text.json') if r['file']=='scenetitle.psb.m.json']
    # Use an explicit mapping shared with the gallery rather than OCR guesses.
    chapter=['Воспоминания, пятерняшки и ты','Остров любви и разочарований','Где скрывается ответ','Моё решение','Одна из пяти','Тайный разговор о будущем','Легенда южного острова']
    character=['Что за привычка?','Неудачная мысль','Но это не так','Ответ ещё не найден','Предпочтения Нино','Если не удаётся объяснить','Вот такие они люди','В тот миг рядом со мной','Самое интересное','Никаких хлопот','Повседневная жизнь Мику','Западный и японский стиль','Хочу посмотреть!','Почему ты здесь?!','Что обронила Ёцуба','Может, подумаешь об этом?','Дружеская ссора','Тайные тревоги','Так вот ты какой...','Непростая задача']
    titles={f'ca{i:02}_01_mini_en':t for i,t in enumerate(chapter,1)}
    titles.update({f'cl{i//4+1:02}_{i%4+1:02}_mini_en':t for i,t in enumerate(character)})
    for name,text in titles.items():
        resource=name+'.psb.m/'+name+'.png';size=Image.open(args.images/resource).size
        im=Image.new('RGBA',size,'#e6f4fb');d=ImageDraw.Draw(im)
        d.rounded_rectangle((4,4,size[0]-5,size[1]-5),radius=14,outline='#b7d5e7',width=3)
        for sz in range(24,11,-1):
            font=ImageFont.truetype(BOLD,sz);lines=wrapped(d,text,font,size[0]-24)
            if len(lines)*(sz+7)<size[1]-20:break
        y=(size[1]-len(lines)*(sz+7))//2
        for line in lines:d.text(((size[0]-d.textlength(line,font=font))/2,y),line,font=font,fill='#3e5770');y+=sz+7
        emit('image',resource,[0,0,*size],im)
    warning='Распространение игры в интернете без разрешения правообладателя и её скачивание из заведомо незаконных источников запрещены законом.\n\nБлагодарим за понимание и сотрудничество.'
    im=Image.new('RGBA',(1920,1080),'black');d=ImageDraw.Draw(im)
    d.text((760,340),'ВНИМАНИЕ',font=ImageFont.truetype(BOLD,54),fill='#f34e59')
    font=ImageFont.truetype(FONT,36);y=450
    for line in wrapped(d,warning,font,1300):
        d.text(((1920-d.textlength(line,font=font))/2,y),line,font=font,fill='white');y+=52
    startup_credit(im)
    emit('image','warning_en.psb.m/warning_en.png',[0,0,*im.size],im)
    for key,r in textures.items():
        im=canvases[key];r['resultPixelSha256']=pixel_digest(im)
        dest=args.preview/key[0]/key[1];dest.parent.mkdir(parents=True,exist_ok=True);im.save(dest)
    manifest={'version':1,'textures':list(textures.values()),'dynamicText':{'file':'option.psb.m.json','value':'Пример отображения текста'}}
    (ROOT/'translation/graphics-manifest.json').write_text(json.dumps(manifest,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
    (args.preview/'font-sizes.json').write_text(json.dumps(fonts,ensure_ascii=False,indent=2),encoding='utf-8')
    print('Generated',sum(len(r['operations']) for r in textures.values()),'overlays for',len(textures),'textures')

if __name__=='__main__':main()
