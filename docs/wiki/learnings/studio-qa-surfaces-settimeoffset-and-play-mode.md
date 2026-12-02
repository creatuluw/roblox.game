---
type: Learning
title: "Studio QA surfaces: setTimeOffset and Play-mode camera limits"
description: "The game exposes a QA interface `setTimeOffset {value: seconds}` that shifts the real clock; day phase is 09–17h. Useful for forcing daylight in screenshots."
tags: [studio-mcp, qa, camera]
timestamp: "2026-12-02T05:30:53.875Z"
---

# Studio QA surfaces: setTimeOffset and Play-mode camera limits

The game exposes a QA interface `setTimeOffset {value: seconds}` that shifts the real clock; day phase is 09–17h. Useful for forcing daylight in screenshots.

Since the round-02 commit there are two more one-shot evidence surfaces on `QACommands`: `State.dump {}` returns `{ timeOffset, cash, permits, businesses, day }` in a single call (state-before/after JSON for round bundles), and `Audio.state {}` returns live SoundGroup volumes + targets + parents for the CORE-11 check. Both take an empty table and follow the same `table`-args / `{ok=...}` contract as the rest of the QA remotes.

Gotchas: `screen_capture` camera params do NOT apply during Play mode, and the player camera can spawn embedded in filler geometry at the map corner (rendering black). Use client Luau Scriptable camera control via the MCP for reliable street-level/aerial shots. City spans ~560×416 studs centered at origin; world lives under `Workspace.City`.
