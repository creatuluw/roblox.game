---
type: Learning
title: Building placement registers state before visuals
description: "Placement flow historically registered state only; the LTY-23 visual layer was pulled forward from M3 and now builds full archetype models with night windows (resolved)"
tags: [buildings, boot-order, m3, lty-23, resolved]
resource: games/leon-tycoon/src/server/systems/BuildingsSystem.luau
timestamp: "2026-12-02T01:31:38.789Z"
---

# Building placement registers state before visuals

**Historical gotcha (resolved):** placement flow originally registered state only; the building kit visual/interaction layer (LTY-23) was queued for M3, leaving placed buildings invisible on the map. The visual + walk-up 'Manage' interaction was pulled forward from M3 and wired via a BuildingsSystem added to boot order.

**Since verified (2026-12-02):** BuildingsSystem now builds the full multi-part archetype model under `Workspace.City.Businesses` — Body (the only collidable part), Door with ProximityPrompt (`Manage <name>`), Neon Sign on a SignFrame with the archetype name painted via SurfaceGui, tagged Window/Roof/Accent parts, and attributes (slabId/archetype/height/roofShape/windowPattern/floors) so later systems never parse part names. Night windows (LTY-25): a 30 s watcher reads `LightingSystem.isNight()` and swaps tagged glass to warm Neon lamp colours at night, restoring day colours by day — degrading to "always day" if LightingSystem is missing. Restore pass rebuilds indexed models at boot.
