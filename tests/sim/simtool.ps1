# Drives the EdgeTX Companion simulator (simulator.exe) on Windows without
# touching any other window: input is posted to the simulator's own windows,
# and captures use PrintWindow, so the windows need not be on top.
# See docs/TESTING.md, "Simulator runs without clicking".
#
#   simtool.ps1 list <pid>                  the process's visible windows
#   simtool.ps1 capture <pid> <out.png>     capture a window (with its frame)
#   simtool.ps1 client <pid>                where the client area starts in a capture
#   simtool.ps1 key <pid> <VK> [count]      post key down/up (115 = F4, 117 = F6)
#   simtool.ps1 click <pid> <x> <y>         left click at client x,y
#   simtool.ps1 hold <pid> "<x>,<y>" <ms>   press, wait, release
#   simtool.ps1 move <pid> <x> <y>          move the window (screen x,y)
#   simtool.ps1 resize <pid> <w> <h>        resize the window
#   simtool.ps1 filedlg <pid> <path>        fill an open file dialog, press Open
#
# The main window is the target unless $env:SIMWIN holds the start of another
# window title, e.g. "Telemetry Simulator", "Debug Output", "Log File".
# Client x,y = capture x,y minus the offset `client` prints.
param([string]$cmd, [int]$procId, [string]$a1, [string]$a2)

Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class W {
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint f);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern uint MapVirtualKey(uint c, uint t);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, System.Text.StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc f, IntPtr l);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
  [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr h, int x, int y, int w, int ht, bool repaint);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  public static System.Collections.Generic.List<IntPtr> Windows(uint pid) {
    var list = new System.Collections.Generic.List<IntPtr>();
    EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p);
      if (p == pid && IsWindowVisible(h)) list.Add(h); return true; }, IntPtr.Zero);
    return list;
  }
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr p, EnumProc f, IntPtr l);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr h, System.Text.StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern IntPtr GetParent(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetDlgItem(IntPtr h, int id);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, string l);
  public static System.Collections.Generic.List<IntPtr> Children(IntPtr parent) {
    var list = new System.Collections.Generic.List<IntPtr>();
    EnumChildWindows(parent, (h, l) => { list.Add(h); return true; }, IntPtr.Zero);
    return list;
  }
  public static string Cls(IntPtr h) { var sb = new System.Text.StringBuilder(256); GetClassName(h, sb, 256); return sb.ToString(); }
  public static string Title(IntPtr h) { var sb = new System.Text.StringBuilder(256); GetWindowText(h, sb, 256); return sb.ToString(); }
}
"@

$p = Get-Process -Id $procId -ErrorAction Stop
$h = $p.MainWindowHandle
# Optional: target another top-level window of the process by title prefix:
#   $env:SIMWIN = "Telemetry Simulator"
if ($env:SIMWIN) {
  foreach ($w in [W]::Windows([uint32]$procId)) { if ([W]::Title($w).StartsWith($env:SIMWIN)) { $h = $w } }
}
if ($h -eq [IntPtr]::Zero) { throw "process $procId has no main window yet" }

switch ($cmd) {
  "list" {
    foreach ($w in [W]::Windows([uint32]$procId)) {
      $r = New-Object W+RECT; [W]::GetWindowRect($w, [ref]$r) | Out-Null
      "{0}  '{1}'  {2},{3} {4}x{5}" -f $w, [W]::Title($w), $r.L, $r.T, ($r.R - $r.L), ($r.B - $r.T)
    }
  }
  "capture" {
    $r = New-Object W+RECT
    [W]::GetWindowRect($h, [ref]$r) | Out-Null
    $w = $r.R - $r.L; $ht = $r.B - $r.T
    $bmp = New-Object System.Drawing.Bitmap $w, $ht
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $hdc = $g.GetHdc()
    [W]::PrintWindow($h, $hdc, 2) | Out-Null     # PW_RENDERFULLCONTENT
    $g.ReleaseHdc($hdc); $g.Dispose()
    $bmp.Save($a1, [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
    "captured ${w}x${ht} -> $a1"
  }
  "key" {
    $vk = [int]$a1; $n = if ($a2) { [int]$a2 } else { 1 }
    $scan = [W]::MapVirtualKey($vk, 0)
    for ($i = 0; $i -lt $n; $i++) {
      [W]::PostMessage($h, 0x0100, [IntPtr]$vk, [IntPtr](1 -bor ($scan -shl 16))) | Out-Null
      Start-Sleep -Milliseconds 150
      [W]::PostMessage($h, 0x0101, [IntPtr]$vk, [IntPtr](1 -bor ($scan -shl 16) -bor (3 -shl 30))) | Out-Null
      Start-Sleep -Milliseconds 250
    }
    "sent VK $vk x$n"
  }
  "click" {
    $lp = [IntPtr](([int]$a2 -shl 16) -bor ([int]$a1 -band 0xFFFF))
    [W]::PostMessage($h, 0x0201, [IntPtr]1, $lp) | Out-Null
    Start-Sleep -Milliseconds 120
    [W]::PostMessage($h, 0x0202, [IntPtr]0, $lp) | Out-Null
    "clicked $a1,$a2"
  }
  "client" {
    $r = New-Object W+RECT; [W]::GetWindowRect($h, [ref]$r) | Out-Null
    $c = New-Object W+RECT; [W]::GetClientRect($h, [ref]$c) | Out-Null
    $pt = New-Object W+POINT; [W]::ClientToScreen($h, [ref]$pt) | Out-Null
    "window {0},{1} {2}x{3}; client {4}x{5}; client origin in capture = {6},{7}" -f $r.L, $r.T, ($r.R-$r.L), ($r.B-$r.T), $c.R, $c.B, ($pt.X-$r.L), ($pt.Y-$r.T)
  }
  "resize" {
    # simtool.ps1 resize <pid> <w> <h>   (keeps position)
    $r = New-Object W+RECT; [W]::GetWindowRect($h, [ref]$r) | Out-Null
    [W]::MoveWindow($h, $r.L, $r.T, [int]$a1, [int]$a2, $true) | Out-Null
    "resized to $a1 x $a2"
  }
  "move" {
    $r = New-Object W+RECT; [W]::GetWindowRect($h, [ref]$r) | Out-Null
    [W]::MoveWindow($h, [int]$a1, [int]$a2, ($r.R-$r.L), ($r.B-$r.T), $true) | Out-Null
    "moved to $a1,$a2"
  }
  "filedlg" {
    # simtool.ps1 filedlg <pid> <full path>   fill an open native file dialog
    # (SIMWIN must name it, e.g. "Log File") and press Open.
    $edit = [IntPtr]::Zero
    foreach ($c in [W]::Children($h)) {
      if ([W]::Cls($c) -eq "Edit" -and [W]::IsWindowVisible($c) -and [W]::Cls([W]::GetParent($c)) -eq "ComboBox") { $edit = $c; break }
    }
    if ($edit -eq [IntPtr]::Zero) { throw "no file name box found" }
    [W]::SendMessage($edit, 0x000C, [IntPtr]::Zero, $a1) | Out-Null    # WM_SETTEXT
    Start-Sleep -Milliseconds 300
    $ok = [W]::GetDlgItem($h, 1)
    [W]::PostMessage($ok, 0x00F5, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null   # BM_CLICK
    "file dialog: set '$a1' and pressed Open"
  }
  "hold" {
    # simtool.ps1 hold <pid> "<x>,<y>" <ms>
    $xy = $a1.Split(","); $ms = [int]$a2
    $lp = [IntPtr](([int]$xy[1] -shl 16) -bor ([int]$xy[0] -band 0xFFFF))
    [W]::PostMessage($h, 0x0201, [IntPtr]1, $lp) | Out-Null
    Start-Sleep -Milliseconds $ms
    [W]::PostMessage($h, 0x0202, [IntPtr]0, $lp) | Out-Null
    "held $a1 for $ms ms"
  }
}
