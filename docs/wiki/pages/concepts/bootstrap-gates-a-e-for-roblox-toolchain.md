---
type: Concept
title: Bootstrap gates A–E for Roblox toolchain
description: "Human-in-the-loop checkpoints required before the Roblox pipeline is fully wired: (A) Studio sign-in, (B) enable Studio as MCP server via Assistant → ⋯ → Manage"
tags: [setup, roblox, gates]
timestamp: "2026-12-01T17:52:31.691Z"
---

# Bootstrap gates A–E for Roblox toolchain

Human-in-the-loop checkpoints required before the Roblox pipeline is fully wired: (A) Studio sign-in, (B) enable Studio as MCP server via Assistant → ⋯ → Manage MCP Servers, (C) create Open Cloud API key at create.roblox.com/dashboard/credentials with `universe-places:write` + `universe.place.luau-execution-session:write` scopes (plus assets read/write for Asphalt), stored in `ROBLOX_API_KEY` user env var, (D) rokit trust prompt for asphalt, (E) publish experience and capture universe + place IDs for `games/starter/game.json`.
