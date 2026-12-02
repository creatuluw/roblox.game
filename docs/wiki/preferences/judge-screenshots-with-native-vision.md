---
type: Preference
title: Judge screenshots with native vision — no external vision delegation
description: "PTW's pi agent has NATIVE VISION: screenshots returned from Studio MCP screen_capture (and any image attachment) are visible directly in the agent's own context"
tags: [vision, playtest, workflow]
timestamp: "2026-12-01T21:31:26.009Z"
---

# Judge screenshots with native vision — no external vision delegation

PTW's pi agent has NATIVE VISION: screenshots returned from Studio MCP screen_capture (and any image attachment) are visible directly in the agent's own context. Judge game screenshots, playtest captures, and visual QA with your own eyes — do NOT delegate visual judgment to external vision tools (zai analyze_image, vision-agent re-dispatch) unless the image truly failed to arrive. The "fresh eyes" evidence rule is still satisfied when the judge is a separate subagent building a DIFFERENT feature, or when the user asks for extra rigor — but the default is: look yourself, state what you see, verdict inline.
