# ADR-015 — Leaderboards: business count + trailing portfolio average net per business

Two global, cross-server leaderboards, written server-side at every daily settlement: (1) **business count**, ranked descending by number of businesses per player; and (2) **portfolio profit**, ranked descending by each player's trailing-7-settlement average net profit per business (minimum two businesses to qualify).

**Context:** the "profit per business" metric on the first leaderboard had three competing readings — per-business lifetime entries, each player's single best business, or each player's summed current daily net. The user chose a portfolio-average measure as a *separate second leaderboard* alongside the business-count board, so no reading is discarded and the boards reward scale (count) and efficiency (average) independently.

**Consequences:**

- **Two boards, two skills.** The business-count board rewards empire breadth (aligned with the permit chain, ADR-006). The portfolio-profit board rewards per-business efficiency — the trailing-7-settlement average net per business — so a player with few, well-run businesses can outrank a sprawling, marginal empire.
- **Metric is per-player, not per-business.** Each player occupies one row on the profit board: their trailing-7-settlement average net profit across all their businesses. Negative values are legal and ranked (a losing portfolio shows as negative, not hidden).
- **Trailing window recomputed per player.** The 7-settlement window is a rolling average over the player's own settlement ledger (ADR-005), recomputed at each settlement from persisted ledger history — not a stored accumulator that drifts.
- **Qualification floor:** a player must own at least two businesses to appear on the profit board (a single business is trivially its own average and uninformative); below the floor they are omitted from the profit board but still appear on the business-count board.
- **Storage:** OrderedDataStore with integer scaling (values ×100) to sidestep float keys; the board is rewritten server-side at each settlement and read-only client-side, consistent with server-authoritative economy rules.
- The store-choice model is unaffected: the leaderboard is a read of the settlement ledger, not a demand input, so ADR-002 determinism, the NPC-demand engine (ADR-008/009), and the net-profit gate (ADR-005/006) are unchanged.
