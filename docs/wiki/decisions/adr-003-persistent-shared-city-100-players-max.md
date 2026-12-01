---
type: Decision
title: "ADR-003: persistent shared city, 100 players max"
description: "Locked architecture: one persistent shared city supporting up to 100 players per server, MT-faithful cutthroat direction. World state lives server-side via Data"
tags: [architecture, adr-003, multiplayer]
resource: docs/adr/003-persistent-shared-city.md
timestamp: "2026-12-01T18:08:07.112Z"
---

# ADR-003: persistent shared city, 100 players max

Locked architecture: one persistent shared city supporting up to 100 players per server, MT-faithful cutthroat direction. World state lives server-side via DataStore + MemoryStore + MessagingService; the deterministic catch-up sim applies to the whole city so every server converges on a single world state; plot mutations serialize through a single authority.
