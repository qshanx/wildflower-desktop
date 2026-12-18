#!/usr/bin/env bash
# Generate on Linux because Windows zstd loses Chinese execution stub names.
set -euo pipefail
[[ "$RID" =~ ^win-(arm64|x64)$ && "$V" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
index="releases.$RID.json"
mkdir baseline
gh release download update-feed -p "$index" -D baseline
old=$(jq -er '.Assets[] | select(.Type=="Full") | .Version' "baseline/$index")
[[ "$old" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$old" != "$V" && "$(printf '%s\n' "$old" "$V" |sort -V|tail -1)" == "$V" ]]
base="WildflowerDesktop-$old-$RID-full.nupkg"
gh release download update-feed -p "$base" -D baseline
sha=$(jq -er --arg file "$base" '.Assets[]|select(.FileName==$file)|.SHA256' "baseline/$index")
echo "$sha  baseline/$base" | sha256sum -c -
full="WildflowerDesktop-$V-$RID-full.nupkg"
delta="WildflowerDesktop-$V-$RID-delta.nupkg"
vpk delta generate -b "baseline/$base" -n "packages/$full" -o "packages/$delta"
cd packages
size=$(stat -c %s "$delta")
(( size > 0 && size < $(stat -c %s "$full") ))
jq -e --arg name "$delta" --argjson size "$size" --arg sha "$(sha256sum "$delta"|cut -d' ' -f1)" --arg sha1 "$(sha1sum "$delta"|cut -d' ' -f1)" '
  .Assets += [(.Assets[0] | .Type="Delta" | .FileName=$name | .Size=$size | .SHA1=($sha1|ascii_upcase) | .SHA256=($sha|ascii_upcase))]' "$index" > new.json
mv new.json "$index"
echo "$RID $old → $V delta $size / full $(stat -c %s "$full")" >> "$GITHUB_STEP_SUMMARY"
