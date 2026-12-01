# tools/new-game.ps1 - scaffold a new game in the monorepo from games/starter (the template).
# Usage: tools\new-game.ps1 candy-tycoon
# Creates games/candy-tycoon with its own Rojo project, wally deps, design/ and game.json,
# with every "starter" reference rewritten. Run tools\check.cmd candy-tycoon right after.
param(
	[Parameter(Mandatory = $true)][string]$Name
)

$ErrorActionPreference = "Stop"
if ($Name -notmatch '^[a-z][a-z0-9-]{1,30}$') {
	Write-Error "game name must be lowercase letters/digits/dashes, starting with a letter (got '$Name')"
}
$root = Split-Path -Parent $PSScriptRoot
$src = Join-Path $root "games\starter"
$dst = Join-Path $root "games\$Name"
if (Test-Path $dst) { Write-Error "games\$Name already exists" }

Copy-Item $src $dst -Recurse
Remove-Item (Join-Path $dst "Packages") -Recurse -Force -ErrorAction SilentlyContinue

# Rewrite the identity in every text file that names the game.
$files = @("moon.yml", "default.project.json", "wally.toml", "game.json")
foreach ($f in $files) {
	$p = Join-Path $dst $f
	if (Test-Path $p) {
		(Get-Content $p -Raw).Replace("starter", $Name) | Set-Content $p -NoNewline
	}
}

# Reset the design docs to the blank spec (a new game starts with a fresh pitch).
$spec = Join-Path $dst "design\GAME_SPEC.md"
if (Test-Path $spec) {
	Set-Content $spec @(
		"# GAME_SPEC.md - fill via /grill-docs or the game-spec skill",
		"",
		"- Working title:",
		"- Genre (or 'like X'):",
		"- The fantasy:",
		"- The one twist:",
		"- Scope: MVP / full launch",
		"- Art style:",
		"- Monetization:",
		""
	)
}

Write-Host "scaffolded games\$Name"
Write-Host "next: tools\check.cmd $Name   (or: moon run games/${Name}:check)"
Write-Host "then: give it a real pitch in design\GAME_SPEC.md and fill game.json ids later"
