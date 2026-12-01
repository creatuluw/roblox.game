---
type: Decision
title: "ADR-007: streak reset + declining state + whole-player insolvency"
description: "Locked design decisions: hard reset on a loss day (no decay of winning streaks), declining businesses decay instead of being evicted, and forced loss applies on"
tags: [adr, economy, bankruptcy]
resource: docs/adr/007-streak-reset-decay-insolvency.md
timestamp: "2026-12-01T18:20:38.566Z"
---

# ADR-007: streak reset + declining state + whole-player insolvency

Locked design decisions: hard reset on a loss day (no decay of winning streaks), declining businesses decay instead of being evicted, and forced loss applies only at whole-player insolvency (MT's actual bankruptcy rule), not per-business.
