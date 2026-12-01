---
type: Artifact
title: CONTEXT.md + ADR 0001–0016 design record
description: "The city-tycoon design interview produced a frozen record: `CONTEXT.md` (glossary + decision index), `docs/adr/0001–0016`, and a research doc. All 16 decisions "
tags: [design, adr, city-tycoon]
timestamp: "2026-12-01T19:08:05.702Z"
---

# CONTEXT.md + ADR 0001–0016 design record

The city-tycoon design interview produced a frozen record: `CONTEXT.md` (glossary + decision index), `docs/adr/0001–0016`, and a research doc. All 16 decisions locked with zero open questions.

Key locks: 1 game day = 24 real hours; deterministic offline sim settled server-side on rejoin; shared city (100 players) via DataStore/MemoryStore; NPC citizens (~400, pooled demand ledger) are the sole revenue source. Deliberately deferred: session structure, era progression, convenience monetization, force-to-auction griefing limits (carried into auction spec).
