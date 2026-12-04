---
type: Decision
title: Per-player persistent city for v1 (pending lock)
description: "Superseded: the per-player private city was the interim recommendation before the user locked the persistent shared city (ADR-003). Shared-city rivalry is v1, not post-v1"
tags: [architecture, persistence]
resource: docs/adr/003-persistent-shared-city.md
timestamp: "2026-12-01T18:00:27.253Z"
---

# Per-player persistent city for v1 (pending lock)

**Superseded.** This was the interim recommendation — each player gets a private persisted city rather than a shared-world architecture, because the then-locked decisions (real-time clock, offline settlement, fairness, permit gate) were per-player-shaped.

The user has since locked the opposite in [ADR-003: persistent shared city, 100 players max](./adr-003-persistent-shared-city-100-players-max.md): one persistent shared city with MT-faithful rivalry is v1 scope. Kept as a decision record of the recommendation trail; do not rely on its direction.
