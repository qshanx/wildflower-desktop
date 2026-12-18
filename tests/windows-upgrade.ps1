param([string]$arch)
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted'){throw 'Disposable CI desktops only'}
$previous=$env:PREVIOUS
$next=$env:V
$arm=$arch -eq 'arm64'
$platform=if($arm){'ARM64'}else{'AMD64'}
$pe=if($arm){0xaa64}else{0x8664}

$ErrorActionPreference='Stop'
function note($t){Write-Host $t}
$app="$env:LOCALAPPDATA\WildflowerDesktop\current\WildflowerDesktop.exe"
$dir="$env:LOCALAPPDATA\WildflowerDesktopData"
if($env:PROCESSOR_ARCHITECTURE -ne $platform -or (Test-Path $app) -or (Test-Path $dir)){throw 'expected clean matching machine'}
note "$platform session=$((Get-Process -Id $PID).SessionId) explorer=$(@(Get-Process explorer -EA SilentlyContinue).Count)"
function installVerified($path,$hash,$version){
 if((Get-FileHash $path).Hash -ne $hash){throw 'installer mismatch'}
 $p=Start-Process $path '-s' -PassThru -Wait
 if($p.ExitCode -ne 0){throw "installer exit $($p.ExitCode)"}
 $v=(Get-Item $app).VersionInfo.ProductVersion
 $bytes=[IO.File]::ReadAllBytes($app)
 $machine=[BitConverter]::ToUInt16($bytes,[BitConverter]::ToInt32($bytes,60)+4)
 if($machine -ne $pe -or !$v.StartsWith($version)){throw 'wrong PE or version'}
 note "Installed $platform $v"
}

. "$PSScriptRoot\x64-ui.ps1"
installVerified "$pwd\WildflowerDesktop-$previous-win-$arch-Setup.exe" $env:INSTALLER_SHA $previous

$packages="$env:LOCALAPPDATA\WildflowerDesktop\packages"
$assets=(Get-Content "feed/releases.win-$arch.json" -Raw|ConvertFrom-Json).Assets
$full=$assets|Where-Object Type -eq Full
$delta=$assets|Where-Object Type -eq Delta
$expected=$full.SHA256
$size=$full.Size
foreach($a in $assets){
 if((Get-FileHash "feed/$($a.FileName)").Hash -ne $a.SHA256){throw 'mismatch'}
}
# Serve only the patch. A full download must fail this test.
Move-Item "feed/$($full.FileName)" .
$server=Start-Process python -WindowStyle Hidden -ArgumentList '-m http.server 18791 --bind 127.0.0.1 --directory feed' -RedirectStandardError requests.log -PassThru
function verifySave($stage){
 sleep 6
 node tests/check-saved-garden.mjs $stage
 if($LASTEXITCODE){throw "save mismatch $stage"}
}
function checkVersion($v){
 $p=Get-Process WildflowerDesktop
 if(!$p.ProductVersion.StartsWith($v) -or !$p.MainWindowHandle){throw "expected $v"}
 note "Running $($p.ProductVersion)"
}
# Seed a genuine old garden before allowing automatic downloads.
New-Item -Type Directory -Force $dir|Out-Null
$settings="$dir\settings.json"
Set-Content $settings '{"AutomaticUpdates":false,"DesktopApplied":false}' -Encoding UTF8
garden
expectGarden 0
plant 0
verifySave baseline
stopHost
if(Get-ChildItem "$packages\*$next*.nupkg"){throw 'unexpected staged package'}
$config=Get-Content $settings -Raw|ConvertFrom-Json
$config.AutomaticUpdates=$true
$config|ConvertTo-Json|Set-Content $settings -Encoding UTF8
Copy-Item staging/WildflowerDesktop.dll (Split-Path $app) -Force
note 'Auto enabled, no staged package. Launching old app.'
Start-Process $app '--diagnostics'
for($i=0;$i -lt 100;$i++){
 sleep 2
 $pkg=Get-ChildItem "$packages\*$next*-full.nupkg"|Select-Object -First 1
 if($pkg -and $pkg.Length -gt 0){break}
}
if(!(Select-String -Path requests.log -Pattern 'delta.nupkg.*200')){throw 'missing delta download'}
if($i -eq 100){throw 'auto download not found'}
note "Patch bytes $($delta.Size) vs full $size"
Add-Type -AssemblyName System.IO.Compression.FileSystem
function contents($path){
 $zip=[IO.Compression.ZipFile]::OpenRead($path)
 try{
  foreach($entry in $zip.Entries){
   if($entry.Name -and $entry.FullName -like 'lib/*'){
    $stream=$entry.Open()
    try { "$($entry.FullName) $((Get-FileHash -InputStream $stream).Hash)" } finally {$stream.Dispose()}
   }
  }
 } finally {$zip.Dispose()}
}
$original=@(contents "$pwd/$($full.FileName)")
$restored=@(contents $pkg.FullName)
if(!$original.Count -or (Compare-Object $original $restored)){throw 'Reconstructed application differs from full release'}
note "Verified $($original.Count) reconstructed files"
checkVersion $previous
sleep 3
click '应用到桌面' 0
sleep 9
expectGarden 1
verifySave downloaded
plant 1
verifySave pending
stopHost
$old=Start-Process $app -PassThru
for($i=0;$i -lt 90;$i++){
 sleep 2
 $p=Get-Process WildflowerDesktop -ErrorAction SilentlyContinue|Where-Object {$_.ProductVersion -like "$next+*" -and $_.MainWindowHandle}|Select-Object -First 1
 if($p -and $p.Id -ne $old.Id){break}
}
if($i -eq 90){throw 'automatic installation or automatic relaunch failed'}
checkVersion $next
for($i=0;$i -lt 20;$i++){
 sleep 2
 $cards=@(buttons '应用到桌面').Count
 note "library cards=$cards"
 if($cards -ge 3 -and (buttons '自动更新')){break}
}
if($cards -lt 3){throw 'new library missing'}
if(!(buttons '壁纸商店') -or !(buttons '自动更新')){throw 'missing new sidebar'}
note 'Automatic install and relaunch confirmed'
click '应用到桌面' 0
sleep 9
verifySave upgraded
stopHost
garden
expectGarden 2
verifySave reopened
plant 2
verifySave added
stopHost
garden
expectGarden 3
verifySave final
stopHost
