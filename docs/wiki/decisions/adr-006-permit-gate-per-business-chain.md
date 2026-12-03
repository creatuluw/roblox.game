---
type: Decision
title: "ADR-006: permit gate is a per-business chain"
description: "Locked: business slot N+1 unlocks only after business N posts 3 consecutive profitable real-time days (net settlement, ADR-005) — each business's own ledger gates the next slot, so empire depth equals the player's worst recent business"
tags: [adr, permits, progression]
timestamp: "2026-12-01T18:58:34.234Z"
resource: docs/adr/006-permit-gate-per-business-chain.md
---

# ADR-006: permit gate is a per-business chain

Business slot N+1 unlocks only after business N posts **3 consecutive profitable real-time days** (net settlement, ADR-005); each business's own daily ledger gates the next slot. Progression is a sequential ladder — a player's empire depth equals their worst recent business.

**Context:** the permit gate had three contested dimensions (profit measure, scope, streak behaviour); for scope the choice was between (A) a per-business chain (MT-faithful ladder) and (B) a portfolio-level gate (any streak anywhere unlocks the next slot). The user chose (A), consistent with the original spec wording and ADR-005's authoritative per-business ledger. This supersedes the earlier pending-reading note.

**Consequences:**

- Business #2 unlocks only after business #1 posts 3 consecutive profitable days; business #3 gates on business #2's own streak — each slot reads only that business's net line, so an earlier business can rot while a newer one still gates the next.
- Every business's **settlement ledger** feeds the gate; the gate is a pure function of that business's daily net-profit history (replayable under ADR-002).
- UI requirement: each business must show its own streak status (e.g. "2/3 profitable days") so the gate is legible per-business, not just per-player.
- Streak-reset harshness is pinned separately by ADR-007 (hard reset on a loss day; declining state; insolvency).
- With a per-business gate, a dead business stops the whole chain — the consequence for chronic loss (ADR-007's decline/sell/refurbish path) determines how a player restarts their ladder.
