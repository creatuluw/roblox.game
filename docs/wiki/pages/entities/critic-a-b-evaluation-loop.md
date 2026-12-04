---
type: Entity
title: Critic A/B evaluation loop
description: A recurring critic loop that re-shoots poses, runs blind A/B against four street refs plus an aerial ref, records traffic-motion video, verifies live behaviors 
tags: [critic, quality]
timestamp: "2026-12-02T10:19:28.105Z"
---

# Critic A/B evaluation loop

A recurring critic loop that re-shoots poses, runs blind A/B against four street refs plus an aerial ref, records traffic-motion video, verifies live behaviors (night restage, park refusals), and scores UI. Round-02: 0/7 accepted but street fidelity 26%→56%, aerial 55%→80%. Verdicts post to the progress page.

**Round-14 (2026-12-04): the build now self-reports the loop's three hygiene contracts in the boot log** — grep these before judging any capture batch:

- `[capture-contract]` — PerfGuardBoot's client-boot viewport check against the 1690x1080 reference frames (OK / DEGRADED / UNKNOWN; round-13 was shot at 1383x825, which silently changed vertical FOV).
- `[plaza] wall rows VERIFIED/FAIL` — the draw-time assertion that every plaza board row label fills >50% of its row's pixel height on the canvas the surface is showing right now (the round-13 TextScaled regression: labels froze at 8 px while the round-13 proximity canvas grew 1.5x→3x). Verdict + pixel math are also recorded as `rowTextVerified`/`rowTextPx`/`rowBandPx` attributes on the wall model.
- `[sync] code state round-14-2026-12-04` — the per-round canary (orchestrator protocol: it bumps EVERY round, even when init.server is otherwise untouched) that identifies which code state a session's log came from; round-13 shipped a build still printing `round-12-2026-12-04`.
