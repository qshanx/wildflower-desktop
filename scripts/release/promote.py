"""Publish the tested artifact set; switch the live feeds last."""
import base64
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import time
from xml.etree import ElementTree as ET

from plan import fetch, plan

REPO = 'qshanx/wildflower-desktop'
KEY = 'xSJG+GMJLKeQ0pE46pbBH7Pz0Zzxd+DZk700+x8DaaU='
NS = 'http://www.andymatuschak.org/xml-namespaces/sparkle'
MAC = 'mac-preview-feed'
WIN = 'update-feed'

def require(ok, message):
    if not ok:
        raise ValueError(message)

def gh(*args):
    return subprocess.check_output(['gh',*args], text=True,timeout=420).strip()

def api(path):
    return json.loads(gh('api','repos/'+REPO+'/'+path))

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def checksums(folder):
    files=sorted(f for f in folder.iterdir() if f.name!='SHA256SUMS.txt')
    (folder/'SHA256SUMS.txt').write_text(''.join(f'{sha(f)}  {f.name}\n' for f in files))

def mac_feed(folder,p):
    tag='mac-free-{version}-{build}'.format(**p)
    name='WildflowerDesktop-'+tag
    ET.register_namespace('sparkle',NS)
    n='{'+NS+'}'
    rss=ET.Element('rss',version='2.0')
    channel=ET.SubElement(rss,'channel')
    ET.SubElement(channel,'title').text='窗外'
    item=ET.SubElement(channel,'item')
    ET.SubElement(item,'title').text=p['version']
    for field,value in [('version',p['build']),('shortVersionString',p['version']),('minimumSystemVersion','14.0')]:
        ET.SubElement(item,n+field).text=str(value)
    require((folder/(name+'.dmg')).stat().st_size>0,'Missing disk image')
    for kind,suffix in [('FULL','.zip'),('PATCH',f"-from-{p['oldbuild']}.delta")]:
        path=folder/(name+suffix)
        sig=os.environ[kind]
        require(len(base64.b64decode(sig,validate=True))==64,'Invalid signature')
        subprocess.run(['node','-e',"""
          const [file,key,sig]=process.argv.slice(1), crypto=require('node:crypto');
          const der=Buffer.concat([Buffer.from('302a300506032b6570032100','hex'),Buffer.from(key,'base64')]);
          if(!crypto.verify(null,require('node:fs').readFileSync(file),
             {key:der,format:'der',type:'spki'},Buffer.from(sig,'base64'))) process.exit(1);
        """,path,KEY,sig],check=True)
        parent=item if kind=='FULL' else ET.SubElement(item,n+'deltas')
        asset=ET.SubElement(parent,'enclosure',url=f'https://github.com/{REPO}/releases/download/{tag}/{path.name}',
                            length=str(path.stat().st_size),type='application/octet-stream')
        asset.set(n+'edSignature',sig)
        if kind=='PATCH':
            require(0<path.stat().st_size<(folder/(name+'.zip')).stat().st_size,'Bad patch size')
            asset.set(n+'deltaFrom',str(p['oldbuild']))
    ET.ElementTree(rss).write(folder/'mac-appcast.xml',encoding='utf-8',xml_declaration=True)
    checksums(folder)
    return tag

def windows(folder,v):
    folder.mkdir()
    for arch in ('x64','arm64'):
        rid='win-'+arch
        source=Path('downloads')/f'windows-{v}-{arch}'
        index=source/f'releases.{rid}.json'
        assets=json.loads(index.read_bytes())['Assets']
        require(sorted(a['Type'] for a in assets)==['Delta','Full'],'Missing delta')
        for a in assets:
            path=source/f"WildflowerDesktop-{v}-{rid}-{a['Type'].lower()}.nupkg"
            require(a['FileName']==path.name and a['Version']==v and a['PackageId']=='WildflowerDesktop'
                    and path.stat().st_size==a['Size'] and sha(path)==a['SHA256'].lower()
                    and hashlib.sha1(path.read_bytes()).hexdigest()==a['SHA1'].lower(),'Bad package')
            shutil.copy(path,folder)
        shutil.copy(index,folder)
        shutil.copy(source/f'WildflowerDesktop-{rid}-Setup.exe',folder)
    checksums(folder)

def verify(tag,files):
    release=api('releases/tags/'+tag)
    actual={a['name']:a['digest'] for a in release['assets']}
    for path in files:
        require(actual.get(path.name)=='sha256:'+sha(path),'Asset mismatch: '+path.name)

def immutable(tag,folder,commit,title):
    files=list(folder.iterdir())
    tags=gh('api','repos/'+REPO+'/releases','--paginate','--jq','.[].tag_name').splitlines()
    if tag not in tags:
        gh('release','create',tag,'--target',commit,'--prerelease','--latest=false',
           '--title',title,'--notes','构建 '+commit+'。Mac 为临时签名预览版，未经过 Apple 公证。',*files)
    else:
        # A previous upload may have stopped before the release was published.
        info=json.loads(gh('release','view',tag,'--json','isDraft,targetCommitish'))
        require(info['targetCommitish']==commit,'Release tag collision')
        if info['isDraft']:
            gh('release','upload',tag,'--clobber',*files)
            gh('release','edit',tag,'--draft=false','--prerelease','--latest=false')
    require(api('git/ref/tags/'+tag)['object']['sha']==commit,'Wrong tag target')
    verify(tag,files)

def switch(tag,files):
    gh('release','upload',tag,'--clobber',*files)
    verify(tag,files)

def main():
    rid=os.environ['RUN_ID']
    require(rid.isdecimal() and os.environ['GITHUB_REPOSITORY']==REPO,'Wrong repository or run')
    run=api('actions/runs/'+rid)
    require(run['path']=='.github/workflows/paired.yml' and run['conclusion']=='success'
            and run['head_branch']=='main' and run['head_repository']['full_name']==REPO
            and run['event'] in ('push','workflow_dispatch'),'Unverified source')
    commit=run['head_sha']
    base=Path('downloads/baseline')
    p=plan(base)
    v=p['version']
    mac=Path('downloads/mac-candidate')
    mt=mac_feed(mac,p)
    win=Path('dist')
    windows(win,v)
    live=Path('live')
    fetch(live)
    def unchanged(folder):
        for path in base.iterdir():
            require(sha(folder/path.name)==sha(path),'Live feed changed since build')
        latest=api('actions/workflows/paired.yml/runs?branch=main&per_page=1')['workflow_runs'][0]
        require(str(latest['id'])==rid,'Superseded build')
    unchanged(live)
    immutable(mt,mac,commit,'窗外 Mac '+v+' 预览版')
    immutable('v'+v+'-preview.1',win,commit,'窗外 Windows '+v)
    files=list(win.glob('*.nupkg'))
    for exe in win.glob('*.exe'):
        copy=win/exe.name.replace('Desktop-win','Desktop-'+v+'-win')
        shutil.copy(exe,copy)
        files.append(copy)
    switch(WIN,files)
    # Keep the old stable installers as well as all indexes for rollback.
    gh('release','download',WIN,'-p','WildflowerDesktop-win-*-Setup.exe','-D',live)
    stable='WildflowerDesktop-mac.dmg'
    gh('release','download',MAC,'-p',stable,'-D',live)
    shutil.copy(mac/('WildflowerDesktop-'+mt+'.dmg'),mac/stable)
    check=Path('check')
    fetch(check)
    unchanged(check)
    originals=list(live.glob('releases.*.json'))+list(live.glob('*.exe'))
    require(len(originals)==4,'Incomplete rollback snapshot')
    try:
        switch(WIN,[win/f.name for f in originals])
        switch(MAC,[mac/stable,mac/'mac-appcast.xml'])
        fetch(Path('published'))
        for f in base.iterdir():
            require(sha(Path('published')/f.name)==sha((mac if f.suffix=='.xml' else win)/f.name),'Readback mismatch')
    except Exception:
        for tag,paths in [(WIN,originals),(MAC,[live/stable,live/'mac-appcast.xml'])]:
            for attempt in range(3):
                try:
                    switch(tag,paths)
                    break
                except Exception:
                    print('Rollback needs attention:',tag,attempt+1)
                    time.sleep(3)
        raise
    print('Published',v,commit)
    gh('release','edit',WIN,'--title','窗外 Windows '+v,'--notes',
       'Windows '+v+' · Intel / AMD 下载 x64-Setup.exe，Windows ARM 下载 arm64-Setup.exe。')

if __name__=='__main__':
    main()
