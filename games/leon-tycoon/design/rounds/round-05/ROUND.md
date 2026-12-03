# ROUND-05 — CRITIC VERDICT (round-05 loss-day economy + hardening + asset-scan judged; the dead session's captures judged without re-capture)

Date: 2026-12-02 (completion session; the original round-05 critic session died mid-round after
capturing, before verdicts). Fresh playtest #1 of this session; sync live; boot prints
`[sync] code state round-05-2026-12-02` + `[QA] handler coverage 26/26 commands (0 missing,
0 orphaned)`. Gate GREEN 459 specs / 20 files (claimed; tag round-05 pushed).

**Headline: 5 of 20 pieces ACCEPT (loss-day chain, auctions, advisor, hardening, economics
identity) — 15 REJECT.** The round-05 engineering wave is REAL: the loss day that was
impossible in round-04 now settles at −38.068 three days running with a live streak reset,
declining state and chain-gate closure; the auction system boots and moves real escrow;
`QA.hardening` is finally runnable; `Permits.walk` no longer wipes a live profile. The visual
half improved but did not close: the horizon ring is STILL absent, golden hour is STILL not
warm, and the >=3-transcribable-signs bar is now failed on ALL THREE street poses (round-03b
had one passing pose). New defects this round: streak-chip glyph renders as a tofu box, the
chip streak never syncs from the server, and the map header business count is wrong.

## Process notes

- The 14 `after-*` captures in `shots/` are the dead session's; judged without re-capture per
  the round brief (md5-unique verified). THREE are pw-test*.jpg calibration leftovers, not
  judged. The task brief said "16 valid captures"; 14 real captures exist, and **4 of the 14
  are invalid for their labels** (see below).
- **CAPTURE-METHOD DEFECT (affects all 14):** every capture is a WINDOW capture — the top
  ~20-25% of every frame is Roblox Studio chrome (title bar, menu bar, ribbon, Rojo panel,
  Client/Server tabs). Round-01..03 used viewport `screen_capture` with no chrome; the dead
  session fell back to `logs/printwindow.ps1` (the pw-test shots are its calibration). Both
  blind judges flagged the chrome unprompted. Next round must crop below the Client/Server tab
  row or restore viewport capture.
- **Invalid captures (4):** `after-golden-17h-aerial` (reads as NIGHT — saturation profile
  ≈ the night aerial), `after-night-22h-street` (reads as DAY — profile ≈ golden street),
  `after-ui-manage` (no panel open — empty state), `after-ui-map` (CityMap modal not open —
  only the right-rail minimap). 10 of 14 captures are honest evidence.
- All QA drives went through the REAL remote path (Client datamodel `QACommand:InvokeServer`;
  real `BusinessPlaceRequest`/`StaffRequest`/`BusinessConfigRequest` fired from the client with
  reply capture). `Permits.walk` was fired WITHOUT confirm deliberately; the live profile was
  never wiped and Hotel unlockability is therefore untested live this round.
- Blind A/B: sides randomized before judging (`C:\Users\PTW\AppData\Local\Temp\ab5\key.json`),
  both sides scored through the zai MCP route with one identical per-side rubric; key written
  after judging (`ab/KEY_after_judging.txt`). A 4th-pair re-check of p3/p4 via a sub-agent
  vision route failed (attachment delivery) and was discarded — the zai-route verdicts stand.
- Saturation measured with the dead session's own `logs/measure_saturation.py` on all 14 shots
  (`logs/saturation-street.txt`, `logs/saturation-night-ui.txt`).

## Claim verification (round-05 claims -> observed)

| # | Claim | Verdict | Evidence |
|---|---|---|---|
| a | Loss-day chain: Grocer +77 suggested -> −38.5 max ×3, streak reset, chip ✗, declining after 3 loss days | **PASS (server) / PARTIAL (chip)** | Suggested: net +72.761 (charm 0.968/−3.2%, upkeep 0.973/−2.7%; fixture +77 at neutral quirks). Max $9: −38.068 on days 1/2/3 (fixture −38.5, −1.1% quirk); revenue 464.64 → 130.68 = units collapse (priceElasticity 4 live). streakOk=false ×3, streak stays 0 = reset. Report declining:1 on day 3; day-4 revenue decayed further to 121.968 (declining decay live). Chain gate CLOSED after the losses (real-remote Bakery → refused "chain"). Chip: QA-path placement never reaches the HUD ("No business yet" — round-04 sync gap 2 still open); after a REAL placement the chip renders but its glyph is a TOFU BOX and its streak NEVER updates (no streak payload). |
| b | Bakery regression settles exactly +100 (300−120−40−10−30) | **HALF** | Live: +111.47 (revenue 308.4, charm +2.8%, upkeep −2.3%). The exact +100 holds only under baseline economics (charm 1/upkeep 1) — pinned in tests/settlement_logic.spec.luau (assert net==100). Per-instance identity shifts the live number +11.5%; a fresh player never sees +100 exactly. |
| c | QA.hardening {} → typed report, validators 11/11, burst 60→6, sliding-window line | **PASS** | {checked 11, refused 11} / {60 calls → 6 allowed, 60s} / "limiter 7/120 in a sliding 60s window - 113 slots free" / 6 guards at 0 failures. The round-03b C18 biggest gap is closed exactly as prescribed. |
| d | Permits.walk {} without confirm → refused with exact guard text, no wipe | **PASS** | "Permits.walk wipes your profile - pass confirm=true (you own 2 slab(s), 2 business(es) right now)"; State.dump unchanged after. Round-04's wipe bug fixed. |
| e | Asset.scan {} → exhaustive counts + consumer/no-consumer line | **PASS with defect** | Boot AND on-demand: "no consumer in DataModel (25644 instances, 13 roots, 20 content properties)" + 13-line root breakdown + 3 hints. DEFECT: QA reply says roots=12, boot stamp says 13; the 3 ContentId boot errors STILL have no named consumer — root cause unfixed. |
| f | Auction start/bid/settle with escrow prints; Input.fire manage/back; Map.select header | **PASS with defect** | A1 opened force @3000 (floor 1000 correctly refused below min); bid 3000 escrow printed (58227.037→55227.037, held 3000, single charge); settle → B31 leased, R8 rent to landlord, AuctionWon analytics, sync "1 leased". Input.fire manage/back: handled=true, panel opens/closes. Map.select detail + header. DEFECT: header "1 business" with 2 live businesses. |
| Visual: horizon ring | **FAIL (3rd round)** | Aerial: "featureless fog plane"; shallow: flat water-sky line, no hills/trees/ring. |
| Visual: warm golden 17:00 | **FAIL (2nd round)** | White blown sun, cream walls, no amber, shadows 1-1.5×; golden aerial capture invalid (night content). |
| Visual: >=3 transcribable signs at 25 studs | **FAIL (worse)** | avenue-a 1 (a street-name paint), business-row 0, bakery-corner 0 — round-03b had bakery-corner at 3. Fascia words illegible at this capture resolution or shrunken. |
| Visual: 2-band walls | **PASS (first time)** | business-row 3 clear midground + 5+ distant; bakery corner consistent brick-base/plaster-upper scheme. |
| Visual: unowned ≤0.35 desaturation | **PASS in pixels (first time)** | Aerial: "unowned plots desaturated pale white/gray, owned vividly saturated, minimap consistent" (r-04 measured 0.35 max server-side; now visible). |
| Visual: street names legible | **PASS (first time)** | "CLEAN AIR STREET TERRACE", "MAPLE ST"/"CANAL ST", "CANAL ST/EAST ST" read from street poses. |
| Visual: clock dial readable | **HALF** | White face + 2 dark hands (10:10) — hands readable ~150-200 studs; NO numerals ever. Up from "small pale patch". |
| Visual: night readability | **HALF** | Night plaza/aerial real and readable — but via ALBEDO not light: 0 confirmed light sources from aerial, plaza lamps render as dark spheres with no glow, night-street capture invalid. |

## Scores & verdicts (ACCEPT = ≥9/10; fidelity ≥90% where a ref applies)

| Piece | R-03b | R-05 | Verdict |
|---|---|---|---|
| A1 worldgen aerial composition | 5 | **7/10** | REJECT |
| A2 ambience kit facades | 5 | **5/10** | REJECT |
| A3 lighting (golden/night) | 6 | **5/10** | REJECT |
| A4 districts + ownership tints | 4 | **8/10** | REJECT |
| A5 city life restage + density | 7 | **6/10** | REJECT |
| A6 QA fixes (park/chain/scan) | 7 | **8/10** | REJECT |
| A7 plaza (kiosk/walls) | 6 | **7/10** | REJECT |
| B8 LifeView + HUD clock chip | 9 | **7/10** | REJECT (regression) |
| B9 ManagePanel + ledger | 7 | **5/10** | REJECT (no pixel evidence) |
| B10 CityMap | 7 | **5/10** | REJECT (no pixel evidence + wrong header count) |
| B11 Camera/Input/Settings | 5 | **7/10** | REJECT |
| C12 permits/chain/streak/loss-day | 6 | **9/10** | **ACCEPT** |
| C13 rent/auctions | 4 | **9/10** | **ACCEPT** |
| C14 offline catch-up | 8 | **8/10** | REJECT |
| C15 campaigns/upgrades | 8 | **8/10** | REJECT (not re-driven) |
| C16 leaderboards | 6 | **6/10** | REJECT |
| C17 advisor | 9 | **9/10** | **ACCEPT** |
| C18 hardening | 6 | **9/10** | **ACCEPT** |
| D19 archetype identity | 6 | **6/10** | REJECT |
| D20 economics uniqueness | 9 | **9/10** | **ACCEPT** |

5 ACCEPT / 15 REJECT (round-03b: 3/17).

## Blind A/B (4 pairs; per-side rubric identical; key in ab/KEY_after_judging.txt)

| Pair | Ours | Ref | Sums | Winner | Fidelity ours | Δ vs r-03b |
|---|---|---|---|---|---|---|
| p1 avenue-a × mt_09 | 17 | 16 | — | **OURS** (narrow) | ~80% | +10 |
| p2 business-row × mt_10 | 16 | 16 | — | TIE | ~70% | +5 |
| p3 bakery-corner × mt_11 | 17 | 15 | — | **OURS** | ~90% | 0 |
| p4 aerial × mt_12 | 15 | 13 | — | **OURS** (narrow) | ~75% | +15 |

First round where the remake does not lose every pair (2 wins, 1 tie, 0 losses). Ours loses the
text/signage aspect on 3 of 4 pairs and carries Studio chrome in every frame; the p4 win is
against a weak reference (mt_12 is itself a Reshade-test shot with heavy HUD).

## Ranked gaps per REJECT (biggest first, builder-executable)

### A3 lighting — 5/10 (worst visual piece)
1. **BIGGEST: golden hour still does not read warm** (third consecutive claim cycle). Fix: at
   the golden bucket set ClockTime ≈ 17.5, tint the SunRays/sun disk to RGB(255,190,130),
   add a warm ColorCorrection tint + raise Atmosphere haze, then VERIFY FROM after-golden-17h
   pixels: sunlit walls must sample amber, shadows ≥2× object height.
2. Plaza lamps render as unlit dark spheres at night — add emissive head material or a night
   PointLight per lamp so the night plaza has anchor light.
3. Night city has zero photometric life from the aerial (0 light sources) — add emissive
   window textures + lamp pools on the main grid so the night aerial shows the district activity.

### A2 facades — 5/10 (regressed on signage)
1. **BIGGEST: ZERO poses meet ≥3 transcribable signs** (bakery-corner went 3 → 0). Fix: bump
   fascia text cap height again, verify legibility AT THE CAPTURE RESOLUTION (1550×1082
   window captures), and place ≥3 labeled facades within each judged pose's frustum.
2. Full shopfront coverage is 0-3 of 12+ per pose. Fix: raise the ambience facade share and
   give player businesses street-side doors+glazing (avenue-a shows openings but no fascia).
3. No awnings/stripes anywhere (the r-03b S34 green-sphere recipe is the exception, not the rule).

### B9/B10 UI evidence — 5/10 each
1. **BIGGEST: the manage panel and the map modal were never captured open** — after-ui-manage
   shows the empty state, after-ui-map shows only the minimap. Fix the capture procedure
   (Input.fire manage → capture; Input.fire map → capture) and re-judge both panels in pixels.
2. CityMap header says "1 business" with 2 live businesses — recount from the live registry on
   every settlement/place/lease.
3. Round-03b's manage-panel clipping fix is still unverified in pixels.

### B8 HUD chips — 7/10 (regression from 9)
1. **BIGGEST: the streak chip glyph renders a TOFU BOX** (clock-tower shot, "□ Grocer streak 0").
   Round-04 verified real glyphs. Fix the font fallback for ✓/✗/− (GothamSSm lacks them? swap
   to BuilderSans or draw the glyph) and re-verify with a zoomed chip crop.
2. The chip streak NEVER updates from the server — no payload carries streak (documented gap
   since round-04). Add streak to BusinessConfigReply/SettlementDigest-driven sync so the chip
   can flip ✓→✗ on a real loss day.
3. Fresh business (streak 0) renders ✗ — streak 0 is not a loss; show the muted dash state
   until the first settlement.

### A1 worldgen aerial — 7/10
1. **BIGGEST: the horizon ring is still absent** (aerial: featureless fog plane; shallow: bare
   water-sky seam). Fix: place the hill/tree ring (or at least a haze-band + 2-3 distant
   silhouette masses) so it intersects the aerial frame edge AND the shallow-pose horizon.
2. Zero life visible from the aerial — seed the perimeter roads with visible car queues or
   accept that density beats must be proven by sampling, not pixels (state which).
3. The exit bridge shows a possibly-broken mid-span gap in the shallow shot — verify geometry.

### A4 districts — 8/10 (closest visual piece)
1. **BIGGEST: owned magenta still garish** — 2 of 4 blind pairs dinged color harmony for the
   magenta plots/strips ("flooding the lower-left", "buzzes harshly"). Fix: keep unowned ≤0.35
   (working) but pull the OWNED magenta ~20% toward the block hue or cap its area, and verify
   blind again.
2. Avenue-a crosswalks render violet/purple instead of white — material/texture bug on that
   crossing set.

### A5 city life — 6/10
1. **BIGGEST: business-row/old-town ped beats still below target** (boot: 1.3p and 1.6p; the
   ≥4 cars + ≥6 peds pose claim fails on 2 of 3 poses in pixels). Fix: route/bias walks
   through the business-row street and assert beats by position sampling per pose.
2. Night clustering absent — plaza empty at 22:00, actors scattered on periphery. Cluster night
   actors near lit windows/lamps once A3's lamps are lit.
3. avenue-a life reads thinner than round-03b's same pose (5c/5p vs 13-15/7-9) — verify no
   density regression came in with the round-05 economy wave.

### A7 plaza — 7/10
1. **BIGGEST: info/leaderboard boards are blank from the spawn angle** — no header
   transcribable. Fix: bigger header text + lit face material (same treatment as A2 fascias).
2. PLAZA KIOSK nameplate crops at the frame bottom in the spawn pose — pull the spawn camera
   back or shrink the kiosk.
3. Lamps unlit at night (see A3).

### C16 leaderboards — 6/10
1. **BIGGEST: wall content unreadable/blank from the plaza** — the readable-surface question
   (panel vs wall) is still unanswered in pixels. Fix: bump row/header size OR declare the
   panel the readable surface in the design doc and render the walls as dummy art.
2. Footer/studio-preview fixes from round-04 unverified this round (no panel pixels).

### C14/C15 — 8/10
1. Offline: no fresh rejoin-catch-up retest this round; digest has no client surface.
2. Campaigns/upgrades: not re-driven; tier-3 cap still unreached via the rate limiter. Re-drive
   in the next playtest.

### A6 — 8/10
1. **BIGGEST: the 203785492 asset-error consumer is still unnamed** (3 boot errors persist).
   The scan narrows but doesn't close — implement the hint-1 flow (expand the grouped error,
   read the setter stack) and name the consumer in the boot line.
2. Asset.scan reply roots=12 vs boot stamp 13 — align the counts (the 13th is "DataModel (rest)").

### D19 — 6/10
1. **BIGGEST: archetype still not identifiable** — fascia bands + a diamond icon exist, but no
   legible label and no bakery props; "none can be confirmed" as bakeries. Fix: street-side
   archetype fascia label ("BAKERY") + marker as the DEFAULT on every player business.
2. Across-archetype distinctness untested again (only one archetype placed).

### B11 — 7/10
1. **BIGGEST: zoom/pitch caps and the settings panel unverified** — drive them via a QA hook
   and print cap/refusal lines.
2. Window-capture chrome pollutes every pose — restore viewport capture or crop.

## Before → after vs round-03b

- Fixed and VERIFIED: loss-day chain end-to-end (the round-04 blocker), auction boot + escrow
  flow, QA.hardening runnable, Permits.walk guard (no wipe), 2-band walls, unowned tint
  desaturation visible in pixels, street names legible, clock hands, aerial landmarks 1 → 3-4,
  roof/plot tints 2 → ~7, aerial fidelity 60% → 75%.
- Regressed: bakery-corner transcribable signs (3 → 0), streak chip glyph (real → tofu), HUD
  chip streak sync still open and now demonstrably wrong in a live loss scenario, capture
  method (viewport → window with chrome), night-street and golden-aerial captures invalid.
- Still NOT visible after three rounds of claims: horizon ring, warm golden cast, ≥3
  transcribable signs per street pose, readable clock numerals, night lamp glow.

## RESEND list (what comes back next round)

1. **A3 lighting**: warm golden pixels + lit night lamps + emissive windows (re-judge blind).
2. **A2/D19 facades + identity**: ≥3 transcribable fascias per pose + archetype labels; re-verify
   at the capture resolution, not in the tree.
3. **B9/B10**: capture manage panel + map modal OPEN (Input.fire path), fix the header business
   count, verify the r-03b clipping fix in pixels.
4. **B8 chips**: glyph tofu fix + streak payload sync + streak-0 semantics.
5. **A1**: horizon ring in both aerial poses (3rd demand) + aerial life story.
6. **A4**: owned-magenta harmony pass + violet crosswalk bug.
7. **Capture hygiene**: viewport-level captures (no Studio chrome) + 4 previously-invalid poses
   re-captured honestly (golden aerial, night street, manage, map).
8. **C14/C15**: fresh offline rejoin + campaign/upgrade drive incl. tier-3 cap.
9. **A6**: name the 203785492 consumer in the boot line; align scan root counts.

## Evidence index

- `shots/` — 14 after-* captures (dead session's; judged as-is) + 3 pw-test calibration leftovers
- `ab/` — KEY_after_judging.txt, ab-reports.md (per-side reports + verdicts)
- `logs/` — console-boot.txt, qa-transcript.txt, studio-console-full.txt,
  vision-audit-reports.txt (per-shot audits), saturation-street.txt / saturation-night-ui.txt
  (measure_saturation.py output on all 14 shots), measure_saturation.py, printwindow.ps1 (dead session's)
- `data/` — qa-state.json (state dump, loss-day chain, digest lines, hardening report, auction
  escrow), scores.json (machine-readable score table)
