# round-14 QA transcript (raw replies, key lines verbatim)

All QA driven from the CLIENT datamodel via
`game:GetService("ReplicatedStorage").Remotes.QACommand:InvokeServer(name, args)`
(server-side execute_luau require = sandbox COPY trap, never used). Real remotes driven
directly where the claim names them (`BusinessConfigRequest:FireServer` for priceMult).
Custom poses (avenue-a, business-row, bakery-corner, old-town, kerb close, wall read) shot via
screen_capture's camera_position/look_at_position (the game CameraRig re-takes the camera
after each capture — verified the frame geometry matched the requested eye/look).

Playtest: fresh boot THIS session on studio c863953b (placeId 130801253090344), verified by
THIS session through get_console_output before any judging. Coverage 39/39.

## State baseline
State.dump -> {permits=1, cash=500, businesses=0, day=2, timeOffset=0}  [fresh profile]

## FTUE + fixtures
Ftue.complete {starter="Bakery"} -> dispatched=true, tutorialDoneBefore=false;
  console: "starter Bakery placed FREE on B23:S77, cash 700 (+200 bonus)"; levers fired as
  StaffRequest(hire 2) + BusinessConfigRequest(priceMult 1) + BusinessConfigRequest(stockAuto true);
  "ledger acknowledged - flags.tutorialDone persisted"; DONE step=done tutorialDone=true
Permits.set {value=3} -> 3; Cash.grant 60000; Slab.grant B11 -> B11:S11; Business.place Bakery -> B11:S11 ($800)
Slab.grant B11 -> B11:S12; Business.place Grocer -> B11:S12 ($1000)
Permits.set {value=5}; Slab.grant -> B11:S13; Bakery -> B11:S13 ($800); Slab.grant -> B11:S14; Grocer -> B11:S14 ($1000)

Settlement.run -> {declining=0, totalNet=443.5, insolvent=0, day=2, owners=1, warnings=0, businesses=5, alreadySettled=false}
Manage.open -> B11:S11 Bakery; the manage card reads VERBATIM:
  "est. day +$100 at full stock (60 units) / revenue $300 - stock $120 - wages $40 - rent $30 - utilities $10
   (ceiling: assumes everything sells)"  [E1 fixture ✓]  + "Auto-stock: ON" + "Staff 2 / 2 / wages $40/day"

Campaign.drive -> {cost=200, multiplier=1.25, remainingSeconds=86400} ✓ (console: "campaign on B11:S11 (2★)")
Upgrade.drive {tier=3} -> supplier tiers 1-3 bought (x0.90/x0.80/x0.70); next refused capRefused=true capReason=cap ✓

## 3 bakeries distinct (live Biz_ model attributes)
Biz_B23:S77 Bakery floors=2 bladeSign=true windowPattern=band doorOffset=0.75 yaw=0 height=17.5 charm=0.958
Biz_B11:S11 Bakery floors=1 bladeSign=true windowPattern=band doorOffset=0   yaw=270 height=12
Biz_B11:S13 Bakery floors=2 bladeSign=false windowPattern=pair doorOffset=0.75 yaw=270 height=17.5
  -> 3 DISTINCT (floors 2/1/2, bladeSign t/t/f, band/band/pair) ✓

## Loss-day chain (ADR-007) — REAL BusinessConfigRequest
BusinessConfigRequest:FireServer("B11:S14", "priceMult", 1.5) x4 (all accepted)
Offline.simulate {hours=24} -> day 3: B11:S14 Grocer net=-45.396 rev=130.005 costs=175.401
  streak=0 stOk=false dec=false; profitable=4 (was 5); the 3 bakeries still profitable at x1.5
  (elasticity absorbs: B11:S11 +146.64, B23:S77 +88.49, B11:S13 +96.73)
Offline.simulate {hours=24} again -> B11:S14 dec=TRUE with streak=0 stOk=false on every later day;
  the other 4 businesses stay profitable streak=4  [loss -> hard streak reset -> declining ✓]
HUD chips at the same moment (pixels): "Grocer streak 0, last -$45.40" with red X;
  the four profitable chips match the digest to the cent (+88.49 / +146.64 / +91.12 / +96.73) ✓

## Offline digest / charms
Offline.rejoin {hours=3} -> digestDays: day 2: 5 lines net 443 / day 3: 5 lines net 377 /
  day 4: 5 lines net 377 / day 5: 5 lines net 377 (identical per-day replay = deterministic);
  charms B11:S11 1.028 / B11:S12 1.022 / B11:S13 0.969 / B11:S14 0.963 / B23:S77 0.958 — 5 DISTINCT ✓

## Auctions (escrow)
Auction.start {blockId="B12"} -> {kind=force, auctionId=A1, listPrice=3000, minBid=3000}
Auction.bid {auctionId="not-an-id"} -> refused: 'args.auctionId is not an auction id like "A1"' (example prints ✓)
Auction.bid {A1, 3100} -> {held=3100, cashBefore=31776.255, cashAfter=28676.255} [escrow exact ✓]
Auction.settle {A1} -> {highBid=3100, resolved=1, landlord=12098332566, leasePrice=3100} ✓

## Map truth
Map.counts -> {drift={}, match=true, header="48 blocks · 42 for sale · 2 yours · 5 businesses",
  registry forSale=42 total=48 yours=2 parks=4 businessRecords=5} — the OPEN map panel header shows the same line ✓

## Hardening
QA.hardening -> validators {checked=11, refused=11}; burst {calls=60, allowed=6, budgetPerMinute=6, windowSeconds=60};
  guards 6x {failures=0, suppressed=0}; window {used=3, "limiter 3/120 in a sliding 60s window - 117 slots free"} ✓

## FTUE Data.reset latch (destructive, last)
Data.reset -> {clearedBusinesses=5, releasedSlabs=5, cash=500}
State.dump -> {permits=1, cash=500, businesses=0}
Ftue.complete {starter="Bakery"} -> dispatched=true, tutorialDoneBefore=false  [latch cleared, tutorial re-arms ✓]

## Rail consist (position sampling)
T0: RailTrain_Car1_Body (616, 3.0, -15.5), Car2_Body (616, 3.0, 4.5)  [dwell, parked at track end]
T1 (+13s): Car1_Body (616, 3.0, 69.7), Car2_Body (616, 3.0, 89.7)  -> +85.2 studs both cars (rigid ✓)
Track1: pos (614, 0.7, 28), size 0.6 x 0.2 x 132 (z -38..+94)
Frustum projection from the live aerial pose (568,180,380 -> 420,0,208, fov 70, 1383x825):
  consistCar1 screen=(+0.78, +0.12) in-frame; consistCar2 (+0.77, +0.04) in-frame  -> geometrically IN the frame;
  visually it lands in the right-edge band where the map chip + Settings button sit — a few-pixel sliver
  under the HUD, not a legible subject (documented; the builder chose the pose).
Plate corners: NW(-0.25,0.61) NE(+0.82,0.07) SW(-0.72,0.41) all in-frame, SE(+0.67,-1.43) OUT (bottom) -> overflow ✓

## NPC motion (kerb camera 58,7,86 -> 76,4.5,82)
T0 sample: 12 peds within 40 studs (Ped_9, Ped_13, Ped_20, Ped_21, Ped_24, Ped_27, Ped_28, Ped_65, Ped_71, Ped_76, Ped_77, Ped_82)
T1 (+~6s) deltas of tracked ids: Ped_9 54.0 / Ped_13 54.5 / Ped_20 49.0 / Ped_65 39.6 / Ped_71 51.8 / Ped_76 51.7 / Ped_82 54.0 studs;
  crowd fully churned; both frames show foreground walkers mid-stride ✓

## Panel LIFO (live)
Input.fire back x3 all dispatched=true; boot self-tests PASS (LIFO + cosmetics, x2 windows);
scrim probe after close: ManageScrim=false MapScrim=false CosmeticsScrim=false SettingsScrim=false

## Night floors
Boot re-affirmed ambient 48,60,82 / outdoor 54,68,92; 18-night-aerial + 19-night-street pixels:
road paint, brick bands, canopies and signage all readable at 22:00 ✓

## Console hygiene (end of session)
"OnClientEvent" lines: 0. Non-environmental errors/warnings: 0
(the only failures in the whole log are StudioAccessToApisNotAllowed DataStore notices, the
 CityStore flush 403s, and the engine/plugin asset-id noise — all environmental, boot-closed)

## A4 DEFECT — the owned block (found while re-affirming tints)
OwnerCarpet_* strips all 56x0x2 kerb strips, NPC sat 0.20-0.27, player strips B11/B23 (0.80,0.55,0.68) sat=0.32 ✓
BUT: BlockOutline_B11 / BlockOutline_B23 (owned) = 56x0.2x56 FULL-BLOCK PLATES, Material=Neon,
  col (0.67,0.33,0.51) [sat 0.51], Transparency=0.55 — every un-owned block sits at 0.88-0.90.
  Pixel samples of the rendered field: (234,111,176) / (226,106,170) / (234,129,160).
  The player's own block — the most-viewed ground in the game (street pose, manage view, 3-bakeries view) —
  renders as a hot magenta field, worst at night (Neon stays bright; pink reflects up the brick walls).
  Round-01 rejected exactly this ("a glowing pink plate") and r12/r13 pulled the carpets to sat<=0.32;
  the outline plate transparency 0.55 escaped both passes because no canonical pose looks at the owned block.
  Also inverted on the owned block: MY slabs render muted Concrete (0.41,0.29,0.27) while the 32 UN-OWNED
  slabs of B11 stay vivid Brick (0.71,0.28,0.18) — "un-owned surfaces are muted" reads backwards there.
  Server == client on every read (not a client-only paint).

## A7 mechanism read (plaza wall rows, live SurfaceGui)
Wall1 BoardSurface canvas 4752x1683 (x2.75, 198 px/stud): row frame 292.5px; labels TextScaled=FALSE,
  TextSize=100 fixed (Rank '1' 46x100, Name 'CREATULUW77' 540x100, Value '5' 46x100)
Wall2 canvas 5184x1836 (x3.00, 216 px/stud): row frame 319.3px; Value '$88.70' 276x100
  -> text is computed from the BASE canvas (2592: 100/108 = 0.93 studs, the boot VERIFIED print) but the
  proximity rescale never re-derives TextSize, so world-space text height HALVES to 0.46-0.50 studs
  exactly when a viewer is closest. The game's own per-step assert prints FAIL (needs >146/160, measures 100).
  Pixels at 25 studs: title + footer legible, the single rank-1 gold band marginally legible ("1 …W77 5", "$88.79-ish"),
  rows not transcribable. (Boards carry 1 player this session, so only 1 data row exists — the ">=3 rows" bar
  is untestable here, but the assert FAIL + fixed TextSize prove the rescale bug at any row count.)
