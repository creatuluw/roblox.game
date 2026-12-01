---
type: Learning
title: Studio's MCP mcp.bat breaks on every Studio update
description: "The official Roblox Studio MCP server's `mcp.bat` launcher breaks every time Studio updates. The fix is a stable wrapper script: register it in pi with `pi mcp "
tags: [mcp, roblox-studio, pi, windows]
timestamp: "2026-12-01T17:22:20.569Z"
---

# Studio's MCP mcp.bat breaks on every Studio update

The official Roblox Studio MCP server's `mcp.bat` launcher breaks every time Studio updates. The fix is a stable wrapper script: register it in pi with `pi mcp add -l roblox-studio -- tools/studio-mcp.cmd` so the config survives Studio upgrades.
