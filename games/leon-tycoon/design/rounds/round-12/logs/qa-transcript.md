# round-12 QA transcript (raw replies/console, key lines verbatim)

All QA commands driven from the CLIENT datamodel via
`game:GetService("ReplicatedStorage").Remotes.QACommand:InvokeServer(name, args)`
(server-side execute_luau require = sandbox COPY trap, never used).
Playtest: fresh boot this session on studio c863953b (placeId 130801253090344), verified by THIS
session through get_console_output before any judging.

## Boot key lines
[QA] handler coverage 39/39 commands (0 missing, 0 orphaned)
[sync] code state round-12-2026-12-04
[sync] round-12 #5: LIFO panel stack (back closes the top-most panel) + Map.open resets to the grid + Manage.open refuses instead of falling through + Ftue.complete QA command (five-remote dance, any starter casing) + map open closes the boards view; round-11 code state was round-10-2026-12-03
[WorldGen] street lamps: 44 brass posts / 88 parts (tag StreetLamp), 16 inside the canonical street pose; night pass = Neon globe + PointLight(range 20, brightness 1.5)
[WorldGen] aerial pose (573, 190, 393) -> (420, 0, 208): plate 69.6% / city 44.8% / bay 77.6% of the 1690x1080 capture (round-10 pose: 54.4% plate), no sky in frame; 5 coast landmarks 120..150 studs, bay ring 160 studs (field luma 91 / plate 233)   <- WorldGen's own measuring rig, NOT the capture pose
[CityLife] citizen parts 226/2800 (R6 rigs, <= 7 each; sidewalks 32, citizens 226, cars 1067, buses 27)
[CityLife] car parts 1067/3120 (7 silhouettes, 7 recipes, <= 26 each; 54 cars, hubcaps + bumpers on every type)
[LightingSystem] night floor re-affirmed: ambient 48,60,82, outdoor 54,68,92 (round-10 values, unchanged)
[LightingSystem] sky grade (night): Atmosphere.Density 0.30 (day 0.35), Glare 0.12, Haze 1.70, stars 5400 (dither x1.80 vs day) - gradient de-banded   <- claim; pixels show contour-ring banding
[LightingSystem] street lamps ON (44) / city glow ON (10 plates)
[plaza] plaza wall text: 24x8.5 studs, 4 rows of 1.487 studs = band 1.07 / rank 1.28 / name 1.05 / value 1.03 -> 1.03 stud cap (floor 1.0, x0.72 em box; the map panel carries the full top 25) - rows legible; base plaque "BOARDS ON THE MAP" 1.13 stud cap - plaque legible
[panels] LIFO self-test open stack=[map > cosmetics] depth=2 top=cosmetics -> back1 top="cosmetics" handled=true closed=true mapStillOpen=true nextTop="map" -> back2 handled=true mapClosed=true empty=true -> PASS
[cosmetics] self-test open=true stack="cosmetics" back=true closed=true single=true -> PASS
[perf] world instances=84318 serverParts=20542 bound=90000 surplus=-5682 parts=ok instances=ok derivation=ceil5000(20542x4.24=87098) clientParts=18894
[perf] streaming=unknown (property read failed: StreamingTargetRadius, StreamingMinRadius)
[perf] targets desktop>=55 fps phone>=30 fps mem<=600 MB (boot mem=2669 MB over)
[perf] reduce: NameTag duplicates 222 (-444), buried sign faces 97 (-194) -> saved 638 instances (re-runnable: Perf.trim)   <- trim NOT run
[asset-scan] id 203785492 absent from place + build (4 build hit(s), 0 outside this module; 0 content-property reference(s)) - error originates outside the game (engine/plugin); closing as environmental

## Manage.open refusal (pre-FTUE)
[QA] Manage.open REFUSED - you have no business yet - run Slab.grant + Business.place first. Nothing was opened by this command (no map, no panel); run Business.place with archetypeId "Bakery" first (or Slab.grant then Business.place)
[QA] Panel.state stack=[empty] depth=0 top=nil map=false manage=false settings=false cosmetics=false

## FTUE one-command dance (lowercase accepted)
[QA] Ftue.complete Bakery - dispatched ... It fires the five real remotes in §9 order (place -> hire 2 -> price 1.0 -> auto stock -> ledger ack), waiting out the pacing floors; flags.tutorialDone is false before it runs. Accepted starter ids (any casing): Bakery, Grocer
[QA] Ftue.complete starter=Bakery step=place slab=B23:S77 (accepted starter ids, any casing: Bakery, Grocer)
[FTUE] creatuluw77: starter Bakery placed FREE on B23:S77, cash 700 (+200 bonus) (step=levers ...)
[FTUE] creatuluw77: ledger acknowledged - flags.tutorialDone persisted (step=done ...)
[QA] Ftue.complete DONE step=done tutorialDone=true slab=B23:S77 cash=700 - levers=price,staff,stock
(r11 had REFUSED lowercase 'bakery'; round-12 accepts any casing)

## Drives (InvokeServer replies, JSON-abbreviated)
Map.counts      -> match=true; registry {forSale:43,total:48,yours:1,businessRecords:1}; header "48 blocks · 43 for sale · 1 yours · 1 business"; later "41 for sale · 3 yours · 3 businesses" (CitySync v16)
Offline.simulate 3h -> seed 21637579, totalNet 88.49  [byte-identical to round-11]
Offline.simulate 48h -> seed 21637612, replayed 2/2 days, digest days[{day:3},{day:4}] IDENTICAL lines (net 307.006 each; same inputs -> same outputs; no daily demand variance observed)
Offline.simulate 24h @price0.5 -> day 6: profitable:0, streakOk:false, e.g. B24:S11 {net:-42.915, revenue:143.85, costs:186.765}  [LOSS DAY]
Offline.simulate 24h @price1.0 -> day 7: streak RESET TO 1 on ALL three (B22:B23:B24)  [ADR-007 hard reset]
Campaign.drive  -> {stars:2, cost:200, multiplier:1.25, remainingSeconds:86400, cash:14888.49}
Upgrade.drive 1st (cash 15k) -> tier1 (x0.90) + tier2 (x0.80) bought, tier3 refused CASH (capRefused=false)  <- not the cap
Upgrade.drive 2nd (cash 60k) -> tier3 bought (x0.70), next refused: capRefused=true capReason=cap  [REAL CAP]
Permits.set {3} -> 3; ADR-006 fired by real settlements: "[SettlementSystem] creatuluw77 unlocked permit slot 4 (business B24:S11 streak 3/3, ADR-006)"
Slab.grant x2 -> B22:S11, B24:S11; Business.place Bakery x2 -> 800 each; 3 bakeries live
Auction.start {B12} -> A1 force list 3000 ends 120s
Auction.bid {auctionId=7} -> ok=false "args.auctionId is not an auction id like """  [hostile refused; message wart: example prints empty]
Auction.bid {A1, 3100} -> {held:3100, amount:3100, cashBefore:8888.49, cashAfter:5788.49}  [escrow]
Auction.settle {A1} -> highBid 3100 resolved 1 lease 3100 landlord 12098332566; "R8 rent now flows to the landlord"
QA.hardening {} -> validators {checked:11, refused:11}; burst {calls:60, allowed:6, budgetPerMinute:6, windowSeconds:60}; guards 6x {failures:0, suppressed:0}; limiter 20/120
Perf.bound -> serverParts=24134 x4.24 = 102328 -> bound=105000 (ceil 5000) parts=ok budget=61152  [serverParts grew 20177 -> 24134 since r11]

## Motion (position sampling, 4.5s)
ped Ped_1..Ped_8 moved 9.2/8.8/7.7/7.9/7.5/7.9/8.5/9.8 studs (WALKING x8)
car Car_342 unionjack 45.0 / Car_343 sports 45.0 / Car_344 wagon 43.8 / Car_345 sedan 24.3 / Car_346 pickup 45.0 / Car_347 compact 45.0 studs

## Gait (limb swing)
LifeView cap: ANIMATION.radiusStuds=80, maxNpcs=24 (src/client/life/LifeView.luau:22,186)
camera FAR (~185 studs): 14 movers, 0 with swing (>5 deg)
camera NEAR (<80 studs, 71 peds in radius): 10 movers sampled -> 3 with swing (maxArmDeg 34.0 / 34.5 / 35.0), 7 glide
rig structure: bare R6 parts (Torso/Head/Hair/2 arms/2 legs + Face decal), no Animator/Motor6D; swing is client-side CFrame.Angles applied by LifeView to the nearest <=24

## Cars
census (day phase, 120 cars): compact:15 pickup:16 sedan:17 sports:19 unionjack:18 van:17 wagon:18
part proof (live models): every type carries BumperF/BumperR + HubcapFL/FR/RL/RR; wagon/sedan/pickup/compact have HeadlightL/R + TaillightL/R; sports/van/unionjack have LightStripF/R; unionjack = Body/Nose/Cockpit + FlagField + FlagDiagAW1/AW2/BW1/BW2/AR/BR + FlagCrossWV/WH/RV/RH (4 diagonal stripes split)
adjacency: same-route near pairs (<14 studs, collinear) = 21; SAME-TYPE = 0 (r11: two sports 3 studs apart, two unionjacks nose-to-tail)
lane queues (types in z-order): OldTownLane 22 "sports,sedan,wagon,pickup,van,compact,unionjack,...", MarketSt 20, ParkRing 18 — mixed

## Tints (numeric)
OwnerCarpet_B22_S/E, B23_E/W, B24_W/S/E + BlockOutline_B22/B23 (owned): rgb(0.67,0.33,0.51) sat=0.50  [claim bar <=0.5 met exactly; r11 outline was sat 0.76 RAW]
BlockOutline_B56/B36/B55/B46/B67 (other owners): rgb(0.55,0.29,0.55) sat=0.46
map panel cells: raw saturated magenta (owner colour #7) — map stays saturated

## 60s OnClientEvent watch
Window START 1796356609, elapsed 60s: 0 hits for OnClientEvent|FireClient|script error|Failed|exception (excluding environmental DataStore 403/flush lines). Only my own watch-start line matched.

## Capture contract
Camera.session re-baselined: canonical=1383x825 (live window after MoveWindow to 1690x1080 outer; docked panels)
Camera.spec aerial -> viewport=1383x825 canonical=1383x825 match stamp=ac1e22d8 cframe=636, 420, 508  [round-11 pose — claim FALSIFIED]
Camera.spec plaza  -> stamp same scheme, cframe 280,10,246 zone
Camera.spec golden -> cframe=36, 13, 36  [== the street pose]
Clock probes: 16:45 -> darkness=0.32; 17:40 -> darkness=0.93 + CityLife phase day->closed  [day reads as night before the 18:00 sunset]

## Environmental noise (not game errors)
DataStoreService StudioAccessToApisNotAllowed 403s (Studio has no API access; CityStore keeps the city dirty — by design)
Assistant plugin version-changed warning + ContentId rbxassetid://203785492 x3 (asset-scan: consumer outside the game — engine/plugin, closed environmental)
