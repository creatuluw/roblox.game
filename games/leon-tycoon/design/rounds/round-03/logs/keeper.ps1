Add-Type @"
using System;
using System.Runtime.InteropServices;
public class W2 {
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
}
"@
$p = Get-Process | Where-Object { $_.MainWindowTitle -like '*LeonTycoon*' } | Select-Object -First 1
if (-not $p) { $p = Get-Process RobloxStudioBeta -ErrorAction SilentlyContinue | Select-Object -First 1 }
$h = $p.MainWindowHandle
$deadline = (Get-Date).AddMinutes(60)
while ((Get-Date) -lt $deadline) {
  if ([W2]::IsIconic($h)) { [W2]::ShowWindow($h, 4) | Out-Null }
  [W2]::ShowWindow($h, 4) | Out-Null
  Start-Sleep -Milliseconds 400
}
