---
type: Decision
title: "Real-time 1:1 time model (ADR-001)"
description: "The game clock runs 1:1 with real time: one game day = 24 real hours. Consequences locked into `docs/adr/0001-time-model-real-time.md`: the 3-day profit streak "
tags: [design, time]
resource: docs/adr/0001-time-model-real-time.md
timestamp: "2026-12-01T17:55:30.372Z"
---

# Real-time 1:1 time model (ADR-001)

The game clock runs 1:1 with real time: one game day = 24 real hours. Consequences locked into `docs/adr/0001-time-model-real-time.md`: the 3-day profit streak goal spans real calendar days, daily settlement runs on the real clock, and the city must persist across sessions.
