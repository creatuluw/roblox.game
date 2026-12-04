---
type: Learning
title: "Critic capture session recipe v2: FTUE cards, custom holds, black-frame diagnosis, streaming-sensitive bound"
description: "Critic round-09 (2026-12-03) reusable facts for future LeonTycoon capture sessions:"
tags: [leon-tycoon, critic, capture-hygiene, studio-mcp, gotchas]
timestamp: "2026-12-03T19:42:11.003Z"
---

# Critic capture session recipe v2: FTUE cards, custom holds, black-frame diagnosis, streaming-sensitive bound

Critic round-09 (2026-12-03) reusable facts for future LeonTycoon capture sessions:

1. FTUE dialogs are NOT in the InputMap panel stack — the back-fire hygiene checklist cannot close the "Pick your first shop"/"Three one-tap levers" cards. Legit dismissal path through real remotes: Slab.grant {slabId=B23:S77} (Data.reset RELEASES the starter reservation) → Permits.set {value=3} (ADR-006 chain refuses slot 3 at permits=2) → FtueRequest:FireServer("place","Bakery") → StaffRequest:FireServer("B23:S77","hire",2) (levers need server-observed hires) → FtueRequest:FireServer("step","done"). Recommend a QA Ftue.complete command.

2. Bare CFrame writes to workspace.CurrentCamera do NOT survive between tool calls (MCP wrapper reclaim); a RenderStepped connection with a cam:SetAttribute("R09HoldEpoch") epoch gate re-asserts reliably AND OUTRACES CameraRig.hold (BindToRenderStep) — never mix a custom hold with Camera.spec within one 45s window or the Camera.spec pose loses. Auto-disconnect the connection via task.delay.

3. BLACK 3D frames with live HUD = critic-side Studio window occlusion, NOT the game (even at the night pose, even with StreamingEnabled true). Signature: two captures md5-identical. Keeper loop: PowerShell ShowWindow(hwnd,9) + SetForegroundWindow, then re-shoot. Round-08's "black night-avenue" reject was almost certainly this artifact — the Camera.spec night pose (352,13,140 → 300,8,208 @22:00) renders fine.

4. The perf instance bound is 4 × CLIENT-VISIBLE parts, so with StreamingEnabled finally TRUE in the place, streaming culling shrinks the bound between boots and the "surplus" swings (4,970 → 16,189 from parts 20,175 → 16,198 alone). Judge surplus against a server-side or fixed bound.

5. Clock.set label lag: the HUD day/night chip lags the LightingSystem ClockTime by up to ~10s (re-derive cadence) — probe Lighting.ClockTime, not the HUD, before night/day captures.

6. ADR-006 chain gate also gates the FTUE starter placement (refused "chain" at permits=2 with 2 businesses) — the starter card is not exempt from the chain.

7. **Round-14 (2026-12-04): the capture contract self-checks at client boot.** `PerfGuardBoot.client.luau` now prints one status line comparing `workspace.CurrentCamera.ViewportSize` against the 1690x1080 reference frame every critic batch is judged at: `[capture-contract] OK: viewport WxH >= 1690x1080`, `[capture-contract] DEGRADED: … resize the Studio window to 1690x1080 before capture batches`, or `[capture-contract] UNKNOWN: no Camera at boot` (one deferred retry, then reported as unknown, never as passed). This exists because round-13 was shot at 1383x825 — a silently smaller viewport changes vertical FOV, so an A/B against a 1690x1080 reference compares two different framings. **Grep the boot log for `capture-contract` and fix DEGRADED before the first shot**; "no DEGRADED line" is not evidence — the OK line is.
