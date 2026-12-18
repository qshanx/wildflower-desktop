"""Choose one patch number from the live feeds, never from a workflow counter."""
import json
import os
import re
import subprocess
from pathlib import Path
from xml.etree import ElementTree as ET

def version(value):
    if not re.fullmatch(r'\d+\.\d+\.\d+', value):
        raise ValueError('Invalid desktop version')
    return tuple(map(int, value.split('.')))

def plan(root):
    win = []
    for arch in ('arm64', 'x64'):
        assets = json.loads((root / f'releases.win-{arch}.json').read_bytes())['Assets']
        full, = [a for a in assets if a['Type'] == 'Full']
        win.append(full['Version'])
    if win[0] != win[1]:
        raise ValueError('Windows channels disagree. Repair before publishing.')
    ns = '{http://www.andymatuschak.org/xml-namespaces/sparkle}'
    item = ET.parse(root / 'mac-appcast.xml').find('./channel/item')
    mac = item.findtext(ns + 'shortVersionString')
    build = int(item.findtext(ns + 'version'))
    major, minor, patch = max(version(mac), version(win[0]))
    return dict(version=f'{major}.{minor}.{patch+1}', build=build+1,
                previous=win[0], mac=mac, oldbuild=build)

def fetch(root):
    root.mkdir()
    for tag, pattern in [('update-feed','releases.win-*.json'),('mac-preview-feed','mac-appcast.xml')]:
        subprocess.run(['gh','release','download',tag,'-p',pattern,'-D',root],check=True)

if __name__ == '__main__':
    root = Path('baseline')
    fetch(root)
    result = plan(root)
    with open(os.environ['GITHUB_OUTPUT'],'a') as out:
        for k,v in result.items():
            print(f'{k}={v}',file=out)
    print(result)
