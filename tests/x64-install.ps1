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

if($mode -eq 'upgrade'){
 installVerified "$pwd\WildflowerDesktop-0.1.9-win-x64-Setup.exe" 'e1fbebec38c8a67cd137f26ab5099b7201330618c99778d4b7aac6d6a6d51ae8' '0.1.9'
 New-Item "$dir\WebView2" -Force -ItemType Directory|Out-Null
 Set-Content "$dir\WebView2\preserve-test.txt" 'keep'
}
installVerified "$pwd\WildflowerDesktop-win-x64-Setup.exe" '8bfb6b223b40fd50c58d0a32adc469056bf5d1354d8343ec9ffa9511daedc0a7' '0.1.14'
if($mode -eq 'upgrade' -and (Get-Content "$dir\WebView2\preserve-test.txt") -ne 'keep'){throw 'data lost'}
foreach($name in 'tianchi.mp4','tianchi.jpg','tianchi.html'){
 if((Get-FileHash "themes\tianchi\$name").Hash -ne (Get-FileHash "$(Split-Path $app)\themes\tianchi\$name").Hash){throw "asset mismatch $name"}
}
note "Verified $mode x64 installation and all Tianchi assets"
$p=Start-Process $app '--diagnostics' -PassThru
Start-Sleep 10
$p.Refresh()
if($p.HasExited){throw "host exited $($p.ExitCode)"}
note "Host alive, library window=$($p.MainWindowHandle -ne 0), title matches=$($p.MainWindowTitle -like '*0.1.14*')"
if(!$p.MainWindowHandle){throw 'no library window'}
