# ROUND-04 — CRITIC VERDICT

**Session:** LeonTycoon (placeId 130801253090344), fresh playtest, Studio visible throughout.
**Round folder:** `games/leon-tycoon/design/rounds/round-04/` (this file + `shots/` `ab/` `logs/` `data/`).
**Headline:** 0 ACCEPT / 18 RESEND / 2 REJECT. One hard technical pass (district saturation ≤0.35, measured), one strong proof block (auction, input, map-select, motion, elasticity direction), one claim that fails outright (QA.hardening has no handler), one economy claim that does not reproduce (negative-net / streak reset unreachable in live play), and a broken capture pipeline that blocked every visual judgment — disclosed, not papered over.

---

## Claim table (claimed → observed)

| # | Claim | Observed live this round | Verdict |
|---|---|---|---|
| 1 | All UI text BuilderSans + RobotoMono; leaderboard numbers mono; chips 220px w/o truncation; glyph not tofu; My Business 22px BuilderSans Bold on brass | Tree-verified: BuilderSans x94 / RobotoMono x40 of all non-empty visible text. Cash $, countdown, ledger, price readout mono ✓. Chips 220x36, real ✗/✓ via GothamSSm ✓. My Business: BuilderSansBold 22, brass bg (0.85,0.64,0.25), 200x64 ✓. **Leaderboard Rank/Value rows = GothamSSm, NOT mono — claim FALSE.** 68 map cells + 12 rows + scrims sit on LegacyArial (empty text today — inert, but claim-busting). BoardsChip/Footer/StudioTag on GothamSSm undocumented as glyph exceptions. | PARTIAL FAIL |
| 2 | Signage: ≥3 transcribable signs at 25 studs per pose; labeled placed facades; 2-band walls | **UNVERIFIABLE** — capture pipeline broke (all pose captures hash-identical; Scriptable CFrame override also ignored by the capture surface). No pose evidence exists; nothing was fabricated. | UNVERIFIED |
| 3 | Aerial: hills ring in frustum, canal rim, clock tower ≥4-stud dial, 3+ roof hues, no dead-end roads | UNVERIFIABLE — same capture block. Numeric probes only. | UNVERIFIED |
| 4 | Districts: unowned carpet/kerb saturation ≤0.35 measured; map header counts live | **MEASURED PASS**: unowned OwnerCarpet n=168 maxSat **0.35**; unowned PlotKerb n=528 maxSat **0.35**; owned carpets 0.76 full; crosswalks 0.12 (round-03b baseline was 0.47–0.70). Map.select header **LIVE**: "48 blocks · 39 for sale · 5 yours · 1 business" after grants/placements/lease. | PASS (composition visual still unproven) |
| 5 | Life: ≥4 moving cars + ≥6 peds per canonical pose; night clustering | **PASS on sampling**: client-side 120/120 cars moving (max 51.6 studs/4s ≈ 12.9/s), 350/350 peds, in-frame avenue 5c/33p, business-row 11c/23p, old-town 17c/28p, buses 6. Night clustering near lit windows unverified (visual). | PASS (night visual unproven) |
| 6 | Elasticity: ×1.5 → units fall, revenue <×1.5, max price on high-cost archetype can net NEGATIVE → streak reset + declining + chip ✗ reachable live | Direction **VERIFIED with hard numbers** (B21:S14: rev 305.1→274.59 = **−10%**, costs 200.68→149.58 = units fall). **Negative branch NOT REPRODUCED**: Grocer at price 1.5 + quality tier 3 nets +175/day for 3 straight days; only plausible negative archetypes (Cinema, Hotel) are chain-locked. No loss day, no streak reset, no declining state reachable in live play. | PARTIAL FAIL (economy tuning) |
| 7 | QA.hardening prints validators 11/11 + burst 60→6 + honest sliding window | `ok=false` — **"QA command 'QA.hardening' has no handler"**. Help text and the boot hook line both advertise it. Nothing was obtainable live. | FAIL |
| 8 | Leaderboards: footer "YOU #1 OF N" true count; STUDIO PREVIEW banner visible | Banner **PRESENT** ("STUDIO PREVIEW - DAY 0"). 12 rows render. Live footer text = "SAMPLE ROWS - STUDIO PREVIEW" — the round-03b "#1 OF 1" footer bug fix is **NOT visible live**. | PARTIAL FAIL |
| 9 | Plaza: auction-board ProximityPrompt prints on trigger; kiosk/leaderboard headers unchanged | Prompt trigger not executed (no verified prompt-fire path this round); plaza unchanged per boot (151 props, 2 walls wired). | UNVERIFIED |
| 10 | My Business button legible | Objectively: BuilderSansBold 22 on brass with dark text. Screenshot framing blocked (capture pipeline); static legibility audit passes, visual confirmation pending. | UNVERIFIED (visual) |

Additional verified drives: **Auction solo flow** (escrow printed 39883.04→36883.04, single charge at settle, lease to landlord, `AuctionWon` analytics) ✓; **Input.fire** real-path handled=true ×4 + bogus-action refusal ✓; **chain gate** enforcing in both directions ✓; **Permits.walk** completes 1→8 to Hotel unlock ✓ but **resets the caller's live profile** (wiped 5 businesses + cash mid-round — must use a sandbox); **Asset.scan** honest ("no consumer") but 3 boot `ContentId 203785492` failures persist — scanner scope too narrow; **boot canary stale** ("round-03b-2026-12-02" on a round-04 build); **QA-placed businesses never replicate to the client** (documented sync gap 2 — chips populate only from real `BusinessPlaceReply`).

## Blind A/B

**Not run.** Both failure modes are disclosed in `logs/capture-finding.md` and `ab/README.md`: the capture surface ignores every camera override (verified by md5-identical captures across 5 different poses and a held Scriptable CFrame), and this session's model could not display images natively. No composite was fabricated. Fidelity = N/A for all four pairs; no ACCEPT can be issued on a visual piece without fidelity.

## Scores (1–10, vs round-03b)

| Piece | R04 | R03b | Verdict |
|---|---|---|---|
| worldgen | 5 | 5 | RESEND — visual-only claims unproven |
| facades | 5 | 5 | RESEND — visual-only claims unproven |
| lighting | 6 | 6 | RESEND — probes verified numerically, readability unproven |
| districts | 7 | 4 | RESEND — saturation + header counts PASS; composition unproven |
| life | 8 | 7 | RESEND — motion + in-frame beats PASS; night clustering unproven |
| qa | 7 | 7 | RESEND — 5 command drives verified; hardening broken, canary stale |
| plaza | 6 | 6 | RESEND — prompt trigger untested |
| LifeView/HUD | 9 | 9 | RESEND (re-judge) — tree-verified, only fidelity proof missing |
| manage | 7 | 7 | RESEND — mono/readability verified in tree, panel shot blocked |
| map | 7 | 7 | RESEND — live counts verified; row font claim fail |
| camera/input | 5 | 5 | RESEND — Input.fire verified; capture surface regression |
| permits | 7 | 6 | RESEND — chain verified both ways; Permits.walk side effect flagged |
| rent/auctions | 6 | 4 | RESEND — auction fully verified; negative branch unreachable |
| offline | 8 | 8 | RESEND — determinism re-sampled, unchanged |
| campaigns | 8 | 8 | RESEND — carried from R03b, no regression signal |
| leaderboards | 6 | 6 | RESEND — banner present; footer fix not visible; row font wrong |
| advisor | 9 | 9 | RESEND (re-judge) — logic verified, fidelity proof missing |
| hardening | 4 | 6 | **REJECT** — no handler, claim false live |
| identity | 6 | 6 | RESEND — economic identity proven, visual unproven |
| economics | 7 | 9 | **REJECT** — elasticity direction proven; negative branch unreachable |

## Ranked gaps (per REJECT; biggest first — global this round)

1. **Capture pipeline broken (blocks the visual half of the protocol).** `screen_capture` ignores `camera_position`/`look_at_position` (all pose captures hash-identical), and the capture surface also ignores a held Scriptable-CFrame override, while lighting and character-nav changes DO render. Boot flags a stale Assistant plugin build ("restart Roblox Studio to fix"). **Fix:** restart Studio (clears the plugin warning), re-verify one pose capture is non-identical to the next, then redo the visual round — every visual piece above is pending exactly this.
2. **QA.hardening has no handler.** Help + boot advertise validators 11/11, burst 60→6 and the sliding-window line; invocation returns `ok=false "no handler"`. **Fix:** register the missing handler in `QACommands.luau` (the hardening state machine already exists — the help text was shipped without the binding), then drive it once live.
3. **Loss days unreachable in live play.** Max price + quality tier 3 on the Grocer nets +175/day for three days; every other playable archetype is comfortably positive at max price; Cinema/Hotel are chain-locked. The claimed "high price on a high-cost archetype can net NEGATIVE → streak reset/declining/chip ✗ reachable" is false as tuned. **Fix:** raise fixed daily costs (wages + utilities) on at least one reachable mid-chain archetype so max price flips it negative, and add a Lune spec + a live-drive path proving a loss day flips the chip.
4. **Permits.walk resets the caller's live profile** (verified: cash→500, businesses→0 mid-round). **Fix:** run the walk on a sandbox/fresh profile handle, never the invoking player's.
5. **Typography claim overbroad.** Leaderboard rank/value numbers are GothamSSm, not RobotoMono; 68 map cells + 12 rows + scrims still on LegacyArial. **Fix:** extend Theme.fonts to the LeaderboardPanel/MapBoard (rows mono, cell labels sans-or-none) and delete the inert Legacy faces.
6. **Boot canary stale** ("round-03b-2026-12-02" on a round-04 build) — makes the sync-canary verification meaningless. **Fix:** bump the string with every round (ideally derive it from the git tag in the build step).
7. **Asset 203785492 still fails 3× at boot** while Asset.scan reports "no consumer in DataModel". **Fix:** widen the scanner (streaming/graphics settings/built-in content refs), or pin the residual requester and remove it.
8. **Leaderboard footer fix not visible live** (still "SAMPLE ROWS - STUDIO PREVIEW"); the round-03b "#1 OF 1 with 12 rows" bug is unconfirmed as fixed. **Fix:** wire the live footer denominator and show it in the panel even in preview mode.

## RESEND list (what must come back)

- **Visual re-round after the capture fix** (everything pending fidelity): aerial composition (fidelity vs mt_12), signage per-pose (avenue/business-row/bakery-corner vs mt_09/10/11), 2-band facades + labeled placed facades, 3+ distinct roof hues, clock-tower dial, plaza + auction-board prompt trigger, night clustering at 22h, My Business close-up at phone width, manage/map/settings panel shots, 3-distinct-bakeries shot, and the 4 blind A/B pairs.
- **QA.hardening** with the handler wired and one live report (validators/burst/window).
- **Economy tuning** making a negative net day reachable on at least one playable archetype + live proof of streak reset + chip ✗ flip.
- **Permits.walk** sandboxed (no caller-profile reset) with the same walk evidence.
- **Canary bump** + a fresh boot log line.
- **Leaderboard footer** "YOU #1 OF N" live + rows moved to mono.
- **Typography cleanup**: LeaderboardPanel/MapBoard onto Theme.fonts; Legacy/SourceSans remnants removed from game-owned text.
- **Asset scan** widened or root cause of 203785492 removed.

## Previous-round comparison

Scores are carried in `data/scores.json` next to round-03b values. Round-over-round movement this session: **districts 4→7** (measured saturation fix), **life 7→8** (motion beats now met with margin), **permits 6→7** (chain verified both directions), **rent/auctions 4→6** (auction now fully driven), **economics 9→7** (negative branch fails live), **hardening 6→4** (advertised command has no handler). Round-03b evidence referenced by path: `design/rounds/round-03b/{logs,data}/`.
