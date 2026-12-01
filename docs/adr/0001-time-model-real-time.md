# ADR-001 — Time model: real-time 1:1 with the real clock

One game day = 24 real-world hours, running 1:1 with the real clock. No compression, no in-session acceleration of production behavior.

**Context:** the "3 profitable days / 72 hours" build-permit gate could be paced by a compressed in-game clock or by the real clock. The user chose real-time 1:1 — 72 hours means 72 real calendar hours, and 3 days means 3 real calendar days.

**Consequences:**

- The profit streak spans 3 real calendar days; players return across sessions.
- The city/economy must persist and continue (or be deterministically settled) while the player is offline.
- Daily settlement fires on the real clock.
- Retention pacing is native (daily check-in cadence); no artificial time gates needed.
- A full loop cannot be playtested in one Studio session, so the sim must be built around a testable/acceleratable clock (time-scale factor or injected clock) without changing production behavior.
