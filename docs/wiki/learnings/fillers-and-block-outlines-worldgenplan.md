---
type: Learning
title: "Fillers and block outlines: WorldGenPlan emits the dense city, FillerClear swaps them on purchase"
description: "Zoomed-out fidelity (MT reference look) is produced by **two pure-plan additions** in `WorldGenPlan.plan()`, not by new server systems:"
tags: [leon-tycoon, worldgen, city-map, ui]
timestamp: "2026-12-01T22:27:51.786Z"
---

# Fillers and block outlines: WorldGenPlan emits the dense city, FillerClear swaps them on purchase

Zoomed-out fidelity (MT reference look) is produced by **two pure-plan additions** in `WorldGenPlan.plan()`, not by new server systems:

- **Fillers** — 2 parts per sellable slab (body `Filler_<slabId>` 7 x h x 7 with h = 8 + (hash(slabId) % 13), roof `Filler_<slabId>_Roof` 7.4 x 0.5 x 7.4), tag `Filler`. Skipped on the 2x2 central park (`layout.isParkCenter`, rows 3-4 / cols 4-5) and within 20 studs of the city centre (plaza pad). Totals: **2,156 buildings / 4,312 parts**.
- **Block outlines** — one `BlockOutline_<blockId>` 56 x 0.15 x 56 plate per block at y 2.2, material Neon, Transparency 0.75, tinted by district stars (1 teal #2E8B8B, 2 yellow #D9A441, 3 green #5A8F4C, 4 purple #8B4B8B, 5 red #B5482F). Totals: **48**.
- Plan total is now **6,733 parts** (2,352 slabs + 16 roads + canal/bridges/plaza + 4,312 fillers + 48 outlines). `plan.meta` gained `fillerCount` (PARTS, not buildings) and `outlineCount`.

Gotchas worth remembering:

1. **Variation without RNG**: `hashOf(id)` is a 31-multiplier polynomial hash with a `% 1000003` modulus (stays inside 2^53 so doubles stay exact). `math.random` anywhere would break the "same city on every server" invariant and the determinism spec.
2. **`PartSpec.transparency` is load-bearing**: WorldGen applies it and sets `CanCollide = transparency == 0`, so a transparent plan part can never block citizens/characters. Outlines rely on this.
3. **`CityLayout` structural type needs full-shape mirrors**: `districtData: (id) -> DistrictInfo?` had to duplicate CityLogic.DistrictData's fields exactly (id/stars/slabPrice/bandMix). A narrower `{ stars: number }?` is rejected by luau-lsp strict — function return types are not width-subtyped here.
4. **Purchase swap**: `BusinessSystem` calls `FillerClear.clearSlab(slabId)` (pcall'd, cosmetic) after `BuildingsSystem.placeBusiness`, and again in `restoreBusinesses` so a rejoin does not draw a building inside its filler. Fillers are found by name prefix in `Workspace.City` — no state to keep in sync.
5. **2D map mirrors the 3D palette**: `src/client/ui/CityMap.luau` builds 8x6 tiles from `CityLogic.districtForBlock`/`districtData` (so map and world cannot drift), 140 px HUD minimap + full-screen card, white dots for owned slabs (tracked from `CitySync.slabs` / `CityBuySlabReply`) and gold dots for businesses.
