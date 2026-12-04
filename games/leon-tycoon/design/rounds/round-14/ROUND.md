# ROUND 14 — CRITIC VERDICT (re-judge the 5 r13 rejects + re-affirm the 18 accepts, 2026-12-04)

Critic session: fresh playtest booted THIS session on studio c863953b (placeId 130801253090344),
coverage 39/39, LIFO + cosmetics self-tests PASS, streaming declared, fps 60 level=0. All QA via
the real client remote (`QACommand:InvokeServer`); the loss-day drive fired the REAL
`BusinessConfigRequest` remote. Custom poses shot through screen_capture's camera args with the
game CameraRig re-take verified after each frame. 19 evidence shots + 3 zoom crops, 4 blind A/B
pairs (seed 1414, key sealed before judging, revealed after), the same row-extent fill math as
r13, sky pixel sampling, and a frustum projection test for the rail consist.

**BOTTOM LINE: 19 ACCEPT / 4 REJECT, avg 8.83 (r13: 18/5, 8.74). Two of the five r13 rejects
flipped: the aerial pose finally delivers (plate fill 48% -> 79.6% by my math, corners clip,
first +13-point A/B jump), and the capture-contract boot check shipped as ranked. The night-sky
rings are finally DEAD after 4 rounds (the flat indoor512 swap worked) — but the dome now reads
amber-BROWN instead of the claimed deep navy, so A3/D19 stay rejects on a new hue bar. The plaza
wall regression is half-fixed: base-canvas rows are real text now (8px -> 100px) and the new
draw-time assertion works — and immediately caught the NEXT bug, which the builder shipped
anyway: the proximity rescale never re-derives TextSize, so rows fail their own assert at every
scaled canvas. The round's biggest NEW finding was hiding in the player's own block all along:
the ownership outline plates render as a 56x56 NEON slab at transparency 0.55 (un-owned: 0.88) —
a hot magenta field on the most-viewed ground in the game, worst at night. Blind A/B: 0-4 to the
refs for the 5th round running, but average fidelity hit 90.5% (r13: 89.25%) and the
bakery-corner pair was decided by ONE point.**

---

## Claim table

| # | Claim | Verdict | Evidence |
|---|---|---|---|
| 1 | Plaza wall rows readable at 25 studs | **FALSIFIED (half-fixed)** | base canvas 2592x918: rows VERIFIED print (label 100px / row 159px = 0.93 studs — the r13 invisible-8px regression IS fixed); but at the x2.75/x3.00 proximity canvases the rows grow to 293/319px while TextSize stays 100 FIXED (TextScaled=false, read live off both SurfaceGuis) = 0.46-0.50 studs; the game's own per-step assert prints `wall rows FAIL (label 100px / row 293px measured, needs > 146px)` twice at boot; 25-stud pixels: title ("BUSINESS COUNT" / "PORTFOLIO AVG (7D)") + footer ("TOP 25 DESC - 1 PLAYERS") legible, rank-1 gold band marginally legible ("1 …W77 5" / "$88.79-ish"), rows not transcribable; (boards carry 1 player this session so only 1 data row exists — the "≥3 names/values" bar is untestable here, but the assert FAIL proves the rescale bug at any row count) |
| 2 | Night sky flat navy, no brown, no rings | **HALF (rings half VERIFIED, navy FALSIFIED)** | `sky faces NIGHT (flat indoor cube) - indoor512_bk.tex` + stars 2400 in the log; pixels: the 4-round contour rings are GONE ✓, stars are real points ✓, faces are flat ✓ — but the dome samples (83,46,4) / (93,53,2) / (60,30,2) are amber-BROWN with blue≈2; the logged navy grade (12,18,34) only ever reaches `Atmosphere.Color` (the horizon air — near-black-navy at the horizon ✓), never the dome faces, which render the indoor512 texture's own warm color; night floors HOLD (48,60,82 / 54,68,92 re-affirmed in boot + roads/canopies readable in night pixels); lamps 44 ON + city glow 10 ON ✓ |
| 3 | Aerial fill ≥60% + consist in frame | **VERIFIED (fill) / DOCUMENTED (consist)** | live contract serves cframe 568,180,380 → (420,0,208) ✓; plate fill by the critic's row-extent math: row 84.0% / col 75.3% / combined **79.6%** (bar ≥60, r13 ~48%); SE corner clips off-frame (screen +0.67,-1.43), no sky in frame, docks+boats integrated right; consist: track extended to 132 studs (RailStation_Track1 z −38..+94), frustum projection puts both cars in-frame (screen 0.77-0.78 right-of-center) and the consist MOVES (z +85.2 studs/13s, rigid pair) — but in the capture it is a few-pixel sliver under the map chip/Settings HUD band: geometrically in frame, visually not a legible subject. Accepted and noted as documented per the round-14 instruction (the builder chose the pose) |
| 4 | Kerbside dressing breaks the fields | **VERIFIED + NEW DEFECT** | 12 trees / 4 kiosks / 8 parked cars live (tags per boot); pixels: avenue-a shows the tree row + benches + parked cars on the lavender lot; business-row shows a kiosk (orange canopy) + 2 white parked cars + trees breaking the tan field; old-town shows kiosk + trees both sides + parked mint pickup; golden frame has trees both edges. BUT the dressing was planted in the canonical camera eyes: avenue-a's frame-center ~30% is a giant kerb tree 1-2 studs from the eye, business-row's left third likewise — the boot print even counts them in-frame ("avenue 8L/3R, business-row 4L/2R") without noticing the eye collision |
| 5 | Capture contract line | **VERIFIED** | boot prints `[capture-contract] DEGRADED: viewport 1x1 < 1690x1080 — resize the Studio window to 1690x1080 before capture batches` — the line + instruction shipped exactly as ranked; ARTIFACT: the check samples before the viewport settles (1x1) while the live session viewport is 1383x824.8; the live-as-canonical deviation (documented r10) persists, now flagged instead of silent → B11 flips to ACCEPT with the timing wart as the residual gap |
| 6 | Canary round-14 | **VERIFIED** | `[sync] code state round-14-2026-12-04` ✓ (r13's stale-label catch fixed) |
| 7 | Regressions hold | **VERIFIED 19/19** | loss-day chain LIVE (priceMult 1.5 ×4 via the real remote → Grocer −45.40 streak=0 stOk=false → second sim → dec=TRUE; HUD chip shows "Grocer streak 0, last −$45.40" red X); Bakery +$100/60-unit fixture VERBATIM in the manage card; FTUE complete + Data.reset latch (cleared 5 businesses, tutorialDoneBefore=false again); auctions escrow exact (held 3100, cash −3100.000, settle → landlord lease, hostile id refused WITH example); offline rejoin digest 4 deterministic day lines + 5 DISTINCT charms (0.958/0.963/0.969/1.022/1.028); campaigns ×1.25/$200/24h; upgrades TRUE tier-4 cap (capRefused=cap); leaderboards honest STUDIO PREVIEW + TOP 25 footer; ADVISOR board legible in the plaza frame; hardening 11/11 + burst 60→6 + guards 6×0/0 + limiter 3/120; zero OnClientEvent session-wide; 3 bakeries DISTINCT (floors 2/1/2, bladeSign t/t/f, band/band/pair, charms 0.958/1.028/0.969); pose beats PASS ×2 boot prints; street lamps ON (44); R6 rigs + limb swing (kerb pair mid-stride, deltas 39.6-54.5 studs/~6s); car types spread (unionjack 4-stripe, taxi, mint pickup, wagon, van); rail consist moving (+85.2/13s rigid); map truth (drift={}, match=true); panel LIFO + back-close (boot PASS ×2 + live back + all scrims false); streaming declared; instance audit printed |

---

## Scores (23 pieces; ACCEPT = ≥9/10 AND ≥90% fidelity where a pair exists)

| Piece | r13 | r14 | Verdict | Reason |
|---|---|---|---|---|
| A1 worldgen/aerial | 8 | 9 | **ACCEPT** | fill 79.6% (bar ≥60) with corner overflow + no sky in frame; docks/boats integrated; consist documented; the uniform periwinkle roof-tile field is the remaining palette note |
| A2 signage | 9 | 9 | ACCEPT | transcribable at every pose incl. wall titles/footers |
| A3 lighting | 8 | 8 | **REJECT** | rings finally dead + lamps/glow/floors all hold — but the dome hue is amber-brown, not the claimed 12,18,34 navy; the grade reaches the air, never the faces |
| A4 districts/tints | 9 | 8 | **REJECT** | kerb strips hold (0.20-0.32) — but the owned-block outline plates are 56x56 Neon sat 0.51 at trans 0.55 vs 0.88 un-owned = hot magenta slab field where the player lives; muting inverted on that block (my slabs muted, un-owned vivid); server==client |
| A5 city life | 9 | 9 | ACCEPT | beats PASS, kerb motion proven numerically + visually |
| A7 plaza | 7 | 8 | **REJECT** | base-canvas rows fixed (100px = 0.93 studs) + the new draw-time assert works — and prints FAIL at every proximity canvas because TextSize is never re-derived (rows 293/319px vs text 100px); rank-1 band only partially legible at 25 studs |
| B8 chips | 9 | 9 | ACCEPT | chips == digest to the cent incl. the red-X declining chip; wart: button labels double-drawn (My Business / Suggested / Hire) |
| B9 map | 9 | 9 | ACCEPT | header truth, reset semantics, no stale selection |
| B10 manage | 9 | 9 | ACCEPT | fixture verbatim; staff 2/2; auto-stock |
| B11 camera/capture | 8 | 9 | **ACCEPT** | the ranked boot check + resize instruction shipped; deviation stays documented; residual: 1x1 boot-timing sample |
| C14 offline | 9 | 9 | ACCEPT | deterministic rejoin digest, 5 distinct charms |
| C15 campaigns | 9 | 9 | ACCEPT | ×1.25 / $200 / 24h |
| C16 leaderboards | 9 | 9 | ACCEPT | honest STUDIO PREVIEW + footer denominator; no forced selection |
| C17 advisor | 9 | 9 | ACCEPT | ADVISOR board in pixels; zero script errors session-wide |
| C18 hardening | 9 | 9 | ACCEPT | 11/11, burst 6/60s, guards 0/0, limiter 3/120 |
| D19 identity | 8 | 8 | **REJECT** | day carriers strong; night dome still wrong-hued (shared root with A3) |
| D20 economics | 9 | 9 | ACCEPT | loss → hard reset → declining FULL live (ADR-007) |
| E1 fixtures | 9 | 9 | ACCEPT | +$100/60 verbatim; TRUE cap refusal |
| E2 perf/modularity | 9 | 9 | ACCEPT | serverParts 20642, trim −656/−50, streaming declared, fps 60 level=0 |
| E3 car variety | 9 | 9 | ACCEPT | unionjack/taxi/pickup/wagon/van + hubcaps/bumpers/lights |
| E4 npc avatars/gait | 9 | 9 | ACCEPT | R6 rigs, 12 tracked movers 39.6-54.5 studs, mid-stride in both kerb frames |
| R8 auctions | 9 | 9 | ACCEPT | escrow exact; hostile refusal with example |
| R9 permits | 9 | 9 | ACCEPT | carried (this session's drives set permits before the gate could be probed; no contradiction) |

**Summary: 19 ACCEPT / 4 REJECT / avg 8.83 (r13 8.74). Deltas: A1 +1 (ACCEPT), B11 +1 (ACCEPT), A4 −1 (regression found), A7 +1 (still reject).**

---

## Blind A/B (rubric 5×12=60 per side; seed 1414, key sealed before judging, revealed after)

| pair | pose | X | Y | ours | ref | winner | fidelity | r13 |
|---|---|---|---|---|---|---|---|---|
| 1 | avenue-a | REF (mt_09) | OURS | 39 | 47 | **REF** | 83% | 91% |
| 2 | business-row | REF (mt_10) | OURS | 40 | 47 | **REF** | 85% | 87% |
| 3 | bakery-corner | OURS | REF (mt_11) | 45 | 46 | **REF (by 1)** | 98% | 96% |
| 4 | aerial | OURS | REF (mt_12) | 44 | 46 | **REF (by 2)** | 96% | 83% |

0-4 (5th round running) but avg fidelity **90.5%** (r13: 89.25%). Pair 4 recovered another +13 on
the tightened pose (96% — one point behind the best pair); pair 3 is now decided by a single
point. Pair 1 slid −8: the new kerb tree sits IN the avenue-a eye and blocks ~30% of the frame —
our own r14 dressing cost us the pair the pose was named for. Blind notes (written pre-reveal):

- pair1 X: "dense corner intersection, ornate masonry corner + dome, red strips with inline INDIANA/ILLINOIS names, trams+cars, warm coherent, small HUD" — 47
- pair1 Y: "giant lollipop tree dead-center-left blocks the avenue the pose is named for; park + benches mid-frame; face-carrying crowds, taillights, name carpets, clock tower behind; lavender car-park field left edge reads off-palette; HUD chips eat the right third" — 39
- pair2 X: "MARVIN GARDENS yellow strip with inline names, ornate brick rows + dome, full-bleed dense blocks, diagonal crossing" — 47
- pair2 Y: "CAFE brick tower anchor strong, kiosk + white parked cars finally break the tan field, unionjack car + walkers with faces; left third blocked by a kerb tree, tan field still owns the right half; HUD right" — 40
- pair3 X: "twin two-band towers + white landmark, 4 crosswalk paths, queues both streets, crossing crowd with faces, BOOK STORE signage transcribable, trees; tan grid flattens the mid-ground; lavender field far left" — 45
- pair3 Y: "KENTUCKY corner, ornate green-brick hotel + HAL Ald book store, red strips with inline names, tram rails, warm coherent; UI panel occludes the left third" — 46
- pair4 X: "diamond plate to ALL FOUR edges (buildings clip top/left/bottom, docks right), park anchor, district bodies, crosswalks + street names from above, no sky; periwinkle roof-tile field uniform bottom-left, tan empties, pink owned patch top-center; consist a sliver under the HUD" — 44
- pair4 Y: "full-bleed grid, colored plot rings, canals + bridges + piers in the fabric, domed civic center, real massing; menu panel occludes a quarter" — 46

---

## Ranked gaps (biggest first, builder-executable fixes)

1. **A4: the owned block renders as a Neon magenta slab field (NEW, worst-at-night).**
   Mechanism measured live: `BlockOutline_B11/B23` (owned) = 56x0.2x56 plates, Material **Neon**,
   Color (0.67,0.33,0.51) (sat 0.51), **Transparency 0.55** — every un-owned block sits at 0.88-0.90.
   Rendered pixels (234,111,176)/(226,106,170); at night the Neon stays bright and reflects pink up
   the brick walls (shot 19). Round-01 explicitly rejected "a glowing pink plate" and the plate was
   supposedly "sunk onto the block floor and faded to a map hint" — the owned state un-fades it.
   ALSO inverted on that block: the player's own slabs render muted Concrete (0.41,0.29,0.27) while
   the 32 un-owned slabs of B11 stay vivid Brick (0.71,0.28,0.18). Fix: give owned plates the same
   0.88 base (mark ownership with the existing 0.32-sat kerb strips + map chip only), or drop the
   plate to a thin border at sat ≤0.35; apply the mute rule per-slab uniformly. It escaped r12/r13
   because no canonical pose looks at the owned block — add a canonical "my block" pose so it gets
   judged every round.
2. **A7: plaza wall TextSize is derived once from the base canvas; the proximity rescale never
   re-derives it.** Live read: TextScaled=false, TextSize=100 fixed while row frames grow to
   292.5/319.3px at x2.75/x3.00 — the game's own per-step assert prints FAIL (needs >146/160,
   measures 100). The r13 ask (assert at every canvas step) shipped and IMMEDIATELY caught this —
   but the code logs the failure and ships it anyway. Fix: re-run the existing TextSize derivation
   inside the canvas-rescale callback (it is already computing box×canvas — it just never runs
   again), or drop the fixed size for TextScaled=true with the constraint raised, keep the assert,
   and make a FAIL flip the canvas step back until it passes.
3. **A3/D19: the night dome hue is brown-amber; the navy grade never reaches the faces.**
   The flat indoor512 swap killed the rings (finally), but the cube's own warm beige is what now
   fills the zenith: pixels (83,46,4)/(93,53,2)/(60,30,2) vs the logged Atmosphere.Color 12,18,34 —
   which only colors the horizon air. Fix: keep the flat-face swap but use a DARK NAVY face set
   (six flat 8x8 navy textures via editable images, or a desaturated/grey cube tinted by the
   existing grade), or paint the dome with a giant inverted dark sphere carrying the same
   per-channel ramp; verify from the avenue-a pose upper third (where the brown is judged), not
   from the property values.
4. **Kerb dressing collides with the canonical camera eyes (cost pair 1 −8 fidelity).** The trees
   were counted per-pose ("avenue 8L/3R, business-row 4L/2R") but none was checked against the eye
   ray: avenue-a (352,14,140) has a tree crown at 1-2 studs blocking the frame center; business-row
   (66,11,130) blocks its left third. Fix: add the 5 canonical eyes as no-plant exclusion spheres
   (r≈6 studs) in the WorldGen dressing pass and re-run the pose-beat counters — the counts stay,
   the eyes clear.
5. **Capture-contract check samples before the viewport settles.** Boot prints viewport 1x1 vs the
   live 1383x824.8 for the whole session. Fix: re-check after the first RenderStep/frame settled
   (or re-sample on Camera.session) so the DEGRADED line reports the real viewport; keep the
   resize instruction either way.
6. **Button labels double-draw (new UI wart).** "My Business", "Suggested", "Hire", "<Prev/Next>"
   render an overlapping dark echo copy offset ~2px — reads as a rendering bug at 100% zoom (see
   shots 13/14 bottom corners + manage panel). Fix: one TextLabel per button (drop the shadow
   duplicate or give the shadow real offset+transparency).

---

## RESEND list (what round-15 must deliver)

1. A4 owned-block plates: transparency to the un-owned baseline (or sat ≤0.35 border), mute rule uniform, canonical "my block" pose added + judged.
2. A7: TextSize re-derived inside the canvas-rescale callback; assert must PASS at every step (and block the step that fails it).
3. A3/D19: navy night face set (or dome-sphere grade); verified by pixels from the avenue-a upper third at 22:00 — target: dome samples within ±15 of a navy ramp per channel, blue > red.
4. Kerb dressing: canonical-eye exclusion spheres; re-print the per-pose counts with an "eye clearance" figure.
5. B11: boot contract check re-sampled after settle.
6. Button label double-draw removed.

## Evidence index

- shots/: 01-day-aerial, 01b aerial-consist, 02-day-street, 03-avenue-a, 04-business-row, 05-bakery-corner, 06-old-town, 07-plaza, 08/09-wallread-25st, 10-day-3bakeries, 12-golden-1645, 13-ui-manage-OPEN, 14-ui-map-OPEN, 15/16-npc-kerb pair, 17-night-avenue-t0, 18-night-aerial, 19-night-street, crops (wallread L/R 2x, night sky, aerial-consist 3x)
- ab/: 4 shuffled pairs + KEY.md (seed 1414, revealed after judging)
- logs/: boot.log (verbatim key lines), qa-transcript.md (raw replies + mechanism reads)
- data/: scores.json (23 pieces, r13 deltas, fidelity per pair), qa-state.json (drive outputs, mechanisms, measurements)
