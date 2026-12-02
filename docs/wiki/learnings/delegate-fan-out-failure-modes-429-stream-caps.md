---
type: Learning
title: "Delegate fan-out failure modes: 429 stream caps, silent no-op runs, trusting builder reports"
description: "Four failure modes hit while fan-out-building LeonTycoon round 1→2 (E:\roblox.game), each with a working recovery:"
tags: [leon-tycoon, delegation, failure-modes, process]
timestamp: "2026-12-02T05:30:27.728Z"
---

# Delegate fan-out failure modes: 429 stream caps, silent no-op runs, trusting builder reports

Four failure modes hit while fan-out-building LeonTycoon round 1→2 (E:\roblox.game), each with a working recovery:

1. **Provider stream cap (429)**: wideband model allows only ~1-2 concurrent streams; a 7-way parallel delegate fan-out got 6× `429 Your stream is busy` mid-flight, leaving HALF-EDITED files on disk (spec parse errors, a mid-refactor LightingSystem). Recovery: run the gate to find damage, repair the partial files inline (they were often 90% done), then re-run remaining tasks SEQUENTIALLY (delegate chain or one sync call each). For this setup: parallel builder fan-outs >2 tasks risk 429s; chain when in doubt.

2. **Silent no-op builder runs**: twice a builder's final message was just "I'll start by reading..." with zero edits (V6 plaza round 1, F-Life round 2). Detect by grepping for the expected markers in the target files (e.g. `grep -c planFor src/shared/BuildingKit.luau`) rather than trusting completion reports. Recovery: retry once; if it no-ops again, implement inline (both pieces were done faster inline than a third delegation round).

3. **Builder claims ≠ reality**: round-1 builders reported gate-green full success while the in-engine reality was broken (lighting crash the critic caught). The gate cannot catch runtime-only breaks. Always pair builder claims with a Studio playtest critic.

4. **Verification marker list** for the leon-tycoon visual wave: `planFor`/`facadeYaw` in BuildingKit, `OwnerCarpet` in WorldGenPlan+CitySystem, `timeOffset` in CityLife+LightingSystem (must re-read per tick), `avenueCarRoutes` in LifePlan, `props` boot print in PlazaSystem, `park blocks are protected` in BusinessLogic+QACommandSet.
