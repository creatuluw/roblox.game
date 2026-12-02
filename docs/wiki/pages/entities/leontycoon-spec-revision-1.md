---
type: Entity
title: LeonTycoon spec revision 1
description: "Three committed design files in `games/leon-tycoon/design/`: GAME_SPEC.md (identity, 16 rules, 13 systems, economy curves), features.json (49 features, M0–M4), DECISIONS.md (ADR→spec mapping + overrides). Build under way: M1 core loop playable and playtest-verified."
tags: [leon-tycoon, spec]
timestamp: "2026-12-01T22:29:42.552Z"
resource: games/leon-tycoon/design/features.json
---

# LeonTycoon spec revision 1

Three committed design files in `games/leon-tycoon/design/`: GAME_SPEC.md (identity, 16 rules, 13 systems, economy curves), features.json (49 features, M0–M4, validated 0 warnings), DECISIONS.md (ADR→spec mapping + overrides).

Build status (2026-12-02): the M1 core loop (place → staff → settle → ledger) is **playable and verified in a live Studio playtest** — 14 of 49 features done in features.json, a build log in `games/leon-tycoon/design/PROGRESS.md`, and DECISIONS.md carries its first revision (2026-12-01b: plots-first world with ~10% NPC ambience buildings — see `decisions/leontycoon-plots-first-npc-buildings`). Landed on top of M1: city life layer (sidewalks, NPC citizens, cars, buses — LTY-24), day/night lighting (LTY-25) and the V2 streetscape worldgen (LTY-26). Next milestones: M2 progression (permits UI, auctions, campaigns, leaderboards), M3 content/juice/FTUE, M4 monetization and launch readiness.
