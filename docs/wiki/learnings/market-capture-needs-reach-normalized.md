---
type: Learning
title: Market capture needs reach-normalized demand; Open Cloud uploads conflict with open Studio
description: "Two verified findings while building LeonTycoon's economy engine:"
tags: [leon-tycoon, market-model, open-cloud, gotchas]
resource: games/leon-tycoon/src/shared/MarketLogic.luau
timestamp: "2026-12-01T20:02:57.194Z"
---

# Market capture needs reach-normalized demand; Open Cloud uploads conflict with open Studio

Two verified findings while building LeonTycoon's economy engine:

1. **Market capture model (decided + implemented in games/leon-tycoon/src/shared/MarketLogic.luau):** distance decay must attenuate REACHABLE DEMAND (absolute multiplier on the pool a shop can serve), NOT just the relative competition weight. First implementation applied decay only inside competition weights — a lone far shop still captured ~96% of a 1000-unit pool because the +1 unrealized-demand denominator barely dents a solo capture. Correct form: captured = pool * reach(i,d) * baseWeight_i / (Σ_j reach_j*baseWeight_j + 1), where reach = Σ_b bandPop_b * decay(dist,b) * prestigeMatch(b,stars) / pop_d (normalized 0..1), decay halves per 2 blocks, zero at 6 (8 for low band). Lodging special case: tourists are unbanded and concentrated at the Docks rail station — reach = 1, lodging demand lives only in the NIGHT pool. Citizens contribute identical DEMAND_UNITS to both day and night pools (v1 simplification). The +1 in the denominator implements ADR-009 pooled competition: more shops thin shares instead of growing demand.

2. **Open Cloud Saved upload conflicts ("Server is busy", code Conflict) while the place is actively held open in Studio.** Engine Luau Execution (run) works fine against the last published version while Studio is open; only version uploads conflict. Smoke-test against the live version correctly detects a stale build (engine_smoke.luau asserts ReplicatedStorage.Shared exists) — a useful pre-check that the pipeline itself works before fighting upload locks. Fix: close/save the place in Studio (or retry later), then re-publish.
