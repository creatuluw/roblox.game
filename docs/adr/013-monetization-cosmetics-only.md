# ADR-013 — Monetization: cosmetics-only for v1 (no economy impact, no paid gate bypass)

v1 monetization is cosmetics-only: building skins, decorations, and name plates. Zero effect on the economy ledger — no paid demand boost, no paid permit-chain bypass, no convenience/speed-up tier for v1.

**Context:** the open question was how the game earns within Roblox's paid-random-item policy without corrupting the deterministic, NPC-demand economy (ADR-002/ADR-008/ADR-009) or the fairness constraint that offline yields equal in-session yields. Options on the table were (a) cosmetics-only, (b) gameplay-adjacent boosts, (c) convenience/speed-ups. The user chose (a).

**Consequences:**

- **The ledger is never for sale.** Building skins, decorations, and name plates are the entire paid surface for v1 and carry no effect on revenue, demand, prestige, permit chain (ADR-006), streak (ADR-007), or settlement (ADR-005). No paid item adds demand-weight, skips a permit, accelerates the clock, or buys a business out of insolvency.
- **Cosmetics ride the visual layer, not the economy layer.** Their appeal depends on the city being worth looking at — which makes the graphics-direction decision (open question 15) a revenue concern, not just an art concern.
- **No convenience tier until the systems it would accelerate exist.** A speed-up/convenience tier is deferred until the advisor (ADR-012) and the marketing/cost-optimization levers (open question 13) are pinned, so any future convenience item has a concrete mechanic to attach to and a fairness boundary already defined.
- **Paid-random-item policy is respected by construction.** A cosmetics-only catalog with no economy effect keeps every paid item fully outside the demand/ledger path, leaving nothing that could be read as pay-to-win or paid-progression.
