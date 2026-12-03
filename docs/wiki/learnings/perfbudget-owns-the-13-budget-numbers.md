---
type: Learning
title: PerfBudget owns the §13 budget numbers
description: **`games/leon-tycoon/src/shared/PerfBudget.luau` is the ONE place the §13 technical budget exists** (new in round-09). Previously the numbers were quoted in fou
tags: [leon-tycoon, perf, budget, round-09]
resource: games/leon-tycoon/src/shared/PerfBudget.luau
timestamp: "2026-12-03T16:48:49.784Z"
---

# PerfBudget owns the §13 budget numbers

**`games/leon-tycoon/src/shared/PerfBudget.luau` is the ONE place the §13 technical budget exists** (new in round-09). Previously the numbers were quoted in four places — GAME_SPEC prose, a comment in `WorldGenPlan.planCapacity`, `PerfGuard.WORLD_PART_BUDGET`, and a critic's memory — four chances to drift; `tests/perf_budget.spec.luau` now pins every number and format headless.

The numbers: `WORLD_PARTS = 61152` (2,352 slabs × 26 parts plan capacity), `INSTANCE_MULTIPLIER = 4` (the bound §13 never wrote down — a measured playtest showed **4.19 instances per part** (19,903 parts / 83,360 instances) because each named plate carries a SurfaceGui+Label, each shop tag a BillboardGui+Label, each business a Model, each lamp a PointLight; 4.19 = 4.7% deliberately-over verdict so the surplus is a visible per-round metric, and a bound of 5 would have hidden it), `DESKTOP_FPS = 55`, `PHONE_FPS = 30` (390×844), `MEMORY_MB = 600`, `LIFE_CAPS = {400 people, 120 cars, 6 buses}` (spec asserts these agree with LifePlan.LIMITS), `STREAMING_RADIUS = 1000` studs, `TOP_CLASSES = 8`, fixed `BUCKETS = part/ui/logic/other` classification.

**Injection gotcha:** `PerfGuard` must stay loadable with no engine and no `require` (its spec `luau.load`s it from disk), so it does NOT require PerfBudget — `PerfGuardBoot.client.luau` requires it from `ReplicatedStorage.Game.PerfBudget` and injects it as `StartDeps.budget`. `PerfGuard.auditReport(world, budget?, streaming, memMb)` is the pure seam: with `budget == nil` it prints the legacy two lines + parts warning; with a budget it prints the §13 verdict, top-8 class breakdown, part/ui/logic/other fold, streaming radius vs the 1,000-stud target, fps/memory targets, and a warning for EVERY broken bound (parts AND instances).
