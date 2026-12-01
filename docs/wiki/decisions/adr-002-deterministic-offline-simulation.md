---
type: Decision
title: "ADR-002: Deterministic offline simulation"
description: City simulation is fully deterministic and seed-replayable; offline time is settled server-authoritatively on rejoin via chunked catch-up ticks. Offline yields 
tags: [architecture, offline, economy]
resource: docs/adr/002-offline-deterministic-simulation.md
timestamp: "2026-12-01T18:00:27.245Z"
---

# ADR-002: Deterministic offline simulation

City simulation is fully deterministic and seed-replayable; offline time is settled server-authoritatively on rejoin via chunked catch-up ticks. Offline yields must be identical to in-session yields (fairness rule).
