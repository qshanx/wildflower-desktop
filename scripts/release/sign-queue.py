"""User LaunchAgent. Only sign data from successful main builds, never execute downloads."""
import base64
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile
import zipfile
from plan import plan

REPO = 'qshanx/wildflower-desktop'
HERE = Path(__file__).resolve().parent
KEY = 'xSJG+GMJLKeQ0pE46pbBH7Pz0Zzxd+DZk700+x8DaaU='

def run(*args):
    return subprocess.check_output(args, text=True, timeout=180).strip()

def api(endpoint, *args):
    return json.loads(run('gh', 'api', 'repos/'+REPO+'/'+endpoint, *args) or '{}')

def latest():
    runs=api('actions/workflows/paired.yml/runs?branch=main&per_page=1')['workflow_runs']
    return runs[0] if runs else None

def download(assets, name, dest):
    asset, = [x for x in assets if x['name']==name and not x['expired']]
    archive=dest.parent/(name+'.zip')
    with archive.open('wb') as f:
        subprocess.run(['gh','api',f"repos/{REPO}/actions/artifacts/{asset['id']}/zip"],
                       stdout=f,check=True,timeout=240)
    if 'sha256:'+hashlib.sha256(archive.read_bytes()).hexdigest()!=asset['digest']:
        raise ValueError('Artifact digest mismatch')
    dest.mkdir()
    with zipfile.ZipFile(archive) as z:
        for entry in z.infolist():
            if entry.filename!=Path(entry.filename).name or entry.file_size>200_000_000:
                raise ValueError('Unexpected artifact member')
            with (dest/entry.filename).open('xb') as out:
                out.write(z.read(entry))

def sign(binary, file):
    args=[binary,'--account','wildflower-desktop']
    sig=run(*args,'-p',file)
    if len(base64.b64decode(sig,validate=True))!=64:
        raise ValueError('Invalid signature')
    run(*args,'--verify',file,sig)
    return sig

def main():
    item=latest()
    if not item:
        return
    sha=item['head_sha']
    if (item['conclusion']!='success' or item['event'] not in ('push','workflow_dispatch')
        or item['head_repository']['full_name']!=REPO or item['head_branch']!='main'):
        return
    rid=str(item['id'])
    done=HERE/'last-success'
    if done.exists() and done.read_text()==rid:
        return
    # Do not sign older builds if main has moved except for documentation changes.
    if api('commits/main')['sha']!=sha:
        compare=api('compare/'+sha+'...main')
        if compare['status']!='ahead' or len(compare['files'])>=300 or any(
            not f['filename'].startswith('docs/') and not f['filename'].endswith('.md')
            for f in compare['files']):
            return
    previous=api('actions/workflows/promote.yml/runs?branch=main&per_page=20')['workflow_runs']
    attempts=[r for r in previous if r['display_title']=='Promote '+rid]
    if attempts:
        if attempts[0]['conclusion']=='success':
            done.write_text(rid)
            print('Published',rid,sha,flush=True)
            return
        if attempts[0]['status']!='completed' or len(attempts)>=3:
            return
    jobs=api(f'actions/runs/{rid}/jobs?per_page=100')['jobs']
    passed={job['name'] for job in jobs if job['conclusion']=='success'}
    if not {'plan','mac','desktop (windows-2022, x64)','desktop (windows-11-arm, arm64)',
            'windows / delta (x64)','windows / delta (arm64)','windows / tests'} <= passed:
        raise ValueError('Incomplete desktop acceptance')
    assets=api(f'actions/runs/{rid}/artifacts')['artifacts']
    with tempfile.TemporaryDirectory() as temp:
        root=Path(temp)
        download(assets,'baseline',root/'baseline')
        p=plan(root/'baseline')
        download(assets,'mac-candidate',root/'mac')
        prefix="WildflowerDesktop-mac-free-{version}-{build}".format(**p)
        if run(HERE/'bin/generate_keys','--account','wildflower-desktop','-p')!=KEY:
            raise ValueError('Unexpected signing identity')
        options=['-X','POST','-f','ref=main','-f','inputs[run]='+rid]
        for label,suffix in [('full','.zip'),('patch',f"-from-{p['oldbuild']}.delta")]:
            sig=sign(HERE/'bin/sign_update',root/'mac'/(prefix+suffix))
            options+=['-f',f'inputs[{label}]='+sig]
        if latest()['id']==item['id']:
            api('actions/workflows/promote.yml/dispatches',*options)
            print('Signed and dispatched',rid,sha,flush=True)

if __name__=='__main__':
    main()
