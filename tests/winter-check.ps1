$ErrorActionPreference='Stop'
if($env:RUNNER_ENVIRONMENT -ne 'github-hosted'){throw "Disposable desktops only"}
$dir="$env:LOCALAPPDATA\WildflowerDesktopData"
if(Test-Path $dir){throw "Expected a clean profile"}
. "$PSScriptRoot\x64-ui.ps1"
New-Item -ItemType Directory $dir | Out-Null
Set-Content "$dir\settings.json" '{"AutomaticUpdates":false,"DesktopApplied":false}' -Encoding UTF8
(New-Object -ComObject Shell.Application).MinimizeAll()
for($n=0;$n -lt 5;$n++){
   [void][W]::SetCursorPos(414,405)
   Start-Sleep 1
   if([W]::Info() -match 'SysListView32'){break}
   Write-Host "cover process=$([W]::Identify())"
}
$proc=Start-Process "$pwd\stage\WildflowerDesktop.exe" '--diagnostics' -PassThru
$report="$dir\checks.txt"
$received=0
$since=0
$seen=@()
$active=''
$loaded=$false
$previous=-1
for($i=0;$i -lt 110;$i++) {
 Start-Sleep 1
 if ($proc.HasExited) {throw 'unexpected exit'}
 if(!(Test-Path $report)){continue}
 $lines=@(Get-Content $report -Encoding UTF8)
 while($received -lt $lines.Length) {
   $msg=$lines[$received++]
   Write-Host $msg
   if ($msg -match '^FAIL') {throw "library failed"}
   if ($msg -eq 'INSTALLED tianchi-winter'){
     $folder="$dir\Wallpapers\tianchi-winter"
     if((Get-FileHash "$folder\tianchi.mp4").Hash -ne (Get-FileHash themes/tianchi-winter/winter.mp4).Hash){throw "media"}
     if((Get-FileHash "$folder\tianchi.jpg").Hash -ne (Get-FileHash library/tianchi-winter-cover.jpg).Hash){throw "cover"}
     Write-Host "Verified winter download and matching cover"
   }
   if ($msg -match '^ACTIVE (.+)'){
     $active=$Matches[1];
     if($active -match '^tianchi'){
       $since=$i
       (New-Object -ComObject Shell.Application).MinimizeAll()
       [void][W]::SetCursorPos(386,329)
       [void][W]::ShowWindow((Get-Process WildflowerDesktop).MainWindowHandle,6)
     }
     $previous=-1;$loaded=$false
     $settings=Get-Content "$dir\settings.json" -Raw | ConvertFrom-Json
     if(!$settings.DesktopApplied -or (($active -eq 'tianchi-winter') -ne ($settings.Plugin -eq 'tianchi-winter'))){throw "active ID"}
   }
   if ($msg -eq 'PASS'){
     if(($seen -join ',') -ne 'tianchi,tianchi-winter,tianchi'){throw "missing desktop playback: $seen"}
     if(Test-Path "$dir\Wallpapers\tianchi-winter"){throw "winter still present"}
     Write-Host 'PASS genuine desktop frames, selected season and removal'
     exit 0
   }
 }
 if($active -notmatch '^tianchi' -or $loaded -or !(Test-Path "$dir\diagnostics.json")){continue}
 $d=Get-Content "$dir\diagnostics.json" -Raw | ConvertFrom-Json
 Write-Host "SAMPLE $active desktop=$($d.desktop) paused=$($d.paused) frames=$($d.page.frameCount) time=$($d.page.clock) motionReduced=$($d.page.reduced) hidden=$($d.page.hidden) red=$($d.page.red)"
 if($d.paused -and $i-$since -lt 7){
   Write-Host "cover process=$([W]::Identify())"
 }
 if($i-$since -ge 6){ [void][W]::ShowWindow((Get-Process WildflowerDesktop).MainWindowHandle,9) }
 if(!$d.desktop -or !$d.ready -or !$d.page.clock -or $d.paused -or $d.page.paused){continue}
 if(($active -eq 'tianchi-winter') -ne ($d.page.red -gt 100)){continue}
 if($previous -ge 0 -and $d.page.clock -gt $previous+.2) {
   Write-Host "Playing $active red=$($d.page.red) t=$previous -> $($d.page.clock)"
   $seen+=$active
   $loaded=$true
   [void][W]::ShowWindow((Get-Process WildflowerDesktop).MainWindowHandle,9)
 }
 $previous=$d.page.clock
}
throw 'timeout'
