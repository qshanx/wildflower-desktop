#!/bin/bash
# Install a pinned user agent, not a self-hosted runner.
set -euo pipefail
cd "$(dirname "$0")"
label=local.wildflower.release-signer
root="$HOME/Library/Application Support/WildflowerRelease"
plist="$HOME/Library/LaunchAgents/$label.plist"
domain="gui/$(id -u)"
umask 077
mkdir -p "$root/bin" "$HOME/Library/LaunchAgents"
archive="${1:?Pass the path to Sparkle-2.11.0.tar.xz}"
echo "34940e60a4f8a0b1c3bcbb8a6ecc15a0708b55d0b667e9a3bfc732df354bb89e  $archive" | shasum -a 256 -c -
tar -xf "$archive" -C "$root" ./bin/generate_keys ./bin/sign_update
test "$("$root/bin/generate_keys" --account wildflower-desktop -p)" = 'xSJG+GMJLKeQ0pE46pbBH7Pz0Zzxd+DZk700+x8DaaU='
install -m 600 plan.py sign-queue.py "$root/"
/usr/bin/python3 - "$root" "$label" "$plist" "$(command -v gh)" <<'PY'
import plistlib,sys,os,urllib.parse
root,label,plist,gh=sys.argv[1:]
env={'PATH':os.path.dirname(gh)+':/usr/bin:/bin:/usr/sbin:/sbin','GH_PROMPT_DISABLED':'1'}
# launchd does not inherit the interactive shell's loopback proxy.
proxy=urllib.parse.urlsplit(os.environ.get('HTTPS_PROXY',''))
if proxy.hostname in ('127.0.0.1','localhost') and proxy.port and proxy.scheme=='http' and not proxy.username and not proxy.password:
    env['HTTPS_PROXY']=f'http://{proxy.hostname}:{proxy.port}'
with open(plist,'wb') as f:
    plistlib.dump(dict(Label=label,StartInterval=180,RunAtLoad=True,
        WorkingDirectory=root,ProgramArguments=['/usr/bin/python3','-B',root+'/sign-queue.py'],
        EnvironmentVariables=env,
        StandardOutPath=root+'/release.log',StandardErrorPath=root+'/error.log'),f)
PY
plutil -lint "$plist"
if launchctl print "$domain/$label" >/dev/null 2>&1; then
  launchctl bootout "$domain/$label"
fi
launchctl bootstrap "$domain" "$plist"
