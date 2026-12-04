# ROUND 11 — critic report (user-requested visual identity: CAR VARIETY + NPC AVATARS, full re-score)

Critic: harsh protocol. Session-connected to the pre-running fresh playtest (studio
c863953b-2d36, placeId 130801253090344) and verified its boot MYSELF from the console before
judging anything. All QA re-driven through the real remotes from the CLIENT datamodel. Capture
hygiene enforced (window keeper → scrim probe → back-fire → hold → capture → md5). FTUE completed
through the real remotes when the starter card contaminated the first frame. Motion judged by
position sampling (actors are anchored — velocity is always 0). Blind A/B with a sealed key,
identical rubric per side. **The user's two new requirements are judged hardest.**

**Verdict up front: this is the strongest round of the project and the first one where the street
tier BEATS the Monopoly Tycoon references blind — avenue-a won its pair outright (51–49) and the
other two street pairs tied (50–50, 49–49), versus round-09's three straight losses at 78–84%
fidelity. The two new identity pieces are real: 7 distinct car silhouettes verified in the live
models (17/17/17/17/17/17/18 census) with candy paints, teal glass and glowing light strips, and
R6 citizens whose ±35° limb-swing gait is proven both in numbers (-35/34/-35) and in mid-stride
pixels. NPC avatars ACCEPT at 9. Car variety lands at 8 — the fleet is genuinely varied, but the
deterministic-spread claim is falsified at street level (two unionjacks nose-to-tail in pixels,
two sports cars 3 studs apart) and detail quality trails the McLean roster (no hubcaps, bumpers
only on the compact, flag on a roof plate not the hood). The aerial remains the weak tier (7,
lost its pair 42–48) and night lighting (8) is one sky-gradient away from acceptance. 15 ACCEPT /
7 REJECT, avg 8.64 (round-09: 7.75, 12/8) — the round-10 fixes (aerial void, night floor, tint
harmony, occlusion-true pose estimates, honest instance bound, map key bands) all verified in
pixels or runtime, and the standing logic accepts all survived live drives, including a FULL
auction escrow chain (start → bid with escrow held → settle with lease) that round-09 never ran.**

---

## 1. The two NEW user requirements (judged hardest)

### E3 — CAR VARIETY: 8/10 REJECT (bar is 9 + 90% fidelity)

**What is real (verified in the live place, not just source):**

| Claim | Pixels/runtime evidence |
|---|---|
| 7 silhouettes as pure recipes | Live census over `workspace.City.Life.Cars`: compact 17 / pickup 17 / sedan 17 / sports 17 / unionjack 18 / van 17 / wagon 17 (= 120 models); part-name prefixes `type_n_Part` prove which model is which type |
| ≤ 14 parts/car | Part-count histogram: 11p ×17 (van), 12p ×34 (compact+sports), 14p ×69 (sedan/pickup/wagon/unionjack) — max is 14 ✓ |
| Candy paint (9 hues) | Pixels: navy, pink/purple, orange, yellow, cyan, teal, mint, cream, red all seen across business-row / van shot / chases; hue scan found 24 violet-paint parts (sat 0.74) |
| Teal glass | Visible on the navy wagon (business-row), the unionjack canopy (chase + van shot), the purple sports cockpit |
| Dark tires + light strips | Black cylinder wheels + white headlight strips + RED NEON taillight strips (glow readable at night — night-street) |
| Unionjack novelty | Car_332/Car_451: navy body + white diagonals + red cross plates on a light-blue canopy — reads as the novelty car |
| Deterministic spread (stride 3/7) | **FALSIFIED at street level**: two unionjacks nose-to-tail in shots/05; closest same-type pair Car_396+Car_410 (sports) at 3 studs. The stride holds per rank index but parked queues from different ranks land same-type adjacent |

**What keeps it out of acceptance (ranked):**

1. **Same-type adjacency in parked queues** — the plan's own claim ("no two ADJACENT cars share a
   type") is visibly false in the most-photographed street. Fix: when parking a queue, re-index
   locally so neighbours differ (stride within the parked rank), or park by type-rotating slots.
2. **Detail quality below the McLean roster** — no hubcaps (ref shows light hubs on every car),
   bumpers only on the compact (ref shows them on all), flag plates sit on the roof canopy rather
   than reading as a hood flag. Fix: +1 hubcap cylinder per wheel is too many parts — instead
   colour the wheel END faces light (cylinders already have caps), add BumperF/R strips to the 6
   types that lack them (stays ≤16), and drop the flag plate stack 0.4 studs onto the nose.
3. **The two close follow attempts on the sports car failed** (bench/plaza occlusion) — its
   silhouette is judged from the business-row queue + live recipe, which is sufficient but not the
   clean money shot the unionjack got. Fix: none needed in-game; QA note — chase-cam needs an
   upward offset bias when the target drives plaza-edge roads.

### E4 — NPC AVATARS: 9/10 ACCEPT

| Claim | Pixels/runtime evidence |
|---|---|
| R6 rigs (head/torso/2 arms/2 legs) | Live model Ped_1: RightArm, Hair, LeftLeg, LeftArm, Torso, RightLeg, Head (7 parts) |
| Face decal readable | Kerb close-up (10 studs): smiley faces visible on 3 of 4 citizens; ALSO readable on a night-street kerb citizen |
| Clothing variety | 6+ shirt colours seen (orange, teal, white, navy, green, pink, purple, blue); varied skin tones; hair caps (brown/dark/red) |
| Walk gait ±35°, arms counter-phase legs | On a walking ped, RightArm/LeftArm/LeftLeg pitch vs torso sampled 5× over 1.5s: `-13/12/-13, -17/16/-17, 0/0/0, 8/-9/8, -35/34/-35` — full ±35° swing with arms counter-phase; idle ped sampled `-0` ×4 (swing correctly walker-only) |
| Nearest-24 client window | Swing observed at 10 studs; positions server-owned (anchored parts; client overlay only) |
| Motion | 6/6 peds moved 7.5–9.3 studs / 4.5s by position sampling |

Warts (non-blocking): the task brief said "4 hair styles" — the rig defines 3 (cap/short/long);
faces are the bundled smiley on every citizen (the MT refs use varied sprite faces — acceptable
for v1, note for polish).

---

## 2. Round-10 fixes → verified / partial

| # | Fix | Status | Evidence |
|---|---|---|---|
| 1 | A1 aerial (void separation + altitude landmarks + tightened pose) | PARTIAL | Void now layered teal-mesa planes + water; night-aerial READABLE (was near-black); districts + docks/cranes/boats read from altitude; plate fills ~45–50% (was ~40%, target ≥60% not met); landmarks inside the plate still tiny |
| 2 | A3 night (lamps at canonical poses + night floor up) | VERIFIED | night-street: warm pools, lit windows, starfield, neon strips, 54 PointLights, readable face at night; night-aerial: lamp points + district tints, no longer near-black. Wart: sky gradient shows crude bands |
| 3 | A4 owned-tint harmony (30% terracotta blend) | MOSTLY | Street frames show no neon carpets; hue scan over all BaseParts: 24 violet parts are ALL candy car paint, ZERO road/carpet; plum strip at the kerb reads muted; bidirectional street paint VERIFIED (MARKET AVENUE both curbs; LAVENDER mirrored). Wart: `BlockOutline_B23` keeps the RAW map pink (sat 0.76) — one hot block visible from altitude |
| 4 | A5 pose beats pixels vs numbers | VERIFIED | Boot line prints occlusion-true beats 5/5 PASS and repeats them; avenue-a pixels ~12–15 peds vs 14.8 estimate; business-row ~8 vs 10.8; bakery-corner ~7 vs 8.7 — every canonical frame now keeps its promise |
| 5 | E2 honest instance bound | VERIFIED | `Perf.bound` derives from server parts (20177 × 4.24 → ceil 90000); live world instances 84495 → surplus −5505 (inside bound); r09's streaming-sensitive inflation is gone. Remaining: streaming verdict=unknown, trim pass not run |
| 6 | Map key bands + cell-tap line | VERIFIED | KEY is its own bottom band in map pixels ("no overlap" geometry printed); cell-tap deviation line printed once (28px < 56px floor, accepted, Prev/Next is the 56px path) |
| 7 | Plaza wall text caps | PARTIAL | 0.86-stud caps live (boot line), walls wired (2); row text STILL doesn't transcribe from the plaza pose |
| 8 | FTUE reset guard | VERIFIED | Starter card armed once on the fresh profile, completed once, never re-armed mid-session (r09's `Data.reset` re-arm wart not re-triggered) |

## 3. Scores (1–10; ACCEPT = ≥9 AND ≥90% fidelity)

| Piece | r08 | r09 | r11 | Verdict | One-line reason |
|---|---|---|---|---|---|
| A1 worldgen aerial | 7 | 5 | **7** | REJECT | void layered + night-aerial readable + fidelity 48→88%; plate still <60% fill, landmarks tiny |
| A2 facades/signage | 6 | 9 | **9** | ACCEPT (re-affirmed) | ≥5 transcribable names at ALL five canonical poses this session |
| A3 lighting | 6 | 6 | **8** | REJECT | night street AND night aerial finally read; sky banding keeps it one step out |
| A4 districts/tints | 7 | 6 | **8** | REJECT | street-level harmony proven in pixels + hue scan; raw-pink block outline from altitude |
| A5 city life | 6 | 7 | **9** | ACCEPT | occlusion-true beats PASS 5/5 AND pixels match on all poses; motion proven |
| A7 plaza | 7 | 8 | **8** | REJECT | crowd fixed (10+ + wall 6); wall row text still illegible at plaza distance |
| B8 streak chips | 9 | 9 | **9** | ACCEPT (re-affirmed) | `streak 1, last +$88.49` matches the digest exactly |
| B9 city map | 9 | 9 | **9** | ACCEPT (re-affirmed) | header parity match=true drift=[]; KEY own band; boards-view sticky wart |
| B10 manage panel | 7 | 9 | **9** | ACCEPT | fixture line verbatim in manage pixels; Manage.open {} wart disclosed |
| B11 camera contract | 6 | 8 | **8** | REJECT | stamps stable, drift honest, live-as-canonical; still below the 1690×1080 reference |
| C14 offline | 9 | 9 | **9** | ACCEPT (re-affirmed) | 3h sim: seed 21637579, digest, +88.49 |
| C15 campaigns | 9 | 9 | **9** | ACCEPT (re-affirmed) | stars 2 / ×1.25 / 24h live |
| C16 leaderboards | 7 | 8 | **9** | ACCEPT | boards + banners + footer IN PIXELS; KEY collision fixed |
| C17 advisor | 9 | 9 | **9** | ACCEPT (re-affirmed) | advisor board in plaza pixels; zero script errors all session |
| C18 hardening | 9 | 9 | **9** | ACCEPT (re-affirmed) | limiter + guards clean; id + slab-ownership validations fired live |
| D20 economics | 9 | 9 | **9** | ACCEPT (re-affirmed) | ADR-006 chain refusal exercised LIVE ("placement refused: chain") |
| E1 fixtures | 9 | 9 | **9** | ACCEPT (re-affirmed) | fixture verbatim + supplier ladder to the REAL tier-3 cap refusal |
| E2 perf/modularity | 5 | 7 | **8** | REJECT | honest bound proven (surplus −5505 inside); streaming unknown, trim not run, idle fps 39–41 |
| R8 auctions | 9 | 9 | **9** | ACCEPT | FULL escrow chain driven live (r09's open caveat closed) |
| R9 permits | 9 | 9 | **9** | ACCEPT (re-affirmed) | permits set/restore + chain refusal live |
| E3 car-variety | — | — | **8** | REJECT (new) | variety real and reads; adjacency claim falsified; detail below ref roster |
| E4 npc-avatars | — | — | **9** | ACCEPT (new) | R6 rigs, faces, variety, gait ±35° proven in numbers + pixels |

**15 ACCEPT / 7 REJECT · avg 8.64 (r09 7.75, r08 7.67).** All ten standing logic accepts survived
live drives; the four visual rejects are each one concrete fix from the bar.

## 4. Blind A/B (sealed key, identical rubric, revealed after judging)

| pair | pose | ours | ref | ours | ref | winner | fidelity | r09 fidelity |
|---|---|---|---|---|---|---|---|---|
| 1 | avenue-a | day-avenue-a | mt_09 | **51** | 49 | OURS | 97% | 78% |
| 2 | business-row | day-business-row | mt_10 | **50** | 50 | TIE | 95% | 81% |
| 3 | bakery-corner | day-bakery-corner | mt_11 | **49** | 49 | TIE | 95% | 84% |
| 4 | aerial | day-aerial | mt_12 | 42 | **48** | REF | 88% | 48% |

Street tier: first blind WIN + two ties vs the classic MT references — the references lost on
facade richness, we won on life readability (R6 crowds with faces vs sprite peds) and street
grammar (bidirectional plates, crosswalks, dash lanes). Aerial: still the losing pair — the void.

## 5. Ranked gaps (REJECT pieces, builder-executable, worst first)

1. **E3 car adjacency + detail (8/10)** — (a) re-index parked queues so neighbours never share a
   type (the stride claim must survive the most-photographed street); (b) light wheel END faces as
   hubcaps + add BumperF/R strips to the 6 types without them (≤16 parts) + drop the flag stack
   onto the nose so the unionjack reads as a hood flag; (c) then re-shoot business-row + one
   close-up per remaining type (pickup, wagon, sedan, compact).
2. **A1 aerial composition (7/10, 88% fidelity)** — (a) tighten the aerial pose or scale the plate
   so it fills ≥60% of frame (currently ~45–50%); (b) 2–3 altitude-scaled landmarks (billboard-
   scale clock tower / hotel silhouettes that read at 420 studs); (c) break the mono hue family of
   the void (one warm band or cloud-shadow layer would separate plate from backdrop).
3. **A3 sky banding (8/10)** — the night sky shows crude horizontal gradient bands. Swap to a
   single softened gradient (Sky box or a dithered Atmosphere) and re-judge from night-street +
   night-aerial.
4. **A4 block outline (8/10)** — `BlockOutline_*` parts paint the RAW map colour (sat 0.76). Run
   the outline through `ownerWorldTint` (or dim it above a camera-altitude threshold); keep the
   minimap cell saturated on purpose.
5. **A7 wall text (8/10)** — the 0.86-stud caps didn't make wall rows transcribable from the plaza
   pose. Either scale rows to ~1.5 studs, move the walls ~20 studs closer to the plaza pose, or
   replace rows with a "see the map → Boards" plaque (the map boards ARE legible).
6. **E2 honest leftovers (8/10)** — fix the `StreamingTargetRadius/MinRadius` property read (API
   changed → verdict=unknown), actually RUN `Perf.trim` (656 instances savable, printed at boot),
   and re-baseline idle fps (39–41 vs the 55 desktop target; guard never degraded, so no auto-
   action fired).
7. **B11 viewport (8/10)** — keeper must land the client viewport at 1690×1080 (docked panels ate
   the resize: 1706×1119 outer → 1399×864 client) or the contract should pin the reference to the
   session viewport permanently.

## 6. RESEND list (round 12)

- Car variety: parked-rank adjacency fix + hubcap/bumper/flag detail pass + close-ups for the four
  unphotographed types (pickup, wagon, sedan, compact). This is the user's headline requirement —
  it should reach 9.
- Aerial: pose/plate fill ≥60% + altitude landmarks + void hue break (gap 2), re-judged from the
  canonical aerial pose.
- Sky gradient de-banding (gap 3), night re-shoot at both canonical night poses.
- Block-outline harmony (gap 4), re-judged from altitude + one owned-street frame.
- Plaza wall legibility decision (gap 5) — bigger rows OR the plaque; either is fine, silence isn't.
- E2: streaming property read fix + run Perf.trim + idle-fps re-baseline (gap 6).
- Panel stack LIFO order (back pops the top-most panel first — this round cosmetics stayed open
  under a map) + `Map.open` should reset to the grid view + `Manage.open {}` should not fall
  through to the map.
- `Ftue.complete {}` QA command (the five-remote dance is still manual and the lowercase-id trap
  cost two refused drives).
- Sync canary hygiene: bump the `[sync] code state` label with the round (still says round-10).

## 7. Session warts (non-blocking, disclosed)

- `[sync] code state round-10-2026-12-03` — the label was never bumped for round-11.
- DataStore flush 403 spam every ~2s (Studio API access disabled; the city is kept dirty
  gracefully — environmental, but it floods the console).
- Panel stack not LIFO: with map open, `Cosmetics.open` + one `back` left the cosmetics scrim
  true; four backs cleared everything.
- `Map.open` re-opened into the sticky boards view; `Manage.open {}` without a slabId opened the
  map panel (with the explicit slabId the manage panel rendered correctly).
- FTUE starter ids are capitalized (`Bakery`); the lowercase attempt was refused by validation —
  correct behaviour, but the refusal line carries no hint, and two drives were burned on it.
- Assistant plugin version-change warning ×3 at boot (environmental).
- fps 39–60 across the session (idle dips below the 55 target; perf guard stayed level 0).
- Critic-side: chase-cam framing failed twice on plaza-edge roads (bench occlusion) — the sports
  close-up was judged from wide frames + the live recipe instead.

## 8. Evidence pack

- `shots/` — 18 captures, all md5-distinct: 4 canonical day street poses, night-street,
  night-aerial, day-aerial, day-plaza, street-courtyard (context), old-town, 3 car shots
  (van+2 unionjacks, unionjack chase, sports via wide frames), 3 NPC shots (kerb ×2 + gait),
  4 UI panels (map grid, boards, leaderboards, manage).
- `ab/` — 4 pairs + KEY.md (rubric + per-side blind notes) + .key_secret.
- `logs/` — drive-plan.md, qa-transcript.md (raw replies), 7 contaminated/discarded frames
  (FTUE card, bus/citizen/bench/plaza-blocked car chases, aerial transition, falling avatar).
- `data/` — scores.json (22 pieces, r09 deltas, A/B with fidelity), qa-state.json (boot, hygiene,
  drives, motion, fleet census, warts).
