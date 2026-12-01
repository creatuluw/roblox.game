# tools/cloud.ps1 - per-game Open Cloud commands (one Roblox account, many experiences).
# Reads games/<game>/game.json for universeId / placeId / testPlaceId, then calls
# tools/rbx_cloud.py (keys come from env vars, never from files).
#
# Usage:
#   tools\cloud.ps1 publish starter                 # Saved version -> testPlaceId (falls back to placeId)
#   tools\cloud.ps1 publish starter -Type Published -Yes   # LIVE publish (explicit consent only)
#   tools\cloud.ps1 run starter                     # engine smoke test on the test place
#   tools\cloud.ps1 run starter -Script tools\mycheck.luau -Version 42
#   tools\cloud.ps1 publish starter -DryRun         # print the request, no key needed
param(
	[Parameter(Mandatory = $true)][ValidateSet("publish", "run")][string]$Action,
	[Parameter(Mandatory = $true)][string]$Game,
	[string]$Script,
	[string]$File,
	[ValidateSet("Saved", "Published")][string]$Type = "Saved",
	[string]$Version,
	[string]$KeyEnv = "ROBLOX_API_KEY",
	[switch]$Yes,
	[switch]$DryRun
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$manifestPath = Join-Path $root "games\$Game\game.json"
if (-not (Test-Path $manifestPath)) {
	Write-Error "[cloud] no game.json for '$Game' (expected $manifestPath)"
}
$g = Get-Content $manifestPath -Raw | ConvertFrom-Json

if (-not $g.universeId) { Write-Error "[cloud] games\$Game\game.json has no universeId - create the experience, then fill it in" }

$rbx = @($Action, "--universe", $g.universeId)

if ($Action -eq "publish") {
	if ($Type -eq "Published" -and -not $g.placeId) {
		Write-Error "[cloud] no placeId in game.json - refusing to resolve a live publish target"
	}
	$place = if ($Type -eq "Published") { $g.placeId } elseif ($g.testPlaceId) { $g.testPlaceId } else { $g.placeId }
	if (-not $place) { Write-Error "[cloud] game.json has neither testPlaceId nor placeId" }
	$rbx += @("--place", $place, "--type", $Type)
	$file = if ($File) { $File } else { "build\$Game\dev.rbxlx" }
	if (-not (Test-Path (Join-Path $root $file))) { Write-Error "[cloud] build output missing: $file (run tools\build.cmd $Game first)" }
	$rbx += @("--file", $file)
	if ($Type -eq "Published" -and -not $Yes) {
		Write-Error "[cloud] live publish refused: pass -Yes after a human agreed to publish"
	}
	if ($Yes) { $rbx += "--yes" }
}
else {
	$place = if ($g.testPlaceId) { $g.testPlaceId } else { $g.placeId }
	if (-not $place) { Write-Error "[cloud] game.json has neither testPlaceId nor placeId" }
	$rbx += @("--place", $place, "--key-env", $KeyEnv)
	$rbx += @("--script", $(if ($Script) { $Script } else { "tools\engine_smoke.luau" }))
	if ($Version) { $rbx += @("--version", $Version) }
}

if ($DryRun) { $rbx += "--dry-run" }

Write-Host "[cloud] python tools/rbx_cloud.py $($rbx -join ' ')"
& python (Join-Path $root "tools\rbx_cloud.py") @rbx
exit $LASTEXITCODE
