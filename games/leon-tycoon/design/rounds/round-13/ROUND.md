# ROUND 13 — CRITIC VERDICT (full re-judge, 2026-12-04)

Critic session: fresh playtest booted THIS session on studio c863953b (placeId 130801253090344),
handler coverage 39/39, LIFO + cosmetics boot self-tests PASS. All QA via the real client remote
(`QACommand:InvokeServer` from the Client datamodel); the loss-day drive fired the REAL
`BusinessConfigRequest` remote. Poses outside the 5-name capture table were shot via a
self-timeout RenderStepped hold (auto-disconnecting, tick-logged). 19 evidence shots + 5 zoom
crops, 4 blind A/B pairs (key sealed before judging, revealed after), numeric tint / fill /
gait / wall / rail measurement.

**BOTTOM LINE: 18 ACCEPT / 5 REJECT, avg 8.74 (r12: 8.57). Four of the seven round-13 claims
verified clean (pose port, gait cap, tints, streaming+panel+regressions), the dusk curve landed
against the printed reality (18:00, not the commit's 18:30), and the tint + perf work is real.
Two claims are falsified: the night sky STILL shows stepped concentric contour rings (3rd round
running, now brown-tinted), and the plaza wall "fix" scaled the canvas but left TextSize=8 —
the leaderboard rows went from illegible (r12) to literally invisible. The boot canary still
says round-12: stale label in a round-13 build. A/B went 0-4 again, but average fidelity rose
to 89.25% (r12: 87.25%) with the aerial pair jumping 72 -> 83 on the shipped pose port.**

---

## Claim table

| # | Claim | Verdict | Evidence |
|---|---|---|---|
| 1 | Aerial pose port (573,190,393 -> 420,0,208) | **MOSTLY TRUE** | live contract serves cframe=573,190,393 stamp=25f321b0 (r12 served 636,420,508); pixels show the plate reaching all four frame edges, docks + 2 boats integrated. BUT plate fill ~48% by the critic's row-extent math (bar >=60; inscribed diamond ~50% geometric max — WorldGen's own 69.6% uses a different metric), rail consist OFF-FRAME (runs at X=616), horizon ridge weak (flat teal backdrop) |
| 2 | Dusk curve (<=0.5 until 17:30, full by 18:00) | **VERIFIED (judged against the print)** | boot: 16:45=0.00 17:00=0.00 17:30=0.50 17:40=0.63 18:00=1.00 22:00=1.00; 16:45 shot reads bright plain day (r12 read 0.32 navy by 16:45); 17:30 shot bright with slight dimming; tint strength 0 per user decision — judged as normal daylight. The commit message's "18:30" is wrong; the code/print/pixels say 18:00 |
| 3 | Gait: maxNpcs 48 + ray recruitment | **VERIFIED** | maxNpcs=48 at LifeView.luau:195, coverageScore (apparent size x ray bearing) recruitment; kerb sample 12/12 movers swinging 8.9-35 deg (r12: 3/10, 7 glide); position deltas 33.2/47.4 studs over 5s; two 5s-apart kerb shots show different crowds mid-stride |
| 4 | Sky de-band + night floors | **HALF (sky half FALSIFIED)** | night floors 48,60,82 / 54,68,92 re-affirmed ✓; Atmosphere 0.22 + stars 2400 in boot — but the night street sky is a brown-amber dome with 8-9 stepped concentric polygon contour rings (crop-night-sky.png). 3rd consecutive round the de-band is claimed and the rings survive |
| 5 | Tints: kerb strips only, sat <=0.35, planes gone | **VERIFIED** | OwnerCarpet_* are 56x0x2 kerb strips; owned strip rgb(0.80,0.55,0.68) sat=0.32; NPC strips 0.22-0.24; map cell stays saturated; no magenta band in any street frame — small pastel patches only |
| 6 | Plaza walls: 1.03-stud rows, x1.5 canvas + distance scaling | **FALSIFIED (regression)** | canvas proximity scaling WORKS (live resizes x2.75 4752x1683 / x3.00 5184x1836 at 36-38 studs) and the SurfaceGui carries real rows (15 labels: 'MARISOL', '9', '$315') — but every TextLabel is TextSize=8 unscaled on a ~198 px/stud canvas = ~0.04-stud text. 25-stud fair-read shot: board shows row lines only, no text. Rows went from r12 "illegible" to INVISIBLE; the boot line "rows legible" is false in pixels |
| 7 | Streaming verdict: retry then 'declared' | **VERIFIED** | boot: unknown provisional -> pending attempt 1/2 retry=5s -> "streaming=on (declared) verdict=ok (declared)". No third 'unknown' |
| 8 | Panel back-order (reconcile, LIFO) | **VERIFIED** | live: Map.open -> grid reset (reset=true, selection=nil); Cosmetics.open -> stack [map > cosmetics]; back closes cosmetics first, map survives (shot 13); back empties. Boot self-tests PASS x2. Bonus: the r12 Leaderboards.open force-select wart is FIXED (selection=false) |
| 9 | Regressions hold | **VERIFIED 19/19** | loss-day chain LIVE (priceMult 1.5 real-remote: Grocer -38 st0; priceMult 0.5: two loss days -> dec=true), Bakery +$100 fixture verbatim, FTUE bypass (fresh profile -> free Bakery, permits=1, "streak 0 -" card), auctions escrow (held 3100 -> settle -> landlord; hostile id refused WITH example now printing — r12 message wart fixed), offline 3h deterministic (3 identical days; charms 0.958/1.028/1.049 distinct), campaigns x1.25/$200/24h, upgrades TRUE tier-3 cap (capRefused=true capReason=cap), leaderboards banner/footer honest, advisor line, hardening 11/11 + burst 60->6 + guards 0/0, zero OnClientEvent 60s, ADR-006 chain gate refused placement live, 3 bakeries distinct (floors 2/1/1, bladeSign t/t/f), pose beats PASS, lamps 44, R6 rigs, car types spread, rail consist moving (Z +1.57/6s, rigid) |

---

## Scores (23 pieces; ACCEPT = >=9/10 AND >=90% fidelity where a pair exists)

| Piece | r12 | r13 | Verdict | Reason (ranked-first gap where REJECT) |
|---|---|---|---|---|
| A1 worldgen/aerial | 7 | 8 | REJECT | pose port finally SHIPPED + composition transformed, but plate ~48% by the critic's fill math (>=60 bar), consist off-frame, ridge weak |
| A2 signage | 9 | 9 | ACCEPT | transcribable at every pose |
| A3 lighting | 8 | 8 | REJECT | dusk curve FIXED — but night sky contour rings persist (3rd round), now brown-tinted |
| A4 districts/tints | 7 | 9 | ACCEPT | planes structurally gone (kerb strips), sat 0.32/0.22-0.24 all <=0.35, map saturated |
| A5 city life | 9 | 9 | ACCEPT | beats PASS, density 325 day, motion proven |
| A7 plaza | 8 | 7 | REJECT | REGRESSION: wall rows invisible (TextSize=8 on a 4752px canvas); plaque + ADVISOR read |
| B8 chips | 9 | 9 | ACCEPT | chips == digest to the cent, live after the loss drive |
| B9 map | 9 | 9 | ACCEPT | grid reset; r12 force-select wart fixed |
| B10 manage | 9 | 9 | ACCEPT | fixture verbatim; staff 2/2; auto-stock |
| B11 camera/capture | 8 | 8 | REJECT | golden pose now has its own CFrame ✓ — viewport still 1383x825 vs 1690x1080, 4th round (documented deviation, keeper loop never re-applied) |
| C14 offline | 9 | 9 | ACCEPT | deterministic, rich digest, loss chain runs through it |
| C15 campaigns | 9 | 9 | ACCEPT | x1.25 / $200 / 24h |
| C16 leaderboards | 9 | 9 | ACCEPT | honest STUDIO PREVIEW; no forced selection |
| C17 advisor | 9 | 9 | ACCEPT | board in pixels; zero script errors session-wide |
| C18 hardening | 9 | 9 | ACCEPT | 11/11, burst 60->6, guards 0/0, limiter 6/120 |
| D19 identity | 8 | 8 | REJECT | day carriers strong + 16:45 no longer navy — night mood harmed by the brown ringed dome |
| D20 economics | 9 | 9 | ACCEPT | loss -> reset -> declining FULL live (ADR-007) |
| E1 fixtures | 9 | 9 | ACCEPT | +$100/60 verbatim; TRUE cap refusal |
| E2 perf/modularity | 8 | 9 | ACCEPT | trim RAN (-666/-40), streaming declared, serverParts 20542 boot < r12's 24134 end, fps 46-57 level=0 |
| E3 car variety | 9 | 9 | ACCEPT | hubcaps/bumpers/lights all types; unionjack 4-stripe in the foreground |
| E4 npc avatars/gait | 8 | 9 | ACCEPT | 48 cap + ray recruitment; 12/12 movers swing (r12 3/10); two-frame proof |
| R8 auctions | 9 | 9 | ACCEPT | escrow full; hostile-refusal message wart fixed |
| R9 permits | 9 | 9 | ACCEPT | ADR-006 gate refused placement live |

**Summary: 18 ACCEPT / 5 REJECT / avg 8.74 (r12 8.57). Deltas: A4 +2; A1, E2, E4 +1; A7 -1.**

---

## Blind A/B (rubric 5x12=60 per side; key sealed before judging, revealed after)

| pair | pose | ours | ref | winner | fidelity | r12 |
|---|---|---|---|---|---|---|
| 1 | avenue-a | 43 | 47 | **REF** | 91% | 96% |
| 2 | business-row | 41 | 47 | **REF** | 87% | 86% |
| 3 | bakery-corner | 44 | 46 | **REF** | 96% | 95% |
| 4 | aerial | 38 | 46 | **REF** | 83% | 72% |

0-4 to the refs (4th round running) but avg fidelity 89.25% (r12: 87.25%). The aerial pair
recovered +11 points of fidelity on the shipped pose port. Ours still wins LIFE on every street
pair (faces, swing, car detail); the ref wins architecture richness and full-bleed composition.
Pair 1 lost ground (-5): the ref's ornate corner + inline-name strips vs our flatter facade row
and the off-palette lavender district field.

---

## Ranked gaps (biggest first, builder-executable fixes)

1. **A7 plaza wall rows are INVISIBLE — regression with an exact mechanism.** The r13 fix
   enlarged the SurfaceGui canvas (x1.5 base -> x3 within 30 studs; live 4752x1683 observed)
   but every row TextLabel still renders at TextSize=8 UNSCALED = ~0.04 studs tall on a
   ~198 px/stud face. The data is in the gui (15 labels, real rows). Fix: set row label
   TextSize from the canvas (e.g. rows of 1.03 studs x ~198 px/stud x 0.72 em ~= 147 px), or
   TextScaled=true inside fixed row frames, and assert `TextLabel.TextBounds.Y > 0.5 *
   rowPixelHeight` at draw time so this can never silently regress again.
2. **A3/D19 night sky contour rings, 3rd round.** Atmosphere 0.22 + star dither did not remove
   the stepped concentric rings; they now render brown-amber at 22:00 (wrong mood too). Fix:
   stop trying to de-band the Atmosphere dome with numbers — replace the night SKY celestial
   face set with a flat deep-navy texture or cover the dome with a dark dithered cloud plate;
   verify from the night-street pose at 22:00 (crop the upper third), not from the aerial.
3. **A1 aerial fill bar still unmet (~48% vs >=60) + consist off-frame.** The pose port landed
   but the diamond is inscribed; to clear 60% the plate must overflow the frame corners. Fix:
   lower/tighten the aerial eye (e.g. eye ~(540,150,370) same look) until two plate corners
   clip off-frame, re-measure with the SAME row-extent math the critic uses, and route the
   capture across the rail leg (the consist lives at X=616 — outside any current frame; either
   extend the track into the bay ring or accept and document that the consist is not an aerial
   subject).
4. **B11 viewport, 4th round.** 1383x825 vs the 1690x1080 reference; the code adopted the live
   window as canonical (documented) but the r12-ranked keeper-loop correction step never
   shipped. Fix: one boot-time window check (viewport < 1690x1080 -> print the exact
   resize instruction and mark the session capture-contract DEGRADED) so it cannot pass
   silently.
5. **Stale canary.** Boot prints `code state round-12-2026-12-04` in a round-13 build. Content
   is provably round-13, but self-identification is the freshness proof. Fix: bump the canary
   string every round (a one-line change), ideally derive the label from the repo tag.
6. **A1 world palette: the lavender district field + tan empty-plot field.** Two same-color
   fields dominate the street pairs (pair2's right half is still bare tan tiles; pair1's left
   edge is a flat lavender field). Fix: break both fields with the existing kerb/lot-line
   vocabulary at higher density near the canonical cameras (street trees, kiosks, parked rows)
   before adding any new palette.

## RESEND list (what the builder must redo for round 14)

- Plaza wall row text: TextSize proportional to canvas + draw-time assertion (A7, regression)
- Night sky: replace/dither the dome, verified from the 22:00 street pose (A3/D19)
- Aerial: push the plate past the frame corners to clear 60% by row-extent + put the consist
  in-frame or document it out (A1)
- Viewport keeper loop at boot (B11)
- Bump the canary label every round (process)
- Field-breaking dressing near the canonical cameras (pair1/pair2 composition)

## Evidence index

- `shots/01-day-aerial.jpg` … `18-three-bakeries.jpg` + `00-aerial-contaminated.jpg`,
  `07b-dusk-1730.jpg`, `17-wall-read-25st.jpg`, `crop-*.png` (19 frames + 5 zoom crops)
- `ab/pair{1..4}_{X,Y}.*` + `ab/KEY.md` + `ab/.key_secret` (seed 1313)
- `logs/boot.log` (boot verbatim + later [perf]/[plaza] lines, canary + streaming + dusk numbers),
  `logs/qa-transcript.md` (raw QA: gait samples, tint probe, wall gui inspection, drives, rail,
  60s watch)
- `data/qa-state.json` (session, drives, captures, measurements, A/B), `data/scores.json`
  (23 pieces + claims + A/B with r12 deltas)
