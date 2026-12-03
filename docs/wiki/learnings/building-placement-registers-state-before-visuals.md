---
type: Learning
title: Building placement registers state before visuals
description: "Placement flow historically registered state only; the LTY-23 visual layer was pulled forward from M3 and now builds full archetype models with night windows (resolved)"
tags: [buildings, boot-order, m3, lty-23, resolved]
resource: games/leon-tycoon/src/server/systems/BuildingsSystem.luau
timestamp: "2026-12-03T14:52:21.225Z"
---

# Building placement registers state before visuals

**Historical gotcha (resolved):** placement flow originally registered state only; the building kit visual/interaction layer (LTY-23) was queued for M3, leaving placed buildings invisible on the map. The visual + walk-up 'Manage' interaction was pulled forward from M3 and wired via a BuildingsSystem added to boot order.

**Since verified (2026-12-02):** BuildingsSystem now builds the full multi-part archetype model under `Workspace.City.Businesses` — Body (the only collidable part), Door with ProximityPrompt (`Manage <name>`), Neon Sign on a SignFrame with the archetype name painted via SurfaceGui, tagged Window/Roof/Accent parts, and attributes (slabId/archetype/height/roofShape/windowPattern/floors) so later systems never parse part names. Night windows (LTY-25): a 30 s watcher reads `LightingSystem.isNight()` and swaps tagged glass to warm Neon lamp colours at night, restoring day colours by day — degrading to "always day" if LightingSystem is missing. Restore pass rebuilds indexed models at boot.

****Round-08 signage renderer switch (2026-12-03, source-verified):** the street-readable name moved to a **BillboardGui** (BuildingKit's screen-resolution recipe, the same switch WorldGen applies to its signage) so names survive compressed captures at 15..40 studs; the physical Neon Sign board carries the shop name from the PLAN so nothing is painted at placement time any more — two SurfaceGuis on one face would z-fight — and the sign part is stamped with a `shopName` attribute instead, so QA can still find the named sign without parsing part names.

Round-04 model contract grew** (still one `Biz_<slabId>` model per business, tag BizModel + Building): the kit's flat Body is split by the drawer into a §7 TWO-BAND elevation — `Body` (60% masonry plinth, still the only collidable part), `WallUpper` (40% plaster), `WallSeam` (brass string course, snapped clear of window panes) — reusing `WorldGenPlan.wallBandParts(...)`, the same recipe ambience shops wear. Round-04 signage: `FasciaBoard` (name board, cream capitals, ≥5.6×1.05 studs), `BladeSign` on corner-slab side walls (both faces carry the name), `FasciaBand` (the archetype accent stripe — the constant colour cue players learn) and `MarkerCore`/`MarkerFrame` (the archetype's signature brass mark); `identityMarker`/`identityAccent`/`yaw`/`bladeSign`/`doorOffset` model attributes carry the street read so QA and later systems (cosmetics skins) never parse part names. The whole model is oriented by the plan's facade yaw to face the street.
