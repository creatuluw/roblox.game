---
type: Learning
title: Business.place ignored blockId entirely
description: Passing `blockId=B44` to `Business.place` silently fell through to auto-pick because the function never read `blockId`. Now resolves the named block first and r
tags: [worldgen, citylife]
resource: games/leon-tycoon/src/server/systems/QACommands.luau
timestamp: "2026-12-02T10:19:28.050Z"
---

# Business.place ignored blockId entirely

Passing `blockId=B44` to `Business.place` silently fell through to auto-pick because the function never read `blockId`. Now resolves the named block first and refuses park blocks (e.g. parks couldn't be claimed by businesses).
