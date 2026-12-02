---
type: Artifact
title: LeonTycoon game (universe/place wiring)
description: "Live Roblox experience: placeId 130801253090344. Studio session mirrors the repo build (ReplicatedStorage → Shared + Game systems + Packages + Client); M1 core loop playtest-verified in-engine."
tags: [leon-tycoon]
timestamp: "2026-12-01T22:29:42.552Z"
resource: games/leon-tycoon/game.json
---

# LeonTycoon game (universe/place wiring)

Live Roblox experience: placeId 130801253090344 (universe/place ids in `games/leon-tycoon/game.json`). The Studio session mirrors the repo build via Rojo: ReplicatedStorage → Shared (lib) + Game (Catalog, ClockLogic, CityLogic, MarketLogic, BusinessLogic, SettlementLogic, CitySystem, BuildingsSystem, CityLife, …) + Packages (wally) + Client.

Status (2026-12-01, evening): server spine (7 systems in boot order), runtime world generation (2,373 parts — 48 blocks / 2,352 slabs / roads / canal / bridges / plaza), v1 UI (HUD + My Business panel) and the M1 core loop **verified in a live Studio playtest** (settlement streak 7,800 → 7,900 → 8,000, spec fixture bit-exact); an independent vision judge accepted the city blockout 6/6. 119 headless specs green.

Pending: cloud publish of the running build (blocked by the Studio edit lock), "Studio Access to API Services" for real DataStore sessions (in-memory fallback active), M2 progression, M3 content/FTUE.
