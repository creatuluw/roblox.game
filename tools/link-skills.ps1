# Junctions kit skills into %USERPROFILE%\.agents\skills\ (skips names that already exist).
$targets = @('E:\tools\roblox-agent-kit\skills', 'E:\tools\roblox-agent\skills')
foreach ($src in $targets) {
    if (-not (Test-Path $src)) { Write-Output "missing: $src"; continue }
    foreach ($s in Get-ChildItem $src -Directory) {
        $dst = Join-Path $env:USERPROFILE ".agents\skills\$($s.Name)"
        if (-not (Test-Path $dst)) {
            New-Item -ItemType Junction -Path $dst -Target $s.FullName | Out-Null
            Write-Output "junctioned: $($s.Name)"
        } else {
            Write-Output "exists, skipped: $($s.Name)"
        }
    }
}
