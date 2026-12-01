# ADR-005 — Profit definition: net profit at daily settlement

"Generating a profit" means **net profit after all costs** at the daily settlement: revenue − wholesale stock − wages − rent − utilities. A business is profitable on a day only when this net figure is positive.

**Context:** the permit gate measures sustained profit, so the meaning of "profit" had to be pinned before any streak logic could be specified. The user chose net-of-everything rather than a narrower measure (e.g. gross revenue, or net of stock only), making the ledger an honest reflection of a business's full cost base.

**Consequences:**

- The **settlement ledger** is the authoritative per-business daily record (revenue and each cost line) — persisted and replayable under ADR-002's deterministic command-log, so every server converges on the same profit history.
- Delegation and wage economics bite: over-staffing can push a business below the profit line, so the AFK-safe path is not free.
- Landlord rent (ADR-004) and utilities are real pacing forces, not cosmetic drains — they can fail the gate.
- UI requirement: the player must be able to see the daily ledger per business, or the gate feels arbitrary.
