param([string]$mode)
$ErrorActionPreference='Stop'
function note($t){Write-Host $t}
$app="$env:LOCALAPPDATA\WildflowerDesktop\current\WildflowerDesktop.exe"
$dir="$env:LOCALAPPDATA\WildflowerDesktopData"
if($env:PROCESSOR_ARCHITECTURE -ne 'AMD64' -or (Test-Path $app) -or (Test-Path $dir)){throw 'expected clean x64 machine'}
note "AMD64 session=$((Get-Process -Id $PID).SessionId) explorer=$(@(Get-Process explorer -EA SilentlyContinue).Count)"
function installVerified($path,$hash,$version){
 if((Get-FileHash $path).Hash -ne $hash){throw 'installer mismatch'}
 $p=Start-Process $path '-s' -PassThru -Wait
 if($p.ExitCode -ne 0){throw "installer exit $($p.ExitCode)"}
 $v=(Get-Item $app).VersionInfo.ProductVersion
 $bytes=[IO.File]::ReadAllBytes($app)
 $machine=[BitConverter]::ToUInt16($bytes,[BitConverter]::ToInt32($bytes,60)+4)
 if($machine -ne 0x8664 -or !$v.StartsWith($version)){throw 'wrong PE or version'}
 note "Installed AMD64 $v"
}

. "$PSScriptRoot\x64-ui.ps1"
if($mode -eq 'upgrade'){
 installVerified "$pwd\WildflowerDesktop-0.1.9-win-x64-Setup.exe" 'e1fbebec38c8a67cd137f26ab5099b7201330618c99778d4b7aac6d6a6d51ae8' '0.1.9'
 garden; expectGarden 0; plant 0; stopHost
}
installVerified "$pwd\WildflowerDesktop-win-x64-Setup.exe" '8bfb6b223b40fd50c58d0a32adc469056bf5d1354d8343ec9ffa9511daedc0a7' '0.1.14'
foreach($name in 'tianchi.mp4','tianchi.jpg','tianchi.html'){
 if((Get-FileHash "themes\tianchi\$name").Hash -ne (Get-FileHash "$(Split-Path $app)\themes\tianchi\$name").Hash){throw "asset mismatch $name"}
}
note "Verified $mode x64 installation and all Tianchi assets"
garden
$n=0
if($mode -eq 'upgrade'){$n=1}
expectGarden $n
click '预览' 3
sleep 6
if(!([W]::list((Get-Process WildflowerDesktop).Id) -match 'True 窗外 · 主题预览')){throw 'preview missing'}
expectGarden $n
click '应用到桌面' 3
sleep 8
if(!(Get-Content "$dir\settings.json" -Raw|ConvertFrom-Json).TianchiTheme){throw 'not applied'}
state
$p=Get-Process WildflowerDesktop
[void][W]::ShowWindow($p.MainWindowHandle,6)
$a=(Get-Content "$dir\diagnostics.json" -Raw|ConvertFrom-Json).page.frameCount
sleep 23
state
if((Get-Content "$dir\diagnostics.json" -Raw|ConvertFrom-Json).page.frameCount -le $a){throw 'not playing'}
[void][W]::ShowWindow($p.MainWindowHandle,9)
click '应用到桌面' 0
sleep 6
expectGarden $n
plant $n
stopHost
garden
expectGarden ($n+1)
stopHost

