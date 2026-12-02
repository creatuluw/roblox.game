---
type: Learning
title: LeonTycoon scaffold maps to tycoon recipe with heavy ADR overrides
description: "`games/leon-tycoon` uses the management-station tycoon recipe (Retail/Restaurant Tycoon 2 style with NPC customers), but 16 pre-existing ADRs override it: share"
tags: [leon-tycoon, tycoon-recipe, adr]
resource: games/leon-tycoon/design/DECISIONS.md
timestamp: "2026-12-02T01:31:38.789Z"
---

# LeonTycoon scaffold maps to tycoon recipe with heavy ADR overrides

`games/leon-tycoon` uses the management-station tycoon recipe (Retail/Restaurant Tycoon 2 style with NPC customers), but 16 pre-existing ADRs override it: shared city, real-time clock, cosmetics-only monetization. DECISIONS.md logs 7 explicit recipe overrides so the recipe defaults don't leak into implementation.

**Revision 2026-12-01b** appended a user decision on top of the overrides: ambient city composition is plots-first (~90% empty plots) with ~10% permanent NPC ambience buildings — see the `decisions/leontycoon-plots-first-npc-buildings` concept (pending implementation in WorldGenPlan/WorldGen/CityLogic).
