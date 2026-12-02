---
type: Learning
title: GLM-5.3-Flash agent profile and its Roblox tooling implications
description: Research findings (Dec 2026) on what GLM-5.3-Flash (320B MoE, 18B active, 1M ctx, native vision, ~$0.15-0.20/$0.50 per M tokens, ~45 tok/s) demands from Roblox 
tags: [glm-5.3-flash, roblox, agentic-coding, windows]
resource: docs/research/roblox-agent-stack.md
timestamp: "2026-12-01T17:21:58.001Z"
---

# GLM-5.3-Flash agent profile and its Roblox tooling implications

Research findings (Dec 2026) on what GLM-5.3-Flash (320B MoE, 18B active, 1M ctx, native vision, ~$0.15-0.20/$0.50 per M tokens, ~45 tok/s) demands from Roblox dev tooling:

1. Terminal-Bench 2.1: 84.3 (0.7 behind Opus 4.8) — near-frontier agentic CLI work, so a CLI-gate-driven stack fits it well.
2. Weaker API/world knowledge + tendency to overclaim "done" → replace model knowledge with deterministic gates: selene + luau-lsp (strict, BOTH old and new solver) + stylua + rojo build + Lune tests after every edit; evidence attached to every "done".
3. Roblox docs are agent-ready (llms.txt, per-page Markdown, docs-scoped http_get in Studio MCP) — make docs lookup mandatory before unfamiliar APIs.
4. Cached turn ≈ $0.003 vs ≈ $0.009 uncached; keep AGENTS.md/system prompt stable to hit prompt caching.
5. Parallelize cheap work (lint/types/tests via Foreman workers), serialize Studio playtests (one visible Studio window; minimized windows screenshot black).
6. Proven long-task endurance (8h task, 20 min human attention — Anthropic report): overnight build-game runs are realistic for a few dollars of spend.

Windows gotchas that shaped the chosen stack: roblox-dev-kit has Windows stubs only (rejected as primary); Studio mcp.bat hardcodes a version and breaks on update → use a newest-version-resolving wrapper .cmd; use junctions not symlinks for skills in ~/.agents/skills/; Rokit shims only resolve inside a rokit.toml folder.
