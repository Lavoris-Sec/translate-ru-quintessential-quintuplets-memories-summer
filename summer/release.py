"""Build the Summer data channel from committed translation files only."""
import argparse, base64, hashlib, io, json, os, re, subprocess, zipfile
from pathlib import Path
here=Path(__file__).resolve().parent
os.chdir(here.parent)
out=Path('build/summer')
out.mkdir(parents=True,exist_ok=True)
candidate=here/'candidate.json'
sha=lambda b:hashlib.sha256(b).hexdigest()
def check(ok,error):
    if not ok: raise ValueError(error)
def read(p):
    return json.loads(p.read_bytes())
def script(name,*args):
    subprocess.run(['pwsh','-NoProfile','-File',here/name,*args],check=True)
def verify(p):
    script('Verify.ps1',p.resolve())
    data=json.loads(base64.b64decode(read(p)['payload']))
    check(data['game']==2507610 and data['build']==13840879 and data['format']==1,'Wrong game or format')
    check(re.fullmatch(r'\d+\.\d+\.\d+',data['version']),'Version')
    return data
def package():
    raw=subprocess.check_output(['git','archive','--format=zip','HEAD','translation/scenes','translation/system','translation/graphics-manifest.json','translation/goto01-apply-manifest.json','translation/ending-credit.json','assets/graphics','assets/ending-credit.png'])
    with zipfile.ZipFile(io.BytesIO(raw)) as src:
        manifest=json.loads(src.read('translation/goto01-apply-manifest.json'))
        names={'translation/'+n for n in manifest['catalogs']+manifest['interfaceCatalogs']}
        check(len(json.loads(src.read('translation/system/text.json')))==118,'Check diagnostic inputs')
        names.update(('translation/graphics-manifest.json','translation/goto01-apply-manifest.json','translation/ending-credit.json','assets/ending-credit.png'))
        for texture in json.loads(src.read('translation/graphics-manifest.json'))['textures']:
            for op in texture['operations']:names.add(op['asset'])
        buf=io.BytesIO()
        with zipfile.ZipFile(buf,'w') as z:
            for n in sorted(names):
                check(re.fullmatch(r'translation/(?:(?:scenes|system)/[a-z0-9_]+|graphics-manifest|goto01-apply-manifest|ending-credit)\.json|assets/(?:graphics/[a-f0-9]{24}|ending-credit)\.png',n),n)
                body=src.read(n)
                if n.endswith('.json'):
                    body=(json.dumps(json.loads(body),ensure_ascii=False,separators=(',',':'))+'\n').encode()
                else:check(body.startswith(b'\x89PNG\r\n\x1a\n'),n)
                entry=zipfile.ZipInfo(n)
                entry.create_system=0
                z.writestr(entry,body)
    check(len(buf.getvalue())<64*1024**2,'Package too large')
    return buf.getvalue()
def deploy(folder,mode,version):
    folder.mkdir(exist_ok=True,parents=True)
    if mode=='stable':p=folder/'beta.json'
    elif mode=='rollback':
        check(re.fullmatch(r'\d+\.\d+\.\d+',version),'Bad version')
        p=folder/(version+'.json')
    else:p=candidate
    doc=verify(p)
    name=folder/(doc['sha256']+'.zip')
    if mode=='beta':
        data=package()
        check(sha(data)==doc['sha256'],'Signed catalogs differ from HEAD')
        history=folder/(doc['version']+'.json')
        check(not history.exists() or verify(history)==doc,'Version already used')
        history.write_bytes(p.read_bytes())
        name.write_bytes(data)
    else:check(version==doc['version'],'Version changed')
    check(sha(name.read_bytes())==doc['sha256'],'Damaged catalogs')
    (folder/('beta.json' if mode=='beta' else 'stable.json')).write_bytes(p.read_bytes())
    print(mode,doc['version'],name)
def build(cache):
    doc=verify(candidate)
    data=package()
    check(sha(data)==doc['sha256'],'Stale candidate')
    payload=out/'summer.zip'
    compiler=Path(os.environ['WINDIR'])/'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
    ui=out/'InstallerWindow.dll'
    subprocess.run([compiler,'/nologo','/target:library','/codepage:65001','/r:System.Drawing.dll',
                    '/r:System.Windows.Forms.dll','/out:'+str(ui),here/'InstallerWindow.cs'],check=True)
    with zipfile.ZipFile(payload,'w',zipfile.ZIP_DEFLATED) as z:
        z.write(ui,ui.name)
        z.writestr('data.zip',data)
        for n in ('Menu.ps1','Verify.ps1','candidate.json','public.xml','NotoSans-OFL.txt','dependencies.json'):
            z.write(here/n,n)
        z.write('game-version.json')
        for n in ('Install-Russian','Apply-AllTranslations','Apply-Graphics','Apply-TranslationCatalog','Add-EndingCredit','Restore-Original'):
            z.write('scripts/'+n+'.ps1')
        for n in ('Metrics','GameCheck','Diagnostic','Run-Test','PrepareFonts','Installer.Common','Archive.Tools'):
            z.write(here/(n+'.ps1'),'scripts/'+n+'.ps1')
        for k,d in read(here/'dependencies.json').items():
            if k=='requirements':continue
            f=cache/(('NotoSans-Regular-'+d['version']+'.ttf') if k=='font' else k+'-'+d['version']+'.zip')
            check(sha(f.read_bytes())==d['sha256'],str(f))
            z.write(f,'NotoSans-Regular.ttf' if k=='font' else k+'.zip',compress_type=zipfile.ZIP_STORED)
    dest=Path('dist/summer-'+doc['version'])
    dest.mkdir(exist_ok=True,parents=True)
    exe=dest/'QQ-Memories-Summer-RU-Setup.exe'
    subprocess.run([compiler,'/nologo','/target:winexe','/win32icon:'+str(here/'fish.ico'),'/platform:x64','/codepage:65001','/r:System.Windows.Forms.dll','/r:System.IO.Compression.dll','/r:System.IO.Compression.FileSystem.dll','/resource:'+str(payload)+',summer','/out:'+str(exe),here/'Setup.cs'],check=True)
    Path(str(exe)+'.sha256').write_text(sha(exe.read_bytes())+'  '+exe.name+'\n','ascii')
    print(exe)
if __name__=='__main__':
    a=argparse.ArgumentParser(description=__doc__)
    a.add_argument('action',choices=['sign','build','beta','stable','rollback'])
    a.add_argument('--version',default='')
    a.add_argument('--notes',default='')
    a.add_argument('--cache',type=Path,default=Path('D:/QQ-RusPatch/downloads'))
    a.add_argument('--folder',type=Path,default=out/'distribution')
    args=a.parse_args()
    if args.action=='sign':
        check(re.fullmatch(r'(?:0|[1-9]\d{0,3})(?:\.(?:0|[1-9]\d{0,3})){2}',args.version) and args.notes.strip() and len(args.notes)<=1500,'Version or notes')
        doc=dict(game=2507610,build=13840879,format=1,version=args.version,notes=args.notes,sha256=sha(package()))
        if candidate.exists():
            last=verify(candidate)
            check(last['sha256']!=doc['sha256'],'No changes in committed catalogs')
            check(tuple(map(int,args.version.split('.')))>tuple(map(int,last['version'].split('.'))),'Increase version')
        raw=out/'manifest.json'
        raw.write_text(json.dumps(doc,ensure_ascii=False),'utf8')
        signed=out/'signed.json'
        script('Sign-Update.ps1',raw.resolve(),signed.resolve(),*([] if candidate.exists() else ['-Initialize']))
        check(verify(signed)==doc,'Invalid signature')
        candidate.write_bytes(signed.read_bytes())
        print(doc)
    elif args.action=='build':build(args.cache)
    else:deploy(args.folder,args.action,args.version)
