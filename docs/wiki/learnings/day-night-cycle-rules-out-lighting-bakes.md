---
type: Learning
title: Day/night cycle is a gameplay signal, ruling out static lighting bakes
description: Because the game uses a real-time 24h clock with business hours as literal mechanics (9–17 / 18–24), a fixed golden-hour lighting bake would hide an actual game
tags: [graphics, design]
resource: games/leon-tycoon/src/server/systems/LightingSystem.luau
timestamp: "2026-12-01T18:57:48.125Z"
---

# Day/night cycle is a gameplay signal, ruling out static lighting bakes

Because the game uses a real-time 24h clock with business hours as literal mechanics (9–17 / 18–24), a fixed golden-hour lighting bake would hide an actual gameplay signal. Visual direction must support dynamic day/night tied to the clock. Graphics option B (Future lighting, PBR, stylized-realistic) recommended to match the Fortnite-reference bar and give cosmetics value.

**Refresh (2026-12-02, source-verified):** the user then explicitly rejected any custom golden-hour grade — `GOLDEN_TINT_STRENGTH = 0` in LightingSystem, normal MT-style neutral daylight + standard Roblox patterns (refs are neutral bright daylight); the `warmthAt` plumbing stays for HUD only. Also worth knowing: `Lighting.Technology` is RobloxScriptSecurity and is never read (a read raises); LightingSystem builds Atmosphere/Bloom/Sky FIRST so no optional knob can leave the place without a sky, and every clock read adds `QACommands.state.timeOffset` so a tester can force any hour.
