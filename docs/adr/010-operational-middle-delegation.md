# ADR-010 — Operational middle: fixed archetype-agnostic levers + tiered delegation

Every business exposes a fixed set of four to five archetype-agnostic operational levers — price, stock level, staffing (count/shift), and one quality/upgrade lever — which the player runs directly or delegates in tiers; delegation carries wages plus a ~±10% manager efficiency penalty, both real cost dials on the settlement ledger.

**Context:** the contested question was how deep per-business operation goes: (a) thin set-and-forget with light automation, (b) the operational middle — a handful of levers the player may run actively or delegate, and (c) full primary-process micromanagement. The user chose (b): the player controls price, stock, staff count/shift, and one quality/upgrade lever per business; staff cover shifts; a full manager automates the business at a ~±10% efficiency penalty; wages plus the manager penalty can push a business below the net-profit line.

**Consequences:**

- **Four to five archetype-agnostic levers reused across the whole catalog:** price, stock level, staffing (count/shift), and one quality/upgrade lever. Every archetype exposes the same lever set, so archetypes differ only by configuration (commodities, capacity, hours, utilities, footprints) plus demand model — not by bespoke mechanics. This keeps per-archetype authoring cost flat as the catalog grows (the lever set is the cost lever for the still-open catalog-scope question).
- **Tiered delegation is offline-viable:** staff cover shifts; a full manager automates the whole business at a ~±10% efficiency penalty. An unattended business therefore continues to run deterministically during ADR-002's offline catch-up — delegation is not flavor, it is the mechanism that makes offline settlement work.
- **Wages and the manager penalty are real pacing dials:** both enter the settlement ledger (ADR-005) and can push a business below the net-profit line, so the AFK-safe path is not free — over-staffing or over-managing is a genuine cost decision, not a cosmetic drain.
- **Determinism:** levers, wages, and the manager penalty are pure functions feeding the settlement ledger, replayable under ADR-002's seeded command-log.
- This ADR resolves the "Delegation economics" open question and fixes the lever vocabulary for the two new requirements (marketing = demand-side lever; cost optimization = cost-side lever) still to be pinned.
