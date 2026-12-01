---
okf_version: "0.2"
---

<!-- wiki-memory:start -->
# Memory — the live contract

Auto-generated digest of the most recent conventions, decisions, rules and
development patterns, plus architecture and global patterns — newest first.
The actual files live in the wiki subfolders; follow the links (clickable in /wiki).
Regenerated on every wiki write and on wiki_mark_synced. Generated 2026-12-01T17:43:40.507Z.

## Recent Decisions

- [Multi-game monorepo with moonrepo manager](decisions/multi-game-monorepo-with-moonrepo-manager.md) — Pivoted from single-game repo to a true multi-game monorepo: moon (moonrepo) as polyglot task manager with affected-graph CI and caching, ga… (2026-12-01)
- [Multi-game monorepo managed by moonrepo (moon)](decisions/multi-game-monorepo-managed-by-moonrepo-moon.md) — Context (2026-12-01)
- [Roblox agent stack chosen around roblox-agent-kit on Windows](decisions/roblox-agent-stack-chosen-around-roblox-agent-kit-on-windows.md) — Selected **`roblox-agent-kit` (JashanMaan28)** as the primary pipeline — the only full kit tested on Windows 11 (41 skills, `build-game` pit… (2026-12-01)

## Active Rules

- [Gates must fail loudly on zero tests](rules/gates-must-fail-loudly-on-zero-tests.md) — A silent 0-tests-passed gate run is worse than a red gate — it proves nothing. Evidence: the spec runner initially reported green with 0 tes… (2026-12-01)

## Recent Learnings — development patterns

- [rokit add has no non-interactive trust prompt](learnings/rokit-add-has-no-non-interactive-trust-prompt.md) — `rokit add` requires an interactive y/N trust confirmation with no flag to skip it, so tools like asphalt must be installed manually (docume… (2026-12-01)
- [Rojo 7.7.1 doesn't support $optional](learnings/rojo-7-7-1-doesn-t-support-optional.md) — The Rojo project schema in 7.7.1 rejects both `$optional` and `optional` fields — plain `$path` entries work. Also fresh clones need `wally … (2026-12-01)
- [Lune require + luau.load gotchas](learnings/lune-require-luau-load-gotchas.md) — In Lune, `require` is compiler-injected and cannot be passed into a `luau.load` chunk's environment (empty env by default). `process.cwd` is… (2026-12-01)
- [selene exclusion machinery is unreliable for defs files](learnings/selene-exclusion-machinery-is-unreliable-for-defs-files.md) — Selene's top-level `exclude` array and glob patterns failed to match the `declare`-syntax definitions file, and `[files]` table syntax didn'… (2026-12-01)
- [moon v2 schema changes from v1](learnings/moon-v2-schema-changes-from-v1.md) — moonrepo 2.x dropped the `type` field from `moon.yml` project configs, and task `runFrom` paths became the boolean `runFromWorkspaceRoot: tr… (2026-12-01)
- [Monorepo wiring gotchas: Lune require, moon v2 schema, Rokit walk-up, Rojo parent paths](learnings/monorepo-wiring-gotchas-lune-require-moon-v2-schema-rokit-wa.md) — Verified-on-machine findings while wiring the multi-game Roblox monorepo (Windows, moon 2.6.8, Rokit 1.2.0, Lune 0.11.0, Rojo 7.7.1): (2026-12-01)
- [repos.md is a URL index, not a practices doc](learnings/repos-md-is-a-url-index-not-a-practices-doc.md) — `docs/repos/repos.md` contains only five repo URLs, not extracted practices. Extracting professional Roblox patterns requires cloning and re… (2026-12-01)
- [slime-tycoon-forge repo is malware bait](learnings/slime-tycoon-forge-repo-is-malware-bait.md) — `pogogt12/slime-tycoon-forge` is not a Roblox project: it contains zero Luau source. Its polished README advertises a "Viscosity engine" wit… (2026-12-01)
- [slime-tycoon-forge repo is malware bait, not a Roblox engine](learnings/slime-tycoon-forge-repo-is-malware-bait-not-a-roblox-engine.md) — While vetting the reference repos in docs/repos/repos.md (cloned 2026-12-01), `pogogt12/slime-tycoon-forge` was confirmed to be fake/malicio… (2026-12-01)
- [Studio's MCP mcp.bat breaks on every Studio update](learnings/studio-s-mcp-mcp-bat-breaks-on-every-studio-update.md) — The official Roblox Studio MCP server's `mcp.bat` launcher breaks every time Studio updates. The fix is a stable wrapper script: register it… (2026-12-01)
- [GLM-5.3-Flash agent profile and its Roblox tooling implications](learnings/glm-5-3-flash-agent-profile-and-its-roblox-tooling-implicati.md) — Research findings (Dec 2026) on what GLM-5.3-Flash (320B MoE, 18B active, 1M ctx, native vision, ~$0.15-0.20/$0.50 per M tokens, ~45 tok/s) … (2026-12-01)

## Architecture

- [File tree](architecture/file-tree.md) — Complete project file listing with per-file descriptions. (2026-12-01)

<!-- wiki-memory:end -->
