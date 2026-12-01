# PROGRESS — LeonTycoon build log

## Session 2026-12-01 (evening) — FIRST VERSION RUNNING ✅

**Milestone: M1 core loop playable in-engine (Studio playtest, agent-driven)**

Verified by live playtest (Studio MCP + QA console, play solo):
- Boot: 7 systems init in order (Data, City, Business, Staff, Settlement, QA, WorldGen) — zero errors
- World: 2,373-part city generated at runtime (48 blocks / 2,352 slabs / roads / canal / 2 bridges / plaza+spawn)
- Loop: QA setCash 10,000 → bought OldTown slab B12:S12 (−1,500 → 8,500) → built Bakery (−800 → 7,700)
  → forced settlement → **+100 net → 7,800** (spec §3 healthy-day fixture, bit-exact in-engine)
- Streak: 3 consecutive forced settlements 7,800 → 7,900 → 8,000 (+100 each; permit #2 at next profit)
- Vision judge (independent): CITY BLOCKOUT ACCEPTED, 6/6 checks; notes: plaza pad occluded by character (move/raise), canal overshoots grid corners (snap length)

Gate: 119 headless specs / 10 files green. Commits: 8752f8b, 250799e, + integration fixes.

### Known gaps / next
- CORE-00 reference art (aisure), CORE-07 lighting judgment, CORE-08..11 (UI shell, input, analytics, audio)
- LTY-09/10 management panel + HUD UI
- Studio persistence: enable "Studio Access to API Services" for real DataStore sessions (in-memory fallback active until then)
- Cloud publish of the running build (v7) once Studio lock released
- M2: permits UI, auctions, campaigns, upgrades, leaderboards, advisor, exploit pass
- M3: building kits (LTY-23), crowds, day/night, FTUE, juice · M4: monetization, rewards, launch checks
