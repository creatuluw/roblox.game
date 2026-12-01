# ADR-002 — Offline behavior: deterministic offline simulation

While a player is away, the sim continues to advance — stock sells/spoils, staff work, revenue and costs accrue — and on rejoin the elapsed real time is settled deterministically via a seeded command-log fast-forward (LeonTycoon pattern).

**Context:** ADR-001 committed to a real-time 1:1 clock, which forces the economy to persist (or be settled) while the player is offline. The choice was between freezing the sim while away (simple, but punishes the 3-day/72-hour permit gate) and deterministically simulating the absence. The user chose deterministic offline simulation.

**Consequences:**

- The full economy must be deterministic and seed-replayable: every mutation is a command under a seeded RNG, so the same elapsed interval settles to the same result.
- Settlement is computed on rejoin from elapsed real time, bounded by performance — catch-up ticks are chunked (a long absence settles in slices, not one giant tick).
- Businesses must be configurable enough to run unattended: stock, staff, and pricing settings are required inputs, not optional. This strengthens the "delegate primary processes" requirement — delegation is not flavor, it is how offline play works.
- Fairness rule: offline yields are identical to what an in-session player would earn over the same time scale — no idle-income multiplier, no afk penalty.
- Anti-exploit: settlement is server-authoritative only; the client never computes or reports its own catch-up.
