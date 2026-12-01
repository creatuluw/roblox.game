---
type: Learning
title: Modern Roblox Studio ships StudioMCP.exe, not mcp.bat
description: Current Roblox Studio builds bundle MCP support as `StudioMCP.exe`; older docs/layouts referencing `mcp.bat` no longer apply. The studio-mcp wrapper was rewritt
tags: [roblox, mcp, windows]
timestamp: "2026-12-01T17:52:31.672Z"
---

# Modern Roblox Studio ships StudioMCP.exe, not mcp.bat

Current Roblox Studio builds bundle MCP support as `StudioMCP.exe`; older docs/layouts referencing `mcp.bat` no longer apply. The studio-mcp wrapper was rewritten (commit d90c20d) to resolve the newest `StudioMCP.exe` by path search instead.
