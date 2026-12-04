---
type: Learning
title: Day/night cycle is a gameplay signal, ruling out static lighting bakes
description: Because the game uses a real-time 24h clock with business hours as literal mechanics (9–17 / 18–24), a fixed golden-hour lighting bake would hide an actual game
tags: [graphics, design]
resource: games/leon-tycoon/src/server/systems/LightingSystem.luau
timestamp: "2026-12-04T00:02:22.061Z"
---

# Day/night cycle is a gameplay signal, ruling out static lighting bakes

Because the game uses a real-time 24h clock with business hours as literal mechanics (9–17 / 18–24), a fixed golden-hour lighting bake would hide an actual gameplay signal. Visual direction must support dynamic day/night tied to the clock. Graphics option B (Future lighting, PBR, stylized-realistic) recommended to match the Fortnite-reference bar and give cosmetics value.

**Refresh (2026-12-02, source-verified):** the user then explicitly rejected any custom golden-hour grade — `GOLDEN_TINT_STRENGTH = 0` in LightingSystem, normal MT-style neutral daylight + standard Roblox patterns (refs are neutral bright daylight); the `warmthAt` plumbing stays for HUD only. Also worth knowing: `Lighting.Technology` is RobloxScriptSecurity and is never read (a read raises); LightingSystem builds Atmosphere/Bloom/Sky FIRST so no optional knob can leave the place without a sky, and every clock read adds `QACommands.state.timeOffset` so a tester can force any hour.

**Round-08 night pass (2026-12-03, source-verified):** WorldGenPlan now places 44 brass street lamps on the roads (tag `StreetLamp`, one `WorldGenPlan.STREET_LAMP` contract shared with tests/world_gen_plan.spec.luau); on every night-bucket change the night pass flips every tagged globe to Neon + enables its PointLight (`[LightingSystem] street lamps ON/OFF (N)`), and the night palette floor was lifted (ambient RGB(38,48,66), exposure 0.55) so lit windows and lamp pools read against the sky at 500-1,000 studs. The GOLDEN_TINT_STRENGTH = 0, never-read Technology, rig-first boot order and live timeOffset claims above all still hold (as of the round-08 pass; the 38,48,66 floor number itself was later superseded — see below).

**Verified/updated 2026-12-04:** `GOLDEN_TINT_STRENGTH = 0`, exposure 0.55, never-read `Technology` and the live timeOffset all still hold, but the round-08 ambient floor RGB(38,48,66) was superseded by the round-10 night aerial pass (A3): the night palette now reads its floors from `WorldGenPlan.NIGHT_GLOW` — ambient 48,60,82 / outdoor 54,68,92. Read the NIGHT_GLOW contract for current numbers, not the older constant.
