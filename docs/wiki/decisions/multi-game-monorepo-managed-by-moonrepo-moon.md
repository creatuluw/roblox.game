---
type: Decision
title: Multi-game monorepo managed by moonrepo (moon)
description: "moonrepo (moon 2.6.8) as the monorepo manager: games as sibling projects with per-project moon.yml tasks, affected-graph CI via `moon ci`, shared Luau in lib/ via Rojo $path, and tools/new-game.ps1 scaffolding — superseding the roblox-agent-kit stack decision for repo organization"
tags: [monorepo, moonrepo, roblox, architecture]
status: accepted
supersedes: roblox-agent-stack-chosen-agent-kit-windows
resource: .moon/workspace.yml
timestamp: "2026-12-01T17:43:04.462Z"
---

# Multi-game monorepo managed by moonrepo (moon)

## Context

The repo started as a single-game scaffold (one default.project.json at the root) but the goal is building multiple Roblox games on one account from one repository, with one pinned toolchain, one quality gate, and per-game cloud targets.

## The choice

**moonrepo (moon 2.6.8)** as the monorepo manager:

- Workspace: `.moon/workspace.yml` with globs `games/*`, `lib/*`, `tools`
- Per-project `moon.yml` tasks (check/build/test/serve/cloud-publish/cloud-run) delegating to repo-root scripts (`tools/check.cmd <game>`)
- Affected-only CI: `moon ci` in GitHub Actions (setup via moonrepo/setup-moon-action)
- Task caching verified (second identical run = cached)
- New games: `tools/new-game.ps1 <name>` copies games/starter and moon auto-discovers them with zero config edits

**Alternatives rejected:**

- Nx/Turborepo — JS-ecosystem-centric; wrong fit for Luau projects
- Lune hand-rolled orchestrator — works but homegrown: no affected graph, no caching, no project model
- Bazel — massively overkill
- Argon — a Rojo-alternative sync tool, not a monorepo manager

**Structure:** games own their Rojo project, wally deps, design docs, art refs, and a `game.json` manifest (universeId/placeId/testPlaceId) for the one-account Open Cloud setup. `lib/shared/` is mounted into every game as ReplicatedStorage.Shared via Rojo parent-relative `$path` (`"../../lib/shared"` — verified working in Rojo 7.7.1).

## Consequences

- Every game must pass `tools/check.cmd <game>` (or `moon run <game>:check`) — non-zero = not done
- `lib/shared` changes affect all games; `moon run :check` gates everything
- moon v2 schema notes: no `type` field in moon.yml; task option is `runFromWorkspaceRoot: true`; cmd-script args need backslashes
- Rokit shims resolve from any repo subdir (walk-up to root rokit.toml — verified)
