---
type: Learning
title: Studio black screenshots = minimized/occluded window
description: If `screen_capture` in Studio MCP returns all-black 3D frames during Play, first check whether the Studio window is minimized or occluded. Restoring the window 
tags: [studio-mcp, screenshots, gotcha]
timestamp: "2026-12-02T05:30:53.861Z"
---

# Studio black screenshots = minimized/occluded window

If `screen_capture` in Studio MCP returns all-black 3D frames during Play, first check whether the Studio window is minimized or occluded. Restoring the window fixed it immediately — the world itself (6,734 replicated parts, correct colors) was fine.

Debug path that wasted time: lighting was ClockTime=14, client parts were replicated, and even a Scriptable aerial camera stayed black. Check window state BEFORE probing Lighting/camera/replication.
