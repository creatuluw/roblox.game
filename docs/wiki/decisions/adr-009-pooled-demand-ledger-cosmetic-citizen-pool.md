---
type: Decision
title: "ADR-009: Pooled demand ledger + cosmetic citizen pool"
description: "Major architecture decision locked: a pooled demand ledger engine plus a cosmetic citizen pool for MT-style crowd feel. Budget caps: ≤400 people and ≤120 cars o"
tags: [architecture, economy, crowds, adr-009]
resource: docs/adr/009-hybrid-demand-simulation.md
timestamp: "2026-12-01T18:26:29.957Z"
---

# ADR-009: Pooled demand ledger + cosmetic citizen pool

Major architecture decision locked: a pooled demand ledger engine plus a cosmetic citizen pool for MT-style crowd feel. Budget caps: ≤400 people and ≤120 cars on screen. Crowds are pure functions of game state, so replays stay deterministic/identical.
