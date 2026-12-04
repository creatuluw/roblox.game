---
type: Learning
title: Day/night cycle is a gameplay signal, ruling out static lighting bakes
description: Because the game uses a real-time 24h clock with business hours as literal mechanics (9–17 / 18–24), a fixed golden-hour lighting bake would hide an actual game
tags: [graphics, design]
resource: games/leon-tycoon/src/server/systems/LightingSystem.luau
resource: games/leon-tycoon/src/server/systems/LightingSystem.luau
timestamp: "2026-12-04T05:15:10.651Z"
---

# Day/night cycle is a gameplay signal, ruling out static lighting bakes

Because the game uses a real-time 24h clock with business hours as literal mechanics (9–17 / 18–24), a fixed golden-hour lighting bake would hide an actual gameplay signal. Visual direction must support dynamic day/night tied to the clock. Graphics option B (Future lighting, PBR, stylized-realistic) recommended to match the Fortnite-reference bar and give cosmetics value.

**Refresh (2026-12-02, source-verified):** the user then explicitly rejected any custom golden-hour grade — `GOLDEN_TINT_STRENGTH = 0` in LightingSystem, normal MT-style neutral daylight + standard Roblox patterns (refs are neutral bright daylight); the `warmthAt` plumbing stays for HUD only. Also worth knowing: `Lighting.Technology` is RobloxScriptSecurity and is never read (a read raises); LightingSystem builds Atmosphere/Bloom/Sky FIRST so no optional knob can leave the place without a sky, and every clock read adds `QACommands.state.timeOffset` so a tester can force any hour.

**Round-08 night pass (2026-12-03, source-verified):** WorldGenPlan now places 44 brass street lamps on the roads (tag `StreetLamp`, one `WorldGenPlan.STREET_LAMP` contract shared with tests/world_gen_plan.spec.luau); on every night-bucket change the night pass flips every tagged globe to Neon + enables its PointLight (`[LightingSystem] street lamps ON/OFF (N)`), and the night palette floor was lifted (ambient RGB(38,48,66), exposure 0.55) so lit windows and lamp pools read against the sky at 500-1,000 studs. The GOLDEN_TINT_STRENGTH = 0, never-read Technology, rig-first boot order and live timeOffset claims above all still hold (as of the round-08 pass; the 38,48,66 floor number itself was later superseded — see below).

**Verified/updated 2026-12-04:** `GOLDEN_TINT_STRENGTH = 0`, exposure 0.55, never-read `Technology` and the live timeOffset all still hold, but the round-08 ambient floor RGB(38,48,66) was superseded by the round-10 night aerial pass (A3): the night palette now reads its floors from `WorldGenPlan.NIGHT_GLOW` — ambient 48,60,82 / outdoor 54,68,92. Read the NIGHT_GLOW contract for current numbers, not the older constant.

**Round-13 verified (2026-12-04, source-verified):** all of the above still holds. Two round-13 changes to cite correctly: (1) the dusk ramp was compressed inside `ClockLogic.darknessAt` — darkness 0 through 17:00, 0.5 at 17:30 (`DUSK_HALF_DARKNESS`), then 0.5 → 1 over 17:30–18:00, full dark for the whole 18:00–06:00 window (anchors: darkness(16:45)=0, darkness(17:40)≈0.63); LightingSystem follows for free because every palette input, the sky grade and the exposure blend on that one number, the lamp/glow passes still flip on the 18:00 `night` bucket, and the boot prints `ClockLogic.duskEvidenceLine()` so a playtest log states the curve the build actually runs. (2) The night sky grade moved again — `NightSkyGrade.NIGHT` is now density 0.22, glare 0.03, haze 1.2, starCount 2400; read NightSkyGrade, not the older round-12 header constants. The `setupRig()` guard still re-affirms the NIGHT_GLOW floors (48,60,82 / 54,68,92) and warns on drift.
