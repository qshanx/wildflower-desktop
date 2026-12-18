param([string]$arch)
$arm=$arch -eq 'arm64'
$platform=if($arm){'ARM64'}else{'AMD64'}
$pe=if($arm){0xaa64}else{0x8664}
$size=if($arm){65423597}else{67826723}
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
$oldHash=if($arm){'20cb64e1dca9d7f0a12b7c7c432eb1c4abf065a91540f63d0ad06deb6e25bdee'}else{'e1fbebec38c8a67cd137f26ab5099b7201330618c99778d4b7aac6d6a6d51ae8'}
installVerified "$pwd\WildflowerDesktop-0.1.9-win-$arch-Setup.exe" $oldHash '0.1.9'

$env:WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS='--remote-debugging-port=9367'
$packages="$env:LOCALAPPDATA\WildflowerDesktop\packages"
$expected=if($arm){'5D78DD8137F108007FEA66A39CF4E593AED418226C8E760707A0FEF226B0E26B'}else{'A23F32270305FD41DCA6E6615577E3168414C977559CB3E83CE002039C7F01E0'}
function verifySave($stage){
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
if(Get-ChildItem "$packages\*0.1.14*.nupkg"){throw 'unexpected staged package'}
$config=Get-Content $settings -Raw|ConvertFrom-Json
$config.AutomaticUpdates=$true
$config|ConvertTo-Json|Set-Content $settings -Encoding UTF8
note 'Auto enabled, no staged package. Launching old app.'
Start-Process $app '--diagnostics'
for($i=0;$i -lt 100;$i++){
 sleep 2
 $pkg=Get-ChildItem "$packages\*0.1.14*.nupkg"|Select-Object -First 1
 if($pkg -and $pkg.Length -eq $size -and (Get-FileHash $pkg.FullName).Hash -eq $expected){break}
}
if($i -eq 100){throw 'auto download not found'}
note "Verified automatic download $($pkg.Name) SHA256 $expected"
checkVersion '0.1.9'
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
 $p=Get-Process WildflowerDesktop -ErrorAction SilentlyContinue|Where-Object {$_.ProductVersion -like '0.1.14*' -and $_.MainWindowHandle}|Select-Object -First 1
 if($p -and $p.Id -ne $old.Id){break}
}
if($i -eq 90){throw 'automatic installation or automatic relaunch failed'}
checkVersion '0.1.14'
for($i=0;$i -lt 20;$i++){
 sleep 2
 $cards=@(buttons '应用到桌面').Count
 note "library cards=$cards"
 if($cards -eq 4){break}
}
if($cards -ne 4){throw 'new library missing'}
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
