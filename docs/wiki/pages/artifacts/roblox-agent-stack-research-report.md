---
type: Artifact
title: Roblox Agent Stack Research Report
description: Deep-research deliverable defining the recommended CLIs, MCP servers, and skills for building Roblox games with GLM-5.3-Flash-class models in the pi harness on 
tags: [research, roblox, tooling, setup]
timestamp: "2026-12-01T17:21:52.575Z"
---

# Roblox Agent Stack Research Report

Deep-research deliverable defining the recommended CLIs, MCP servers, and skills for building Roblox games with GLM-5.3-Flash-class models in the pi harness on Windows.

## What it documents

- **Format**: Markdown research report with install checklist (`docs/research/roblox-agent-stack.md`)
- Generated from: web research (Dec 2026) across official Roblox docs/plugin, roblox-agent-kit, m4bwav/roblox-agent, scenario-labs skills, roblox-dev-kit, robld, GLM-5.3-Flash benchmark sources

## Key conclusions

- Primary kit: **roblox-agent-kit** (JashanMaan28) — the only full pipeline tested on Windows 11 (41 skills, build-game evidence pipeline, screenshot judge)
- Safety layer: **m4bwav/roblox-agent** evergreen skills + rbx_check.py/rbx_cloud.py
- Deep procedures reference: scenario-labs roblox-tooling/expert
- MCPs: official **Roblox Studio MCP** (via newest-version wrapper .cmd on Windows), roblox-cloud MCP, official Blender MCP
- Toolchain: Rokit-pinned Rojo/Wally/Selene/StyLua/luau-lsp/Lune/Asphalt
- roblox-dev-kit rejected as primary (Windows paths are stubs only)
- GLM-5.3-Flash implications: deterministic gates > model knowledge; both-solver type checks; evidence-based done; vision-agent screenshot judging; parallel Foreman workers, serialized Studio playtests

## Relationships

- Related concept: [glm-5-3-flash-agent-profile-roblox-tooling](../../learnings/glm-5-3-flash-agent-profile-roblox-tooling.md)
