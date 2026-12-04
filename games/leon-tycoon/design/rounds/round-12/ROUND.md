# ROUND 12 — CRITIC VERDICT (full re-judge, 2026-12-04)

Critic session: fresh playtest booted THIS session on studio c863953b (placeId 130801253090344),
canary `[sync] code state round-12-2026-12-04` verified, coverage 39/39, LIFO + cosmetics
self-tests PASS. All QA via the real client remote. 19 evidence shots, 4 blind A/B pairs
(key sealed in `ab/.key_secret`, revealed only after verdicts were written), motion + gait by
position/limb sampling, numeric tint + plate-fill measurement.

**BOTTOM LINE: 14 ACCEPT / 9 REJECT, avg 8.57 (r11: 8.64). The A/B went 0-4 to the
references (r11: 1 win / 2 ties / 1 loss). Three of the seven round-12 claims are falsified or
half-true (aerial pose never shipped, sky still banded, tint muting perceptually fails), and the
street A/B pairs regressed on the pink sidewalks + bare tan field. The panel-stack work (claim 5)
and the car finishing/adjacency work (claim 1) are real, verified wins.**

Note: the task header's "round-11 scores" differ from the sealed round-11 scores.json on disk
(e.g. A1 6 vs 7, A3 6 vs 8, E3 6 vs 8). This report uses the SEALED r11 scores as the delta
baseline; deltas below are against those.

---

## Claim table

| # | Claim | Verdict | Evidence |
|---|---|---|---|
| 1 | Cars: adjacency fix, hubcaps+bumpers all 7, unionjack 4-stripe split, 4-side finishing | **VERIFIED** | census 7 types (15/16/17/19/18/17/18 of 120); part-list proof of BumperF/R + 4 hubcaps on every type; unionjack 4 diagonal stripes render on the hood; head+tail lights on all; 21 same-lane near pairs, **0 same-type** (r11 had 2+); parked-row pixels (unionjack/compact/sedan/pickup nose-to-tail) + close-ups of 6 types |
| 2 | Aerial pose tightened to (~520,300,430)→(336,0,208), plate ≥60%, landmarks 100–160, void hue break | **FALSIFIED** | `init.client.luau:771` still `pos(636,420,508)` (round-11 values); `Camera.spec aerial` serves 636,420,508; only WorldGen's internal measuring rig moved to (573,190,393)→(420,0,208). Plate fill **~29%** by hue classification (~40% generous) vs ≥60%; landmarks (120–150 studs) present but thin |
| 3 | Night sky de-banded (Atmosphere 0.30) + night floors hold | **HALF** | floors 48,60,82 / 54,68,92 re-affirmed; Atmosphere 0.30 in boot — but the night street sky shows **concentric contour-ring banding** across the upper third (08-night-street.jpg). De-band not achieved; new shape of the r11 band wart |
| 4 | Owned world tints blended 0.45 (sat ≤0.5), map stays saturated; plaza wall 1.0-stud caps + plaque | **NUMERICALLY TRUE / PERCEPTUALLY FAILED** | `OwnerCarpet_*` + owned `BlockOutline_*` = rgb(0.67,0.33,0.51) **sat 0.50** exactly (r11 outline was raw 0.76 — that part is fixed); map stays saturated. But full-sidewalk planes at sat 0.50/value 0.67 read as loud candy pink, dominate streets 03/04/19, and cost pair2+pair3 the A/B. Wall caps 1.03–1.28 + plaque verified; wall ROW rows still illegible (A7) |
| 5 | Panel stack LIFO; Map.open resets grid; Manage.open refuses; Ftue.complete one-command lowercase | **VERIFIED** | boot self-tests PASS ×2; live pixels: map→cosmetics→back keeps map, back empties; `Map.open {}` → neutral "Tap a block" card (r11 sticky selection fixed); `Manage.open {}` pre-FTUE REFUSES with `stack=[empty]` (r11 map-fallback fixed); `Ftue.complete {starter='bakery'}` ran the full five-remote dance, `tutorialDone=true` (r11 refused lowercase) |
| 6 | Canary round-12-2026-12-04 | **VERIFIED** | boot line + sync note |
| 7 | Regressions hold | **VERIFIED 16/17** | loss-day chain LIVE (day6 all-negative `profitable:0` → day7 streak reset to 1 ×3); Bakery +100 fixture verbatim; FTUE one-command; auction escrow full (numeric-id refusal → held 3100 → settle → landlord); offline deterministic (seed 21637579 == r11 byte-identical); campaigns ×1.25; upgrades true tier-3 cap (needed a cash re-drive — first drive at 15k hit the cash wall, not the cap); leaderboards banner+footer; advisor; hardening 11/11; zero OnClientEvent in the 60s window; 3 bakeries distinct (charms 0.958/0.995/0.959); pose beats PASS ×2; lamps 44; R6 rigs; car types. **NUANCE:** gait swing cap starves the noon crowd (see E4) |

---

## Scores (23 pieces; ACCEPT = ≥9/10 AND ≥90% fidelity)

| Piece | r11 | r12 | Verdict | Reason (ranked-first gap where REJECT) |
|---|---|---|---|---|
| A1 worldgen aerial | 7 | 7 | REJECT | pose claim never shipped; plate 29–40% vs ≥60; pair4 72% fidelity. Fix: port WorldGen's aerial numbers into the init.client pose table (one line) + re-shoot |
| A2 signage | 9 | 9 | ACCEPT | CAFE/NEWSSTAND/BARBERSHOP/FLORIST/BOOK STORE/BAKERY/HOTEL transcribable at every pose |
| A3 lighting | 8 | 8 | REJECT | night street excellent but sky contour-ring banding falsifies "de-banded"; dusk ramp crude (0.32@16:45 → 0.93@17:40). Fix: replace/patch the sky gradient (procedural or dithered plate), compress the darkness curve |
| A4 districts/tints | 8 | 7 | REJECT | sat 0.50 numerically at bar but full-sidewalk planes still read loud pink — palette break cost two A/B pairs. Fix: tint only thin kerb strips or push to sat ~0.32/lighter value; keep the outline |
| A5 city life | 9 | 9 | ACCEPT | beats PASS ×2, density (335/120 day), motion proven 7.5–9.8 & 24–45 studs/4.5s |
| A7 plaza | 8 | 8 | REJECT | plaque + ADVISOR read; leaderboard wall row text still illegible at plaza distance. Fix: surface-GUI prox enlarge or in-world "read" prompt |
| B8 chips | 9 | 9 | ACCEPT | chips == digest to the cent across 3 bakeries (124.53/95.93/86.55, streak 1) |
| B9 map | 9 | 9 | ACCEPT | Map.open resets grid (wart fixed); parity match=true; wart: Leaderboards.open force-selects B22 |
| B10 manage | 9 | 9 | ACCEPT | fixture line verbatim; refusal path fixed; staff 2/2; auto-stock |
| B11 camera | 8 | 8 | REJECT | stamps stable/drift honest, but golden pose == street pose (weak composition) and viewport still under the 1690×1080 reference |
| C14 offline | 9 | 9 | ACCEPT | 3h sim byte-identical to r11; rich per-day digest; ADR-002 catch-up |
| C15 campaigns | 9 | 9 | ACCEPT | ×1.25 / $200 / 24h |
| C16 leaderboards | 9 | 9 | ACCEPT | boards in pixels; STUDIO PREVIEW + SAMPLE ROWS + read-only footer honest |
| C17 advisor | 9 | 9 | ACCEPT | board in plaza pixels; zero script errors session-wide |
| C18 hardening | 9 | 9 | ACCEPT | 11/11 validators, burst 60→6 sliding, guards 0/0, limiter 20/120 |
| D19 identity | 8 | 8 | REJECT | identity carriers strong (street names, clock tower, docks) but no warm dusk moment — "golden" reads navy; ramp crude |
| D20 economics | 9 | 9 | ACCEPT | loss-day chain + streak reset + ADR-006 unlock all LIVE |
| E1 fixtures | 9 | 9 | ACCEPT | +$100/60 units verbatim; true tier-3 cap refusal; staff cap enforced |
| E2 perf/modularity | 8 | 8 | REJECT | fps 48–60 level=0 (big improvement over r11's 39–41 idle) but streaming verdict=unknown (3rd round), trim NOT run (638 savable), serverParts +20% (20177→24134), mem 2.7GB+ over target |
| E3 car-variety | 8 | 9 | ACCEPT | every r11 falsifier fixed: adjacency 0 same-type (21 near pairs), hubcaps+bumpers+lights all types, 4-stripe unionjack on hood; close-ups + parked-row pixels |
| E4 npc-avatars | 9 | 8 | REJECT | rigs/faces/motion hold, swing 35° works — but maxNpcs=24 vs 71 near-camera peds at day density: 7/10 movers glide, foreground rigs glide in your face. Fix: raise cap to ~48 (closed-form CFrame, trivial) or prioritize by screen coverage |
| R8 auctions | 9 | 9 | ACCEPT | full escrow chain live; hostile id refused |
| R9 permits | 9 | 9 | ACCEPT | ADR-006 unlock fired by real settlements |

**Summary: 14 ACCEPT / 9 REJECT / avg 8.57 (r11 8.64). REJECT delta: A4 −1, E4 −1; E3 +1.**

---

## Blind A/B (rubric 5×12=60 per side; key sealed before judging, revealed after)

| pair | pose | ours | ref | winner | fidelity | r11 |
|---|---|---|---|---|---|---|
| 1 | avenue-a | 43 | 45 | **REF** | 96% | ours won, 97% |
| 2 | business-row | 38 | 44 | **REF** | 86% | tie, 95% |
| 3 | bakery-corner | 39 | 41 | **REF** | 95% | tie, 95% |
| 4 | aerial | 31 | 43 | **REF** | 72% | ref won, 88% |

0–4 to the refs. The street pairs lost on the pink owned-sidewalk bands (pairs 2/3) and the bare
tan tile field (pair 2 right half); the aerial lost on the unchanged plate composition. Ours still
wins LIFE (faces, cars, paint) on every street pair — the ref wins architecture richness and
palette coherence.

---

## Ranked gaps (biggest first, builder-executable fixes)

1. **A1 aerial pose port never shipped** — `init.client.luau:771` still (636,420,508)→(336,0,208); WorldGen's rig moved but the capture contract didn't. Fix: one-line port of (573,190,393)→(420,0,208) (or the claimed (520,300,430)→(336,0,208)) into the pose table, re-measure plate % in the SAME rig the capture uses, re-shoot.
2. **E4 gait cap starves the noon crowd** — 24-swing cap vs 71 near-camera peds (day phase 335 people); foreground rigs glide. Fix: raise `ANIMATION.maxNpcs` 24→48 and/or recruit by screen-coverage (nearest + nearest-to-ray) instead of radius order.
3. **A4 pink sidewalk bands** — sat 0.50 on full sidewalk planes dominates streets; cost two A/B pairs. Fix: tint only the 2-stud kerb strip, or drop the carpet to sat ~0.32 / value ~0.8 (pastel wash), keep block outlines at the current blend.
4. **A3 sky banding** — concentric contour rings in the night street sky. Fix: swap the Sky celestial textures for a flat deep-navy face set or add a dithered high-altitude cloud plate; verify from the night-street pose, not just the aerial.
5. **A7 plaza wall row legibility** — caps grew 0.86→1.03 but rows still unreadable at plaza pose. Fix: enlarge wall row SurfaceGuis ×1.5 with max-distance scaling, or ship the "read boards" prox prompt that opens the panel.
6. **E2 hygiene debt** — streaming verdict unknown 3 rounds running; trim pass never RUN (638 savable); serverParts +20% in one round. Fix: run `Perf.trim` once at boot; retry the streaming property read on `workspace` after full replication (or via `pcall` on `Players.RespawnLocation`-style typed access), and gate new worldgen parts.
7. **D19 dusk ramp** — darkness 0.93 by 17:40; no golden moment. Fix: compress the darkness curve (≤0.5 until 17:30), restore a warm CoC/tint at 16:30–17:30, and give the golden pose its own composition (not == street).
8. **B11 capture contract** — viewport 1383×825 vs the 1690×1080 reference; golden pose == street pose. Fix: keeper loop window-size correction step + a dedicated golden CFrame.
9. **B9 wart** — Leaderboards.open force-selects B22. Fix: open the boards view without a selection (Map.open {} semantics).

## RESEND list (what the builder must redo for round 13)

- Aerial pose port + plate % ≥60 re-shot from the ACTUAL capture pose (A1)
- Gait cap raise + glide-free foreground (E4)
- Tint refinement: kerb-strip or pastel-wash carpets (A4)
- Night sky de-band verified at street level (A3)
- Plaza wall row legibility fix (A7)
- Perf.trim run + streaming verdict resolved + part-growth gate (E2)
- Dusk curve + golden pose (D19/B11)
- Leaderboards.open selection wart (B9)

## Evidence index

- `shots/01-day-aerial.jpg` … `19-three-bakeries.jpg` (19 frames; contaminated map-open frame in `logs/`)
- `ab/pair{1..4}_{X,Y}.jpg` + `ab/KEY.md` + `ab/.key_secret`
- `logs/boot.log` (key boot lines), `logs/qa-transcript.md` (raw QA + motion + gait + tints + watch), `logs/golden-probe-1740.jpg`
- `data/qa-state.json` (state, drives, digests, census, tints, plate fill), `data/scores.json` (23 pieces + claims + A/B)
