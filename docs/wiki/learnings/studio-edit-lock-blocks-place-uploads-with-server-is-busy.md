---
type: Learning
title: Studio edit lock blocks place uploads with 'Server is busy'
description: While Roblox Studio has the LeonTycoon place open in an editing session, Roblox's server holds an edit lock on it, so scripted version uploads (e.g. via Open Cl
tags: [roblox, studio, upload, mcp]
timestamp: "2026-12-01T20:06:57.993Z"
---

# Studio edit lock blocks place uploads with 'Server is busy'

While Roblox Studio has the LeonTycoon place open in an editing session, Roblox's server holds an edit lock on it, so scripted version uploads (e.g. via Open Cloud/MCP) are rejected with a 'Server is busy' error.

Remedy: user closes the place (File → Close, or close Studio entirely), the upload is retried (takes seconds), then Studio can be reopened. Nothing in Studio is lost — uploads create a new version alongside saved work, they don't overwrite it.

Related gate: Studio must also be enabled as an MCP server (Assistant → ⋯ → Manage MCP Servers) for tooling to reach the live place.
