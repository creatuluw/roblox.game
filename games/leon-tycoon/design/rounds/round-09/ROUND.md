# ROUND 09 — critic report (re-judge of round-08 UNVERIFIED pieces + verify the round-09 fixes)

Critic: harsh protocol. Session-owned fresh playtest (restart via MCP, boot log captured by this
session). All QA re-driven through the real remotes (ReplicatedStorage.Remotes.QACommand from the
CLIENT datamodel; server-side execute_luau never used). Capture hygiene enforced before every
world shot: back-fire → 4-scrim probe → pose → capture → md5-distinct. Blind A/B re-run with
randomized sides (key in `ab/KEY.md`, caveat disclosed there).

**Verdict up front: the round-09 fixes are real and the visual pack is finally judgeable — the
three UI/process fixes (cosmetics back-close, Map.counts parity, capture hygiene) verified in
pixels and runtime, signage claims proven for the first time in 9 rounds (A2 ACCEPT), and the
perf audit restored with StreamingEnabled finally true in the live place. But the aerial tier is
now cleanly measured and it is WEAK (A1 falls 7→5; the A/B lost 24–50), the night aerial is still
near-black, and the owned-carpet magenta fails its own harmony claim. 12 ACCEPT / 8 REJECT,
avg 7.75 (round-08: 7.67) — barely moved: the fixes lifted the ceiling, the aerial drags the floor.**

---

## 1. Round-09 fixes → verified / partial

| # | Fix | Status | Evidence |
|---|---|---|---|
| 1 | Street lamps (44 posts / 88 parts / 16 in street frustum, night flip ON) | VERIFIED IN PIXELS | boot `street lamps ON (44)`; night-street capture: glowing globes + warm pools on pavement/grass + lit windows + starfield (shots/night-street.jpg). Probes before the shot: 54 PointLights enabled, 534 Neon parts, 1447 parts within 90 studs of the eye |
| 2 | Cosmetics back-close (single instance by construction + self-test) | VERIFIED AT RUNTIME | fresh boot `self-test ... -> PASS`; live 2 cycles: `Cosmetics.open -> scrim=true` → `Input.fire back -> handled=true` → scrim closed (`open panel=nil`). Round-08's runtime failure is gone. Wart: with map+cosmetics both open, back pops the MAP first (stack not LIFO) |
| 3 | Map.counts counts business RECORDS | VERIFIED | 2 records on 1 block: registry `{businessRecords=2; businesses=1}`, header `"... 2 businesses"`, console `business records - 2 record(s) over 1 block(s) with a business`; boards capture header shows `3 businesses` for 3 records. Round-08's truth-wording bug is dead |
| 4 | Pose beats (boot 5/5 PASS + pixels) | PARTIAL | avenue-a pixels MATCH the estimate for the first time (~20 peds / 6-8 cars visible vs 20.6/5.7). business-row ~6 visible vs 14.2, bakery-corner ~6 vs 16.4, night-street ~8 vs 20.6 — the wedge math reserves actors the camera never sees (occlusion behind buildings) |
| 5 | Perf audit + streaming | RESTORED, JUDGED IN E2 | audit lines print again (REG-2 fixed), `workspace.StreamingEnabled == true` in the live place (REG-3 fixed), fps=60. NEW finding: the instance bound is 4 × CLIENT-VISIBLE parts, so streaming culling SHRINKS the bound and inflated the surplus 4,970 → 16,189 (+25%) between boots. The 2,666 legibility instances (Billboard 391 + Surface 922 + TextLabel 1353) bought the first fully legible signage round — worth it; the bound math is not |

## 2. Scores (1-10; ACCEPT = ≥9 AND ≥90% fidelity)

| Piece | r08 | r09 | Verdict | One-line reason |
|---|---|---|---|---|
| A1 worldgen aerial | 7 | **5** | REJECT | clean aerial finally judged: plate fills ~40% of frame in a mono-teal void, no horizon-ring read, life invisible; A/B lost 24–50 (48% fidelity) |
| A2 facades/signage | 6 | **9** | ACCEPT | ≥3 transcribable BillboardGui names at EVERY canonical pose (~5–7 each, incl. the chimney CAFE tower); tech + pose claims both proven at last |
| A3 lighting | 6 | **6** | REJECT | night street genuinely good (pools+windows+stars); night aerial still near-black; noon flat/teal-washed |
| A4 districts/tints | 7 | **6** | REJECT | owned carpet renders as HOT MAGENTA dominating the street frame (harmony fails in pixels); CANAL STREET paint mirrored; PLAZA MAYOR fine |
| A5 city life | 6 | **7** | REJECT | avenue-a estimate→pixels parity achieved; the other three poses still under-show vs their numbers; motion proven (rail 10.54 studs/5s) |
| A7 plaza | 7 | **8** | REJECT | fascias legible, ~9 citizens, PLAZA MAYOR band reads; two leaderboard walls placed but board text illegible at plaza distance |
| B8 streak chips | 9 | **9** | ACCEPT (re-affirmed) | truthful `streak 0 -` in manage pixels |
| B9 city map | 9 | **9** | ACCEPT (re-affirmed) | header truthful `3 businesses`; parity fix landed; map-cell touch-target wart noted |
| B10 manage panel | 7 | **9** | ACCEPT | manage-OPEN capture correct: fits 1413×865, no clipping, honest ceiling disclosure |
| B11 camera contract | 6 | **8** | REJECT | determinism PROVEN (identical cframe 5s apart, md5-distinct world frames, hold auto-release); viewport still 1413×865 vs canonical 1690×1080 |
| C14 offline | 9 | **9** | ACCEPT (re-affirmed) | not re-driven; no contradiction |
| C15 campaigns | 9 | **9** | ACCEPT (re-affirmed) | not re-driven; no contradiction |
| C16 leaderboards | 7 | **8** | REJECT | footer/banner IN PIXELS at last (STUDIO PREVIEW ×3 + read-only footer); KEY-section text collision remains |
| C17 advisor | 9 | **9** | ACCEPT (re-affirmed) | advisor billboard in pixels; zero script errors |
| C18 hardening | 9 | **9** | ACCEPT (re-affirmed) | not re-driven; no contradiction |
| D20 economics | 9 | **9** | ACCEPT (re-affirmed) | ADR-006 chain refusal exercised LIVE on the FTUE starter path |
| E1 fixtures | 9 | **9** | ACCEPT (re-affirmed) | +$100/60-unit fixture verbatim in manage pixels |
| E2 perf/modularity | 5 | **7** | REJECT | audit+streaming fixed, fps=60; bound formula streaming-sensitive (surplus 25% over), needs honest re-baseline + reduction pass |
| R8 auctions | 9 | **9** | ACCEPT (re-affirmed) | wiring ok×4 at boot; escrow not re-driven |
| R9 permits | 9 | **9** | ACCEPT (re-affirmed) | permits + chain refusal live |

**12 ACCEPT / 8 REJECT · avg 7.75 (r08 7.67).** Assigned-piece avg 7.33 — the fixes lifted
A2/B10 hard, A1/A4 fell once clean pixels replaced excuses.

## 3. Blind A/B (all four pairs VALID instruments this round)

| pair | pose | ours | ref | winner | fidelity |
|---|---|---|---|---|---|
| 1 | avenue-a | 36/60 | 46/60 | REF | 78% |
| 2 | business-row | 38/60 | 47/60 | REF | 81% |
| 3 | bakery-corner | 37/60 | 44/60 | REF | 84% |
| 4 | aerial | 24/60 | 50/60 | REF | 48% |

Street-level pairs are now competitive (78–84%); the aerial is not (48%). Key + rubric in
`ab/KEY.md`. Blinding caveat disclosed there (critic shot its own frames this round).

## 4. Capture hygiene (the round-08 self-inflicted failure mode)

- The checklist worked: 12/12 shipped world/panel shots are panel-free, md5-distinct, and named
  after their true subject.
- Four contamination events were CAUGHT AND DISCARDED (evidence kept in logs/):
  1. FTUE starter card ×2 — the FTUE dialogs are NOT in the InputMap panel stack, so the
     back-fire hygiene cannot close them. Fix path: complete the FTUE through the real remotes
     (Slab.grant B23:S77 → Permits.set 3 → FtueRequest place → StaffRequest hire 2 →
     FtueRequest step done). Recommend a QA `Ftue.complete {}` so no future capture session
     repeats this five-remote dance.
  2. Hold conflict ×1 — a custom RenderStepped beat-hold outraces CameraRig's hold; poses must
     not be mixed within one 45s window (one contaminated night-aerial discarded, re-shot clean).
  3. BLACK FRAMES ×4 — two md5-IDENTICAL (the degenerate signature), caused by CRITIC-SIDE
     window occlusion, NOT the game; keeper loop (ShowWindow 9 + SetForegroundWindow) fixed it
     and the re-shoot rendered. **Fairness correction to round-08: its "black night-avenue"
     reject was almost certainly the same artifact — the canonical night pose renders fine.**

## 5. Ranked gaps (REJECT pieces, builder-executable, worst first)

1. **A1 aerial composition (5/10, 48% fidelity)** — the plate is well-drawn but staged in a
   void. Fixes: (a) separate the void from the plate (water/outlying terrain in a different hue
   family, subtle cloud shadows), (b) make the horizon ring + docks + landmarks read from 420
   studs (scale the ring elements up or add 4-5 altitude-scale landmarks), (c) either tighten
   the aerial pose (~520,300,430) so the plate fills ≥60% of frame, or grow the world's
   visual footprint. The MT reference (mt_12) is a full-bleed city; ours is a stamp on a postcard.
2. **A3 night aerial readability** — from altitude the 44 lamp PointLights (range 20) and window
   glow vanish; the plate reads near-black. Fixes: emissive window surfaces with larger footprint,
   lamp-halo billboards visible at distance, or a night-only ambient lift applied above a camera
   altitude threshold. Verify from the aerial pose, not the street.
3. **A4 owned-carpet harmony** — the magenta carpet is neon-saturated against an otherwise
   muted palette and dominates the canonical street frame. Desaturate the owner tint ~30%
   toward the palette's terracotta/rose family; keep the mini-map dot saturated for readability.
   Street-name paint: paint both directions (or rotate to read from the canonical poses).
4. **A5 estimate↔pixel parity** — move pose reservations into the camera's TRUE visible set
   (the wedge math ignores building occlusion), then re-print the estimates from that set so the
   boot line is a promise the frame can keep on all five poses, not just avenue-a.
5. **E2 honest bound** — compute the instance bound from the server-side part count (or the
   fixed budget), not 4× client-visible parts under streaming; then run a reduction pass
   (merge SurfaceGui/TextLabel instances, distance-fade BillboardGui) against the honest number.
6. **B11 canonical viewport** — the capture contract assumes 1690×1080; the live window is
   1413×865. Keeper should size/restore the Studio window before capture batches (MoveWindow to
   1690×1080), or the contract should adopt the session's live viewport as its canonical stamp.
7. **C16 KEY collision** — "You are #7 of 8 owner colours" collides with the $500 price row.
   Give the key rows their own band. Also: plaza leaderboard wall text is illegible at plaza
   distance — larger wall text or a "see the map for boards" plaque (A7).
8. **A7 crowd density at the walls** — plaza reads alive (~9 citizens) but the walls themselves
   have no gathered crowd; reserve a wall ring in LifePlan so the boards have an audience.

## 6. RESEND list (round 10)

- Aerial rework (gap 1) + night-aerial glow (gap 2), re-judged from the canonical aerial pose.
- Owner-tint desaturation + bidirectional street-name paint (gap 3), re-judged from
  day-street + avenue-a pixels.
- Frustum-true pose estimates (gap 4) with a boot line that matches what a frame can show.
- Honest instance bound + reduction pass (gap 5).
- Window-sized captures (gap 6) so the drift warning disappears and cross-round A/B returns.
- QA `Ftue.complete {}` + LIFO panel-stack order (back pops the top-most panel first).
- C16 KEY fix + leaderboard wall text scale (gap 7).

## 7. Session warts (non-blocking, disclosed)

- `[sync] code state round-07-2026-12-02` — stale label on round-09 content.
- `[QA] auction wiring` boot-order race: MISSING×4 in one boot, ok×4 in the next.
- `Data.reset` releases the FTUE starter reservation → the starter card re-arms mid-session.
- Map cells: 11/59 touch targets ≥56 px (48 cells below the mobile floor).
- Assistant plugin version-change warning ×3 at boot (environmental, disclosed by asset-scan).
- Critic-side: bare CFrame writes do not survive the MCP wrapper; custom holds need the
  epoch-attribute RenderStepped pattern (survives, and outraces CameraRig.hold — do not mix).

## 8. Evidence pack

- shots/ — 12 captures (9 world + 2 panels + 1 supplemental), all md5-distinct, all hygiene-checked.
- ab/ — 4 pairs + KEY.md + .key_secret.
- logs/ — boot-console.txt, qa-transcript.txt, drive-plan.md, 3 contamination shots,
  black-frames/ (4, two md5-identical), backup-console.txt (pre-restart boot for the
  auction-wiring race evidence).
- data/ — scores.json (r08 deltas + fidelity), qa-state.json (state + hygiene + drift + motion).
