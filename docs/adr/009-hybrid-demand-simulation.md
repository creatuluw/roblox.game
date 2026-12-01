# ADR-009 — Hybrid demand simulation: pooled demand diffusion + bounded cosmetic citizens

The demand engine's revenue math runs as **pooled demand diffusion** at district and commodity level (damped price elasticity), with **no agent-level economics**. A bounded cosmetic pool of instanced representative citizens renders the MT-style crowd; their movement is a pure function of the settled demand output.

**Context:** ADR-008 fixed *who* generates demand (simulated NPC citizens, never players) but left the simulation resolution open. The options were (a) full agent simulation — every citizen an individual entity with home/job/needs walking the city and picking stores (MT's visible crowds are real, but heavy CPU, and catch-up must replay agent-days); (b) pooled aggregate demand — district/commodity demand pools with damped price elasticity deciding revenue (cheap, deterministic, scales; crowds cosmetic); (c) hybrid — pooled demand decides all revenue plus a bounded pool of visible representative citizens for the MT look without agent-level economics. The user chose (c).

**Consequences:**

- **Revenue math is pooled, not per-citizen:** daily revenue is a diffusion pass over district and commodity demand pools with damped price elasticity. No citizen carries a wallet, home, job, or needs that touch the ledger — there is no agent-level economy to simulate or exploit.
- **Catch-up settlement is a seeded math pass:** under ADR-002, elapsed offline time is settled by re-running the pooled diffusion deterministically (chunked, seeded RNG). It is cheap and replayable because it never replays individual agent-days.
- **Cosmetic citizens are a pure function of demand output:** the visible crowd's composition, routes, and dwell times derive deterministically from each tick's settled demand output, so the same interval renders the same crowd — offline and online converge identically, with no extra state to persist or reconcile.
- **Perf budget is bounded:** the instanced citizen pool is capped (LeonTycoon-style ≈400 representative people / ≈120 cars) regardless of city size or demand magnitude, so 100-player shared cities (ADR-003) stay within render and simulation budgets. The pool is representational — its size does not change ledger results.
- This ADR resolves the "Demand simulation granularity" open question and retires the full-agent option; the crowd remains a design/art concern (MT "voyeur" feel, research doc §2.3), not an economics concern.
