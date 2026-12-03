# ROUND 08 — critic report (completion)

Critic: harsh protocol, fresh playtest restart, all QA re-driven on the real remotes
(ReplicatedStorage.Remotes.QACommand invoked from the CLIENT datamodel), all 18 existing shots
read directly by the judge, blind A/B with randomized sides (key in `ab/KEY.md`).
The previous critic session died at 53 min (provider limit) AFTER driving its QA drives and
saving 18 captures; this session re-drove everything and judged the saved pack.

**Verdict up front: the sim core is the best-verified round yet (8 pieces re-verified at 9 with
exact numbers), but the round CANNOT ship its visual claims — 12 of 18 captures are unusable,
the A/B instrument measured UI occlusion instead of the world, and three regressions are new
(cosmetics back-close fails at runtime; the E2 boot audit is silently dead; StreamingEnabled is
false in the live place). 10 ACCEPT / 11 REJECT, avg 7.67 (round-07: 7.9).**

---

## 1. Claim table (round-08 claims → verified / failed)

| # | Round-08 claim | Status | Evidence |
|---|---|---|---|
| 1 | Loss-day chain (grocer max price → streak reset + declining) | VERIFIED | priceMult 1.5 via real BusinessConfigRequest → -33.747/day ×3 → declining=1 (DecliningEntered fired) → streak 0; digest days 3-5 "1 profitable business" of 2 |
| 2 | Rail consist MOVES | VERIFIED | 10 consist parts displaced 7.74 studs over 5.0s (~1.55 studs/s); station static |
| 3 | 44 street lamps + lifted night floor | VERIFIED (log + pixels) | boot `street lamps ON (44)`; night-street capture: 4 lamps ON with warm pools + lit upper windows (r07 had 0/0) |
| 4 | BillboardGui signage switch | TECH VERIFIED / POSE CLAIM UNPROVEN | FLORIST·BARBERSHOP·BAKERY·CAFE·NEWSSTAND·DELI·BUTCHER genuinely transcribable at distance; but no valid day-pose capture exists to prove ≥3 per canonical pose |
| 5 | Camera.spec night = lit-avenue framing (FIXED) | SOURCE VERIFIED / PIXELS FAILED | pose table retargeted (352,13,140 → 300,8,208 @22:00); the ONLY capture at that pose is a BLACK frame |
| 6 | CameraRig 30s time-boxed hold (MITIGATED) | VERIFIED | hold=30s holding=true → `qa-hold released (30s window)`; hold-verify pair md5-distinct |
| 7 | Cosmetics panel in back-close (FIXED) | **FAILED AT RUNTIME** | reproduced 3×: `Cosmetics.open -> open=true` then `Input.fire back -> handled=false, open panel=nil`, CosmeticsScrim never closes; control: same stack closes Settings fine |
| 8 | LifePlan pose beats/reservations | VERIFIED (numbers) | boot pose-beat lines 5/5 PASS with 2-3× headroom; BUT the clean night-street pixels show 0 peds / 0 cars |
| 9 | E2 boot audit lines (world parts vs budget 61,152 / instances / streaming radius) | **REGRESSED** | r07 printed them; r08 prints a raw stack (PerfGuard:678 unguarded StreamingTargetRadius read kills the audit callback) |
| 10 | StreamingEnabled (M3 wave) | **FALSE IN LIVE PLACE** | workspace.StreamingEnabled == false although default.project.json declares true — place-level $properties never reached the open place |
| 11 | Handler coverage | VERIFIED, GREW | 35/35 (0 missing, 0 orphaned) — the brief's 33/33 is stale |

## 2. Scores (1-10; ACCEPT = ≥9 AND ≥90% fidelity)

| Piece | r07 | r08 | Verdict | One-line reason |
|---|---|---|---|---|
| A1 worldgen aerial | 8 | **7** | REJECT | aerial captures contaminated; night aerial clean but dim, no ring/boats discernible |
| A2 facades/signage | 4 | **6** | REJECT | BillboardGui signs truly transcribable (first round ever) — but per-pose claim has no valid capture |
| A3 lighting | 6 | **6** | REJECT | night street improved (lamps+windows); night aerial still flat; lit-avenue pose only black pixels |
| A4 districts/tints | 7 | **7** | REJECT | neon-buzz complaint unjudgeable — no clean owned-carpet street capture |
| A5 city life | 6 | **6** | REJECT | beats PASS numerically; the one clean night-street frame shows zero visible life |
| A7 plaza | 7 | **7** | REJECT | plaza capture contaminated |
| B8 streak chips | 9 | **9** | ACCEPT | OK/X glyphs live in every usable frame; server payload matches (grocer streak 0 after chain) |
| B9 city map | 8 | **9** | ACCEPT | header now truthful (9 businesses = 9 in list); footer clean in-frame; QA counts registry still mislabels (disclosed) |
| B10 manage panel | 8 | **7** | REJECT | manage-OPEN capture is mislabeled (shows the map) — no valid pixels |
| B11 camera/capture contract | 6 | **6** | REJECT | 30s hold + drift line work; still not deterministic (viewport drift warning; black night-avenue; no panel-closed guard) |
| C14 offline catch-up | 9 | **9** | ACCEPT | rejoin digest contiguous 1..6 (r07 skip did not reproduce), scoped=0 |
| C15 campaigns/upgrades | 9 | **9** | ACCEPT | ×1.25 cost 200; tiers ×0.90/×0.80/×0.70 then cap refused |
| C16 leaderboards | 9 | **7** | REJECT | leaderboard capture mislabeled (cosmetics stack) — boards occluded; server side healthy |
| C17 advisor | 9 | **9** | ACCEPT | zero errors all session; suggested-price fixtures exercised in the chain |
| C18 hardening | 9 | **9** | ACCEPT | 11/11 fuzz refused, burst 60→6, guards 0, honest sliding window |
| D19 identity (3 bakeries) | 8 | **7** | REJECT | 3bakeries capture contaminated; distinctness unverifiable |
| D20 economics | 9 | **9** | ACCEPT | full chain live incl. the REAL ADR-006 gate refusal at permits=1 |
| E1 fixtures | 9 | **9** | ACCEPT | +100→+111.47, +77→+91.119, loss -33.747/day, elasticity 490→138 rev — every delta charm/itemized |
| R8 auctions | 9 | **9** | ACCEPT | escrow 4000 → increment 500 → settle lease 4500, cash conserved |
| R9 permits | 9 | **9** | ACCEPT | chain refusal live on placement; Permits.set shortcut disclosed |
| E2 perf/modularity | — | **5** | REJECT | 60fps level=0, 20,234 parts vs 61,152 budget; BUT audit lines dead (REG-2) + streaming false in place (REG-3) |

**10 ACCEPT / 11 REJECT · avg 7.67 (r07 7.90)** — down 0.23: B10/C16/D19 lost their pixel
evidence, E2 enters at 5 on a real regression; offset by A2 +2 and B9 +1.

## 3. Blind A/B (all four pairs INVALID as fidelity instruments)

| pair | ours | ref | winner | fidelity |
|---|---|---|---|---|
| avenue-a × mt_09 | 26/60 | 53/60 | REF | unmeasurable |
| business-row × mt_10 | 26/60 | 53/60 | REF | unmeasurable |
| bakery-corner × mt_11 | 26/60 | 54/60 | REF | unmeasurable |
| aerial-hold-1 × mt_12 | 15/60 | 50/60 | REF | unmeasurable |

Every "ours" side is the same City-Map-open frame ± seconds (the dead session never closed the
panel between captures). r07's aerial blind WIN (39 vs 29) is neither confirmed nor refuted.
Pairs preserved in `ab/` as process-failure evidence.

## 4. Evidence pack health

- 6 of 18 shots usable: night-22h-street, night-22h-aerial, ui-map-OPEN, ui-settings, ui-cosmetics,
  aerial-hold-2 (md5-distinct hold proof only).
- 8 world shots map-contaminated; night-avenue-a is a BLACK frame; ui-hud / ui-leaderboard /
  ui-manage-OPEN are mislabeled (cosmetics stack / map instead of their named subject).

## 5. Ranked gaps (REJECT pieces, builder-executable)

1. **CAPTURE PROCESS (blocks A1/A2/A4/A5/A7/D19 and the whole visual claim set)** — add a
   panel-closed assertion to the capture path (capture-ready lines must print `panel=none` and
   screen_capture must refuse while any scrim is Visible), close panels between captures
   (Input.fire back after each), then RE-SHOOT the full world pack: avenue-a, business-row,
   bakery-corner, street-noon, golden-17h, plaza, 3bakeries, aerial, night-avenue.
2. **Cosmetics back-close runtime failure (REG-1)** — source reads correct yet the InputMap
   stack reports no open panel while CosmeticsScrim is Visible. Debug live (breakpoints on
   `openPanel()`/`isOpen`), find the instance/closure divergence, and add a QA assertion
   (`open cosmetics → Input.fire back → scrim false` as a boot-able self-test).
3. **E2 audit regression (REG-2)** — pcall the `workspace.StreamingTargetRadius` read in
   PerfGuard's audit callback (round-07 had it guarded); the world-parts/instances/streaming
   lines must print again.
4. **StreamingEnabled false in the live place (REG-3)** — rebuild the place (or set the
   properties manually) so the declared `StreamingEnabled:true` + `Technology:Future` are live,
   then re-verify the streaming boot fact prints against a real radius.
5. **Night lighting ceiling (A3)** — night aerial still dim/flat (weak aggregate glow, no
   skyline read); night street vanishing point is a black void; the lit-avenue pose needs a
   valid (non-black) capture before the round-08 framing fix can count.
6. **Per-pose signage proof (A2)** — the BillboardGui tech is proven transcribable; capture the
   canonical day poses cleanly and count ≥3 transcribable names per pose, then this claim can
   finally be accepted.
7. **Mislabeled UI captures (B10/C16)** — re-capture manage-OPEN and leaderboard with correct
   subjects; verify the saved filename matches the open panel (same panel-state assertion as gap 1).

## 6. RESEND list (what round 09 must deliver)

- Full clean world capture pack (day + night poses) with the panel-closed guard in place.
- Valid night-avenue capture at the FIXED lit-avenue pose (non-black).
- PerfGuard audit lines printing again + streaming boot fact true in the place.
- Cosmetics back-close fixed at runtime with a self-test line.
- Re-run the blind A/B on the clean pack (same pairs, fresh randomization).

## 7. Session warts (non-blocking, disclosed)

- PerfGuard prints a raw stack at boot (REG-2) — handled elsewhere but ugly.
- ContentId rbxassetid://203785492 ×3 — environmental (Assistant plugin); Asset.scan closure
  line proves no consumer in the DataModel.
- The stuck CosmeticsScrim (REG-1) overlays the current playtest until stopped.
- Map.counts QA registry counts blocks-with-businesses as "businesses" (QA-tooling truth gap;
  player-facing header is correct).
