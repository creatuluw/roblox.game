# ROUND 15 — QA LOG EVIDENCE (assembled from live console pulls, 2026-12-04)

## Boot (fresh playtest, studio c863953b, placeId 130801253090344)

```
[QA] handler coverage 39/39 commands (0 missing, 0 orphaned)
[WorldGen] street lamps: 44 brass posts / 88 parts (tag StreetLamp), 16 inside the canonical street pose; night pass = Neon globe + PointLight(range 20, brightness 1.5)
[WorldGen] night glow: 2 plates / 10 Neon sheets (tag CityGlow, y 72..92, night transparency 0.9791 x 5 = 0.9)
[LightingSystem] rig instances: CityHaze (Atmosphere), CityBloom (BloomEffect), CitySky (Sky)
[LightingSystem] sky grade (day): Atmosphere.Density 0.35 (day 0.35), Glare 0.25, Haze 2.20, stars 3000 (dither x1.00 vs day), sky 214,204,190 (graded), faces day (stock) - gradient de-banded
[plaza] wall rows VERIFIED (label 100px / row 159px measured, 12 labels, 4 rows, canvas 2592x918, 0.67 studs)   x2 walls
[plaza] wall canvas LeaderboardWall1 -> x2.75 4752x1683 px (nearest player 39 studs)
[plaza] wall canvas LeaderboardWall2 -> x3.00 5184x1836 px (nearest player 37 studs)
[plaza] wall rows FAIL (label 100px / row 293px measured, needs > 146px, 4 rows, canvas 4752x1683)
[plaza] wall rows FAIL (label 100px / row 319px measured, needs > 160px, 4 rows, canvas 5184x1836)
[sync] code state round-14-2026-12-04
[perf] world instances=82257 serverParts=23961 bound=105000 surplus=-22743 parts=ok instances=ok derivation=ceil5000(23961x4.24=101594) clientParts=17084
[perf] streaming=on (declared) radius=1000 min=64 target=1000 verdict=ok (declared)
[cosmetics] self-test open=true stack="cosmetics" back=true closed=true single=true -> PASS
[panels] LIFO self-test open stack=[map > cosmetics] depth=2 top=cosmetics -> back1 top="cosmetics" handled=true closed=true mapStillOpen=true nextTop="map" -> back2 handled=true mapClosed=true empty=true -> PASS
[boot] auction wiring ok after 0.00s (AuctionStartRequest / AuctionBidRequest / AuctionReply / AuctionSync; ORDER puts AuctionSystem before QACommands; remotes before the CityStore load)
[boot] LeonTycoon boot complete
```

**CAPTURE-CONTRACT LINE: ABSENT.** Zero `[capture-contract]` / `viewport` / `1690` / `1080` lines in a
fully-retained boot console (other client boot prints — `[hud] layout`, `[map] cell taps`,
`[settings] mix`, `[client] ready` — all present). PerfGuardBoot.client is the ONLY caller of
`PerfGuard.start` and the `[perf] fps=` heartbeat prints exist, so the script demonstrably ran past
`PerfGuard.start(...)`; its source (read from the live client clone: 4827 B, hasCall=true, hasLate=true)
ends with the unconditional `reportCaptureContract()` call. No error line for the script exists in the
console. The tail print did not execute this boot; cause unidentified from the console alone.

## Live viewport / window state (keeper loop)

- Session viewport at boot: **1007x664** (canonical per first `Camera.spec` line); captures came back
  **1259x830** — r14's captures were **1729x1031**. The Studio window sat at 1314x919.
- Critic resized the window to 1806x1152 mid-session (keeper loop); captures then **1805x1080**
  (contract 1690x1080, r14 1729x1031 — parity restored). `Camera.session` re-anchored canonical;
  subsequent `Camera.spec` printed `DRIFT dx=492 dy=233` once against the stale pre-resize canonical.
- fps followed the window: 50-54 level=0 at 1314x919 → **60 level=0 steady at 1806x1152**.

## Plaza A7 live probes (server datamodel reads)

```
LeaderboardWall1 scale=2.75 BoardSurface canvas=4752x1683 rows=4
  Rank label: TextSize=100 TextScaled=false TextBounds.Y=100 textPx=278   <- refit computed 278, live value 100
LeaderboardWall2 scale=3.00 BoardSurface canvas=5184x1836 rows=4
  Rank label: TextSize=100 TextScaled=false TextBounds.Y=100 textPx=303
Manual write experiment (same instance, no constraints on label or band):
  target.TextSize = 278 -> read back after 0.5s: 100 ; after 2.5s: 100  (write does not stick)
Instance identity: same instance after 6s (criticMark attribute survived) — labels are NOT recreated.
UITextSizeConstraint near label: none (kids=[], parentKids=[]). Only TextSize writer in src: PlazaSystem L1314.
```

## Night dome A3 live probe (22:00)

```
Lighting children: Atmosphere:CityHaze, BloomEffect:CityBloom, Sky:CitySky
ColorCorrectionEffect present: FALSE (day AND night probes)
Sky faces at night: rbxasset://textures/sky/indoor512_* (beige-amber cube by nature)
Dome pixels (night avenue frame, upper third): (93,53,4) (83,46,2) (84,47,5) (48,23,1) (47,22,0)
  -> amber-brown, blue ≈ 0-5; navy target (12,18,34) missed by +71..81 on red alone
Street-direction sky: (0,1,3) (1,2,4) — near-black
```

## A4 owned-plate live probe

```
BlockOutline_B23 (player's free block): Material=Neon Transparency=0.72 Color=0.62,0.36,0.50
Plate transparency spread: 43 @ 0.879, 4 @ 0.899, 1 @ 0.72 (the owned plate is the ONLY 0.72)
Slab tint: owned blocks (B21/B22/B23/B24) read pastel magenta-pink (owner hue kept, sat 0.42 wash);
  un-owned blocks read district body (tan OldTown etc.). No muted-gray inversion anywhere.
```

## Drives (all via the real client remote `Remotes.QACommand:InvokeServer`)

```
Ftue.complete {starter=Bakery}        -> dispatched, tutorialDoneBefore=false; 1 Bakery B23:S77
Permits.set {value=4}                 -> ok 4
Cash.grant {amount=30000}             -> ok; then +50000 later
Slab.grant B22:S31 / B24:S55 / B21:S14 -> ok (slabs 2/3/4)
Business.place Bakery B22:S31         -> ok cost 800
Business.place Bakery B24:S55         -> ok cost 800
Business.place Grocer  B21:S14        -> ok cost 1000
Auction.start {B31, floor=1000}       -> refused "bid 1000 is below the minimum next bid 3000" (example included)
Auction.bid {A1, 3500}                -> escrow exact: cashBefore 27400 -> cashAfter 23900, held 3500
Auction.settle {A1}                   -> resolved, highBidder==landlord, leasePrice 3500, "R8 rent now flows"
Campaign.drive {B23:S77}              -> multiplier 1.25, cost 200, 86400 s
Upgrade.drive {tier=3} (cash 17.7k)   -> refused capReason="cash" (not the cap)
Upgrade.drive {tier=3} (cash 50k)     -> tier 3 bought (x0.70) then "tier 3 refused (cap)" capRefused=true capReason=cap
Offline.rejoin {hours=14}             -> 0 days (00:01 -> 14:01 crosses no midnight — correct deterministic behavior)
Offline.rejoin {hours=40}             -> 2 days: "day 3: 4 settlement lines, net 409, 4 profitable businesses",
                                         "day 4: ... net 409 ..."; seed 21637612; catch-up "2/2 day(s) replayed (ADR-002)"
BusinessConfigRequest FireServer(B21:S14,"priceMult",1.5)  -> applied (manage card: "Price $9 +50% vs suggested")
Settlement.run xN (clock-advanced across boundaries)       -> day 5 net +289.61, day 6 +289.61, day 7 declining=1
HUD chips after chain  -> "Bakery streak 5, last +$124.53 OK" / "+$94.52 OK" / "+$109.30 OK"
                          "X Grocer streak 0, last -$38.73"  (red X, hard reset)
Advisor line           -> "Accept the suggested price at your Grocer (now 150%)"
QA.hardening           -> validators checked=11 refused=11; burst 60->6; guards 6 remotes; limiter 9/120 honest
Asset.scan             -> dispatched (roots 12, properties 20, id 203785492 environmental)
Map.counts             -> drift={}; registry==synced; header "48 blocks · 40 for sale · 4 yours · 4 businesses"; match=true
Data.reset             -> clearedBusinesses=4 releasedSlabs=4 cash 500 permits 1
FTUE latch             -> "[FTUE] flags.tutorialDone dropped mid-session (Data.reset) - §9 stays completed for
                          THIS SESSION (completed-skipped, no re-arm); the next join replays it"
```

## Motion sampling (server positions, 6 s apart)

```
Car_39 (268,2,277)->(211,2,273)  = 57.2 studs/6s   Car_40 z150->z211 = 61   Car_41 x198->x137 = 61
RailTrain_Car1_Body z68.1->z70.8 = +2.7 studs/6s (0.45 studs/s — station dwell creep)
RailTrain_Car2_Body z88.1->z90.8 = +2.7  | rigid gap EXACTLY 20.0 at both samples
```

## Pose beats (boot + live, day AND night phases)

```
avenue-a 8/5 PASS, business-row 8/5 PASS, bakery-corner 7/4 PASS, old-town 6/3 PASS, night-street 6/2 PASS
plaza wall crowd 8 (day) / 6 (night)
```

## OnClientEvent audit

`script_grep "OnClientEvent"` over the live place: the ONLY hits are Roblox's own engine Chat scripts
(Chat.BubbleChat / Chat.ChatScript.ChatMain). Zero OnClientEvent connections in game code.
