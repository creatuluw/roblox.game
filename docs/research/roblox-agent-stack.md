# Roblox × GLM-5.3-Flash — Best CLIs, MCPs & Skills, and Your Exact Setup

*Deep research synthesis, December 2026. Sources: official Roblox docs/plugin, roblox-agent-kit, roblox-dev-kit, m4bwav/roblox-agent, scenario-labs skills, 0CE4NS gamedev kit, Be1l/roblox-template, LeniLilac/roblox-port-template, Lyceum/Parasail/DataCamp GLM-5.3-Flash benchmarks, Anthropic GLM-5.3 capability report.*

---

## TL;DR — the stack in one table

| Layer | Pick | Why it wins for a Flash-class model |
|---|---|---|
| Harness | **pi** + **Foreman** workers (what you already run) | Lazy-loaded skills keep context lean; cheap per-turn loops; parallel workers |
| Primary kit | **roblox-agent-kit** (JashanMaan28) | The only full pipeline **tested on Windows 11**: 41 skills, pitch→launch `build-game`, evidence gates, screenshot judge, `rbx-check` |
| Safety net | **m4bwav/roblox-agent** (5 evergreen skills) | Windows junction install; `rbx_check.py` (one JSON report, ~3 s), `rbx_cloud.py`; documents Studio-MCP's known bugs |
| Deep procedures | **scenario-labs** roblox-tooling + roblox-expert | The most rigorously tested Roblox CI/publish procedures found anywhere (two-solver type gates, ShipCheck, merge_place, key-scope preflight) |
| Toolchain CLIs | **Rokit** pinning: Rojo 7.7.1, Wally 0.3.2, Selene 0.32.0, StyLua 2.6.0, luau-lsp 1.70.1, Lune 0.11.0, Asphalt | Deterministic floor — lint + types + build + tests in seconds, so the model doesn't have to "know" Luau, it just has to pass the gate |
| MCP — Studio | **Roblox Studio MCP** (built into Studio, official) | 30+ tools: script edit/grep, `execute_luau`, DataModel inspect, playtest start/stop, input simulation, screenshots **and video capture**, mesh/texture/scene/avatar generation, Creator Store insert, Open Cloud invoke |
| MCP — cloud | **roblox-cloud MCP** (from agent-kit) or `rbx_cloud.py` | Headless Open Cloud Luau Execution, cloud test runs, place upload, read-only DataStore inspection — testing with **zero Studio windows** |
| MCP — 3D | **Blender MCP** (official, blender.org v1.0.3) | Mesh QA against Roblox limits (20k tris, UV, n-gon checks) + FBX export + Open Cloud asset upload |
| Skills — assets | **find-resources** (roblox-dev-kit) + your **aisure** + **music** MCPs | Free-asset search with license gate + backdoor scan; AI reference art, icons, thumbnails, BGM, SFX |
| Judge | Your **vision-agent** (GLM-5.3-Flash native vision) + **visual-qa** skill | Fresh-eyes screenshot verdicts — never trust the builder's self-report |
| Memory | Your **docs/wiki** (OKF) + **grill-docs** | The "second brain" vault pattern (0CE4NS kit): every mistake becomes a one-line rule |
| Meta-loop | **gauntlet-loop** + **ponytail** | Builder/critic loop until the bar passes; smallest-change discipline for cheap models |
| 3D gen | Your **threejs-3d-generator** (Tripo) | Reference image → low-poly FBX → Blender QA → Roblox upload |

**What NOT to install:** TabooHarmony/roblox-brain, MSayib/roblox-dev-skill, ivar-anon/roblox-dev, afrxo/roblox-agent-skills (already merged into roblox-agent-kit — duplicates + the originals' bugs), ohzw/roblox-dev-skills (no LICENSE), TestEZ (archived since 2024 — use Jest Roblox), and never double-register the Studio MCP (official plugin + manual entry = every tool twice).

---

## 1. What GLM-5.3-Flash actually is — and what that demands from tooling

**Profile (320B MoE, 18B active, 1M context, native multimodal, MIT license):**

| Property | Value | Consequence |
|---|---|---|
| Terminal-Bench 2.1 | **84.3** (0.7 behind Claude Opus 4.8) | Agentic CLI work is near-frontier — your whole stack is CLI-driven, this is the benchmark that matters |
| DeepSWE v1.1 | 63.4 (vs 46.2 for GLM-5.2) | Real-repo bug fixing is strong |
| Cost | ~$0.15–0.20/M input, ~$0.50/M output; cached turn ≈ $0.003 vs ≈ $0.009 uncached; ~6× cheaper than full GLM-5.3 | Long build-game sessions are affordable — *if* you keep the system prompt stable so caching hits |
| Speed | ~45 tok/s median output, ~280 ms TTFT (provider-dependent) | Single-stream is slow; parallelize via Foreman workers instead of one giant session |
| Long-task endurance | Proven: 8-hour continuous task with 20 min human attention (Anthropic report) | `build-game`-style overnight builds are realistic |
| Weak spots | Weaker world knowledge / API recall than frontier models; overclaims "done" | The entire setup below exists to compensate |

**Eight rules that follow from this profile:**

1. **Replace model knowledge with deterministic gates.** Flash-class models write more type errors and outdated-API calls than Opus-class. Every save must pass `selene` + `luau-lsp` (strict) + `stylua` + `rojo build` + Lune tests. Errors feed straight back to the model. This is the single highest-leverage piece of the stack.
2. **Type-check with BOTH Luau solvers.** scenario-labs proved each solver alone misses real bugs (widened types on the new solver, wrong `{Vector3}` inference on the old); run `luau-lsp analyze` twice.
3. **Never accept "done" without evidence.** Use the agent-kit `game-plan` pattern: a feature is done only with lint+types+tests+playtest+screenshot-judge proof attached to the commit.
4. **Make docs lookup mandatory.** Roblox docs are agent-ready (`llms.txt`, Markdown per page, search endpoint; Studio MCP's `http_get` is docs-scoped). Flash models confidently write deprecated calls — require the docs check before touching unfamiliar APIs.
5. **Judge visuals with fresh eyes.** Playtest screenshots go to the vision-agent with the reference image, blind to the builder's claims. Judge scores against reference art before a feature commits.
6. **Keep contexts small and prompts stable.** One task per session, skills lazy-loaded (pi does this), AGENTS.md stable → prompt-cache hits (~3× cheaper turns).
7. **Volume to Flash, judgment to bigger models.** Implementation loops = GLM-5.3-Flash. Spec decisions, gnarly architecture reviews, judge ties → escalate to GLM-5.3 / Opus-class via your commandcode router if available.
8. **Parallelize cheap work, serialize Studio.** Lint/types/tests/build run in parallel Foreman workers freely. Studio playtests are one-at-a-time (one visible Studio window; screenshots of a minimized window come out black).

---

## 2. The stack in detail

### 2.1 CLIs — the deterministic floor (all pinned per-project in `rokit.toml`)

| CLI | Role | Why a Flash model needs it |
|---|---|---|
| **Rokit** | Toolchain manager; per-project pins + shims | Reproducible versions everywhere, CI included. Note: shims only work inside a folder whose `rokit.toml` lists the tool |
| **Rojo 7.7.1** | Filesystem ↔ Studio sync; builds `.rbxl` from source | Code lives in git as normal `.luau` files — the agent edits files, not a GUI |
| **Wally 0.3.2** | Package manager | Battle-tested deps instead of model-written code: **ProfileStore** (session-locked DataStores), **Promise**, **Signal**, **Janitor**, **Jest Roblox** |
| **Selene 0.32.0** | Luau linter | Catches unused/dead/shadowed code for free; fail the gate on any warning |
| **StyLua 2.6.0** | Formatter | Kills style churn in diffs |
| **luau-lsp 1.70.1** | Strict type analysis with Roblox defs + Rojo sourcemap | The #1 error-catcher; run both solvers |
| **Lune 0.11.0** | Headless Luau runner | Unit tests in <1 s **without Studio**; also hosts build/upload tooling scripts |
| **Asphalt** | Asset upload → typed ID constants | Files in `assets/` become `src/shared/assets.luau` IDs; uploads via a dedicated key/account |
| **rocale-cli** (official) | Build/upload/run via Open Cloud | Roblox's own CLI for headless place execution |
| **robld** (optional) | Agent-first: `place.rbxlx` in git + Script Sync bootstrap | Alternative to Rojo if you want world state in git too; one Go binary |

### 2.2 MCP servers — the hands

**Roblox Studio MCP (official, built into Studio — the center of everything):**

- Read tools: `list_roblox_studios`, `get_studio_state`, `get_console_output`, `script_read`, `script_search`, `script_grep`, `search_game_tree`, `inspect_instance`, `screen_capture` (now also **records video during playtest**), `http_get` (Roblox docs only), `skill`/`list_skills` (Studio's own 7 skills: debugging, profiling, scene analysis, unit tests, docs search), `search_asset`, `wait_job_finished`, `store_image`
- Mutating tools: `execute_luau`, `multi_edit`, `insert_asset`, `generate_mesh`, `generate_material`, `generate_procedural_model`, `generate_texture`, `generate_scene`, `generate_avatar`, `generate_animation`, `auto_setup_avatar`, `segment_mesh`, `upload_image`, `start_stop_play` (+ playtest automation), `character_navigation`, `user_keyboard_input`, `user_mouse_input`, `subagent`, `open_cloud_invoke`, `create_skill`/`edit_skill`, `save_place`, `submit_feedback`
- Windows server binary: `%LOCALAPPDATA%\Roblox\mcp.bat` — ⚠️ it hardcodes one Studio version and breaks on Studio updates; use a wrapper `.cmd` that resolves the newest one (Section 3)
- Enable once: Studio → Assistant → ⋯ → Manage MCP Servers → **Enable Studio as MCP server** (local stdio, port 13469)

**roblox-cloud MCP** (ships with roblox-agent-kit, zero deps): Creator Docs search + Markdown fetch, **Open Cloud Luau Execution** (headless server-side Luau), cloud test runs, place upload/publish, read-only DataStore inspection. This is how tests run in CI without any Studio window.

**Blender MCP** (official from blender.org): drives Blender for creature/prop builds, mesh checks, FBX export. ⚠️ Security: `execute_blender_code` runs model-written Python with full filesystem access and no sandbox — only connect to backed-up scenes. Your **threejs-3d-generator (Tripo)** skill covers the generation side (text/image → mesh at a triangle budget); Blender MCP covers QA/repair/export.

### 2.3 Skills — the brain (and the three-kit split)

**Kit 1 — roblox-agent-kit (primary, Windows-tested).** 41 skills in standard Agent Skills format + Node scripts + hooks. Highlights:

- `game-spec`: pitch → ~10-question interview → `design/GAME_SPEC.md` + `features.json` (30–60 features, each with its own proof-of-work checks) + DECISIONS.md + PROGRESS.md. Recipes for obby, tycoon, simulator, tower defense, RPG, battlegrounds, horror, roleplay, round-based.
- `build-game`: the full pipeline — reference art first, then feature-by-feature: implement → `rbx-check` → tests → Studio playtest → **independent judge scoring screenshots vs reference art** → commit with evidence → milestone tags (`milestone/M1`…). Resumes across sessions via PROGRESS.md. M0 foundation → M1 core loop → M2 progression → M3 content/polish → M4 launch/monetization.
- Hooks: after every `.luau` write → selene + luau-lsp strict check with errors fed back (the Claude-Code hook won't run in pi — replicate with your own rule in AGENTS.md: "run `node tools/rbx-check.mjs` after every edit").
- Scripts: `rbx-new` (scaffold), `rbx-check` (StyLua, selene, luau-lsp, Rojo build), `opencloud`, `refimage` (reference art), `game-plan` (validates the plan; **refuses "done" without evidence**).
- Domains: Luau core/types/patterns, architecture, ECS, networking, security, data, performance, GUI, input, camera, physics, NPC AI, characters, animation/VFX, building, lighting, audio, localization, game design, player psychology, growth, analytics, monetization, publish checklist.

**Kit 2 — m4bwav/roblox-agent (safety + checks layer).** Five "evergreen" skills, each with dated research + evals. Verified on Windows 11. Key content: how to connect Studio MCP **safely** (never two registrations; `list_roblox_studios` proof; the known bugs — `execute_luau` sandbox limits, stale reads before `multi_edit`, disconnects, the setting resetting after Studio updates), Script-Sync-vs-Rojo decision table, one-writer-per-script rule, the verification ladder, secure-code rules (never trust the client, server authority, DataStore safety, vetting Creator Store inserts), and `rbx_check.py` (rojo build + sourcemap + selene + StyLua + luau-lsp + Lune test → **one JSON report in ~3 s**) + `rbx_cloud.py` (Open Cloud create/poll/logs/upload, key never printed, refuses live publish without `--yes`).

**Kit 3 — scenario-labs roblox-tooling + roblox-expert (reference procedures).** A 1000-line procedures doc where **every procedure lists its code, its test, and the recorded result**: scaffold template with exact gotchas (`emitLegacyScripts: false`; client entry in `ReplicatedStorage.Client` — a RunContext-Client Script in StarterPlayerScripts runs twice), two-solver type gates, ShipCheck release gate, Script Sync health checks, **Open Cloud limits table** (≤10 incomplete tasks/place → HTTP 429; 5 creates/min; 4 MB result cap; 450 KB logs; 5-min default timeout; no physics; place Scripts don't run; changes never persist; DataStore calls hit real data), two-phase publish (Saved → Published, whole-run-or-nothing), API-key scope matrix per job, stale-base-place refusal (Version History check), Team Create race cautions. Treat it as the playbook for CI and publishing.

**Supporting skills worth stealing selectively:**

- **find-resources** (roblox-dev-kit): searches Creator Store + Poly Haven + ambientCG + Kenney + Freesound, gates licenses (CC0 preferred, non-commercial refused), writes CREDITS.md, and **scans free models for backdoor scripts** before use (Lune parses the file; nothing executes).
- **0CE4NS claude-roblox-gamedev-kit patterns** (not the whole kit — it assumes Obsidian + Claude Code): mesh-QA gate (measured checks + fresh critic + 3-round limit), game-research (dated studies of competitor games: page, passes/products, YouTube transcripts, frame strips), vfx-review (blind fresh reviewer vs goal board), and the **Lessons-Learned vault** (~90 one-line rules from real mistakes). Your docs/wiki IS the vault — record every agent mistake as a rule.
- **Be1l/roblox-template principles**: AGENTS.md as the canonical prompt; `scripts/check` as the *definition of done* ("non-zero exit = not done"); nothing vendored without license review.
- **LeniLilac/roblox-port-template trick**: the Windows `studio-mcp.cmd` wrapper (below).

---

## 3. Your setup, specifically (Windows + pi + your plugins)

You already own most of the expensive parts. Here's the mapping of what you have → what it does in the Roblox pipeline:

| Tool you already have | Role in the Roblox pipeline |
|---|---|
| **pi + agent team** (worker, scout, reviewer, planner, griller, vision-agent) | worker = feature implementation loops; scout = docs lookup + free-asset hunting; reviewer = Luau security/perf review; griller = the `game-spec` interview (same pattern as grill-me); planner = milestone plans; **vision-agent (GLM-5.3-Flash, native vision) = the screenshot judge** |
| **Foreman** | Parallel feature Tasks with disjoint files; review gates = the evidence rule; budget caps per Task |
| **Orca + orchestration** | Optional heavier parallelism: per-agent worktrees (the roblox-isolate pattern: branch + place copy + Rojo port + verified Studio assignment) |
| **vision-agent + visual-qa + image-analysis + seeing-images** | Playtest screenshot judging, UI review, reference-art comparison — this replaces the kits' "judge" subagents |
| **aisure MCP** | Reference art, mood boards, game icon, thumbnails (`refimage` equivalent) |
| **music MCP** | BGM + SFX generation → upload via Asphalt |
| **threejs-3d-generator (Tripo)** | Creature/prop meshes: reference views → low-poly FBX at a triangle budget → Blender QA → upload |
| **gauntlet-loop** | The meta-wrapper: define the quality bar, builder/critic per feature, loop until it passes blind comparison |
| **grill-docs + griller** | The game-spec interview, CONTEXT.md glossary of game terms |
| **websearch-deep + neo/ego-browser** | game-research studies of competing Roblox games |
| **rafter / rafter-code-review** | Security review whenever the diff touches remotes, DataStores, purchases, or client-trust boundaries |
| **ponytail** | Surgical-change discipline (small diffs pass gates faster and cost less) |
| **docs/wiki (OKF)** | The Lessons-Learned vault; wiki-recap records each session's gotchas automatically |

### 3.1 One-time Studio setup

1. Install Roblox Studio, sign in, open a Baseplate.
2. Assistant → ⋯ → Manage MCP Servers → **Enable Studio as MCP server**.
3. Install the Rojo plugin: `rojo plugin install` (or from Creator Store).
4. Keep the Studio window **visible, not minimized** — minimized windows screenshot as black.

### 3.2 Toolchain

Install Rokit once (rojo-rbx/rokit → `rokit self-install`), then in each game project a `rokit.toml` pinning: rojo 7.7.1, wally 0.3.2, selene 0.32.0, stylua 2.6.0, luau-lsp 1.70.1, lune 0.11.0, asphalt. Then `rokit install`. (Rokit's shims resolve only inside a folder with a `rokit.toml` — run all checks from the project root.)

### 3.3 Register the Studio MCP in pi — with the Windows wrapper

pi reads project MCP servers from `.pi/mcp.json` (after project trust) and user-level from `~/.pi/agent/mcp.json`. Studio's own `mcp.bat` hardcodes one Studio version and silently breaks when Studio updates, so register through a wrapper that always resolves the newest one (pattern from LeniLilac/roblox-port-template):

`E:\roblox.game\tools\studio-mcp.cmd`:

```bat
@echo off
setlocal
for /f "usebackq delims=" %%F in (`powershell -NoProfile -Command "(Get-ChildItem \"$env:LOCALAPPDATA\Roblox\" -Recurse -Filter mcp.bat -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1).FullName"`) do set "MCPCMD=%%F"
if not defined MCPCMD (
  echo [studio-mcp] mcp.bat not found under %LOCALAPPDATA%\Roblox 1>&2
  exit /b 1
)
call "%MCPCMD%"
```

Then, from the project root:

```bash
pi mcp add -l roblox-studio -- E:\roblox.game\tools\studio-mcp.cmd
pi mcp list        # verify it connects; /reload inside a session
```

**Never** also install the official `roblox-studio-agent-plugin` on top of this (and vice versa) — you'd see every Studio tool twice and the model will get confused about which to call.

Optional, for 3D work:

```bash
pi mcp add -l blender -- uvx --from "git+https://projects.blender.org/lab/blender_mcp.git@v1.0.3#subdirectory=mcp" blender-mcp
```

(warm it once before a session — first `uvx` fetch is ~200 MB and outlives MCP timeouts; requires Blender 5.1+ with the MCP add-on and "Allow Online Access").

### 3.4 Install the skills

Skills land in `~/.agents/skills/` (user) or `.agents/skills/` (project — pi discovers these). On Windows use junctions, not symlinks (no admin needed):

```powershell
git clone https://github.com/JashanMaan28/roblox-agent-kit E:\tools\roblox-agent-kit
git clone https://github.com/m4bwav/roblox-agent E:\tools\roblox-agent

# roblox-agent-kit skills (41)
foreach ($s in Get-ChildItem E:\tools\roblox-agent-kit\skills -Directory) {
  New-Item -ItemType Junction -Path "$HOME\.agents\skills\$($s.Name)" -Target $s.FullName | Out-Null
}

# m4bwav roblox-agent skills (5)
foreach ($s in Get-ChildItem E:\tools\roblox-agent\skills -Directory) {
  New-Item -ItemType Junction -Path "$HOME\.agents\skills\$($s.Name)" -Target $s.FullName | Out-Null
}
```

Also copy the two Python workhorses into your project's `tools/`: `rbx_check.py` and `rbx_cloud.py` (from m4bwav). And grab the scenario-labs procedures doc as `docs/reference/procedures.md` in the project — tell the agent (in AGENTS.md) to consult it for CI/publishing.

Node 18+ is required for agent-kit scripts (you have Node — it's what pi runs on; ⚠️ and per your global rule, never kill node.exe by name — MCP servers are Node children; kill specific PIDs only).

### 3.5 Open Cloud keys (test/publish split — one key per job, minimum scopes)

| Key | Scopes | Restricted to |
|---|---|---|
| `ROBLOX_TEST_API_KEY` | `universe-places:write` + `universe.place.luau-execution-session:write` | a **test** experience/place (separate `testPlaceId` — cloud runs upload the dev build there) |
| `ROBLOX_PUBLISH_API_KEY` | `universe-places:write` (+ `universe:write` only if restarting servers) | production experience; stored in CI as a protected-environment secret |
| `ASPHALT_API_KEY` | assets read+write | a **separate uploader account** keeps asset moderation off your main account |

Keys come from https://create.roblox.com/dashboard/credentials → env vars only (never in the repo). Add scope preflight (`check_key` / introspect) in CI per the scenario-labs pattern. Note: keys auto-expire after 60 days unused.

### 3.6 Project files pi reads every session

Write a project `AGENTS.md` that encodes: the check gate ("after every `.luau` edit run `python tools/rbx_check.py`; non-zero exit = not done"), the docs-first rule (look APIs up via Studio MCP `http_get` / llms.txt before unfamiliar calls), the one-writer-per-script rule, the evidence rule (no "done" without check+test+playtest+screenshot-judge), free-model backdoor scanning, and a pointer to `docs/reference/procedures.md`. This file is also your prompt-cache anchor — keep it stable.

---

## 4. The fast build loop (how it all fits)

1. **Spec** — `/grill-docs` (or the `game-spec` skill): pitch → interview → `design/GAME_SPEC.md` + `design/features.json` (30–60 features, each with the checks that prove it) + DECISIONS.md. Generate reference art with **aisure** now — everything visual is later judged against it.
2. **Scaffold** — `rbx-new` / agent-kit template: Rojo layout, strict `.luaurc`, `rokit.toml`, selene/stylua configs, dependency-free test runner, CI workflow. `rojo build -o place.rbxlx` once, then open that file in Studio and **only ever save it in Studio** (rebuilding over it erases Studio-made content).
3. **Connect** — `rojo serve` + click Connect in the Studio Rojo plugin; `pi mcp list` shows roblox-studio green. Verify with `list_roblox_studios` (names your open place).
4. **Per-feature loop** (Foreman Task per milestone or per feature group, disjoint files):
   - worker implements → runs `rbx_check.py` → fixes until JSON report is green
   - tests: Lune specs headless (<1 s); engine specs via `execute_luau` in a playtest; full suite via Open Cloud in CI
   - playtest via Studio MCP (`start_stop_play`, input simulation, `screen_capture`/video)
   - **vision-agent judges** screenshots vs `art/refs/` reference images, blind to the builder
   - commit with the evidence in the message; `game-plan status` refuses "done" without it
5. **Security pass** before any networking/data feature merges — rafter-code-review on the remotes/DataStore/purchase surface.
6. **CI** — GitHub Actions: static job (no secrets): wally, sourcemap, both-solver luau-lsp, selene, stylua, Lune tests, ship build, ShipCheck. Engine job: upload dev build as Saved version of the **test** place → Open Cloud Luau Execution → exit 1 on failures (queue in one concurrency group; the 429/10-task limit is real).
7. **Ship** — ShipCheck release gate; two-phase publish (Saved → Published only when the whole run passed); remember the Open Cloud publish API does **not** update EditableImage/EditableMesh/PartOperation/UnionOperation/SurfaceAppearance/BaseWrap — those need a human File → Publish in Studio; then optionally restart outdated servers (10-min bleed-off).
8. **Learn** — every mistake becomes a one-line rule in `docs/wiki/` (wiki-recap does this automatically after sessions). This vault is what makes run #10 faster than run #1 — the 0CE4NS kit ships ~90 such rules from one real project.

**Speed math:** Flash turns cost ~$0.003–0.009 each; a full M0–M4 build-game run is realistically a few dollars of model spend. The bottleneck is Studio wall-time (playtests) — so maximize what runs without Studio (Lune + Open Cloud) and keep one human-visible Studio as the final judge.

---

## 5. Gotchas that cost hours (collected from the research)

| Gotcha | Rule |
|---|---|
| Studio MCP `mcp.bat` breaks after Studio updates | Use the newest-version wrapper `.cmd`, never the hardcoded path |
| Minimized Studio screenshots are black | Keep the window visible during judged playtests |
| Double Studio-MCP registration | Official plugin OR manual/pi entry — never both |
| `execute_luau` sandbox, stale reads before `multi_edit`, disconnects | Known bugs catalogued in m4bwav skill — read it before blaming the model |
| Client script in `StarterPlayerScripts` with `RunContext=Client` runs **twice** | Client entry goes in `ReplicatedStorage.Client` (`emitLegacyScripts: false`) |
| `rojo build` silently drops `Position`/`Orientation` property arrays | Use 12-number CFrame in model JSON |
| Rojo live-sync deletes untracked instances under a `$path` on reconnect | Serve into a solo/local place, never the shared Team Create session |
| `rojo build` over your place erases Studio-made content | Build once, then treat `place.rbxlx` as Studio-owned (or robld/Script Sync flow) |
| Open Cloud: ≤10 unfinished tasks, 5 creates/min, no physics, place Scripts don't run, no persistence, DataStores are REAL | Engine specs require their own modules; DataStore specs only on a test universe; queue CI jobs |
| Publish API skips EditableImage/Mesh/CSG/SurfaceAppearance/Wrap instances | Human publishes those from Studio; ShipCheck warns per instance |
| Free models carry backdoors (loadstrings, purchase prompts, teleports) | `scan-model.sh` / `script_grep` every community model before use; delete unneeded scripts |
| selene rules disabled globally hide everything | Relax per-line with `-- selene: allow(rule)`, never in `[lints]` |
| TestEZ is archived | Use Jest Roblox (`roblox/jest` 3.20.1 + jest-globals) |
| Rokit shims resolve only inside a `rokit.toml` folder | Run every tool from the project root |
| Windows symlink needs admin | Use junctions (`New-Item -ItemType Junction`) |
| luau-lsp without Roblox defs types every Roblox global as Unknown | Always pass `--definitions` + `--sourcemap` (with `--include-non-scripts`) |

---

## 6. Install checklist (copy-paste order)

```text
[ ] 1. Studio: enable MCP server; install Rojo plugin; keep window visible
[ ] 2. Rokit: self-install; project rokit.toml (rojo, wally, selene, stylua, luau-lsp, lune, asphalt); rokit install
[ ] 3. tools/studio-mcp.cmd wrapper; pi mcp add -l roblox-studio -- <wrapper>; pi mcp list
[ ] 4. Junction roblox-agent-kit + m4bwav skills into ~/.agents/skills/
[ ] 5. Copy rbx_check.py + rbx_cloud.py into tools/; scenario procedures into docs/reference/
[ ] 6. Open Cloud: test key + publish key + asphalt key (separate uploader account); env vars set
[ ] 7. Project AGENTS.md: gate rule, docs-first rule, evidence rule, one-writer rule, backdoor-scan rule
[ ] 8. Scaffold: rbx-new → rojo build -o place.rbxlx → open in Studio → rojo serve → Connect
[ ] 9. Optional: Blender 5.1+ + MCP add-on; pi mcp add -l blender (uvx, pre-warmed)
[ ] 10. Git repo + CI (agent-kit template's ci.yml; test-place secrets in a protected environment)
[ ] 11. /grill-docs the game spec; aisure reference art; then per-feature gauntlet loop
```

## 7. Source index

- Official: `create.roblox.com/docs/studio/mcp` · `Roblox/roblox-studio-agent-plugin` · `Roblox/rocale-cli` · Open Cloud Luau Execution reference · DevForum Studio-MCP update threads (video capture, save_place, Open Cloud invoke, background playtests)
- Kits: `JashanMaan28/roblox-agent-kit` · `m4bwav/roblox-agent` · `WojciechJelen/roblox-dev-kit` (macOS/Linux only — Windows stubs) · `scenario-labs/skills` (roblox-tooling/expert) · `0CE4NS/claude-roblox-gamedev-kit` · `Be1l-ai/roblox-template` · `LeniLilac/roblox-port-template` · `aduermael/robld`
- Model: Lyceum GLM-5.3-Flash specs page · Parasail GLM-5.3-vs-Flash cost analysis · DataCamp/Lambda benchmarks · Anthropic GLM-5.3 capability report · requesty cost-per-solve table
