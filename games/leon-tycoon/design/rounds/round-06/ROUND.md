# ROUND-06 — CRITIC VERDICT

Date: 2026-12-03. Judge: critic (this session). Build: round-06 commits (`0b1cede` + M3 wave `764e431` + CosmeticsPanel fix `bbfed0b`), pushed byte-exactly into the Edit DataModel by a worker (56/56 hash-verified; critic spot-verified `GOLDEN_TINT_STRENGTH = 0` via direct Source read and the round-06-only `CanalBoat` symbol). Fresh playtest restart; boot: canary `[sync] code state round-07-2026-12-02` (label ahead of the judge round by design), **handler coverage 32/32**, FTUE/Cosmetics ready, **zero CosmeticsPanel crash lines**, zero OnClientEvent warnings over 60s+, zero script errors all session. Gate re-run by the critic: **481 passed / 0 failed / 20 files, EXIT=0** (`logs/gate-run.txt`).

RUBRIC CHANGE HONORED: the golden-hour warmth demand is RETIRED. Lighting judged as normal MT-style daylight + normal Roblox night (lamp/window life still judged). `GOLDEN_TINT_STRENGTH = 0` verified live.

Evidence: `shots/` 12 final captures (v3, clean), `ab/` 4 blind pairs + KEY, `logs/` boot + QA transcript + gate + audits, `data/` qa-state.json + scores.json.

**Capture-hygiene confession**: pass 1 was poisoned (map modal open from Map.counts onward, FTUE coach card up in 4/5 street shots, and my prep script overwrote `shots/after-aerial.jpg` with an MT ref — caught by md5). ALL 12 captures were re-taken clean (v3): map/manage closed, coach hidden after the tutorial was legitimately completed through the real lever path (bonus evidence: the FTUE seven-step machine works end-to-end). Final md5 sweep: no shot equals any ref.

## Verdict summary — 9 ACCEPT / 11 REJECT

| # | Piece | r-05 | r-06 | Verdict |
|---|---|---|---|---|
| 1 | A1 worldgen aerial | 7 | **6** | REJECT |
| 2 | A2 facades/signage | 5 | **5** | REJECT |
| 3 | A3 lighting (new rubric) | 5 | **7** | REJECT |
| 4 | A4 districts/tints | 8 | **8** | REJECT |
| 5 | A5 city life | 6 | **7** | REJECT |
| 6 | QA surface/coverage | 8 | **9** | ACCEPT |
| 7 | Plaza | 7 | **8** | REJECT |
| 8 | LifeView/HUD overall | 7 | **8** | REJECT |
| 9 | Streak chips (B8) | 7 | **9** | ACCEPT |
| 10 | Manage panel | 5 | **7** | REJECT |
| 11 | City map (B9) | 5 | **9** | ACCEPT |
| 12 | Camera/input | 7 | **7** | REJECT |
| 13 | Permits + chain | 9 | 9 | ACCEPT |
| 14 | Rent/auctions | 9 | 9 | ACCEPT |
| 15 | Offline catch-up | 8 | **9** | ACCEPT |
| 16 | Campaigns/upgrades | 8 | **9** | ACCEPT |
| 17 | Leaderboards | 6 | **7** | REJECT |
| 18 | Advisor | 9 | 9 | ACCEPT |
| 19 | Hardening | 9 | 9 | ACCEPT |
| 20 | Identity | 6 | **8** | REJECT |
| 21 | Economics | 9 | 9 | ACCEPT |

(streak chips reported as their own subsystem at 9 ACCEPT; avg 7.85 vs r-05's 7.15)

## Blind A/B (same 4 pairs, strict per-side rubric, vision route)

| Pair | Ours | Ref | Ours/60 | Ref/60 | Winner |
|---|---|---|---|---|---|
| 1 aerial | after-aerial | mt_12 | 31 | 27 | **OURS** |
| 2 street day | after-street-avenue | mt_05 | 31 | 26 | **OURS** |
| 3 night street | after-night-22h-street | mt_03 | 28 | 32 | **REF** |
| 4 street density | after-business-row | mt_08 | 33 | 26 | **OURS** |

Fidelity estimate of ours vs the MT set: aerial ~65%, street day ~78%, night ~68%, life density ~76%. Caveat: the refs are 640×480-era pixelated captures — winning them is necessary, not sufficient.

## Regressions/claims scoreboard (the round-6 claimed fixes)

| Claim | Verdict | Evidence |
|---|---|---|
| Signage: fascia cap ≥1.2, awnings restored, ≥3 transcribable signs/pose, 2-band walls | **FAIL (headline)** | Transcribable painted text per pose: avenue 1 (road paint), business-row 0, bakery-corner 0, plaza 1 (PLAZA MAYOR), golden 1. ZERO legible fascias at street poses. Awnings present (0–5/pose), 2-band walls 1–4/pose. |
| Streak chips: glyph + payload + streak-0 neutral | **PASS** | ASCII OK/X/− letters (no tofu); chips carry server digest values exactly; X only after real losses; '−' + "not settled yet" for fresh; streak climbs live. |
| Horizon ring visible in aerial | **FAIL (4th round)** | Dead-flat horizon at every frame edge, day AND night. ROOT CAUSE FOUND: ring tuned for 1366×728 (aspect 1.876) but captures are 1690×1080 (aspect 1.565) — the 115..345° span doesn't fit the real frustum. |
| Boats 2–3 + rail consist readable; bridge gap closed | **PARTIAL FAIL** | 0 boats, 0 train visible from the judged aerial; bridge continuity confirmed where in frame. |
| Roofs multi-hue | **PASS** | ~6 hue families day, ~5 night. |
| Crosswalks cream (bug fix) | **PASS ×2** | Server: 0 violet of 626 RoadMarking (cream 408, brass 218); pixels: cream/white in all 5 street poses. |
| Owned 35% pastel harmonized | **PARTIAL** | ownerWorldTint probed live: raw 0.735 → world 0.63–0.657. Harmonized but sits between "harmonized" and "still saturated". |
| Unowned ≤0.35 pale | **PASS** | Unowned carpets sat 0.10–0.29 (probed live). |
| Life ≥4 cars + ≥6 peds at canonical poses | **PARTIAL** | Day: avenue 10p/5c ✓, business-row 3–6p/4–5c ✓, bakery-corner 1–3p/4–5c ✗, plaza 5–8p/0–1c. Motion proven 345/345 peds, 126/126 cars. |
| Night clustering near lit windows | **WEAK** | Night street: 2–3 peds clustering at lamps ✓ but 0–2 cars; aerial night life 0. |
| Map.counts proves registry==header==pixels | **PASS** | match=true, drift={}, no MISMATCH; header correct at 2 businesses; detail card verbatim. |
| Manage.open / Input.fire | **PASS (pixels shallow)** | Panel opens with correct contents, back closes; clipping pass not re-run. |
| Offline.rejoin {hours=14} per-day digest | **PASS** | day2..8 digest lines, deterministic totals, cash correct. |
| Campaign.drive ×1.25 + refuse-when-active | **PASS** | x1.25, cost 200; second drive refused "active". |
| Upgrade.drive tier-3 cap refusal, cash unchanged | **PASS** | reason=cap, cash 29303.957 → 29303.957. |
| Loss-day chain regression | **PASS** | +72.761 (fixture +77), −38.068 ×3 (fixture −38.5), declining after 3, streak reset, chain CLOSED for slot 3 ("placement refused: chain"). |
| Bakery +100 fixture | **PASS (quirk-disclosed)** | +111.47 live (charm +2.8%); exact +100 holds at neutral quirks (Lune-pinned). |
| Identity: 3 bakeries distinct | **ECONOMICS PASS / VISUAL FAIL** | charm/upkeep lattices all distinct; but the bakery row reads as identical clones in pixels (same roof/walls/awning/fascia). |
| Lighting (new rubric) | **DAY PASS / NIGHT THIN** | Noon clean bright daylight, no tinting; 10/10 lamps ON with pools; but only 21 Neon windows among 2314 window parts; night aerial reads dim-flat. |

## Ranked gaps per REJECT (builder-executable fixes)

**A1 worldgen aerial (6):**
1. Rebuild the horizon ring's visible-span math for the REAL capture aspect (1690×1080 = 1.565, halfHFOV ≈ 45.7°), or pin screen_capture to 1366×728 — currently the ring is tuned for a frustum the camera doesn't have, which is why it is invisible for the 4th round.
2. Move/scale the 3 canal boats + rail consist into the judged aerial frustum (they exist in the tree but don't intersect the frame at (636,420,508)→(336,0,208)).
3. Give the aerial a life story: boats/train in frame + at least car-scale movement on the avenue from height.

**A2 facades/signage (5):**
1. Make fascia text actually legible at 15–25 studs: high-contrast cream ink on darker boards, bolder font, taller text plate; validate by OCR at 20 studs in the three street poses (≥3 transcribable per pose).
2. Put the awning layer on the park-ring avenue row (0–2 there vs 5 on business-row).
3. Push 2-band walls above 4/pose; most facades still read single-tone (monotony complaint).

**A3 lighting (7):**
1. Widen the emissive-window set (street-level commercial rows first): 21 Neon windows among 2314 window parts is starved; target 10+ lit windows on the night street pose.
2. Make the night aerial read as a lit city (aggregate lamp/window glow from height — emissive globes + low warm night ambient floor).
3. Dial the 17h dusk grade down (costs legibility, gains nothing).

**A4 districts (8):** if magenta still buzzes, push the world blend toward 0.5 pastel; keep the map at raw saturation.

**A5 life (7):** raise the night base on the two framed lit rings and sample night beats at the poses; fix bakery-corner's 1–3 peds.

**Plaza (8):** fascia legibility (A2 root) + more crowd.

**LifeView/HUD (8):** capture Cosmetics + Settings panels once (boot-ready only so far); investigate the single fps=6 tick during restage.

**Manage (7):** run the clipping/overlap pixel pass on the manage card (r-04 fix still unverified in pixels).

**Camera/input (7):** pin the capture resolution contract (same fix as A1#1); add the QA zoom/pitch-cap hook (carried from r-05).

**Leaderboards (7):** capture the wall/panel with the STUDIO PREVIEW banner + footer denominator in pixels.

**Identity (8):** apply the per-instance seed to visible traits (awning hue, marker glyph, fascia ink, roof tone) so same-archetype neighbors differ at a glance; then capture an across-archetype row.

## Found bugs (new this round, not previously on the books)

1. **FTUE starter placement is gated by the ADR-006 chain** — the free starter card was refused `refused:chain` because my streak was reset. Design conflict: ADR-012's free starter business should probably bypass the chain (it's the tutorial).
2. **FTUE lever hint gap**: the starter record staffs 0, partial-slot hires refuse, so the "hire 2 staff" lever only closes via `hire 1` (+1 to 2/2) — the coach card gives no hint and the player is stuck with all levers seemingly satisfied. (Critic needed server-source reading to finish the tutorial.)
3. **Frustum aspect mismatch** (A1#1 above) — the worldgen ring was tuned for a capture resolution the actual viewport never produces.
4. Screen-capture resolution is 1690×1080, not the 1366×728 the pose log and ring math assume — reconcile the recipe.

## Before → after vs round-05

- Fixed and VERIFIED: streak chips end-to-end (glyph + payload + three-state) — the r-04/05 chip saga closes; Map.counts header truth (bug dead, match=true twice); crosswalk violet bug (0 violet, cream everywhere); Offline.rejoin with per-day digest; Campaign/Upgrade drives with refusals; motion proof (345/345, 126/126); night lamps 10/10 ON with glow pools; identity economics (4 distinct bakeries); FTUE walkthrough completes live; CosmeticsPanel boot crash gone; coverage 32/32.
- Still NOT visible after four rounds of claims: horizon ring (now root-caused to the aspect mismatch), ≥3 transcribable signs per street pose (fascia text sub-legible at any judged distance), canal boats/rail from the aerial.
- Regressions: none detected (all r-05 PASS re-verified; bakery fixture quirk-disclosed as before).

## RESEND list (next round)

1. **A1**: horizon ring in the REAL frustum (aspect-corrected or pinned capture res) + boats/rail in frame — re-judge blind.
2. **A2**: ≥3 transcribable 3D signs per street pose (legibility pass on fascia ink/plate) + avenue awnings — re-judge blind at the same poses.
3. **A3**: emissive-window expansion + night aerial glow story — re-judge night blind.
4. **A5**: night density at the judged poses + bakery-corner day beats.
5. **Identity**: visible per-instance variation on same-archetype neighbors + an across-archetype row shot.
6. **B10/leaderboards/cosmetics/settings**: the four pixel passes not yet run (manage clipping, leaderboard wall/banner, cosmetics panel, settings panel).
7. **Found-bug decisions**: FTUE starter vs ADR-006 chain; lever hint copy; capture-resolution contract pin.

## Evidence index

- `shots/` — 12 final v3 captures (aerial, street-avenue, business-row, bakery-corner, plaza, golden-17h, night-street, night-aerial, ui-hud, ui-manage-OPEN, ui-map-OPEN, 3bakeries)
- `ab/` — pair1..4_X/Y.png + KEY_blind.txt (unblinded after judging)
- `logs/` — console-boot.txt, qa-transcript.txt, gate-run.txt (critic re-run), disk-audit.txt, vision audit outputs (in-session), capture-forensics files (win-*.png etc., kept for the record)
- `data/` — qa-state.json, scores.json
