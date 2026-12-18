$ErrorActionPreference='Stop'
$rid="win-$env:ARCH"
$file="WildflowerDesktop-$env:PREVIOUS-$rid-Setup.exe"
$release=gh api "repos/$env:GITHUB_REPOSITORY/releases/tags/update-feed" | ConvertFrom-Json
$asset=$release.assets | Where-Object name -eq $file
if ($asset.digest -notmatch '^sha256:([a-f0-9]{64})$'){throw 'Missing baseline digest'}
$env:INSTALLER_SHA=$Matches[1]
gh release download update-feed -p $file
if ($LASTEXITCODE){throw 'Baseline download failed'}
$src='previous/src/windows/ProgramUpdates.cs'
$url='https://github.com/qshanx/wildflower-desktop/releases/download/update-feed/'
$text=Get-Content $src -Raw
if (!$text.Contains($url)){throw 'Baseline feed changed'}
$text.Replace($url,'http://127.0.0.1:18791/') | Set-Content $src
dotnet publish previous/src/windows/WildflowerDesktop.csproj -c Release -r $rid --self-contained true "-p:Version=$env:PREVIOUS" -o staging
if ($LASTEXITCODE){throw 'Baseline build failed'}
"INSTALLER_SHA=$env:INSTALLER_SHA" >> $env:GITHUB_ENV
