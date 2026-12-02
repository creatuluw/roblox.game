---
type: Learning
title: Internal acceleratable clock for testing
description: Alongside real-time production behavior, the sim carries an internal acceleratable clock so the full daily loop can be tested in Studio (a day in seconds) witho
tags: [testing, time, qa, lty-25]
resource: games/leon-tycoon/src/shared/ClockLogic.luau
timestamp: "2026-12-02T01:31:38.789Z"
---

# Internal acceleratable clock for testing

Alongside real-time production behavior, the sim carries an internal acceleratable clock so the full daily loop can be tested in Studio (a day in seconds) without changing production time behavior.

**Mechanism (verified 2026-12-02):** `QACommands.state.timeOffset` (seconds, ±30 days) is added by EVERY clock consumer to `os.time()` — `Clock.set` / `Clock.advanceMinutes` / `Clock.setTimeOffset` and `Offline.simulate {hours}` all move the whole city, not just one reader (offset range ±30 days) — `SettlementSystem` (settlement grid + catch-up) and `LightingSystem` (sun/day-night) both read it.

**LTY-25 addition:** ClockLogic now also carries the sun mapping the settlement clock shares one source of truth with: sunrise 06:00, noon 12:00, sunset 18:00 (so `sunClockTimeAt` is the identity), golden-hour warmth windows (morning 06→10 peaking 08:00, evening 15:30→18:30 peaking 17:00) and dusk from 16:00 — `LightingSystem` turns these numbers into Roblox Lighting properties, keeping the day/night cycle headless-testable in `tests/clock_logic.spec.luau`.
