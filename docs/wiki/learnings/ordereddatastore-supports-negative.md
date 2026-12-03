---
type: Learning
title: OrderedDataStore supports negative leaderboard values
description: Persisting profit-per-business scores to OrderedDataStore works fine with negative values — net-losing players rank below zero, so no clamping or offset scheme 
tags: [leaderboard, datastore]
resource: games/leon-tycoon/src/server/systems/LeaderboardSystem.luau
timestamp: "2026-12-01T19:01:00.125Z"
---

# OrderedDataStore supports negative leaderboard values

Persisting profit-per-business scores to OrderedDataStore works fine with negative values — net-losing players rank below zero, so no clamping or offset scheme is needed. Throttling is acceptable at one write per settlement per player.
