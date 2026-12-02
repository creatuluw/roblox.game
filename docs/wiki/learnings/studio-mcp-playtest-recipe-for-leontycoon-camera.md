---
type: Learning
title: "Studio MCP playtest recipe for LeonTycoon: camera control, QA surface, geometry, gotchas"
description: "Studio MCP facts for E:\\roblox.game (LeonTycoon playtesting), learned by the round-00/01/02 loops:"
tags: [leon-tycoon, studio-mcp, gotchas, qa]
timestamp: "2026-12-02T05:30:27.728Z"
---

# Studio MCP playtest recipe for LeonTycoon: camera control, QA surface, geometry, gotchas

Studio MCP facts for E:\\roblox.game (LeonTycoon playtesting), learned by the round-00/01/02 loops:

- **Minimized/occluded Studio window → uniform dark screenshots** (UI composites but 3D is black). Restore via PowerShell `ShowWindow(hwnd, 9)` + `SetForegroundWindow` on the RobloxStudio* process before every capture batch. Already a repo rule in AGENTS.md; it re-bites every new session.
- **screen_capture's camera_position/look_at_position params are edit-time only** — during Play they silently capture the game camera. Control the play camera via `execute_luau` datamodel_type="Client": `workspace.CurrentCamera.CameraType = Enum.CameraType.Scriptable; cam.CFrame = CFrame.new(pos, lookAt)`. The round-01 critic's working poses live in `games/leon-tycoon/design/rounds/round-01/logs/camera-pose-log.txt`.
- **execute_luau sandbox**: rejects multi-line scripts and property reads like `Lighting.Technology` (RobloxScriptSecurity, "lacking capability RobloxScript"); keep snippets single-statement, never read security-gated props.
- **QA surface**: `ReplicatedStorage.Remotes.QACommand:InvokeServer(command, args)` from the Client datamodel (18 commands after round 02: Cash.grant, Clock.set (forward-only ≤24h), Clock.advanceMinutes, Slab.grant, Business.place, Settlement.run, Offline.simulate, Data.reset/reload, State.dump, Audio.state/setVolume, Analytics.walkFunnel/custom, help + legacy aliases). `QACommands.state.timeOffset` is THE shared clock offset — LightingSystem and CityLife both re-read it per tick.
- **Game geometry**: city spans 0..560 × 0..416 studs (NOT centered at origin); center ≈ (280, 8, 208); park = central 2×2 blocks (rows 3-4, cols 4-5); park ring road rectangle x 208..352, z 136..280.
- **Boot asset error** `rbxassetid://203785492 failed: Asset type does not match` ×3: NOT in the Rojo tree and NOT in Edit-mode instances (probed) — hunt during Play with script_grep; cosmetic only.
