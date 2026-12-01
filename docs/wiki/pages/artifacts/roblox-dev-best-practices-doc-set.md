---
type: Artifact
title: Roblox Dev Best-Practices Doc Set
description: "Artifact: extracted best-practices documentation for professional-level Roblox game building."
tags: [roblox, best-practices, documentation, artifact]
timestamp: "2026-12-01T17:33:48.552Z"
---

# Roblox Dev Best-Practices Doc Set

Artifact: extracted best-practices documentation for professional-level Roblox game building.

## What it documents

- Source: the five repos listed in `docs/repos/repos.md` — all five were cloned and read on 2026-12-01
- Practices extracted with evidence (file path + snippet + rationale) from `rojo-rbx/desert-bus-2077` (official Rojo ecosystem demo) and `MaximumADHD/Super-Nostalgia-Zone` (shipped game, 218 files)
- Study guidance for the two .rbxl archives and a malware case study for `pogogt12/slime-tycoon-forge` (see [slime-tycoon-forge-is-malware-bait](./slime-tycoon-forge-is-malware-bait.md) learning) — no practices were extracted from it

## Structure

- `README.md` — index, source map with trust ratings, fit with project stack (Rokit/Wally/Rojo)
- `01-project-structure-and-toolchain.md` — pinned toolchain manifests, repo→DataModel mapping, property pinning, `$ignoreUnknownInstances`, folder-as-script, rbxmx/.model.json assets
- `02-code-architecture.md` — ServerSession/ClientSession pattern, server-authoritative sim, GameConstants with IsStudio test mode, one-script-per-feature, runtime generation with cache/debounce/tags, PlayerDataStore atomic updates, self-locking modules, Roact session-store UI
- `03-networking.md` — typed ApiSpec (t-validated named args), remote generation with both-end validation, fail-fast contracts, AllPlayers sentinel, gateway pattern, server identity/ownership checks, FilteringEnabled enforcement
- `04-quality-ci-and-deploy.md` — CI deploy via pinned tools + secret cookie, multi-build publishing (place + module assets), build-watch+serve dev loop, debug flags, git hygiene, licensing
- `05-study-corpora-and-vetting.md` — using the archives safely, slime-tycoon-forge case study, repo vetting checklist

## Details

- **Location**: `docs/roblox-dev/` (6 markdown files, ~880 lines)
- **Format**: Markdown; every practice cites its source file
- Generated from: shallow clones of the 5 repos.md repos, read in full on 2026-12-01
- Aligns with the chosen stack in [roblox-agent-stack-chosen-around-roblox-agent-kit-on-windows](./roblox-agent-stack-chosen-around-roblox-agent-kit-on-windows.md) (Foreman→Rokit, submodules→Wally mappings noted per practice)
