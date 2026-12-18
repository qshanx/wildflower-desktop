function state{$d=Get-Content "$dir\diagnostics.json" -Raw|ConvertFrom-Json; note "ready=$($d.ready) paused=$($d.paused) frames=$($d.page.frameCount) flowers=$($d.page.flowerCount) size=$($d.page.width)x$($d.page.height)"}
function buttons($name){
 Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
 $r=[Windows.Automation.AutomationElement]::RootElement
 $p=Get-Process WildflowerDesktop|select -First 1
 $c=New-Object Windows.Automation.PropertyCondition([Windows.Automation.AutomationElement]::ProcessIdProperty,[int]$p.Id)
 $w=$r.FindAll([Windows.Automation.TreeScope]::Children,$c)
 foreach($a in $w){
 $k=New-Object Windows.Automation.PropertyCondition([Windows.Automation.AutomationElement]::NameProperty,$name)
 $a.FindAll([Windows.Automation.TreeScope]::Descendants,$k)
 }
}
function click($name,$i){
 for($retry=0;$retry -lt 24;$retry++){
  $b=@(buttons $name)
  if($b.Count -gt $i){break}
  sleep 1
 }
 if($b.Count -le $i){throw "Button unavailable after waiting: $name"}
 note "$name count=$($b.Count)";$b[$i].GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()}

Add-Type -TypeDefinition @"
using System;using System.Runtime.InteropServices;using System.Text;using System.Collections.Generic;
public class W{
 [DllImport("user32.dll")]public static extern bool IsIconic(IntPtr h); [StructLayout(LayoutKind.Sequential)] public struct Pt{public int X,Y;}
 [DllImport("user32.dll")] public static extern bool GetCursorPos(out Pt p);
 [DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(Pt p);
 [DllImport("user32.dll")] public static extern int GetClassName(IntPtr h,StringBuilder b,int n);
 [DllImport("user32.dll")] public static extern void keybd_event(byte vk,byte scan,uint flags,UIntPtr extra);
 public static void Desktop(){keybd_event(91,0,0,UIntPtr.Zero);keybd_event(68,0,0,UIntPtr.Zero);keybd_event(68,0,2,UIntPtr.Zero);keybd_event(91,0,2,UIntPtr.Zero);}
 [DllImport("user32.dll")]static extern IntPtr GetAncestor(IntPtr h,uint flags);
 public static string Identify(){
 Pt pt; GetCursorPos(out pt);
 var window=WindowFromPoint(pt);
 int id;GetWindowThreadProcessId(window,out id);
 string name=System.Diagnostics.Process.GetProcessById(id).ProcessName;
 if(name=="SystemPropertiesPerformance"||Info().EndsWith("ConsoleWindowClass")||(name=="explorer" && Info().Contains("OOBE"))||name=="WWAHost"||name=="ShellExperienceHost"||name=="StartMenuExperienceHost"||name=="SearchHost"||name=="Widgets"||name=="MicrosoftWindows.Client.WebExperience"||name=="CloudExperienceHostBroker"||name=="Windows.Internal.ShellCommon.ShareExperienceHost"||name=="WindowsWelcomeExperienceHost"){
 ShowWindow(GetAncestor(window,2),6);}
 return name;
 }
 public static string Info(){Pt p;if(!GetCursorPos(out p))return "cursor unavailable";var b=new StringBuilder(100);GetClassName(WindowFromPoint(p),b,100);return p.X+","+p.Y+" "+b;}
 public delegate bool CB(IntPtr h,IntPtr l);
 [DllImport("user32.dll")]static extern bool EnumWindows(CB c,IntPtr l);
 [DllImport("user32.dll")]static extern bool EnumChildWindows(IntPtr h,CB c,IntPtr l);
 [DllImport("user32.dll")]static extern uint GetWindowThreadProcessId(IntPtr h,out int id);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")]public static extern bool ShowWindow(IntPtr h,int cmd);
 [DllImport("user32.dll")]public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")]public static extern bool SetCursorPos(int x,int y);
 [DllImport("user32.dll")]public static extern void mouse_event(int f,int x,int y,int d,int e);
 public static string[] list(int pid){var a=new List<string>();EnumWindows((h,l)=>{int id;GetWindowThreadProcessId(h,out id);if(id==pid){var s=new StringBuilder(120);GetWindowText(h,s,120);a.Add(h+" "+IsWindowVisible(h)+" "+s);}return true;},IntPtr.Zero);return a.ToArray();}
}
"@
function wins{foreach($p in (Get-Process WildflowerDesktop)){note $p.ProductVersion;note ([W]::list($p.Id) -join '|')}}
function tap($x,$y,$f=2){
 for($i=0;$i -lt 12;$i++){
  [void][W]::SetCursorPos($x,$y)
  sleep -Milliseconds 350
  note "target=$([W]::Info())"
  if([W]::Info() -match 'SysListView32'){break}
  note "cover process=$([W]::Identify())"
  sleep 2
 }
 if($i -eq 12){throw 'point remains covered'}
 [W]::mouse_event($f,0,0,0,0);sleep -Milliseconds 80;[W]::mouse_event(($f*2),0,0,0,0);sleep 1}

function expectGarden($n){
$d=Get-Content "$dir\diagnostics.json" -Raw|ConvertFrom-Json
if(!$d.ready -or !$d.desktop -or $d.page.flowerCount -ne $n -or ((Get-Date)-(Get-Item "$dir\diagnostics.json").LastWriteTime).TotalSeconds -gt 7){throw "garden mismatch expected $n"}
note "garden OK $n"
}

function garden {
 Start-Process $app '--diagnostics'
 sleep 6
 $started=Get-Date
 click '应用到桌面' 0
 for($i=0;$i -lt 24;$i++){
  sleep 1
  if((Test-Path "$dir\diagnostics.json") -and (Get-Item "$dir\diagnostics.json").LastWriteTime -gt $started){break}
 }
 if($i -eq 24){throw 'no current desktop sample'}
 if(!(Test-Path "$dir\diagnostics.json")){
  $w=[Windows.Automation.AutomationElement]::FromHandle((Get-Process WildflowerDesktop).MainWindowHandle)
  $labels=$w.FindAll([Windows.Automation.TreeScope]::Descendants,[Windows.Automation.Condition]::TrueCondition)
  foreach($a in $labels){if($a.Current.Name -match '当前 Windows|不支持|找不到|失败|无法|WebView2|未能|没有完成|^0x|保留原'){note ($a.Current.Name -replace '[A-Za-z]:\\.*','[path]')}}
  note "webviews=$(@(Get-Process msedgewebview2 -EA SilentlyContinue).Count)"
 }
 if(!(Test-Path "$dir\diagnostics.json")){note "No desktop diagnostics";throw 'no desktop'}
 state
}
function stopHost {
[void][W]::ShowWindow((Get-Process WildflowerDesktop).MainWindowHandle,9)
sleep 2
click '恢复系统壁纸' 0
sleep 2
$p=Get-Process WildflowerDesktop
note $p.CloseMainWindow()
sleep 3
if(Get-Process WildflowerDesktop -ErrorAction SilentlyContinue){throw 'still running'}

}
function plant($n) {
 $p=Get-Process WildflowerDesktop
 [void][W]::ShowWindow($p.MainWindowHandle,6)
 (New-Object -ComObject Shell.Application).MinimizeAll()
 sleep 5
 $d=Get-Content "$dir\diagnostics.json" -Raw|ConvertFrom-Json
 $x=$d.page.width;$y=$d.page.height
 $r=$x-[math]::Min(65.0,0.04*$x)
 $w=[math]::Max(140.0,[math]::Min(176.0,0.12*$x))
 $top=$y-[math]::Max(68.0,0.08*$y)-$w*.59
 [void][W]::SetCursorPos(942,646)
 sleep 1
 for($attempt=0;$attempt -lt 10;$attempt++){
  $target=[W]::Info()
  note "desktop target=$target"
  if($target -match 'SysListView32'){break}
  note "cover process=$([W]::Identify())"
  Add-Type -AssemblyName System.Windows.Forms
  [Windows.Forms.SendKeys]::SendWait('{ESC}')
  sleep 1
  (New-Object -ComObject Shell.Application).MinimizeAll()
  sleep 2
 }
 if([W]::Info() -notmatch 'SysListView32'){throw 'desktop obscured'}
 sleep 2
 tap 942 646
 if($n -eq 1){tap 919 503}else{tap 852 503}
 sleep 1
 $msg=(Get-Content "$dir\diagnostics.json" -Raw|ConvertFrom-Json).page
 note "selected=$($msg.plantingMode)"
 if($n -eq 0){tap 545 648}elseif($n -eq 1){tap 710 632}else{
  [void][W]::SetCursorPos(291,569)
  Start-Sleep -Milliseconds 400
  if([W]::Info() -notmatch 'SysListView32'){note "overlay=$([W]::Identify())";sleep 2}
  if([W]::Info() -match 'SysListView32'){tap 291 569}else{tap 638 678}
 }
 sleep 1
 state
 expectGarden ($n+1)
 [void][W]::ShowWindow($p.MainWindowHandle,9)
 sleep 1
}

# The disposable Server image may have no wallpaper and disabled shell animations.
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class DisplayTest {
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] public static extern bool SystemParametersInfo(uint a,uint b,string p,uint f);
 [DllImport("user32.dll")] public static extern bool SystemParametersInfo(uint a,uint b,IntPtr p,uint f);
}
"@
[void][DisplayTest]::SystemParametersInfo(0x1043,0,[IntPtr]1,3)
[void][DisplayTest]::SystemParametersInfo(0x14,0,(Resolve-Path 'themes/tianchi/tianchi.jpg').Path,3)
Start-Sleep 2
