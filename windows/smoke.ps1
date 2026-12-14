$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type @'
using System;
using System.Runtime.InteropServices;
public class Desktop {
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
    [DllImport("user32.dll")] public static extern void mouse_event(int flags,int dx,int dy,int data,IntPtr info);
    [DllImport("user32.dll")] static extern IntPtr GetDlgItem(IntPtr h,int id);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern IntPtr SendMessage(IntPtr hwnd,uint msg,IntPtr wp,System.Text.StringBuilder lp);
    public static string Output(IntPtr h) {
        var sb = new System.Text.StringBuilder(512);
        SendMessage(GetDlgItem(h,11),13,512,sb);
        return sb.ToString();
    }
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern bool EnumDisplaySettings(string name,int mode,IntPtr settings);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int ChangeDisplaySettings(IntPtr settings,int flags);
    public static int SetSize() {
        IntPtr dm = Marshal.AllocHGlobal(220);
        try {
            Marshal.WriteInt16(dm,68,220);
            Marshal.WriteInt16(dm,70,0);
            for (int i=0;EnumDisplaySettings(null,i,dm);++i) {
                if(Marshal.ReadInt32(dm,172)>=1440 && Marshal.ReadInt32(dm,176)>=960 && Marshal.ReadInt32(dm,168)==32)
                    return ChangeDisplaySettings(dm,4);
            }
            return -1;
        } finally { Marshal.FreeHGlobal(dm); }
    }

    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr hwnd,int x,int y,int w,int h,bool redraw);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hwnd,uint msg,IntPtr wp,IntPtr lp);
    [DllImport("user32.dll")] public static extern int GetSystemMetrics(int index);
}
'@
[Desktop]::SetProcessDPIAware()
[Desktop]::SetSize()
Start-Sleep -Milliseconds 600
$width = [Math]::Min(1440, [Desktop]::GetSystemMetrics(0))
$height = [Math]::Min(944, [Desktop]::GetSystemMetrics(1)-48)
Write-Host "Desktop capture $width by $height"
New-Item -ItemType Directory -Force dist/screenshots | Out-Null
Expand-Archive dist/MARS-Windows-x64.zip 'dist/Smoke test' -Force
$app = Start-Process 'dist/Smoke test/MARS/MARS.exe' -PassThru
function CommandId([int]$id) {
    if (![Desktop]::PostMessage($hwnd,273,$id,0)) { throw "PostMessage failed" }
    Start-Sleep -Milliseconds 350
}
function WaitTitle($pattern) {
    for ($i=0; $i -lt 60; $i++) {
        $app.Refresh()
        if ($app.MainWindowTitle -match $pattern) { return }
        Start-Sleep -Milliseconds 200
    }
    throw "Expected $pattern, got $($app.MainWindowTitle)"
}
function Snapshot($name) {
    Start-Sleep -Milliseconds 900
    $app.Refresh()
    if ($app.HasExited) { throw "Unexpected exit $($app.ExitCode)" }
    Write-Host "$name $($app.MainWindowTitle)"
    $img = [Drawing.Bitmap]::new(($width-16),($height-9))
    $gfx = [Drawing.Graphics]::FromImage($img)
    $gfx.CopyFromScreen(8,1,0,0,$img.Size)
    $gfx.Dispose()
    $img.Save("$PWD/dist/screenshots/$name.png",[Drawing.Imaging.ImageFormat]::Png)
    $img.Dispose()
}
try {
    Start-Sleep -Seconds 4
    $app.Refresh()
    $hwnd = $app.MainWindowHandle
    if (!$hwnd) { throw "No MARS window ($($app.ExitCode))" }
    [Desktop]::MoveWindow($hwnd,0,0,$width,$height,$true)
    [Desktop]::SetForegroundWindow($hwnd)
    Snapshot Welcome
    WaitTitle Ready
    CommandId 40
    CommandId 101
    Snapshot Editor
    # The first control in the centered, 504px transport is Assemble.
    [Desktop]::SetCursorPos([int]($width / 2) - 194, 87)
    Start-Sleep -Milliseconds 250
    [Desktop]::mouse_event(2,0,0,0,0)
    [Desktop]::mouse_event(4,0,0,0,0)
    Start-Sleep -Milliseconds 500
    [Desktop]::SetCursorPos(2,2)
    Snapshot Assembly
    WaitTitle Assembled
    CommandId 72
    [Windows.Forms.SendKeys]::SendWait('{F7}')
    WaitTitle Stepped
    Snapshot Step
    CommandId 124
    Snapshot DataLabels
    CommandId 123
    CommandId 33
    WaitTitle Backstepped
    CommandId 10008
    CommandId 31
    Snapshot Breakpoint
    WaitTitle Breakpoint
    CommandId 38
    CommandId 31
    Snapshot Output
    WaitTitle Finished
    if ([Desktop]::Output($hwnd) -notmatch '34\s+55\s+89') { throw "Unexpected sequence: $([Desktop]::Output($hwnd))" }
    CommandId 6008
    [Windows.Forms.SendKeys]::SendWait('123{ENTER}')
    CommandId 5000
    [Windows.Forms.SendKeys]::SendWait('0x41424344{ENTER}')
    CommandId 291
    Snapshot Inspector
    CommandId 121
    Snapshot FloatingPointRegisters
    CommandId 122
    Snapshot ExceptionRegisters
    CommandId 120
    CommandId 292
    Snapshot Ascii
    CommandId 290
    CommandId 51
    Snapshot Statistics
    CommandId 52
    Snapshot Reference
    CommandId 45
    Snapshot Appearance
    CommandId 86
    Snapshot Studio
    CommandId 143
    CommandId 40
    Snapshot Tokyo
    CommandId 102
    CommandId 31
    Snapshot Input
    WaitTitle 'Waiting for input'
    [Windows.Forms.SendKeys]::SendWait('21{ENTER}')
    WaitTitle Finished
    Snapshot Result
    if ([Desktop]::Output($hwnd) -notmatch 'Twice that is 42') { throw "Unexpected output: $([Desktop]::Output($hwnd))" }
    CommandId 31
    WaitTitle 'Waiting for input'
    CommandId 35
    WaitTitle 'Stopped'
    CommandId 140
    CommandId 103
    CommandId 800
    CommandId 31
    WaitTitle Finished
    Snapshot Bitmap
    CommandId 801
    Snapshot Heatmap
    CommandId 802
    Snapshot Lab
    CommandId 803
    Snapshot Float
    CommandId 40
    CommandId 262
    [Windows.Forms.SendKeys]::SendWait('^{END}')
    Start-Sleep -Milliseconds 500
    CommandId 260
    CommandId 143
    CommandId 306
    CommandId 42
    [Desktop]::MoveWindow($hwnd,0,0,960,650,$true)
    $width = 960
    $height = 650
    Snapshot Compact
    $app.CloseMainWindow()
    if (!$app.WaitForExit(5000)) { throw 'Could not exit' }
    $exe = (Resolve-Path 'dist/Smoke test/MARS/MARS.exe').Path
    $file = (Resolve-Path 'dist/Smoke test/MARS/examples/Fibonacci.asm').Path
    $folder = Split-Path $file
    $app = Start-Process $exe -ArgumentList ('"'+$folder+'" "'+$file+'"') -PassThru
    WaitTitle 'Fibonacci.asm.*Ready'
    $hwnd = $app.MainWindowHandle
    [Desktop]::SetForegroundWindow($hwnd)
    [Desktop]::MoveWindow($hwnd,0,0,$width,$height,$true)
    CommandId 99
    [Windows.Forms.SendKeys]::SendWait('hell')
    Start-Sleep -Milliseconds 400
    Snapshot Filtered
    [Windows.Forms.SendKeys]::SendWait('{ENTER}')
    WaitTitle 'Hello.asm.*Ready'
    CommandId 118
    CommandId 98
    CommandId 99
    [Windows.Forms.SendKeys]::SendWait('fib')
    Start-Sleep -Milliseconds 400
    [Windows.Forms.SendKeys]::SendWait('{ENTER}')
    WaitTitle 'Fibonacci.asm.*Ready'
    CommandId 118
    $app.CloseMainWindow()
    if (!$app.WaitForExit(5000)) { throw 'Could not save session' }
    $app = Start-Process $exe -PassThru
    WaitTitle 'Fibonacci.asm.*Ready'
    $cfg = Get-Content "$env:LOCALAPPDATA/MARS-Windows/settings.json" -Raw | ConvertFrom-Json
    if ($cfg.speed -ne 6 -or $cfg.inspector -or $cfg.theme -ne 3 -or $cfg.active -ne $file) { throw 'Session restoration failed' }
    $hwnd = $app.MainWindowHandle
    [Desktop]::MoveWindow($hwnd,0,0,$width,$height,$true)
    if (!$cfg.sidebar -or $cfg.folder -ne $folder -or $cfg.files.Count -ne 2) { throw 'Expected one tab per folder file opened' }
    Snapshot Restored
    $width = [Math]::Min(1440, [Desktop]::GetSystemMetrics(0))
    $height = [Math]::Min(944, [Desktop]::GetSystemMetrics(1)-48)
    [Desktop]::MoveWindow($hwnd,0,0,$width,$height,$true)
    CommandId 42
    CommandId 140
    Snapshot Explorer
    CommandId 17
    WaitTitle 'Hello.asm.*Ready'
    Snapshot AfterClose
} finally {
    if (!$app.HasExited) {
        $app.CloseMainWindow()
        if (!$app.WaitForExit(3500)) { $app.Kill(); throw "Close failed" }
    }
}
