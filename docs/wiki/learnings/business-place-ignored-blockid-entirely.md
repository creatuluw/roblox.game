---
type: Learning
title: Business.place ignored blockId entirely
description: Passing `blockId=B44` to `Business.place` silently fell through to auto-pick because the function never read `blockId`. Now resolves the named block first and r
tags: [worldgen, citylife]
resource: games/leon-tycoon/src/server/systems/QACommands.luau
timestamp: "2026-12-04T05:15:10.651Z"
---

# Business.place ignored blockId entirely

Passing `blockId=B44` to `Business.place` silently fell through to auto-pick because the function never read `blockId`. Now resolves the named block first and refuses park blocks (e.g. parks couldn't be claimed by businesses).

**Re-verified 2026-12-04 (round-13 diff):** the claim still holds — `Business.place` resolves an explicit `blockId` inside that block only and refuses park blocks outright (`park blocks are protected`, outranking ownership), and `Slab.grant` still skips park blocks when auto-picking. Also new in QACommands this round: `Leaderboards.open {}` — the map's boards are a client control, so the relay first RESETS the map to the grid with no selection (a bare capture had come back B22 force-selected) and the client's Leaderboards branch skips its `open()` when the map is already up.
