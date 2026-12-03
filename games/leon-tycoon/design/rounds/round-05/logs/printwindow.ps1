param([string]$OutPath, [string]$Which = "largest")
Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public class WinCap {
  public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr lParam);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out RECT rect);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hWnd, IntPtr hdc, uint flags);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr hWnd, StringBuilder sb, int max);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int cmd);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
  public struct RECT { public int Left, Top, Right, Bottom; }
}
"@
$targetPid = (Get-Process RobloxStudioBeta | Select-Object -First 1).Id
$wins = New-Object System.Collections.ArrayList
$cb = [WinCap+EnumProc]{ param($h, $l)
  $pid2 = 0
  [WinCap]::GetWindowThreadProcessId($h, [ref]$pid2) | Out-Null
  if ($pid2 -eq $targetPid -and [WinCap]::IsWindowVisible($h)) {
    $r = New-Object WinCap+RECT
    [WinCap]::GetWindowRect($h, [ref]$r) | Out-Null
    $w = $r.Right - $r.Left; $hh = $r.Bottom - $r.Top
    if ($w -gt 0) {
      $sb = New-Object System.Text.StringBuilder 256
      [WinCap]::GetWindowText($h, $sb, 256) | Out-Null
      [void]$wins.Add(@{H=$h; W=$w; Ht=$hh; Title=$sb.ToString()})
    }
  }
  return $true
}
[WinCap]::EnumWindows($cb, [IntPtr]::Zero) | Out-Null
if ($Which -eq "largest") {
  $win = $wins | Sort-Object { $_.W * $_.Ht } -Descending | Select-Object -First 1
} else {
  $win = $wins | Sort-Object { $_.W * $_.Ht } -Descending | Select-Object -Index ([int]$Which)
}
if (-not $win) { Write-Output "LIST:"; $wins | ForEach-Object { Write-Output ("  {0}x{1} h=0x{2:X} '{3}'" -f $_.W, $_.Ht, $_.H, $_.Title) }; exit 2 }
if ($win.W -lt 400) { [WinCap]::ShowWindow($win.H, 9) | Out-Null; Start-Sleep -Milliseconds 1200; [WinCap]::SetForegroundWindow($win.H) | Out-Null; Start-Sleep -Milliseconds 400; $r2 = New-Object WinCap+RECT; [WinCap]::GetWindowRect($win.H, [ref]$r2) | Out-Null; $win.W = $r2.Right - $r2.Left; $win.Ht = $r2.Bottom - $r2.Top }
$w = $win.W; $hh = $win.Ht
$bmp = New-Object System.Drawing.Bitmap $w, $hh
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.Clear([System.Drawing.Color]::Black)
$hdc = $g.GetHdc()
[WinCap]::PrintWindow($win.H, $hdc, 2) | Out-Null
$g.ReleaseHdc($hdc); $g.Dispose()
$bmp.Save($OutPath, [System.Drawing.Imaging.ImageFormat]::Jpeg)
$bmp.Dispose()
Write-Output "saved $OutPath ${w}x${hh} from '$($win.Title)'"
