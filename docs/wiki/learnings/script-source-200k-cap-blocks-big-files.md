---
type: Learning
title: Script.Source 200k cap blocks big files
description: "**Roblox hard engine cap: `Script.Source` / `ModuleScript.Source` cannot be assigned a string ≥ 200,000 characters.** Error: "Unable to assign property Source. "
tags: [rojo, studio-mcp, source-limit, leon-tycoon]
resource: games/leon-tycoon/src/shared/WorldGenPlan.luau
timestamp: "2026-12-03T16:48:23.131Z"
---

# Script.Source 200k cap blocks big files

**Roblox hard engine cap: `Script.Source` / `ModuleScript.Source` cannot be assigned a string ≥ 200,000 characters.** Error: "Unable to assign property Source. Provided string length (215885) is greater than or equal to max length (200000)".

Consequence for the sync procedure ([[byte-exact-studio-sync-without-rojo-hash-diff]]): `games/leon-tycoon/src/shared/WorldGenPlan.luau` is now 215,885 bytes (was 190,815 in Studio), so it cannot be pushed into Studio by a direct `execute_luau` Source write — and **Rojo sets the same property, so Rojo cannot sync it either**. Any source file over ~200 KB must be **split on disk** before it can land in Studio at all.

**RESOLVED 2026-12-03 round-08/09:** WorldGenPlan was split along one seam — `WorldGenPlan.luau` (145,015 bytes) keeps the composition + `plan()`, `WorldGenPlanData.luau` (95,088 bytes) owns the constants, aerial pose maths and every distant-world/street-furniture pass (`buildHorizon`, `buildStreetLamps`, …). Both halves are far under the cap again; the shared contracts are one aliased table (`WorldGenPlan.PALETTE == WorldGenPlanData.PALETTE`), and `tests/world_gen_plan.spec.luau` pins the seam (aliases identical, every cross-seam pass exported, moved-family outputs re-derived through the data half). Watch file size during growth rounds: `wc -c` on the biggest src files before attempting a sync, and split at a named seam rather than truncating.

Known engine limit, not an MCP quirk — DevForum threads: "Increase Script Source property character limit from 200,000", "String too long - Trying to edit source of script". Watch file size during growth rounds; check `wc -c` on the biggest src files before attempting a sync.
