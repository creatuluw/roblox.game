# ADR-011 — Catalog scope: focused v1 (~10–14 archetypes), era progression deferred

The v1 catalog is a focused set of ~10–14 business archetypes chosen to cover both day and night settlement windows plus commodity diversity. The catalog is a config-driven archetype table; decade/era progression is deferred to post-launch and the table is built to be extended.

**Context:** the open question was how large the v1 catalog should be and whether it carries MT's decade progression (research doc §2.3: ~40 building types, decade-gated unlocks from 1930 → 2030). The user chose (b) focused v1 — a small table covering day/night hours and commodity breadth, with era progression postponed.

**Consequences:**

- **The catalog is a config-driven archetype table**, mirroring the MT manual's Fact File 2 structure (research doc §2.4): each archetype is a row of commodities sold, stock capacity, business hours (day/night), utility-cost profile, available footprints, and build-quality tiers. No archetype carries bespoke mechanics — it is pure configuration.
- **Per-archetype authoring cost is art + footprint + config only.** Because ADR-010 fixed the operational levers as archetype-agnostic (price, stock, staffing, one quality/upgrade lever) and ADR-008/009 fixed the demand model, adding an archetype never adds code — only a table row plus its art and footprint geometry. The ~10–14 target is bounded by art/footprint budget, not by mechanics.
- **The day/night split is mandatory in v1**, not deferred: the table must include daytime businesses (9:00–17:00) and nighttime entertainment/hospitality (18:00–24:00, research doc §2.3), so both of the daily settlement windows produce revenue and the day/night cycle (research doc §2.3) is a real economy decision from launch.
- **Era progression is deferred, but the table is extensible.** New archetypes and future decade gates slot in as additional table rows plus unlock conditions; nothing in the demand or settlement path is hard-coded to the v1 roster.
- **Commodity diversity is a v1 constraint, not a goal to maximize:** the roster must span the citizen-type demand (ADR-008) — staples, entertainment, hospitality — without needing all ~40 MT types; cross-catalog complementarity (clustering) can be designed with the smaller set.
