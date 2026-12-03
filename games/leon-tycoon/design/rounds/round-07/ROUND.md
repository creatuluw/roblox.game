# ROUND-07 — CRITIC VERDICT

Date: 2026-12-03. Judge: critic (harsh protocol). Build: round-07 (canary `[sync] code state round-07-2026-12-02`), tag round-07 pushed. Studio session `41cc76ac-f039-4954-8277-8e6d815206d4`, fresh playtest. Gate re-run by the critic: **623 passed / 0 failed / 25 files, GATE GREEN, EXIT=0** (`logs/gate-run.txt`). Boot: **QA handler coverage 33/33** (round-07 adds `Camera.spec`), FTUE session opened, CosmeticsSystem 7 items, **zero CosmeticsPanel crash lines**, **zero OnClientEvent warnings and zero script errors across the whole session + a dedicated 60 s quiet window**.

Judgment method confession (round-06 discipline, adapted): this session's direct image-attachment channel is dead (every `read` of a JPG returns "model does not support images" — in the main session AND the vision-agent's). All visual judgments therefore ran through a **fallback vision route** (`pi -p` with a vision-capable model, images attached, origin-blind), plus Windows OCR and local VLMs (qwen2.5vl, moondream) for the signage audit. Blind protocol preserved: pairs were X/Y-labeled before dispatch, the KEY stayed in `ab/KEY_blind.txt`, agents were told nothing about origins. **Capture-hygiene incident, disclosed**: a synthetic OS click let another desktop surface cover Studio's right/bottom; 10 of 15 first-pass captures were pixel-verified ~51 % black padding. ALL world captures were re-taken after `SetForegroundWindow`+`MoveWindow`; every shipped capture is 0 % black (pixel-checked). The cosmetics and leaderboard panels could not be opened through the click path (synthetic OS clicks never fire `GuiButton.Activated` at this DPI geometry) — they were revealed via `Visible=true` on the already-built panels; this audits the rendering, not the click path.

## Verdict summary — 10 ACCEPT / 10 REJECT (avg 7.90 vs round-06's 7.85)

| # | Piece | r-06 | r-07 | Verdict |
|---|---|---|---|---|
| 1 | A1 worldgen aerial | 6 | **8** | REJECT |
| 2 | A2 facades/signage | 5 | **4** | REJECT |
| 3 | A3 lighting (rubric) | 7 | **6** | REJECT |
| 4 | A4 districts/tints | 8 | **7** | REJECT |
| 5 | A5 city life | 7 | **6** | REJECT |
| 6 | A7 plaza | 8 | **7** | REJECT |
| 7 | B8 streak chips | 9 | 9 | ACCEPT |
| 8 | B9 city map | 9 | **8** | REJECT |
| 9 | B10 manage panel | 7 | **8** | REJECT |
| 10 | B11 camera/input + capture contract | 7 | **6** | REJECT |
| 11 | C14 offline catch-up | 9 | 9 | ACCEPT |
| 12 | C15 campaigns/upgrades | 9 | 9 | ACCEPT |
| 13 | C16 leaderboards | 7 | **9** | ACCEPT |
| 14 | C17 advisor | 9 | 9 | ACCEPT |
| 15 | C18 hardening | 9 | 9 | ACCEPT |
| 16 | D19 identity | 8 | **8** | REJECT |
| 17 | D20 economics | 9 | 9 | ACCEPT |
| 18 | E1 economics fixtures | 9 | 9 | ACCEPT |
| 19 | R8 auctions | 9 | 9 | ACCEPT |
| 20 | R9 permits + chain | 9 | 9 | ACCEPT |

Also exercised this round (not scored rows): **FTUE — first judging — would score 9, ACCEPT-grade**: greet→walk→place→levers→ledger→done all through real paths, tutorialDone persisted, starter BYPASSES the permit chain at permits=1/streak=0 (round-06 bug #1 dead), one-tap `hire 2` accepted (round-06 bug #2 dead), +200 signing bonus lands (500→700). **QA surface 9** (33/33, `Camera.spec` shipped).

## Blind A/B (strict per-side, fallback vision route)

| Pair | Ours | Ref | Ours/60 | Ref/60 | Winner |
|---|---|---|---|---|---|
| 1 avenue-a | after-avenue | mt_09 | 28 | 38 | **REF** |
| 2 business-row | after-business-row | mt_10 | 30 | 35 | **REF** |
| 3 bakery-corner | after-bakery-corner | mt_11 | 30 | 32 | **REF (narrow)** |
| 4 aerial | after-aerial | mt_12 | **39** | 29 | **OURS** |

Fidelity of ours vs the MT set: avenue ~55 %, business-row ~70 %, bakery-corner ~78 %, aerial ~88 %. Refs are 640×480-era captures — winning them is necessary, not sufficient.

## Claims scoreboard (the round-7 claimed fixes)

| Claim | Verdict | Evidence |
|---|---|---|
| Horizon ring + canal boats + rail in the 1690×1080 aerial; bridge gap closed | **MOSTLY PASS (first time in 5 rounds)** | Blind aerial judge: ours has a "fogged silhouette skyline/terrain ring", canal boats + road traffic visible, bridge/rail structures in frame; ours BEAT mt_12 (39 vs 29). No ACTIVE train consist visible. Caveat: judged at 1806×1080/aspect 1.673 after window drift (see B11). |
| Signage: ≥1.2-stud fascia caps, ≥3 transcribable/pose, awnings restored, 2-band walls | **FAIL (3rd round)** | Transcribable painted text per pose: avenue 0, business-row 0, bakery-corner 0, plaza 0, golden 0, street-noon 0. Awnings 2–5 and 2-band walls 5–8 on close street poses — the dressing landed; the TEXT still does not survive 15–25 studs (OCR + 2 VLMs + fallback VLM all zero). |
| Streak chips: server payload, streak-0 neutral dash, glyphs | **PASS** | HUD/manage render server digest values; `streak 0 -` dash; `streak 1 OK` after a profitable day (live); X+reset via loss chain; no tofu. |
| Lighting rubric (normal daylight + standard night) | **DAY PASS / NIGHT FAIL at canonical poses** | Day clean and untinted. Night street pose: 0 lamps, 0 lit windows, 0 peds/cars; night aerial dim/flat (~5 magenta clusters, no aggregate glow). |
| Life: ≥4 cars + ≥6 peds per canonical pose; night clustering | **FAIL at 3 of 4 day poses + night** | avenue 2p/0c, bakery-corner 0p/2c, night-street 0p/0c; business-row 13p/4c is the only pass. Motion proof solid: 110/110 peds, 54/54 cars moved in 5 s. |
| Map.counts registry==header==pixels, no MISMATCH | **PASS (with new wording bug)** | match=true twice; header + detail card verbatim in pixels. BUT header "5 businesses" counts blocks-with-businesses (9 businesses → "5"). |
| Manage.open / Map.open capture-ready + fits=true | **PASS** | Both print capture-ready with fits=true; touch targets 13/13, 57/57 ≥56 px; back closes (verified per panel). |
| FTUE starter bypasses chain (ADR-012), works after reset | **PASS** | Live placement at permits=1/streak=0; after Data.reset the card refuses only with `wrong-step` (session already done — needs fresh join), not `chain`. |
| Offline.rejoin 14h per-day digest | **PASS** | 4 digest lines, seed 21637738, correct no-op scope. |
| Campaign.drive ×1.25 + refuse-when-active | **PASS** | ×1.25, cost 200; second drive refused. |
| Upgrade.drive tier-3 cap refusal, cash unchanged | **PASS** | capReason=cap; cash 6196.567 unchanged. |
| Leaderboards: footer true count + STUDIO PREVIEW banner | **PASS** | `YOU #1 OF 1` verbatim + STUDIO PREVIEW banner captured in pixels. |
| Loss-day chain (max price ×3 → reset + declining; suggested +77) | **PASS** | −39.351 ×3 → decliningDays 3, declining=1, streak 0; suggested-price day +73.976. |
| Bakery +100 fixture | **PASS (quirk-disclosed)** | Live +88.49…+93.69 (charm −0.7…−4.2 %); exact +100 at neutral quirks (Lune, gate). |
| Auction boot + escrow | **PASS** | Floor refusal, escrow held 4000 (6196.567→2196.567), settle → lease 4000. |
| Permits.walk guard | **PASS** | 7 rungs each refuse→mark→claim; Hotel unlock at 8. |
| Zero OnClientEvent warnings (60 s) | **PASS** | 0 across buffer + 60 s quiet window. |
| 3 bakeries distinct + charms differ | **VISUAL PASS / TEXT FAIL** | Mirrored door/window, sign hue (yellow vs cyan), chimney side, massing all differ at a glance — but every fascia sign box renders BLANK. |
| CosmeticsPanel boots without line-643 crash | **PASS** | No crash lines all session; panel renders 7 items with R$ prices and owned counts. |

## Found bugs (new this round)

1. **QA fast-forward silently skips settlement days** — `Clock.advanceMinutes` does not wake the scheduler (it sleeps on a real-time `task.wait`), and `Settlement.run` settles only the current day index; the digest shows days 2,4,5,6 — **day 3 never settled**. QA-only (live servers use the real scheduler), but it corrupts any loss-chain reproducibility built on clock jumps.
2. **Map header "businesses" counts blocks-with-businesses** — 9 businesses over 5 blocks render as "5 businesses" (MapViewModel.counts counts `kind=="building"` blocks). Truth-wording bug.
3. **Capture contract is not deterministic**: viewport 1631×1042 → 1382×826 after a window move; canvas 1690×1080 vs 1806×1080; screen_capture pads ~51 % black when the OS window is displaced; the MCP wrapper resets `Scriptable→Custom` right after `Camera.spec` (pose never holds across calls). The round-06 aspect conclusion (1.565) is itself state-dependent — the ring math must be aspect-robust, not aspect-pinned.
4. **Synthetic clicks cannot open panels** (cosmetics/settings rows, Boards chip): `GuiButton.Activated` never fires from injected OS clicks at this DPI geometry — QA has no cosmetics/leaderboard open hook (add QA-relay actions).
5. **Cosmetic UI defects (pixel-audit)**: map key footer "You are #7 of 8 owner colours" overlaps the "$500" Docks label; settings Reset buttons show duplicated/bleeding label rendering; HUD "My Business" button text crushed at bottom-right.
6. **Console spam**: `[CityStore] flush failed … 403` prints every few seconds, drowning all other output (de-spam to once per N minutes).
7. **Stale asset id**: `rbxassetid://203785492` fails ×3 at boot, asset-scan finds no consumer — dead Sky/content reference.

## Ranked gaps per REJECT (builder-executable)

**A2 facades/signage (4) — biggest gap in the game:**
1. Make fascia text transcribable at 15–25 studs: raise cap height to ≥1.5 studs equivalent on street-facing fascias, high-contrast ink on dark boards, TextureCanvas at ≥512 px per sign, and validate with OCR in the three street poses (≥3 verbatim names per pose). This is the third consecutive round failing this exact bar — treat as the headline.
2. The canonical `street`/`golden` poses (36,13,36→0,7,0) frame SIDE/REAR walls of an empty district: 0 awnings, 0 signs, 0 life, 0 lamps at night. Either populate/light the center district or repoint the canonical pose at a business row — the contract currently photographs the game's emptiest corner.

**A3 lighting (6):**
1. Night street pose shows 0 lamps/0 lit windows — extend the lamp+emissive-window set into (or repoint the pose at) a lit commercial row; target ≥10 lit windows + ≥5 lamp pools in the canonical night street frame.
2. Night aerial reads dim/flat — raise aggregate glow (emissive globes visible from 420 studs + a low warm night ambient floor) so the city reads as LIT from height.

**A5 city life (6):**
1. Give the canonical poses their beats: ≥4 cars on the avenue framing (0 today), ≥6 peds at bakery-corner (0 today), and a night cluster near lit sources (0 today). Same pose-vs-world mismatch as A2#2 — fix the world, not the camera.

**A1 worldgen aerial (8):**
1. Put an ACTIVE rail consist in the aerial frustum (structures are in frame, no train).
2. Give the ring a designed read (landmark silhouettes, not terrain fog) so it survives the aspect-drift found this round.

**A4 districts (7):**
1. Two independent blind judges flagged "jarring neon ground / dominant neon-pink" again — push the owned-carpet world blend toward pastel (r-06 fix was partial); keep raw saturation on the map only.

**B9 map (8):**
1. Fix the header wording: count BUSINESSES (9), not blocks-with-businesses (5) — or relabel the line.
2. Move the owner-colour footer out of the key's price column (overlap in pixels).

**B10 manage (8):**
1. Fix the HUD "My Business" button text crush (bottom-right) and the settings Reset duplicate-render artifact; both visible in captures.

**B11 camera/input (6):**
1. Make the capture contract actually deterministic: pin the capture resolution in the QA path (Camera.spec should also print/assert a fixed viewport, and screen_capture must not pad when the window moves), and make CameraRig hold Scriptable against the MCP wrapper reset (re-assert each Heartbeat while a QA flag is set).
2. Add QA-relay actions for Cosmetics.open and Leaderboards.open (synthetic clicks can't fire Activated).

**D19 identity (8):**
1. The identity lattices now visibly differ — finish the job by putting the business NAME on the blank fascia sign boxes (same fix as A2#1); blank glowing boxes waste the differentiation.

**A7 plaza (7):**
1. Plaza fascias: 0 transcribable this round (r-06 had PLAZA MAYOR legible) — same A2 text fix; plus more crowd at the plaza pose (5 peds).

## Before → after vs round-06

- Fixed and VERIFIED this round: horizon ring + canal boats finally visible from the aerial (blind WIN vs mt_12, 39 vs 29 — r-06 called it dead-flat for 4 rounds); identity at-a-glance (3-bakery row now visibly differs: mirrored doors, sign hue, chimney side, massing); FTUE end-to-end with chain bypass + one-tap hire-2 (r-06 bugs #1/#2 dead); leaderboards with banner+footer in pixels (7→9); manage panel fits=true at both window states (7→8); chip three-state re-verified with a live OK glyph; loss chain, auctions escrow, offline digest, campaigns/upgrades, hardening all hold.
- Still NOT fixed after three-plus rounds of claims: ≥3 transcribable signs per street pose (0 again, everywhere), night street at the canonical pose (0 lamps/0 windows/0 life), and the magenta ground buzz.
- Regressions: none detected in economics/data (all r-06 ACCEPTs re-verified). Presentation regressions vs r-06 evidence: plaza fascia legibility (PLAZA MAYOR was readable in r-06, 0 now) and A4 magenta complaints resurfaced in blind judging.

## RESEND list (next round)

1. **A2**: transcribable fascia text (≥3/pose, OCR-validated) + repoint or repopulate the canonical street pose — re-judge blind at the same poses.
2. **A3**: night lamps + emissive windows at the canonical night poses (street AND aerial glow) — re-judge night blind.
3. **A5**: life beats at all canonical day poses (avenue cars, bakery-corner peds) + a night cluster.
4. **A1**: active rail consist in the aerial frame; designed ring silhouette.
5. **A4**: kill the neon-pink ground read (world blend pastel).
6. **B9**: header counts real businesses + footer overlap fix.
7. **B11**: deterministic capture contract (pinned resolution, Scriptable hold, QA opens for cosmetics/leaderboards).
8. **Bugs**: settlement-skip on QA clock jumps, stale asset id 203785492, CityStore flush spam.

## Evidence index

- `shots/` — 17 final captures (aerial, street-noon, plaza, avenue, business-row, bakery-corner, 3bakeries, golden-17h, night-street, night-aerial, ui-hud, ui-manage-OPEN, ui-map-OPEN, ui-settings, ui-cosmetics, ui-leaderboard, ui-chip-OK) — all pixel-verified 0 % black-padding
- `ab/` — pair1..4 X/Y + KEY_blind.txt (unblinded after judging; assignment documented)
- `logs/` — console-boot.txt, qa-transcript.txt, gate-run.txt (critic re-run, GATE GREEN 623/0/25 EXIT=0), vision-fallback-raw/
- `data/` — qa-state.json (full state timeline incl. capture-contract forensics), scores.json (20 pieces with r-06 deltas + fidelity per pair)

## Verification pass (run #34, investigate node) — 2026-12-03

Read-mostly audit of this bundle; writes below are evidence artifacts only (no game-code edits).

**Verdict recount + correction.** Mechanical recount from `data/scores.json` rows gives **10 ACCEPT / 10 REJECT, avg 7.90** — the original headline here and the scores.json summary block said 9 / 11 / 7.80 (stale round-06 carryover). Both now state the recounted numbers (`scores.json` summary carries a `correctedFrom` field). The round-over-round narrative flips: 7.90 vs round-06's 7.85 is a slight **improvement**, not a dip. All 20 per-row r-06/r-07/verdict values verified identical between the table above and `scores.json`; the 7 new bugs and the RESEND list are unaffected.

**Build identity.** Judged build = tag `round-07` → commit `057502d` (2026-12-03 08:12, gate 623/0/25 per `logs/gate-run.txt`). HEAD at audit = `cf7ff0f` (09:57, gate 627/0/25) landed AFTER the capture window (09:08–09:32); the tag→HEAD delta is spec-coverage only (Theme.cardFits capture aids in Theme/ManagePanel/SettingsPanel + mobile_layout.spec + qa_commands.spec) — no gameplay surface changed, verdicts unaffected. The working tree carries UNCOMMITTED post-judgment WIP (BuildingKit.luau +208, WorldGenPlan.luau +198, features.json) — explicitly NOT part of the judged build. Recorded in `data/build.json`.

**Gate re-run at HEAD.** Working-tree run went RED at selene (unused `STREET_POSE_ARCHETYPES` — a WIP artifact, absent from HEAD); re-run in a clean worktree at `cf7ff0f`: **627 passed / 0 failed / 25 files, GATE GREEN, EXIT=0** (`logs/gate-run-head.txt`).

**Integrity / md5.** 17 shots + 8 A/B jpgs + KEY + 3 log txts + 8 vision-fallback raws + 2 data files all present and non-empty; A/B X/Y md5s map exactly to the four `ours` shots per `KEY_blind.txt`; **shared-md5 count between all 17 shots and the 4 mt_09..12 refs = 0** (the round-06 shot-overwrite incident did NOT recur). Full log: `logs/bundle-integrity.txt`.

**Cross-consistency audit.** 12/12 checks PASS (`data/verification.json`): 33/33 handler coverage (console-boot.txt:19), 0 OnClientEvent warnings / 0 script errors / 60 s quiet clean, mapCounts match=true (with the disclosed businesses-vs-blocks wording bug), motionProof 110/110 peds + 54/54 cars, captureContractObservations present (B11 basis), A/B winners identical across KEY / scores / ROUND.md, evidence-index shot list == 17 files on disk, and the judged `Theme.luau` (`git show round-07`) confirmed on BuilderSans + RobotoMono with `after-ui-hud.jpg`, `after-ui-manage-OPEN.jpg`, `after-ui-map-OPEN.jpg` as the typography evidence shots.

**Bottom line:** the round-07 judgment stands at **10 ACCEPT / 10 REJECT, avg 7.90** (vs round-06's 7.85), with the 7 new bugs and RESEND list unchanged; the bundle is internally consistent and reproducibly pinned to tag `round-07` (057502d).

## Verification pass re-check (run #38, investigate node) — 2026-12-03

Second-pass re-verification of the same bundle after HEAD moved; writes are evidence artifacts only (no game-code edits, pre-existing WIP untouched).

**Recount stands.** Fresh mechanical recount from `data/scores.json` rows: **10 ACCEPT / 10 REJECT, sum 158/20 = 7.9000** — identical to the run #34 correction; all 20 per-row (id, r-06, r-07, verdict) values re-diffed against the table above: 20/20 identical.

**Build identity re-pinned.** Tag `round-07` is an annotated tag (object `c9319860`) peeling to **`057502d`** — the judged commit is unchanged. HEAD moved `cf7ff0f` → **`dd61300`** (12:52), which is exactly the evidence-bundle commit itself: `git diff --name-only cf7ff0f dd61300` = 44 files, **0 outside `games/leon-tycoon/design/rounds/round-07/`** — evidence-only delta, verdicts unaffected. Working tree still carries the same UNCOMMITTED WIP (BuildingKit / WorldGenPlan / BuildingsSystem / PlazaSystem / WorldGen / features.json + world_gen_plan.spec) — not part of the judged build. Recorded in `data/build.json` (`run38` block).

**Integrity re-sweep.** All artifacts present and non-empty: 17 shots + 8 A/B jpgs + `KEY_blind.txt` + 4 log txts + 8 vision-fallback raws + 4 data files. **PASS: shared md5 count = 0** between all 17 shots and the mt_09..12 refs (authoritative sweep at absolute paths in `logs/bundle-integrity-r38.txt` — supersedes the misleading early 'OVERLAP FOUND' line in the old `bundle-integrity.txt`, which came from a wrong relative path). A/B sanity map re-verified byte-exact: pair1_X = after-avenue, pair2_Y = after-business-row, pair3_X = after-bakery-corner, pair4_Y = after-aerial, per `KEY_blind.txt`.

**Gate re-run at HEAD dd61300.** Clean detached worktree (`E:/roblox.game-headcheck-r38`, removed afterwards): selene **0 errors / 0 warnings**, **627 passed / 0 failed / 25 files, GATE GREEN, EXIT=0** (`logs/gate-run-head-r38.txt`; the exploit_hardening.spec 'bad payload: forged' FuzzProbe WARN is expected noise).

**Re-check ledger.** 4/4 PASS entries appended to `data/verification.json` (`verdict-recount-r38`, `build-identity-r38`, `integrity-r38`, `gate-head-r38`), each with a concrete source reference; top-level `run` field notes the re-verification.

**Bottom line (unchanged):** the round-07 judgment stands at **10 ACCEPT / 10 REJECT, avg 7.90**; the bundle is internally consistent, pinned to tag `round-07` (057502d), and HEAD `dd61300` adds evidence only.
