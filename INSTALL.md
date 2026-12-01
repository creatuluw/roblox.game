# INSTALL.md — what is already set up, and what you do by hand

## Status snapshot (2026-12-01) — multi-game monorepo

**Already installed and verified by the agent:**

- **moon 2.6.8** (monorepo manager, npm global) — workspace wired: `games/*`, `lib/*`, `tools`
  are projects; `moon query projects` lists them; `moon run starter:check` green + cached
- **Rokit 1.2.0** (`~/.rokit/bin`, on user PATH for NEW terminals) — walk-up verified: shims
  resolve from `games/<game>/` via the root `rokit.toml`
- Toolchain pinned in root `rokit.toml`, version-verified:
  rojo 7.7.1 · wally 0.3.2 · luau-lsp 1.70.1 · selene 0.32.0 · stylua 2.6.0 · lune 0.11.0
- selene roblox std (`roblox.yml` at root)
- luau-lsp Roblox type definitions (`tools/defs/globalTypes.d.luau`)
- Kits cloned to `E:\tools\` — roblox-agent-kit (41 skills), m4bwav/roblox-agent (5 skills)
- 46 skills junctioned into `%USERPROFILE%\.agents\skills\` (`tools\link-skills.ps1` re-runs safely)
- `.pi\mcp.json`: `roblox-studio` (via `tools\studio-mcp.cmd`) + `roblox-cloud` (enable after keys)
- **Monorepo layout**: `games/starter` (first game, gate green) · `games/example-arena`
  (scaffolded proof of N-game support — delete when you like) · `lib/shared` (shared Luau,
  mounted as ReplicatedStorage.Shared into every game)
- Both games' gates verified green directly AND via moon; moon caching verified
- Scenario-labs procedures playbook at `docs\reference\procedures.md`

## Repo structure

```
E:\roblox.game\
├── .moon\workspace.yml        # moon: projects = games/*, lib/*, tools
├── rokit.toml                 # toolchain pins (resolves from every subdir)
├── games\
│   ├── starter\               # a real game: default.project.json, moon.yml, game.json,
│   │                          #   src\, tests\, design\, art\refs\, assets\, wally.toml
│   └── example-arena\         # second-game proof (delete whenever)
├── lib\shared\                # Luau shared by ALL games -> ReplicatedStorage.Shared
├── tools\                     # check.cmd, build.cmd, test.luau, cloud.ps1, new-game.ps1,
│                              #   studio-mcp.cmd, rbx_check.py, rbx_cloud.py, kit-scripts\
└── docs\                      # research\ + reference\procedures.md + wiki\
```

## 1. Roblox Studio (manual — needs your account)

1. Download + install Roblox Studio: https://create.roblox.com → Create → Download Studio.
   Sign in with YOUR account.
2. Open any place (File → New → Baseplate).
3. Assistant → **⋯ → Manage MCP Servers** → turn ON **Enable Studio as MCP server**.
   (This toggle can silently reset after Studio updates — check it first if the agent
   suddenly can't connect.)
4. Keep the Studio window **visible, not minimized** — minimized windows screenshot black.
5. Install the Rojo plugin into Studio: `rojo plugin install` (or from Creator Store).

## 2. First pi session in this project (manual — security trust)

```
cd E:\roblox.game
pi
```

- Accept the **project trust** prompt — this enables `.pi\mcp.json`.
- `/mcp` → `roblox-studio` should connect (Studio running, toggle on). Verify: ask the agent
  to "list my open Roblox Studio windows".
- The 46 Roblox skills (game-spec, build-game, roblox-security, ...) load on demand.
- Never also install Claude-Code's official roblox-studio-agent-plugin — duplicate tools.

## 3. Open Cloud keys (manual — your Roblox account; ONE account, many experiences)

Create keys at https://create.roblox.com/dashboard/credentials → one key per job, minimum
scopes, restricted to the matching experience:

| Env var | Scopes | Purpose |
|---|---|---|
| `ROBLOX_API_KEY` | `universe-places:write` + `universe.place.luau-execution-session:write` | CI/test: upload dev builds + headless Luau |
| `ROBLOX_PUBLISH_API_KEY` | `universe-places:write` | production publish only (CI secret, protected env) |
| `ASPHALT_API_KEY` | assets read+write | asset uploads — use a separate uploader account |

Then per game: create the experience (it lands under your account), create a **test place**
for CI uploads, and fill `games/<game>/game.json` with `universeId`, `placeId`, `testPlaceId`.
`tools\cloud.ps1` reads that file — keys stay in env vars.

```powershell
[Environment]::SetEnvironmentVariable("ROBLOX_API_KEY", "<key>", "User")
```

After that, flip `"enabled": true` on `roblox-cloud` in `.pi\mcp.json`.
Keys auto-expire after 60 days unused.

## 4. Asphalt (optional — asset uploads, interactive trust)

Rokit's trust prompt needs an interactive terminal, so it was left out of the automated setup:

```
cd E:\roblox.game
rokit add Regnum/asphalt     # answer y to trust
rokit install
```

## 5. Blender MCP (optional — 3D asset pipeline)

Blender 5.1+ → preferences → add extension repo `https://lab.blender.org/` → enable the MCP
add-on. Then:

```
pi mcp add -l blender -- uvx --from "git+https://projects.blender.org/lab/blender_mcp.git@v1.0.3#subdirectory=mcp" blender-mcp
```

Warm it once before first use (~200 MB download). Security: runs model-written Python
unsandboxed — only connect to backed-up scenes.

## 6. GitHub CI (optional)

Push to GitHub; `.github/workflows/ci.yml` runs `moon ci` (affected games only) and per-game
cloud engine tests. Needs repo secret `ROBLOX_API_KEY` + filled `game.json` ids per game.

## Daily loop (after setup)

1. `moon run <game>:serve` → click **Connect** in Studio's Rojo plugin (that Studio window
   now holds THIS game's place)
2. Start pi in `E:\roblox.game` → work; the agent gates with `tools\check.cmd <game>`
3. Save the place in Studio at milestones (scripts live in git; the world lives in the place file)

## Making a second game

```
powershell -File tools\new-game.ps1 candy-tycoon
tools\check.cmd candy-tycoon
```

moon auto-discovers it. Then fill its `game.json` ids when the experience exists.

## Troubleshooting

- **studio-mcp fails / not found**: run `tools\studio-mcp.cmd` directly; it prints what it
  can't find. It always resolves the NEWEST `mcp.bat` under `%LOCALAPPDATA%\Roblox`.
- **rokit shims "not recognized"**: run commands from inside the repo (root `rokit.toml`
  resolves from any subdir — verified). New terminals get `~/.rokit/bin` on PATH automatically.
- **moon task fails on forward-slash cmd paths**: moon task args for `.cmd` scripts must use
  backslashes (see `games/starter/moon.yml`).
- **luau-lsp "Unknown global"**: re-fetch `tools/defs/globalTypes.d.luau` from
  JohnnyMorganz/luau-lsp `scripts/globalTypes.d.luau`.
- **specs show "0 files"**: spec filenames must end `.spec.luau` under `games/<game>/tests/`.
- **node processes**: never kill node.exe by name (pi + MCP servers run on it) — kill specific PIDs only.
