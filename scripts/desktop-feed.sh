#!/usr/bin/env bash
set -euo pipefail
pattern='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'
[[ "$V" =~ $pattern && "$MIN_HOST" =~ $pattern ]]
mkdir dist current
newer() {
  [[ "$1" =~ $pattern && "$1" != "$V" && "$(printf '%s\n' "$1" "$V" | sort -V | tail -1)" == "$V" ]]
}
if [[ "$CHANNEL" == windows ]]; then
  gh release download "v$V-preview.1" -D dist
  gh release download update-feed -p 'releases.win-*.json' -D current
  for arch in x64 arm64; do
    index="releases.win-$arch.json"
    versions=$(jq -er '.Assets[].Version' "current/$index")
    for old in $versions; do newer "$old"; done
    test -s "dist/WildflowerDesktop-win-$arch-Setup.exe"
    jq -e '(.Assets|map(.Type)|sort)==["Delta","Full"]' "dist/$index"
    for type in Full Delta; do
      file="WildflowerDesktop-$V-win-$arch-$(printf '%s' "$type" | tr 'A-Z' 'a-z').nupkg"
      test -s "dist/$file"
      jq -e --arg version "$V" --arg type "$type" --arg file "$file" \
        --arg sha "$(sha256sum "dist/$file" | cut -d' ' -f1)" \
        --arg sha1 "$(sha1sum "dist/$file" | cut -d' ' -f1)" \
        --argjson size "$(stat -c %s "dist/$file")" '
        .Assets[] | select(.Type==$type) |
        .PackageId=="WildflowerDesktop" and .Version==$version and .FileName==$file and
        .Size==$size and (.SHA256|ascii_downcase)==$sha and (.SHA1|ascii_downcase)==$sha1' "dist/$index"
    done
    test "$(stat -c %s "dist/WildflowerDesktop-$V-win-$arch-delta.nupkg")" -lt "$(stat -c %s "dist/WildflowerDesktop-$V-win-$arch-full.nupkg")"
  done
  (cd dist && sha256sum -c SHA256SUMS.txt && sha256sum *.exe *.nupkg *.json | sort > ../checked && sort SHA256SUMS.txt | cmp - ../checked)
elif [[ "$CHANNEL" == pond-garden ]]; then
  gh release download update-feed -p theme.json -D current
  newer "$(jq -er .version current/theme.json)"
  mkdir -p staging/themes staging/scripts
  cp -R themes/pond-garden staging/themes/
  cp scripts/package-theme.py staging/scripts/
  touch -t 202001010000 staging/themes/pond-garden/*
  python3 staging/scripts/package-theme.py --version "$V" --min-host-version "$MIN_HOST" --output dist
  (cd dist && unzip -t *.zip && sha256sum *.zip theme.json > SHA256SUMS.txt)
else
  exit 1
fi
digest=$(sha256sum dist/SHA256SUMS.txt | cut -d' ' -f1)
echo "Verified $CHANNEL $V · SHA256 $digest" >> "$GITHUB_STEP_SUMMARY"
[[ -z "$ACCEPTANCE" || "$digest" == "$ACCEPTANCE" ]]
