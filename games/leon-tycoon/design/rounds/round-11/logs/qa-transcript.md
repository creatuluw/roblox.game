# round-11 QA transcript (raw replies, abbreviated where the payload is long)

All replies are the RAW JSON of ReplicatedStorage.Remotes.QACommand:InvokeServer from the CLIENT datamodel.

## Boot (this session's console, key lines)
[QA] handler coverage 38/38 commands (0 missing, 0 orphaned)
[CityLife] citizen parts 226/2800 (R6 rigs, <= 7 each; sidewalks 32, citizens 226, cars 324, buses 27)
[CityLife] pose beats avenue-a 14.8p/5.4c lit 14.8 (beat 8/5) PASS, business-row 10.8p/7.8c lit 10.8 (beat 8/5) PASS, bakery-corner 8.7p/4.4c lit 8.7 (beat 7/4) PASS, old-town 17.8p/12.0c lit 17.2 (beat 6/3) PASS, night-street 14.8p/5.4c lit 14.8 (beat 6/2) PASS
[CityLife] density (occlusion-true) avenue 14.7p/5.4c, business-row 10.2p/7.8c, old-town-lane 17.1p/12.0c
[CityLife] plaza wall crowd 6 (Ped_PlazaWalls, phase closed)
[WorldGen] street lamps: 44 brass posts / 88 parts (tag StreetLamp), 16 inside the canonical street pose
[LightingSystem] street lamps ON (44)
[QA] auction wiring: AuctionStartRequest=ok AuctionBidRequest=ok AuctionReply=ok AuctionSync=ok
[sync] round-10 #5: canary bumped, auction wiring watch (bounded 5 s), FTUE reset guard, map key bands + cell-tap deviation line, plaza wall text 0.86-stud caps (5 rows, floor 0.80)
[perf] world instances=84495 serverParts=20177 bound=90000 surplus=-5505 parts=ok instances=ok derivation=ceil5000(20177x4.24=85550) clientParts=18994
[perf] streaming=unknown (property read failed: StreamingTargetRadius, StreamingMinRadius)
[cosmetics] self-test open=true stack="cosmetics" back=true closed=true single=true -> PASS

## FTUE completion (real remotes, client)
[FTUE] creatuluw77: refused starter card bakery           <- lowercase id refused (validation)
[FTUE] creatuluw77: starter Bakery placed FREE on B23:S77, cash 700 (+200 bonus) (step=levers timed=true slab=B23:S77 walk=119 studs)
[FTUE] creatuluw77: step ledger (step=ledger timed=true slab=B23:S77 walk=119 studs)
[FTUE] creatuluw77: ledger acknowledged - flags.tutorialDone persisted (step=done timed=true slab=B23:S77 walk=119 studs)
[FTUE] tutorial complete - the settlement digest owns the return prompt

## Drives (InvokeServer replies)
Map.counts     -> {"drift":[],"registry":{"forSale":43,"total":48,"yours":1,"parks":4,"owned":1,"businessRecords":1,"rivals":0,"businesses":1},"header":"48 blocks . 43 for sale . 1 yours . 1 business","match":true}
State.dump     -> {"permits":1,"cash":700,"businesses":1,"day":2}
Perf.bound     -> {"derivation":"ceil5000(20243x4.24=85830)","bound":90000,"serverParts":20243}
QA.hardening   -> {"window":{"used":4,"message":"limiter 4/120 in a sliding 60s window"},"guards":{...all "failures":0,"suppressed":0}}
Offline.simulate {hours=3} -> {"totalNet":88.49,"seed":21637579,"digest":{"days":[{"net":88.49,"lines":[{"streak":1,"revenue":287.4,"costs":198.91,"charmNote":"charm -4.2%"}]}]}}
Campaign.drive -> {"stars":2,"cost":200,"multiplier":1.25,"remainingSeconds":86400}
Upgrade.drive  -> {"steps":["supplier tier 3 bought for 20000 (cash 50000 -> 30000, cost factor x0.70)","supplier tier 3 refused (cap, cash 30000)"],"capReason":"cap","tier":3,"capRefused":true}
Settlement.run -> {"alreadySettled":true,"day":2,"warnings":0}
Auction.start  -> {"listPrice":3000,"blockId":"B12","minBid":3000,"kind":"force","auctionId":"A1"}
Auction.bid (1)    -> refused: "args.auctionId is not an auction id like \"A1\""  <- validation worked
Auction.bid ("A1") -> {"held":3100,"amount":3100,"cashBefore":14000,"cashAfter":10900,"auctionId":"A1"}
Auction.settle -> {"highBid":3100,"resolved":1,"leasePrice":3100,"landlord":12098332566}
Slab.grant     -> {"slabs":2,"slabId":"B23:S71"}
Business.place (permits=1, owned slab) -> refused: "placement refused: chain"   <- ADR-006 live
Camera.spec aerial -> viewport=1399x864 canonical=1399x864 (session) match stamp=f9d87278 ... cframe=636,420,508
Camera.spec plaza  -> stamp=66d75874 cframe=280,10,246
Camera.spec street -> stamp=41c9bdb8 cframe=36,13,36

## 60s OnClientEvent watch
Window elapsed 60s; grep over console for OnClientEvent|FireClient|script error|Failed|exception
(excluding the environmental DataStore/flush lines): 0 hits.

## Clock lines
Clock.set {hour=22} -> offset 77606 (night); Clock.set {hour=12} -> offset 127627 (day).
One day-aerial captured ~1.5s after the noon switch caught the lighting tween mid-flight (discarded, kept in logs/).
