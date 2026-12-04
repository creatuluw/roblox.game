# round-13 QA transcript (raw replies/console, key lines verbatim)

All QA driven from the CLIENT datamodel via
`game:GetService("ReplicatedStorage").Remotes.QACommand:InvokeServer(name, args)`
(server-side execute_luau require = sandbox COPY trap, never used). Real remotes driven
directly where the claim names them (BusinessConfigRequest for priceMult). Camera poses via
Camera.spec holds; poses outside the 5-name table (business-row, kerb close-up, wall read)
via a self-timeout RenderStepped hold re-asserting a Scriptable CFrame (auto-disconnects;
tick counter logged to a workspace attribute as liveness proof — 451 ticks observed).
Playtest: fresh boot THIS session on studio c863953b (placeId 130801253090344), verified by
THIS session through get_console_output before any judging.

## Boot verification
- `[sync] code state round-12-2026-12-04` — STALE LABEL. Round-13 content is demonstrably in
  the build (aerial pose 573,190,393 serves from the LIVE contract; dusk numbers print the new
  curve; wall canvases scale x2.75/x3.00), but the canary was never bumped. Boot
  self-identification cannot prove code state. PROCESS CATCH, not a content falsification.
- `[QA] handler coverage 39/39 commands (0 missing, 0 orphaned)` ✓
- cosmetics self-test PASS, panels LIFO self-test PASS (boot, x2 windows) ✓

## Claim probes (InvokeServer replies, JSON-abbreviated)
Ftue.complete {starter="Bakery"} -> dispatched=true starter=Bakery tutorialDoneBefore=false;
  State.dump after -> {permits:1, cash:700, businesses:1, day:3} [free bakery + $200 bonus;
  permits=1, streak=0 shown in the manage card "trades day / streak 0 -"]  [claim 9 FTUE bypass ✓]
Camera.session -> canonical=1383x825 (session) reference=1690x1080 ("session window is
  canonical since round-10" — documented deviation; keeper loop never re-applied this round)
Camera.spec {pose="aerial"} -> viewport=1383x825 canonical=1383x825 match stamp=25f321b0
  hold=30s cframe=573, 190, 393 look=-0.4997,-0.6206,-0.6043  [claim 1 pose port LIVE ✓]
Clock.set {hour=16.75} -> advancedSeconds ... [LightingSystem] -> sun 16:45 (day), darkness=0.00
Clock.set {hour=17.5} -> [LightingSystem] sun 17:30, darkness=0.50; boot print: 16:45=0.00
  17:00=0.00 17:30=0.50 17:40=0.63 18:00=1.00 22:00=1.00  [claim 2: full dark at 18:00, NOT
  18:30 as the commit message said — judged against the printed reality ✓]
Clock.set {hour=22} -> night; night floors re-affirmed in boot: ambient 48,60,82 outdoor 54,68,92

## Motion / gait (claim 3)
Citizens: workspace.City.Life.Citizens.Ped_*; bare R6 rigs
  (Hair/Head/RightLeg/Torso/RightArm/LeftLeg/LeftArm — no Animator/Motor6D; LifeView applies
  client-side CFrame swings to the recruited set)
- day phase: 325 rigs (night: 34); dense cluster (84,84) r=34: 13 peds
- kerb camera (58,7,86) -> (76,4.5,82); T0 sample of 12 peds within 40 studs:
  ALL 12 with limb swing: LA/RA/LL/RL angles 8.9 / 10.9 / 14.9 / 19.9 / 20 / 29.5 / 30.5 /
  32.3 / 33 / 34.2 / 34.6 / 35 deg  [r12: 3/10 swing, 7 glide]
- T1 (+5s): crowd churned (new ids in range); position deltas of tracked peds:
  Ped_41 (55.0,97.5)->(31.5,73.0) = 33.2 studs; Ped_46 (73.0,122.3)->(73.0,74.9) = 47.4 studs;
  movers carry swing 0.9..34.9 deg (the 0.9 entry is a stander at a crossing, not a mover)
- shots 15-npc-kerb1.jpg / 16-npc-kerb2-5s.jpg: different crowd, foreground walkers visibly
  mid-stride in both
LifeView.ANIMATION.maxNpcs = 48 (src/client/life/LifeView.luau:195), recruitment by
  coverageScore (apparent size x bearing-to-camera-ray), radiusStuds = 80  [claim 3 ✓]

## Night sky (claim 4 — the de-band half)
Boot claims Atmosphere 0.22 + stars 2400 "gradient de-banded". Pixels: 08-night-street.jpg
  upper third = brown-amber dome with 8-9 stepped CONCENTRIC POLYGON contour rings (crop
  crop-night-sky.png). Same wart shape as r12 (navy rings), now warm-tinted. FALSIFIED 3rd
  round running. Night floors hold ✓ (48,60,82 / 54,68,92).

## Tints (claim 5 — numeric, server-side instance read)
OwnerCarpet_* parts are 56 x 0 x 2 stud KERB STRIPS (thin edges — the r12 full-sidewalk
  planes are structurally gone):
- player-owned strip B11_S/N/W/E: rgb(0.80,0.55,0.68) sat=0.32  [r12: sat 0.50 planes]
- NPC owner strips B12/B13: rgb(0.51,0.47,0.39) sat=0.24; B14/B15/B16: rgb(0.32,0.40,0.31) sat=0.22
- all world tints sat <= 0.32 (bar <=0.35) ✓; map panel cell stays raw saturated magenta ✓
- street frames: no magenta band flanking the bakery corner (04) or business row (03); small
  pastel patches only  [claim 5 ✓]

## Plaza walls (claim 6)
- Boot: "row canvas x1.5 base -> x3 within 30 studs"; live resize lines
  "wall canvas LeaderboardWall1 -> x2.75 4752x1683 px (nearest player 38 studs)" / "Wall2 ->
  x3.00 5184x1836 px (36 studs)" — the proximity scaling WORKS.
- Wall CFrames: LeaderboardWall1@(255,7,183) look (0.71,0,0.71); Wall2@(305,7,183) look
  (-0.71,0,0.71).
- Fair read test from 25 studs (inside the x3 ring), shot 17-wall-read-25st.jpg + 2x crop:
  the board shows row divider lines ONLY — no text.
- Server-side SurfaceGui inspection: LeaderboardWall1 BoardSurface canvas=4752x1683
  labels=15 ('1' 'MARISOL' '9' '2' ...) TextSize=8 scaled=false; Wall2 canvas=5184x1836
  labels=15 ('1' 'MARISOL' '$315' ...) TextSize=8 scaled=false.
  => the rows carry real data but render at 8 px on a ~198 px/stud canvas = ~0.04 studs tall.
  The r13 fix scaled the CANVAS, not the TEXT. Rows went from r12 "illegible" to INVISIBLE.
  The boot line "rows legible" is false in pixels.  [claim 6 FALSIFIED — exact mechanism]

## Panels (claim 8)
Map.open {} -> {reset:true}; console: "view=grid boardsClosed=false selection=nil open=true
  stack=[map] depth=1 top=map"
Cosmetics.open {} -> stack=[map > cosmetics] depth=2 top=cosmetics (12/12 touch targets >=56px)
Input.fire back -> closed "cosmetics" stack=[map] depth=1 top=map (map still open — shot 13)
Input.fire back -> closed "map" stack=[empty] depth=0 top=nil
Leaderboards.open {} -> {selection:false}; console: "reset creatuluw77's map to the grid (no
  selection)" — the r12 B22 force-select wart is FIXED. Boards panel: BUSINESS COUNT +
  PORTFOLIO AVG (7d), STUDIO PREVIEW banner + SAMPLE ROWS footers + read-only settlement line.
  [claim 8 ✓ live, matching the boot self-tests]

## Drives (regressions, claim 9)
Slab.grant x2 -> B11:S11, B11:S12 (slabs:3); Business.place Bakery -> REFUSED "placement
  refused: chain" (ADR-006 gate LIVE at permits=1)
Permits.set {value=3} -> 3; place Bakery x2 -> B11:S11 ($800), B11:S12 ($800) -> 3 bakeries
Permits.set {value=5}; Slab.grant -> B11:S13; Business.place Grocer -> B11:S13 ($1000)
BusinessConfigRequest:FireServer(slab, "priceMult", 1.5) x4 (REAL remote, all accepted);
  Offline.simulate {hours=24} -> seed 21637675; Grocer B11:S13 net -38, streak 0 (RESET);
  bakeries still profitable at x1.5 (elasticity absorbs)
priceMult 0.5 x4; simulate 24h -> day 6: B23:S77 -41 st=0, B11:S13 -38 st=0, profitable=2;
  simulate 24h again -> B11:S13 dec=TRUE (declining engaged after repeated losses)  [ADR-007
  loss-day chain: loss -> hard streak reset -> declining ✓]
Offline.simulate {hours=3} (first drive of the session, 3 bakeries) -> seed 21637581,
  totalNet 937.53, days identical lines net 312.51 x3 (deterministic); charms from the digest:
  B11:S11 charm 1.028 (+2.8%), B11:S12 1.049 (+4.9%), B23:S77 0.958 (-4.2%) — 3 DISTINCT ✓
  (B23:S77's 0.958 equals r12's deterministic value)
Campaign.drive -> {cost:200, multiplier:1.25, remainingSeconds:86400} ✓
Upgrade.drive {tier=3} after Cash.grant 60000 -> tier2 ($5000, x0.80) + tier3 ($20000, x0.70)
  bought; tier4 REFUSED capRefused=true capReason=cap  [TRUE CAP, no cash-wall ambiguity]
Auction.start {blockId="B12"} -> A1 force list 3000 minBid 3000
Auction.bid {auctionId=7} -> refused: 'args.auctionId is not an auction id like "A1"'
  [hostile refused; r12's empty-example message wart FIXED — the example prints]
Auction.bid {A1, 3100} -> {held:3100, cashBefore:35000, cashAfter:31900}  [escrow]
Auction.settle {A1} -> {highBid:3100, resolved:1, landlord:12098332566, leasePrice:3100} ✓
QA.hardening {} -> validators {checked:11, refused:11}; burst {calls:60, allowed:6,
  budgetPerMinute:6, windowSeconds:60}; guards 6x {failures:0, suppressed:0}; limiter 6/120 ✓
Perf.bound -> serverParts=24063 (session total incl. my 4 placed businesses) bound=105000
  boot baseline 20542 (r12 round-end: 24134 — the world is leaner than r12's end state)

## 3-bakeries distinct (server model probe)
Biz_B23:S77: charm=0.958 floors=2 height=17.5 yaw=0 doorOffset=0.75 bladeSign=true
Biz_B11:S11: floors=1 height=12 yaw=270 bladeSign=true
Biz_B11:S12: floors=1 height=12 yaw=270 bladeSign=false
HUD chips updated live: Bakery X streak 0 last -$40.84 / Bakery OK streak 6 +$7.86 /
  Bakery OK streak 6 +$132.42 / Grocer X streak 0 last -$37.60 (matches the digest nets)

## Rail consist (motion)
RailTrain_Car1_Body Z 18.38 -> 19.95 (+1.57 studs / ~6s); Car2 Z 38.38 -> 39.95 (rigid
  consist, same delta). Boot: cycle=34s dwell=5s leg=12s travel +-8.8 bounded=true. MOVING ✓
  (note: at world X=616 — outside the aerial frame; consist NOT readable in the aerial shot)

## Perf / hygiene
- Perf.trim RAN at boot: pass 1 -666 instances, pass 2 -40 (r12: never run) ✓
- streaming verdict: pending attempt=1/2 retry=5s -> "on (declared) verdict=ok (declared)"
  [claim 7 ✓ — no third "unknown"]
- fps 46..57 level=0 across the session (target >=55 desktop; borderline-satisfies at idle)
- boot mem 2688 MB "over" the 600 MB target (Studio-inflated; persistent, documented)
- 60s OnClientEvent watch: 0 hits for OnClientEvent|FireClient|script error|Failed|exception
  (excluding the environmental CityStore 403 flush lines, Studio has no API access) ✓

## Environmental noise (not game errors)
CityStore 403/flush (Studio API access off, by design), Assistant plugin version-changed
warning + ContentId rbxassetid://203785492 x3 (engine/plugin consumer, closed environmental).
