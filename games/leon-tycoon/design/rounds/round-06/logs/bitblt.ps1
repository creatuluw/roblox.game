param([string]$OutPath)
Add-Type -AssemblyName System.Drawing
Add-Type @'
using System;using System.Runtime.InteropServices;
public class B {
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetDC(IntPtr h);
  [DllImport("user32.dll")] public static extern int ReleaseDC(IntPtr h, IntPtr dc);
  [DllImport("gdi32.dll")] public static extern IntPtr CreateCompatibleDC(IntPtr dc);
  [DllImport("gdi32.dll")] public static extern IntPtr CreateCompatibleBitmap(IntPtr dc, int w, int h);
  [DllImport("gdi32.dll")] public static extern IntPtr SelectObject(IntPtr dc, IntPtr o);
  [DllImport("gdi32.dll")] public static extern bool BitBlt(IntPtr dst, int dx, int dy, int w, int h, IntPtr src, int sx, int sy, int rop);
  [DllImport("gdi32.dll")] public static extern bool DeleteObject(IntPtr o);
  [DllImport("gdi32.dll")] public static extern bool DeleteDC(IntPtr dc);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out R r);
  public struct R { public int L,T,Ri,B; }
}
'@
[B]::SetProcessDPIAware() | Out-Null
$p = Get-Process RobloxStudioBeta | Select-Object -First 1
$h = $p.MainWindowHandle
$fr = [B]::SetForegroundWindow($h)
Start-Sleep -Milliseconds 700
$r = New-Object B+R
[B]::GetWindowRect($h, [ref]$r) | Out-Null
$w = $r.Ri - $r.L; $hh = $r.B - $r.T
$src = [B]::GetDC([IntPtr]::Zero)
$mem = [B]::CreateCompatibleDC($src)
$bmpH = [B]::CreateCompatibleBitmap($src, $w, $hh)
$old = [B]::SelectObject($mem, $bmpH)
$ok = [B]::BitBlt($mem, 0, 0, $w, $hh, $src, $r.L, $r.T, 0x00CC0020)
[B]::SelectObject($mem, $old) | Out-Null
$bmp = [System.Drawing.Image]::FromHbitmap($bmpH)
$bmp.Save($OutPath, [System.Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()
[B]::DeleteObject($bmpH) | Out-Null; [B]::DeleteDC($mem) | Out-Null; [B]::ReleaseDC([IntPtr]::Zero, $src) | Out-Null
Write-Output "bitblt ok=$ok fg=$fr window=($($r.L),$($r.T)) ${w}x$hh -> $OutPath"
