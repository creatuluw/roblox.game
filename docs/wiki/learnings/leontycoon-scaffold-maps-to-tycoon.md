---
type: Learning
title: LeonTycoon scaffold maps to tycoon recipe with heavy ADR overrides
description: "`games/leon-tycoon` uses the management-station tycoon recipe (Retail/Restaurant Tycoon 2 style with NPC customers), but 16 pre-existing ADRs override it: share"
tags: [leon-tycoon, tycoon-recipe, adr]
timestamp: "2026-12-01T19:15:27.714Z"
---

# LeonTycoon scaffold maps to tycoon recipe with heavy ADR overrides

`games/leon-tycoon` uses the management-station tycoon recipe (Retail/Restaurant Tycoon 2 style with NPC customers), but 16 pre-existing ADRs override it: shared city, real-time clock, cosmetics-only monetization. DECISIONS.md logs 7 explicit recipe overrides so the recipe defaults don't leak into implementation.
