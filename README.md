# roblox.game — multi-game Roblox monorepo

Several Roblox games, one repo, one account, one toolchain. Managed by
[moon](https://moonrepo.dev) with a deterministic quality gate so AI agents
(pi + GLM-5.3-Flash-class models) can build high-quality games fast.

- **Games**: `games/<name>/` — each is its own experience (own universe/place ids in `game.json`)
- **Shared code**: `lib/shared/` — mounted into every game as ReplicatedStorage.Shared
- **Manager**: moon — per-project tasks, caching, affected-only CI (`moon ci`)
- **Gate**: `tools\check.cmd <game>` — non-zero exit = not done
- **Rationale**: `docs/research/roblox-agent-stack.md` · **Setup**: `INSTALL.md` · **Agent rules**: `AGENTS.md`

## Commands

| Command | Does |
|---|---|
| `tools\check.cmd <game>` | THE gate for one game (wally → lint → format → sourcemap → strict types → build → tests) |
| `moon run <game>:check` | Same gate via moon (cached; `moon ci` runs only affected games) |
| `moon run <game>:build` | Dev build → `build/<game>/dev.rbxlx` |
| `moon run <game>:serve` | Rojo live-sync into the Studio place |
| `powershell -File tools\new-game.ps1 <name>` | Scaffold a new game (moon discovers it automatically) |
| `pwsh tools\cloud.ps1 publish <game>` | Upload Saved version to the game's test place |
| `pwsh tools\cloud.ps1 run <game>` | Headless engine smoke test via Open Cloud |
| `moon query projects` | List every game/lib/tools project |

Current games: `starter` (+ `example-arena` scaffold as a second-game proof — delete when you like).

## The workflow

1. **Spec it** — `/skill:game-spec "<pitch>"` → `games/<name>/design/GAME_SPEC.md` + `features.json`
2. **Reference art** — generate into `games/<name>/art/refs/` (everything visual is judged against these)
3. **Build features** — implement → gate → playtest via Studio MCP → screenshot judged vs refs → commit with evidence
4. **Cloud CI** — affected games only: dev build → test place → headless Luau engine tests
5. **Ship** — `pwsh tools\cloud.ps1 publish <game> -Type Published -Yes` after human go-ahead (see `docs/reference/procedures.md`)

## One account, many games

Each `games/<name>/game.json` holds that game's `universeId`, `placeId` (production) and
`testPlaceId` (CI target). All experiences live under your one Roblox account; the Open Cloud
key in `ROBLOX_API_KEY` is scope-restricted per experience. `tools/cloud.ps1` wires it together.

## Manual (human) side

Roblox Studio installed + signed in, "Enable Studio as MCP server" on, Rojo plugin installed —
see INSTALL.md §1-2. Studio stays open and visible during agent work.
