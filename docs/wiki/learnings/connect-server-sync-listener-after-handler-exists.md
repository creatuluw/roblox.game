---
type: Learning
title: Connect server-sync listener after the handler exists
description: Client UI modules must connect their server-sync OnClientEvent listener last — the server fires the first sync during boot, before the module finishes loading
tags: [leon-tycoon, client-ui, remotes, cosmetics]
resource: games/leon-tycoon/src/client/ui/CosmeticsPanel.luau
timestamp: "2026-12-03T07:06:09.510Z"
---

# Connect server-sync listener after the handler exists

# Connect server-sync listener after the handler exists

Round-07 bug in `CosmeticsPanel.build()`: the `syncRemote.OnClientEvent` connection was made mid-build, before `api.apply` was assigned. The server fires its **first cosmetics sync during boot — before the client module finishes loading** — so the early connection ran against a half-built panel and crashed on load.

Fix: move the `OnClientEvent:Connect(...)` to the end of `build()`, immediately before `paintAll()` and after `api.frame`/`api.apply` exist. The comment in source marks the ordering as load-bearing.

Rule of thumb for every client UI module that consumes a server sync push: connect the listener **last**, after every function/state it invokes exists — never assume the server waits for the module.

Resource: games/leon-tycoon/src/client/ui/CosmeticsPanel.luau
