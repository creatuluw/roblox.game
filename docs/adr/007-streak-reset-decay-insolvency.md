# ADR-007 — Streak reset, declining state, and insolvency

A business's permit streak resets on a single net-loss day; 3 consecutive net-loss days put the business into a **declining** state (prestige/quality decay, fewer customers, recoverable). The player may sell, refurbish, or demolish any business at any time. Forced asset surrender happens only at whole-player **insolvency** — 2 consecutive negative-cash midnight settlements.

**Context:** ADR-006's per-business chain made the streak-reset rule load-bearing: how a loss day affects the gate determines whether the ladder is a hard climb or a recoverable setback. The two remaining contested choices were (a) single loss-day reset vs a rolling/best-of grace window, and (b) what happens to a persistently unprofitable business — decay, forced sale, or nothing. The user chose package C: hard reset + decay with no per-business ejection, reserving forced liquidation for whole-player insolvency only.

**Consequences:**

- The **daily settlement** (ADR-005's ledger) now also evaluates streak transitions: a net-loss day zeroes that business's streak; a third consecutive net-loss day flips the business into **declining** state.
- **Declining state** is recoverable — it decays prestige/quality and cuts customer traffic while it persists, and clears when the business returns to a profitable day. It must be visible in the UI with a clear recovery path, or it reads as arbitrary punishment.
- **Insolvency** is the only forced-loss event: 2 consecutive negative-cash midnight settlements (player-wide, not per-business) force asset surrender. A single money-losing business can never be liquidated on its own — the player retains sell/refurbish/demolish agency at all times.
- **Real-time pacing rationale**: under ADR-001's 1:1 clock, one loss day already costs 3 real calendar days of gate progress; building-level liquidation on top would be double punishment. Decay, not eviction, is the correct pressure at business scope.
- Deterministic: streak/declining/insolvency transitions are pure functions of the settlement ledger, so they replay identically under ADR-002's command-log.
- The gate (ADR-006) reads the streak that ADR-007 resets: a reset costs the full 3 profitable days again, so a chronically unprofitable business stops the chain until the player either fixes it or pivots (refurbish/demolish).
