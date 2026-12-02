# ROUND-03 — CRITIC VERDICT (visual + UI round; first UI judging)

Date: 2026-12-02. Two playtests: #1 abandoned after ~25 min (Studio window minimized to black —
round-02 gotcha, force-restored with a ShowWindow keeper loop, `logs/keeper.ps1`); #2 restarted per
instruction and is the source of every shot in `shots/`. Evidence recorded from Play-mode
datamodels, screen_capture, video_capture, QA invokes, and console output only (Edit-mode reads
declared out of scope; one Edit-mode observation — that the running tree lacked the round-03
client files — was logged before the instruction and is noted as a process discrepancy below, not
used as a verdict).

**Headline: 0 of 11 pieces ACCEPT (7 visual re-judged + 4 UI judged for the first time). All 11
REJECT.** Street fidelity 56% → **58%** (p1 40→50, p2 45→55/tie, p3 70→70). Aerial fidelity 80% →
**60%** — round-02's "dominant win" over the mt_12 map render does not survive a fresh blind judge
(2 vs 3). Only two claimed fixes are verified in pixels: **night staging of the life pools**
(counts and both directions of the restage) and **night readability of canopies/lawns**. The
biggest claimed fixes — roof variety, 5 landmarks + clock face, horizon ring, canal rim, full
ambience facades, readable signage, desaturated unowned tints, golden hour — are NOT visible in
any judged frame. Two new runtime failures surfaced: the claimed new client UI (LifeView,
Settings, InputMap, CameraRig) does not run in the place at all, and the CityLife event flood is
now worse than round-02 (2048→8192 dropped events).

## Claim verification (claimed → observed)

| # | Claim | Verdict | Evidence |
|---|---|---|---|
| 1 | Ambience buildings: per-slab-hash roof variety (3 roof materials + parapet/AC/chimney, ±15° yaw) so the aerial stops reading checkerboard; 5 landmarks (4 quadrant ≥40 studs + OldTown clock tower with 4-stud clock face) above the roofline; horizon ring + canal shoreline rims | **FAIL (all three)** | Aerial blind judge: roofs "near-uniform flat white boxes... no parapets, AC units, chimneys"; "exactly one structure clearly breaks the roofline... no clock face discernible"; "city sits on a featureless teal plane... unmistakably a floating diorama"; canal = "bare flat teal rectangle... no shoreline rim". A Big-Ben-style tower + silo DO appear in the avenue street pose, so landmark structures exist somewhere — but the aerial composition (the claim) does not show them. |
| 2 | Kit: ambience ids emit full facades (door/shopfront/awning/fascia/label); fascia 2× taller, near-black on brass, ≥3 signs transcribable at 25 studs; ±40% height jitter; 2-band walls | **FAIL** | Avenue-a: "unarticulated boxes... no doors, no awnings, no fascia"; ZERO readable in-world text in any street shot (claim needs ≥3 at 25 studs); business-row: "~6-7 blank walls facing the street"; height "essentially uniform"; 2-band visible ONLY on the bakery corner building (pre-existing). The bakery corner remains the one good kit piece (door, reveals, sills, coursing). |
| 3 | Lighting: golden 17:00 warms sun (≈255,190,130), shadows ≥2× noon, ambient dimmed less; night ambient ≈RGB(34,44,62) + OutdoorAmbient (58,72,96) keeps edges readable; Technology=Future set via rojo $properties with boot note | **PARTIAL (1 of 3)** | Golden: FAIL — "plain dusk/gray dimming... sun disc bright white... shadows fail the ≥2× test decisively... no warm cast". Night: VERIFIED — canopies/lawns now keep readable edges ("lawn stays dark green... edges legible"; lit windows + lamp glow present). Technology: boot log is byte-identical to round-02 ("set Technology=Future on the place or via rojo $properties") — no write note; default.project.json does carry the $properties entry, so the place in Studio is not picking it up (or the note was never added). |
| 4 | Districts: unowned carpet/kerb tints desaturated to ≤0.35 (map keeps saturated); street names bigger | **FAIL** | Street shots still show "bright magenta/pink strip... violet/purple strip" (avenue-a) and "glowing hot-pink/magenta tiles... most saturated elements in the scene" (business-row, bakery-corner). Owned carpets are legitimately saturated, but the judged complaint is identical to round-02 — at street level the tint reads as placeholder zoning. Street names: present but still small ("small white text, lower-left"). |
| 5 | QA: Business.place resolves explicit blockId and refuses park blocks/'B44' outright; Permits.set claims chain slots; boot runs one-time descendant scan printing the 203785492 consumer | **FAIL (all three)** | Fresh playtest: `Business.place {blockId="B44", archetypeId="Bakery"}` with a free owned slab + cash → `{ok=true, slabId="B11:S11"}` — silently places on the first free owned slab, park blockId never resolved, no refusal. `Permits.set 5` then `Business.place Hotel` → "placement refused: locked" (unchanged from round-02). No 203785492 scan line at boot in either playtest; the asset error still fires 3× at client boot. |
| 6 | Life: Clock.set day↔night restages IMMEDIATELY with print '[CityLife] phase day->night: people 320->96, cars 120->54' | **HALF TRUE** | Restage: VERIFIED — night 22h: 101 peds (31.6% of 320) / 54 cars / 3 buses; day 12 after night: 335 peds / 120 cars. Print: FAIL — the full console around Clock.set 22 and 12 contains every `[QA] Clock.set before/after` line and ZERO `[CityLife] phase` lines. |
| 7 | Plaza: advisor kiosk labeled; leaderboard panels have header text | **PARTIAL** | Kiosk structure with a mounted sign exists (round-02 gap: "not identifiable" — now structurally present) but "the label is not legible — the structure cannot be positively identified as an advisor kiosk". The big board IS populated ("10-12 rows of small yellow text") but unreadable at street distance; the kiosk's own panels remain blank/faint. |
| NEW-1 | LifeView consumes CityLife batch — ZERO OnClientEvent warnings after 60s | **FAIL, WORSE** | Playtest #1: 8192 events dropped; playtest #2: 2048 and climbing. "did you forget to implement OnClientEvent?" floods the console. |
| NEW-2 | HUD clock chip: no mojibake, countdown present ('next settlement in Hh Mm') | **HALF TRUE** | No mojibake ✓. Countdown: FAIL — chip reads "next settlement in" and the string ENDS there; no "Hh Mm", no fallback. "A classic dangling string." |
| NEW-3 | Settings panel: 4 mix sliders write SoundService groups with readback prints, Back closes | **FAIL (does not exist in the running game)** | PlayerGui has no SettingsButton/SettingsScrim/sliders (enumerated live). Boot prints no `[settings] mix:` line. |
| NEW-4 | Camera rig: zoom caps 15/160, pitch 20-75°, refuses to engage when CameraType is Scriptable (leaves screenshot camera alone) | **UNVERIFIABLE** | No CameraRig in the running client (no `[camera]` prints, no rig behavior). The Scriptable capture camera was never disturbed by anything — trivially true when the rig does not exist. |
| NEW-5 | InputMap: M/P/O keys + gamepad, '[input] action=' prints, Esc closes panels, touch-target audit line at boot | **FAIL (absent)** | No `[input]` lines anywhere (boot print at the init tail is absent too). M/P/O keypresses: no prints, no panel opens (M verified live — ManageScrim stays false). Esc pressed on the open Manage panel: stays open (verified live). |
| NEW-6 | ManagePanel: price ±50%, staff rows, manager toggle, 7-day ledger renders; CityMap: owner colors saturated + legend; blocks clickable | **PARTIAL** | Manage: price row ($6.00, mult 1.00), staff 3/3 +/−, Manager OFF toggle, Auto-stock, Quality Q1→Q2 all render ✓ — but the 7-day ledger is a STUB ("7-day ledger syncs at settlement" / "no ledger remote in v1"), and both the HUD ManageButton and the panel's Close ✕ are dead (only a scrim tap closes). CityMap: 48 tiles + saturated colors + ★1-★5 legend + markers ✓; right ~45% of the dialog is blank; blocks-clickable unjudged from a still. Also observed: the two scrims stack instead of exclusive-opening. |
| — | Motion proof (round-02 demand) | **VERIFIED** | `logs/video/avenue-motion.mp4` (10s at the avenue pose) + deterministic sampling: 5 cars tracked at t0/t2/t4 — every car moves ~10-20 studs/2s ≈ 9.9 studs/s, matching the claimed 10 studs/s loops. |

## Runtime-state finding (process, for the builders to resolve)

The client boot in BOTH playtests ends at `[client] UI ready (LeonTycoonUI: Hud + ManagePanel +
CityMap)` with none of the claimed controller list (`[client] ready (7 controllers: Hud,
ManagePanel, CityMap, LifeView, SettingsPanel, CameraRig, InputMap)`), no `[settings] mix`, no
`[input] keys`, no `[camera]` prints, and the Play-mode `ReplicatedStorage.Client` tree contains
only `ui/{Hud, CityMap, ManagePanel}` — no `init.client`, no `input/`, no `life/`, no
`SettingsPanel`. All NEW-UI claims are therefore judged against the RUNNING client and fail as
"absent". Whether the cause is Rojo sync state in this Studio session or missing code, the
builders must prove the new client actually boots in the place before the next round; the critic
judges what runs. (Two rojo.exe serve processes were found racing on port 34872, both started
2026-12-01 22:22 — one fresh server was started mid-round per the restart protocol.)

## Blind A/B (4 pairs; sides randomized pre-judging; identical prompts per side; key in `ab/KEY_after_judging.txt`)

| Pair | Ours | Ref | Scores (ours/ref) | Winner | Fidelity ours vs ref |
|---|---|---|---|---|---|
| p1 avenue-a | after-street-avenue-a | mt_09 | 3 / 4 | **REF** | **50%** (life now exceeds the ref — the ref has zero pedestrians; facades/materials still far behind) |
| p2 business-row | after-street-business-row | mt_10 | 3 / 3 | **TIE** (edge: ref's readable "MARVIN GARDENS" band; ours transcribes zero in-world text) | **55%** |
| p3 bakery-corner | after-street-bakery-corner | mt_11 | 3 / 2 | **OURS** | **70%** |
| p4 aerial | after-aerial-45deg | mt_12 | 2 / 3 | **REF** (flip vs round-02) | **60%** |

Street fidelity **≈58%** (was 56%). Aerial fidelity **≈60%** (was 80% — re-judged honestly against the same ref).

## Scores & verdicts (stingy; 9 = would ship; ACCEPT needs ≥9 AND ≥90%)

| Piece | Round-02 | Round-03 | Verdict |
|---|---|---|---|
| Worldgen aerial composition | 5 | **5/10** | REJECT |
| LTY-23 building kit | 5 | **5/10** | REJECT |
| CORE-07 / LTY-25 lighting | 7 | **7/10** | REJECT |
| LTY-26 districts + ownership | 6 | **6/10** | REJECT |
| LTY-20-world plaza | 8 | **8/10** | REJECT |
| CORE-05/10/11 QA / analytics / audio | 6 | **6/10** | REJECT |
| LTY-24 / ADR-009 city life | 6 | **7/10** | REJECT |
| UI: LifeView + HUD clock chip | — | **3/10** | REJECT |
| UI: ManagePanel + ledger | — | **5/10** | REJECT |
| UI: CityMap | — | **6/10** | REJECT |
| UI: Camera / Input / Settings | — | **1/10** | REJECT |

Overall: **whole round REJECTED.** One honest gain (city life 6→7 on the verified night staging +
motion proof) and one honest loss (aerial 80→60 fidelity on re-judge). Every other piece is
frozen at its round-02 score: the round-03 claimed fixes are not visible in the rendered game.

## Ranked gaps per rejected piece (builder-executable)

### 1. UI: Camera / Input / Settings — 1/10
1. **BIGGEST: none of the three systems run in the place.** No Settings UI, no InputMap prints, no
   key bindings, no camera rig. First task next round is not polish — it is to make the new client
   actually boot in the Studio place (prove the sync story, then show `[client] ready (7
   controllers...)`, `[settings] mix:`, `[input] keys:` in the boot log). Without that, this piece
   stays unjudgeable.
2. Esc does not close panels in the running client (verified live with Manage open) — whatever
   syncs must include the InputMap Back route.
3. The claimed M/P/O gamepad mappings: unverifiable until the above lands.

### 2. UI: LifeView + HUD clock chip — 3/10
1. **BIGGEST: CityLife event flood, now worse than round-02 (2048→8192 dropped).** Fix: make the
   client CityLife subscriber exist in the running build OR rate-limit/dirty-on-change the server
   broadcast; the acceptance test is literally "zero OnClientEvent warnings after 60s of play" and
   it has never passed.
2. HUD countdown after "next settlement in" renders nothing. Fix: guarantee the Countdown label is
   set every tick (the disk code defaults to "in --h --m" — that fallback must appear when the
   settlement time is unknown); acceptance test: the chip never ends on the bare word "in".
3. HUD minimap has no legend (the CityMap panel has one; the HUD strip does not).

### 3. Worldgen aerial composition — 5/10
1. **BIGGEST: the checkerboard claim STILL does not hold after the round-03 fix was claimed
   landed.** The aerial blind judge sees "near-uniform flat white boxes" with no roof variety.
   Whatever per-slab-hash variety exists in code is invisible at aerial scale. Concrete fix: make
   roof variation read at 400 studs — push roof tone deltas apart (slate ≈ RGB(60,64,72),
   terracotta ≈ RGB(150,72,48), tar-gravel ≈ RGB(80,74,68)), put parapet/AC/chimney clusters as
   BUMP-UP geometry (≥3 studs proud of the roofline, ≥4 studs across), and rotate footprints ±15°
   so shadow outlines differ. Verify with the same aerial pose before claiming.
2. Landmarks + clock face are not on the aerial skyline (1 thin tower, no face). Fix: raise the 4
   quadrant landmarks to ≥60 studs so they clear the fog/roofline in the aerial frame, and give
   the OldTown tower a 4-stud clock face with a COLOR delta (white face, black hands, dark rim) —
   at 400 studs the face needs contrast, not just geometry. Also confirm all 5 exist in the aerial
   frame (the avenue pose sees a Big-Ben-style tower the aerial does not).
3. Teal void + bare canal unchanged. Fix: horizon ring of low hills 30-80 studs tall at 1,200-1,600
   studs (claimed, not present in frame — verify placement puts them INSIDE the aerial view frustum
   at the round-02 pose), and a shoreline rim: 2-stud promenade strip + seawall on both canal edges
   with a distinctly darker water tint than the void.

### 4. LTY-23 building kit — 5/10
1. **BIGGEST: ambience facades are still blank boxes on the two poses we lose (p1, p2).** The
   facade fix demonstrably works on PLACED businesses (bakery corner is the best piece in the
   game) but the ambience rows next to them remain unarticulated, and the business-row pose shows
   ~6-7 blank walls facing the road. Fix: run the same facingFor + facade dressing over the
   AMBIENCE kit path and the row-facing logic; acceptance test: in the avenue-a and business-row
   shots, zero road-facing walls are blank.
2. Zero readable signage anywhere (claim needs ≥3 transcribable at 25 studs). Every judged street
   frame found ZERO legible in-world text. Fix: if fascia labels are SurfaceGuis, set the text
   size so cap-height ≥2 studs, pure black on brass, AlwaysOnTop=false but CanvasSize ≥64
   px/stud; then verify by OCR-ing a 25-stud street capture (the round can be judged by text
   extraction alone).
3. ±40% height jitter is not visible between neighbors ("essentially uniform... one outlier").
   Fix: apply the jitter from the block's slab hash with min 2-story / max 4-story delta between
   ADJACENT slabs, and let the 2-band wall treatment (brick lower / plaster upper) apply to the
   ambience kit too, not just placed businesses.

### 5. LTY-26 districts + ownership — 6/10
1. **BIGGEST: street-level saturation clash persists.** Avenue-a and business-row both still
   read "bright magenta/violet strips" as placeholder zoning. If unowned carpets were desaturated
   ≤0.35 the visual signature would change — it did not. Fix: dump the live Color of 20+ sampled
   unowned carpets/kerbs (QA command or execute), convert to HSV, and assert S ≤ 0.35; the hot
   magenta/violet that remains must be only on OWNER carpets, and those should be tinted at lower
   transparency (t=0.4+) so they don't glow.
2. Street names on carpets still unreadable ("small white text"). Fix: cap-height ≥1.5 studs,
   letterspaced, low-contrast (cream on dark asphalt), rotated along the road axis.
3. The bakery-corner plot glow covers the entire plot AND the sidewalk (judge: "bleeds harshly").

### 6. CORE-05/10/11 QA / analytics / audio — 6/10
1. **BIGGEST: Business.place STILL does not refuse park blockIds** — verified on a fresh boot:
   `{blockId="B44"}` → `{ok=true, slabId="B11:S11"}`. Fix: resolve the explicit blockId FIRST;
   if it is a park block, return `{ok=false, result="park blocks are protected"}`; never
   substitute a different slab when the caller names one. Acceptance test: the exact QA invoke
   from round-02 and round-03 must return the refusal.
2. The claimed 203785492 descendant scan does not exist (no boot line; error still fires 3×).
   Fix: actually add the one-time scan at boot; print the consumer path or the "no consumer in
   DataModel" line; if it is a place-file instance, fix it in Studio and re-save the place.
3. Permits.set 5 still does not claim the Hotel slot ("placement refused: locked" after Permits 5,
   third round running). Fix: make Permits.set write the actual claimed-chain state the placement
   check reads, or document the chain rule it can't override.

### 7. LTY-24 / ADR-009 city life — 7/10 (up from 6; real fixes verified)
1. **BIGGEST: the claimed phase print is missing.** The restage works (counts verified both
   directions) but '[CityLife] phase day->night: people 320->96, cars 120->54' never prints —
   the verification hook the claim promised does not exist. Fix: add the print at the phase
   transition; acceptance test: Clock.set 22 then read the console for the line within 5s.
2. Business-row density remains sparse (1 car, 2 peds in frame) while the avenue has 9-10 cars /
   12-14 peds. Fix: distribute SHOP_BOOST across placed-business fronts (B11/B22/B33 row) the
   way it is distributed at the park ring; acceptance test: business-row pose ≥4 on-road cars and
   ≥6 peds.
3. Star field not visible in the night street frame (Sky.StarCount=3000 exists; the street pose
   reads a flat navy sky). Verify star visibility from a ground pose.

### 8. CORE-07 / LTY-25 lighting — 7/10 (night improved; golden still broken)
1. **BIGGEST: golden hour is still plain dusk.** Same failure as round-02, unchanged: white sun
   disc, short shadows, no warm cast. Fix: at the 17:00 bucket set the sun's Color to
   RGB(255,190,130) AND the sun ELEVATION low (ClockTime handles azimuth; also push Brightness
   down less than Ambient) — then verify shadow length ≥2× the noon shadow in a re-shot. If
   Atmosphere density is flattening the color, drop Density at the golden bucket.
2. Technology=Future: the project file carries the $properties entry but the running place does
   not show it (no boot note, no visual difference). Fix: confirm the place in Studio actually
   received the property (File > place settings), then add the boot note the claim promised.
3. Night star field: verify from street level (round-02 night shots showed it; this round's
   street frame reads flat navy).

### 9. LTY-20-world plaza — 8/10
1. **BIGGEST: the advisor kiosk label is not legible.** Structure + sign now exist; the label
   fails at gameplay distance. Fix: "ADVISOR" cap-height ≥1.5 studs, cream on dark, verify from
   the spawn pose.
2. Leaderboard rows populated but unreadable at street distance; the kiosk's own two panels are
   still blank. Fix: raise row text size / contrast; populate the kiosk panels with the demo
   placeholder pass.
3. Night lamps: 9 globes emissive but ZERO glow pools on the ground ("no radial light circles on
   the white terrace"). Fix: the lamps' PointLights must actually exist/enable at night (check
   Range/Brightness and that the night phase enables them), not just emissive globes.

### 10. UI: CityMap — 6/10
1. **BIGGEST: the right ~45% of the dialog is blank dead space.** Fix: use it (search box, block
   detail card, or center the grid and shrink the dialog).
2. Blocks clickable: unproven from a still — add a boot/QA line proving the click handler, or
   demonstrate a click during the next round.
3. HUD minimap has no legend while the panel does; make the legend a shared component.

### 11. UI: ManagePanel + ledger — 5/10
1. **BIGGEST: the 7-day ledger is a stub** ("no ledger remote in v1"). Claim said it renders; it
   does not. Fix: if the remote truly does not exist, the honest fallback must be a rendered
   placeholder table (7 rows with day numbers and dashes), not two gray caption lines and 40%
   empty card space.
2. The Close ✕ button is unresponsive (3 precise clicks failed) and the HUD ManageButton is dead
   (deps.onManage never wired in the running client). Fix both; acceptance test: button clicks
   open/close the panel.
3. Scrims stack instead of exclusive-opening (Manage opened on top of Map, and the first manage
   capture recorded the wrong panel). Fix: opening one closes the others.

## Before → after vs round-02 (paths)
- Night staging (round-02 gap 1: "night pool does not drop"): FIXED and verified both directions
  (`round-03/data/qa-state.json` cityLifePoolCounts).
- Night readability (round-02: "canopies crush to black"): FIXED (`shots/after-night-22h-street.jpg`).
- Motion proof (round-02: "still unproven"): DONE — video + deterministic position sampling
  (`logs/video/avenue-motion.mp4`).
- Avenue life density (round-02: 5-12 peds): IMPROVED (9-10 cars, 12-14 peds) — but only on the
  park ring; business-row is still sparse.
- NOT moved (claimed fixed, pixels say no): checkerboard, landmarks/clock on skyline, horizon
  ring, canal rim, ambience facades, readable signage, height jitter, 2-band on ambience,
  golden hour, unowned tint desaturation, street-name size, kiosk label, phase print,
  Business.place park guard, 203785492 scan, Hotel permit chain.
- REGRESSED: aerial fidelity 80→60 (fresh blind judge), CityLife event flood 1024→8192 dropped.

## Process notes
- Playtest #1 abandoned at ~25 min (Studio window minimized → black viewport; round-02 gotcha).
  Restored with a ShowWindow keeper loop; evidence from #1 is consistent with #2.
- Playtest #2 restarted per instruction; all `shots/` captures are from #2.
- screen_capture worked reliably once the window was visible; every capture with the window
  minimized came back as a 50KB black frame with UI only — check the byte size if shots look wrong.
- `ui_diff_check` timed out on every 2-image call this session; judging ran through paired
  `analyze_image` calls with identical prompts (blindness preserved via X/Y labels).
- The vision-agent direct-attachment route remains stripped in this session ("model does not
  support images") — zai MCP route again, as in round-02.
- Two rojo.exe serve processes raced on port 34872 (both from 2026-12-01 22:22); one fresh server
  was started mid-round. The client tree in the running play session still lacked the round-03
  client files (Play-mode observation, logged in data/qa-state.json) — builders must prove the
  new client boots in the place.
