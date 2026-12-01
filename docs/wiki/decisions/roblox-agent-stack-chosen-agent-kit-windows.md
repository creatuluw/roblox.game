---
type: Decision
title: Roblox agent stack chosen around roblox-agent-kit on Windows
description: Selected **`roblox-agent-kit` (JashanMaan28)** as the primary pipeline — the only full kit tested on Windows 11 (41 skills, `build-game` pitch→launch with evide
tags: [roblox, agents, windows, toolchain]
resource: docs/research/roblox-agent-stack.md
timestamp: "2026-12-01T17:22:20.560Z"
---

# Roblox agent stack chosen around roblox-agent-kit on Windows

Selected **`roblox-agent-kit` (JashanMaan28)** as the primary pipeline — the only full kit tested on Windows 11 (41 skills, `build-game` pitch→launch with evidence gates, independent screenshot judge). **`roblox-dev-kit` is rejected as base despite official pi support: its Windows paths are stubs — its skills work but its installer doesn't.**

Safety layer: `m4bwav/roblox-agent` (5 evergreen skills, junction install, `rbx_check.py` lint+types+build+test in one ~3s JSON report, `rbx_cloud.py` that refuses live publish). Toolchain pinned via Rokit (Rojo/Wally/Selene/StyLua/luau-lsp/Lune/Asphalt) — the gate-driven toolchain is what makes GLM-5.3-Flash viable without needing to 'know' Luau.
