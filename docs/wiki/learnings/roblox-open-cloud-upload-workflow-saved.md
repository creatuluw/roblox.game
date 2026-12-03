---
type: Learning
title: "Roblox Open Cloud upload workflow: Saved vs published versions"
description: Uploading a build via Open Cloud saves a new version (e.g. version 6) but does NOT make it live to players — the server only runs the new version when it's late
tags: [roblox, deployment, studio-mcp]
resource: docs/reference/procedures.md
timestamp: "2026-12-01T20:07:58.448Z"
---

# Roblox Open Cloud upload workflow: Saved vs published versions

Uploading a build via Open Cloud saves a new version (e.g. version 6) but does NOT make it live to players — the server only runs the new version when it's later published/restarted. This lets code-tree uploads be smoke-tested safely via engine scripts on live servers without affecting players.

Smoke test pattern: upload, then run an engine test on Roblox's real servers (returned `{"ok": true}`) to confirm code trees load before proceeding.

For live Studio access, the Roblox MCP connection requires the user to enable Studio as an MCP server (Assistant → Manage MCP Servers) and keep the Studio window visible (not minimized).
