#!/bin/bash
set -euo pipefail

out="${1:?Usage: bash scripts/publish-mac-update.sh RELEASE_DIR [--publish]}"
mode="${2:---check}"
[[ "$mode" == --check || "$mode" == --publish ]]
repo=qshanx/wildflower-desktop
tag=update-feed
root="$(cd "$(dirname "$0")/.." && pwd)"
export WILDFLOWER_SPARKLE_DIR="${WILDFLOWER_SPARKLE_DIR:-$root/artifacts/sparkle-2.11.0}"
account="${WILDFLOWER_SPARKLE_ACCOUNT:-wildflower-desktop}"
feed="$out/mac-appcast.xml"
zip=("$out"/WildflowerDesktop-mac-*.zip)
[[ "${#zip[@]}" == 1 && -f "${zip[0]}" && -s "$feed" ]]
archive="${zip[0]}"
name="${archive##*/}"
dmg="${archive%.zip}.dmg"
test -f "$dmg"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/app" "$stage/remote"
ditto -x -k "$archive" "$stage/app"
app="$stage/app/窗外.app"
plist="$app/Contents/Info.plist"
read_plist(){ /usr/libexec/PlistBuddy -c "Print :$1" "$plist"; }
build="$(read_plist CFBundleVersion)"
prefix="https://github.com/$repo/releases/download/$tag/"
[[ "$(read_plist CFBundleIdentifier)" == local.wildflower.pond ]]
[[ "$(read_plist SUFeedURL)" == "${prefix}mac-appcast.xml" ]]
[[ "$(read_plist SUPublicEDKey)" == "$("$WILDFLOWER_SPARKLE_DIR/bin/generate_keys" --account "$account" -p)" ]]
signature="$(python3 - "$feed" "${prefix}$name" "$build" "$(stat -f %z "$archive")" <<'PY'
import sys
from xml.etree import ElementTree as ET
feed, url, build, size = sys.argv[1:]
ns = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
items = ET.parse(feed).findall("./channel/item")
assert len(items) == 1, "Expected exactly one update"
item = items[0]
asset = item.find("enclosure")
assert item.findtext(ns+"version") == build, "Appcast build differs from app"
assert asset.attrib["url"] == url and asset.attrib["length"] == size, "Appcast archive differs from local file"
print(asset.attrib[ns+"edSignature"])
PY
)"
"$WILDFLOWER_SPARKLE_DIR/bin/sign_update" --account "$account" --verify "$archive" "$signature"
codesign --verify --deep --strict "$app"
xcrun stapler validate "$app"
spctl --assess --type execute "$app"
codesign --verify "$dmg"
xcrun stapler validate "$dmg"

if [[ "$mode" == --check ]]; then
  printf 'Verified Mac build %s. Nothing uploaded.\n' "$build"
  exit 0
fi

# Read the same Release used by clients; do not create or rewrite Windows assets.
gh release view "$tag" -R "$repo" --json isDraft,assets > "$stage/release.json"
python3 - "$stage/release.json" <<'PY'
import json, sys
assert not json.load(open(sys.argv[1]))["isDraft"], "Update feed release must already be public"
PY
if gh release download "$tag" -R "$repo" -p mac-appcast.xml -D "$stage/remote"; then
  python3 - "$stage/remote/mac-appcast.xml" "$build" <<'PY'
import sys
from xml.etree import ElementTree as ET
ns = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
versions = [int(i.findtext(ns+"version")) for i in ET.parse(sys.argv[1]).findall("./channel/item")]
assert versions and int(sys.argv[2]) > max(versions), "New Mac build must be above the published build"
PY
else
  python3 - "$stage/release.json" <<'PY'
import json, sys
assert not any(a["name"] == "mac-appcast.xml" for a in json.load(open(sys.argv[1]))["assets"]), "Could not verify the current appcast"
PY
fi
gh release upload "$tag" -R "$repo" "$archive" "$dmg"
gh release upload "$tag" -R "$repo" "$feed" --clobber
gh release download "$tag" -R "$repo" -p mac-appcast.xml -D "$stage/remote" --clobber
cmp "$feed" "$stage/remote/mac-appcast.xml"
printf 'Published Mac build %s: https://github.com/%s/releases/tag/%s\n' "$build" "$repo" "$tag"
