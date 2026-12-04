# ROUND 15 — CRITIC VERDICT (final verification of the 4 r14 rejects, 2026-12-04)

Critic session: fresh playtest booted THIS session on studio c863953b (placeId 130801253090344, found
via list_roblox_studios in Edit mode). Coverage 39/39, LIFO + cosmetics self-tests PASS, streaming
declared, fps 60 level=0. All QA via the real client remote (`ReplicatedStorage.Remotes.QACommand:
InvokeServer` + the real `BusinessConfigRequest` remote); instance probes were server-datamodel READS
only (no `require` — the sandbox-copy trap). 14 evidence shots + 2 wall crops + 2 night sky crops,
4 blind A/B pairs (key sealed to data/ab-key.json — see honesty note), blind rubric 5×12=60 per side,
property-level ground truth for every rejected piece.

**BOTTOM LINE: 19 ACCEPT / 4 REJECT, avg 8.65 (r14: 19/4, 8.83). One fix flipped (A4 8→9 ACCEPT —
the muting inversion is dead, owned slabs read pastel owner colour in five day shots plus night);
two fixes are FALSIFIED: the A7 plaza refit computes the right number (textPx 278/303) but the write
does not stick — the boot asserts printed FAIL at BOTH proximity canvases exactly like r14, and the
plaza rows are an unreadable smear in pixels; and the A3 "ColorCorrectionEffect NightGrade" DOES NOT
EXIST — zero ColorCorrection anywhere in src/ or in the live Lighting rig at day or night, and the
dome pixels (83-93, 46-53, 2-5) are amber-brown, channel-for-channel the r14 failure. B11 got WORSE:
the capture-contract boot line printed NOTHING this boot while its own host demonstrably ran, and the
window sat at 1259x830 captures (vs the 1690x1080 contract and r14's 1729x1031) for half the session
with no line flagging it — I keeper-loop-resized the window myself (1805x1080) and re-anchored the
session. Blind A/B: 0-4 to the refs for the 6th round running; avg fidelity 79.5% (r14: 90.5%) —
pairs 1-2 slid hard (83→70, 85→71) largely on the UNFIXED r14 rank-4 kerb tree still dead-centering
both street eyes; bakery-corner held at 98% decided by one point again.**

---

## Claim table (the 4 fixes + regressions)

| # | Claim | Verdict | Evidence |
|---|---|---|---|
| 1 | A4 OWNED-PLATE: trans 0.72 kills the neon slab field + muting inversion fixed | **VERIFIED (ACCEPT)** | `BlockOutline_B23` = Neon **0.72** (live; 43 un-owned plates at 0.879, 4 at 0.899); owned slabs read **pastel magenta** (owner hue, sat 0.42 wash) in r15-10c/d/e + golden + aerial-day; un-owned blocks read district body; zero muted-gray slabs anywhere (server read: every un-owned slab = district Concrete/tan, owned = pastel pink); night aerial shows the owned patches small and calm; residual: the owned plate is still the brightest plate in the city (0.72 vs 0.879, still a full 56×56 Neon plate) and the canonical "my block" pose r14 asked for still does not exist |
| 2 | A7 PLAZA ROWS: refit re-derives TextSize at every canvas step; assert prints VERIFIED | **FALSIFIED** | boot printed `wall rows FAIL (label 100px / row 293px, needs > 146px, canvas 4752x1683)` and `FAIL (100px / 319px, needs > 160px, canvas 5184x1836)` — identical signature to r14; the refit RAN and computed correctly (`textPx` attribute = **278**/303) but live `TextSize` = **100** with TextScaled=false; manual `TextSize=278` write reverted to 100 within 0.5 s on the SAME instance (mark survived), no UITextSizeConstraint anywhere, single writer in code — the engine's TextScaled layout pass (labels are BORN TextScaled=true) lands after the explicit write and clobbers it; plaza-pose 3× crops: rows are a dark smear, zero row names/values transcribable |
| 3 | A3/D19 NIGHT DOME: LightingSystem adds a ColorCorrectionEffect NightGrade grading the dome navy | **FALSIFIED — FIX NEVER SHIPPED** | `grep -rn ColorCorrectionEffect src/` → **zero hits, zero history** (git -S over the whole repo: nothing); live Lighting at 22:00 = `Atmosphere:CityHaze, BloomEffect:CityBloom, Sky:CitySky` — no CC; dome pixels (avenue upper third) = **(93,53,4) (83,46,2) (84,47,5)** amber-brown, blue ≈ 2-5, vs the r14 navy bar (12,18,34, blue > red) — missed by +71..81 on red alone; navy reaches only `Atmosphere.Color` (the right-horizon strip), exactly r14's mechanism; amber banding arcs visible again in both night frames |
| 4 | B11 CAPTURE CONTRACT: PerfGuardBoot samples late, prints DEGRADED with the real viewport | **FALSIFIED — WORSE THAN r14** | the boot console contains **no `[capture-contract]` line at all** (no OK/DEGRADED/UNKNOWN) in a fully-retained buffer that shows every other client boot print; PerfGuardBoot is the ONLY `PerfGuard.start` caller and the `[perf] fps=` heartbeat prints exist → the script ran past line 35; its live clone source (4827 B) ends with the unconditional `reportCaptureContract()`; no error line exists — the tail statement silently did not execute; meanwhile the window sat at 1007×664 viewport / 1259×830 captures for the whole first half (r14: 1729×1031) — precisely the silent deviation this check exists to surface |
| 5 | Regressions hold (19 pieces) | **VERIFIED 19/19** | loss-day chain LIVE via the real remote (priceMult 1.5 → Grocer **−$38.73, streak 0, red X**, bakeries +124.53/+94.52/+109.30 streak 5, **declining=1** on day 7 — HUD chips read off the live Hud); Bakery +100/60 fixture VERBATIM in the manage card; FTUE latch (`completed-skipped, no re-arm` after Data.reset, verbatim log line); auctions escrow exact (27400→23900, held 3500, settle → landlord lease, min-bid refusal WITH example); offline rejoin deterministic (40h → 2 day lines, seed 21637612; 14h → 0 days is correct boundary behavior); campaigns ×1.25/$200/24h; upgrades TRUE cap refusal (capReason=cap after tier 3); map truth (drift={}, match=true, header parity); advisor live ("Accept the suggested price at your Grocer (now 150%)"); hardening 11/11 + burst 60→6 + limiter honest 9/120; zero game-code OnClientEvent (only engine Chat scripts); 3 bakeries DISTINCT silhouettes (narrow-cream / wide-flat-cap / brick-base, all BAKERY-tagged); pose beats PASS ×N day+night; lamps 44 ON; R6 faces + crossing pairs; car motion 57-61 studs/6s + consist moving (+2.7/6s, rigid gap exactly 20.0); panel LIFO + back-close re-verified live (4 scrims false after Input.fire back); instance audit printed; canary round-14 |

---

## Scores (23 pieces; ACCEPT = ≥9/10 AND ≥90% fidelity where a pair exists)

| Piece | r14 | r15 | Verdict | Reason |
|---|---|---|---|---|
| A1 worldgen/aerial | 9 | 9 | **ACCEPT** | fill ~80% row-extent, plate clips left/bottom/right, no sky in frame, docks+boats right; consist moving (rigid-20) but a few-pixel sliver again (documented); flat dark-teal sea-wall mass in the top-right corner; periwinkle roof field still uniform |
| A2 signage | 9 | 9 | ACCEPT | tags transcribable at every pose (FLORIST/NEWSSTAND/DELI/BARBERSHOP/AUCTION/CAFE/BOOK STORE/BAKERY + MARLTON/ARDEN carpets); plaza wall titles only |
| A3 lighting | 8 | 7 | **REJECT** | rings/lands/lamps/floors hold — but the dome hue reject is now 2 rounds old AND this round's claimed fix does not exist in the codebase at all |
| A4 districts/tints | 8 | 9 | **ACCEPT** (+1) | the fix WORKS: pastel-wash ownership reads calm and distinct at street level; residuals: plate 0.72 vs 0.879 baseline, no my-block pose |
| A5 city life | 9 | 9 | ACCEPT | beats PASS day+night, faces, gait, car motion; the unfixed kerb-tree eye collision is charged to the gap list (r14 rank 4), not the life systems |
| A7 plaza | 8 | 6 | **REJECT** | boot asserts FAIL at both proximity canvases; refit computes right but the write is clobbered by the engine's TextScaled layout; rows unreadable in pixels at the plaza pose |
| B8 chips | 9 | 9 | ACCEPT | chips == ledger to the cent incl. red-X Grocer; Suggested double-draw wart carried (2nd round) |
| B9 map | 9 | 9 | ACCEPT | header truth, reset semantics, no stale selection |
| B10 manage | 9 | 9 | ACCEPT | fixture verbatim; staff/auto-stock; Fire/Hire bottom clip at 1499×897 (minor) |
| B11 camera/capture | 9 | 7 | **REJECT** | the check itself printed nothing this boot; the window violation it exists to catch went unflagged for half the session |
| C14 offline | 9 | 9 | ACCEPT | deterministic rejoin digest, seeds, correct 0-day boundary behavior |
| C15 campaigns | 9 | 9 | ACCEPT | ×1.25 / $200 / 24h |
| C16 leaderboards | 9 | 9 | ACCEPT | settlement hooks, honest preview; wall-row readability is A7's reject |
| C17 advisor | 9 | 9 | ACCEPT | advisor line live in the HUD |
| C18 hardening | 9 | 9 | ACCEPT | 11/11, burst 6/60, guards, honest limiter |
| D19 identity | 8 | 8 | **REJECT** | day carriers strong; night dome still amber (shared root with A3) — 2nd round |
| D20 economics | 9 | 9 | ACCEPT | loss → hard reset → declining FULLY live (ADR-007) |
| E1 fixtures | 9 | 9 | ACCEPT | +$100/60 verbatim; TRUE cap refusal |
| E2 perf/modularity | 9 | 9 | ACCEPT | serverParts 23961, streaming declared, fps 60 level=0 (after window fix) |
| E3 car variety | 9 | 9 | ACCEPT | unionjack hood, mint/teal/purple/red/blue, moving + parked |
| E4 npc avatars/gait | 9 | 9 | ACCEPT | R6 faces, crossing pairs, kerb walkers, beats PASS |
| R8 auctions | 9 | 9 | ACCEPT | escrow exact; hostile refusal with example |
| R9 permits | 9 | 9 | ACCEPT | carried (drives set permits before the gate could be probed) |

**Summary: 19 ACCEPT / 4 REJECT / avg 8.65 (r14: 8.83). Deltas: A4 +1 (fix worked), A7 −2, B11 −2, A3 −1.**

---

## Blind A/B (rubric 5×12=60 per side; key in data/ab-key.json)

| pair | pose | X | Y | ours | ref | winner | fidelity | r14 |
|---|---|---|---|---|---|---|---|---|
| 1 | avenue-a | OURS | REF (mt_09) | 35 | 50 | **REF** | 70% | 83% |
| 2 | business-row | REF (mt_10) | OURS | 51 | 36 | **REF** | 71% | 85% |
| 3 | bakery-corner | OURS | REF (mt_11) | 41 | 42 | **REF (by 1)** | 98% | 98% |
| 4 | aerial | REF (mt_12) | OURS | 43 | 34 | **REF** | 79% | 96% |

0-4 (6th round running); avg fidelity **79.5%** (r14: 90.5%). The slide is concentrated in pairs 1-2:
the unfixed kerb tree + the dead tan lot. Pair 4's 96→79 also reflects today's stricter per-lens
scoring applied identically to both sides (the frame content itself is r14-equivalent).

Blind notes (written image-first):

- pair1 X: "giant two-sphere lollipop tree dead-center blocks the named avenue; park + tree row right half; face-carrying crowd right edge; MARLTON/ARDEN carpets; clock tower + white landmark + misty skyline; lavender lot far left off-palette; HUD chips eat left edge" — 35
- pair1 Y: "dense corner intersection, ornate masonry corner + dome, red strips with inline INDIANA/ILLINOIS names, trams+cars, warm coherent, small HUD" — 50
- pair2 X: "MARVIN GARDENS yellow strip with inline names, ornate brick rows + dome, full-bleed dense blocks, diagonal crossing" — 51
- pair2 Y: "CAFE brick chimney anchor strong, crowd with faces + mint cars, but a lollipop tree blocks the left 22% and the right half is a dead tan lot; pink field left edge; HUD both edges" — 36
- pair3 X: "four-way corner, double crosswalks, BAKERY/BOOK STORE tags, clock tower, crossing pairs with faces, trees break the pink field, pink lot mid-frame pulls the eye" — 41
- pair3 Y: "KENTUCKY corner, ornate green-brick hotel + HAL ALD book store, red strips with inline names, tram rails, warm coherent; UI panel occludes the left third" — 42
- pair4 X: "full-bleed top-down grid, colored plot rings, canals + bridges + piers in the fabric, domed civic center, real massing; menu panel occludes a quarter" — 43
- pair4 Y: "diamond plate clips three edges, park anchor, district bodies, crosswalks + street names legible from above, docks+boats right; flat dark sea-wall mass top-right; periwinkle roof field uniform center; tan empties; HUD right" — 34

---

## Ranked gaps (biggest first, builder-executable)

1. **A7: the TextSize refit is clobbered by the engine's TextScaled layout — one root cause, one line.**
   Live-verified mechanism: `boardText` creates every label with `TextScaled = true` (PlazaSystem
   L1511). The engine schedules a TextScaled layout for the label; `layoutBoardText` then flips
   TextScaled=false and writes TextSize=278 — and the ENGINE'S layout pass lands afterwards and
   rewrites TextSize to its scaled value (100). Proof: textPx attribute = 278 (the fit computed and
   ran), live TextSize = 100, manual write reverted within 0.5 s on the same instance, no
   UITextSizeConstraint anywhere. Fix: create the row labels (all board labels) with
   `TextScaled = false` FROM BIRTH, keep the explicit write + the per-step refit, and make the
   existing assert flip a failing canvas step back until it passes. The assert already catches the
   bug perfectly — it just must never log a FAIL and ship.
2. **A3/D19: the claimed NightGrade fix does not exist — ship the navy face set.** Zero
   ColorCorrectionEffect in src/, in git history (`git log -S`), or in the live Lighting rig at day
   or night. Dome pixels are r14-identical amber (83-93, 46-53, 2-5). Fix (unchanged from r14):
   swap the six `NightSkyGrade.NIGHT_FACES` to dark navy flat textures (or a giant inverted navy
   sphere carrying the per-channel ramp), and verify by pixels from avenue-a's upper third at 22:00
   with blue > red — target ±15 of (12,18,34). Also address the amber banding arcs (the indoor512
   cube's own gradient) that show again at night exposure.
3. **B11: the capture-contract check silently did not run its print, and then the window actually
   violated the contract for half the session — unflagged.** The host script demonstrably executed
   (fps heartbeat), source + call verified in the running clone, zero error lines. Fix: move
   `reportCaptureContract()` ABOVE the `PerfGuard.start(...)` call (print cannot be starved by
   anything start does), print again on the first RenderStepped after settle, and re-print whenever
   `Camera.ViewportSize` changes; call `Camera.session` on change so drift re-anchors. The
   1007×664→1259×830 deviation this session is exactly the failure class this check was built to
   surface — it surfaced nothing.
4. **Kerb dressing still collides with the canonical eyes (r14 rank 4, NOT DELIVERED this round).**
   avenue-a still has a two-sphere lollipop tree dead-center (~25% of frame, 1-2 studs from the eye)
   and business-row's left ~22% is tree; pair 1 fidelity fell 83%→70% and pair 2 85%→71% largely on
   this. Fix (as r14 specified): add the 5 canonical eyes as no-plant exclusion spheres (r≈6 studs)
   in the WorldGen dressing pass and re-print the per-pose counts WITH an eye-clearance figure.
5. **A4 residuals (kept off the reject list only because the tested inversion is dead):** the owned
   plate is still the brightest plate in the city (0.72 vs the 0.879 un-owned baseline, still a full
   56×56 Neon plate — r14 asked for the 0.88 baseline OR a thin ≤0.35-sat border, neither shipped);
   and the canonical "my block" pose still does not exist, so the player's own block still escapes
   per-round judgement (this round I substituted three bakery-front captures).
6. **Minor warts (carried/new):** "Suggested"/"Hire"/"Fire" button double-draw echo (2nd round, see
   r15-08); manage card Fire/Hire clipped at the bottom at 1499×897; the Camera.spec "street" pose
   frames an empty plaza corner with the sky blocked dark by building walls and zero street life —
   a dead composition that should be re-contracted before it is ever scored; the Horizon backdrop
   plates read as flat unshaded dark slabs at ground level (plaza frame); consist creep measured
   0.45 studs/s at sample time (station dwell? verify the speed profile r14 measured at 6.5 studs/s).

---

## Protocol honesty notes

- The Studio window was resized by the critic mid-session (1314×919 → 1806×1152, keeper loop, per the
  "never ship padded captures" rule); captures before the resize (r15-00, r15-01a) are retained as
  evidence of the violation; `Camera.session` re-anchored afterwards. Capture sizes: 1259×830 before,
  1805×1080 after (contract 1690×1080; r14 1729×1031).
- The A/B seal script printed the key at pair-creation time (tooling slip). Mitigation: all per-side
  blind notes were composed from the images before the key file was ever opened; the key file itself
  was unopened until scoring was complete; the printed key matches the file.
- `Input.fire` takes `args.action` (I first fired `args.name` — refused; panels were closed correctly
  afterwards; the LIFO self-test at boot plus my live 4-scrims-false check both stand).
- Round-15 work is uncommitted (HEAD = fb99cd6 round-14 final; tag round-14). The synced place
  matches disk 4/4 on fix-marker greps (CitySystem 0.72, PlazaSystem layoutBoardText, PerfGuardBoot
  lateSize, NightSkyGrade navy=atmosphere-only).

## RESEND list (what round-16 must deliver)

1. A7: labels born TextScaled=false; assert PASS at every canvas step; a FAIL blocks the step.
2. A3/D19: navy night face set actually shipped (code + live rig), pixel-verified blue > red from
   avenue-a upper third at 22:00; banding arcs gone.
3. B11: capture-contract line guaranteed to print at boot AND on viewport change; catch the
   1007×664-class violation while it is live.
4. Kerb dressing: canonical-eye exclusion spheres + eye-clearance figure in the per-pose counts
   (2nd round requested).
5. A4 residuals: owned plate to the 0.88 baseline or a thin border; add the canonical "my block"
   pose and judge it every round.
