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
