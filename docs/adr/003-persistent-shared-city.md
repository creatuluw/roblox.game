# ADR-003 — City persistence: one persistent shared city

The city is a single persistent shared world-state. All players compete for the same slabs, customers, and leases in one city; per-server capacity is capped at 100 players.

**Context:** the choice was between a persistent shared world (Monopoly-Tycoon-faithful rivalry) and per-server sharded instances (simpler, isolated economies). The user chose the shared city, accepting the higher technical risk for MT-faithful shared-city rivalry at launch.

**Consequences:**

- World-state lives server-side: DataStore persistence for durable state, MemoryStore for hot in-memory state, MessagingService for cross-server coordination.
- Plot ownership must survive across server instances.
- ADR-002's deterministic catch-up settlement now applies to the whole CITY sim, not per-player saves — every server applies the same seeded command-log fast-forward so all servers converge on one world state.
- Concurrent mutations (two players claiming the same slab, auctions) must serialize through a single authority (DataStore UpdateAsync / MemoryStore queue pattern).
- Fairness rule extends to the city: the world advances while everyone sleeps.
- Anti-exploit: every mutation is server-authoritative.
