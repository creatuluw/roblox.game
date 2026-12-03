---
type: Learning
title: QA remotes take table args and return {ok, result}
description: The QA remote API expects table arguments (e.g. `{ value = N }`, bare numbers fail) and returns `{ ok, result }` — extract values from the nested `result` field
tags: [qa, remotes]
resource: games/leon-tycoon/src/server/systems/QACommands.luau
timestamp: "2026-12-01T21:47:28.965Z"
---

# QA remotes take table args and return {ok, result}

The QA remote API expects table arguments (e.g. `{ value = N }`, bare numbers fail) and returns `{ ok, result }` — extract values from the nested `result` field. Also, server-side reads during QA hit sandbox isolation (each call is a fresh VM); the client QA channel is the reliable window into real server state.
