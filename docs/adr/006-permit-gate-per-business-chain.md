# ADR-006 — Permit gate: per-business chain

Business slot N+1 unlocks only after business N posts **3 consecutive profitable real-time days** (net settlement, ADR-005); each business's own daily ledger gates the next slot. Progression is a sequential ladder — a player's empire depth equals their worst recent business.

**Context:** the permit gate had three contested dimensions: the profit measure, the gate's scope, and the streak behavior. Profit was pinned by ADR-005 (net settlement). For scope, the choice was between a **per-business chain** (MT-faithful: each new business must itself prove profitability) and a **portfolio-level gate** (any streak anywhere unlocks the next slot). The user chose the per-business chain.

**Consequences:**

- Business #2 unlocks only after business #1 posts 3 consecutive profitable days; business #3 gates on business #2's own streak — each slot reads only that business's net line, so an earlier business can rot while a newer one still gates the next.
- Every business's **settlement ledger** feeds the gate; the gate is a pure function of that business's daily net-profit history (replayable under ADR-002).
- UI requirement: each business must show its own streak status (e.g. "2/3 profitable days") so the gate is legible per-business, not just per-player.
- The chain's harshness is set by the still-open streak-reset rule: a single loss-day reset costs the player 3 real days per step, while a rolling/best-of window softens it — that trade-off is the next question.
- Couples with the fate-of-chronically-unprofitable-businesses question: with a per-business gate, a dead business stops the whole chain, so the consequence for chronic loss determines how a player can restart their ladder.
