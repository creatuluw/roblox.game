param([int]$X, [int]$Y)
Add-Type @'
using System;using System.Runtime.InteropServices;
public class M {
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f,uint dx,uint dy,uint d,UIntPtr e);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out R r);
  public struct R { public int L,T,Ri,B; }
}
'@
[M]::SetProcessDPIAware() | Out-Null
$p = Get-Process RobloxStudioBeta | Select-Object -First 1
$r = New-Object M+R
[M]::GetWindowRect($p.MainWindowHandle, [ref]$r) | Out-Null
[M]::SetForegroundWindow($p.MainWindowHandle) | Out-Null
Start-Sleep -Milliseconds 500
$x = $r.L + $X; $y = $r.T + $Y
[M]::SetCursorPos($x,$y) | Out-Null
Start-Sleep -Milliseconds 250
[M]::mouse_event(2,0,0,0,[UIntPtr]::Zero); Start-Sleep -Milliseconds 80; [M]::mouse_event(4,0,0,0,[UIntPtr]::Zero)
Write-Output "clicked image($X,$Y) -> screen($x,$y)"
