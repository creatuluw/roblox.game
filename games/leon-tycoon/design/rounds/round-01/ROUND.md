# ROUND-01 — CRITIC VERDICT (post Wave-V builders)

Date: 2026-12-02. Fresh Studio playtest (restart before capture, Rojo live). All captures in `shots/`, blind pairs in `ab/`, console + pose logs in `logs/`, QA state + scores in `data/`.

**Headline: 0 of 7 pieces ACCEPT.** Every piece REJECTED. Street-level fidelity vs MT refs ≈ **26%**, aerial ≈ **55%**. Two builders' claims are outright false (plaza = placeholder stub; lighting = dead at boot), one user complaint is blind-confirmed (aerial monotone checkerboard), and one new integrity bug was found (businesses can be placed inside the protected park).

## What was verified working (evidence, not praise)
- QA surface: 15 commands all functional. `help` lists them; Cash.grant / Slab.grant / Business.place / Permits.set / Settlement.run (day=2, 4 businesses, net 919, insolvent 0) / Analytics.walkFunnel (10/10 console-logged).
- District paving: sampled 10 interior slabs across all 5 districts — materials/colors all correct (OldTown Brick 181,72,47 · Midtown Concrete 242,232,213 · Docks WoodPlanks 165,132,94 · Uptown Slate 104,117,138 · Parkside Grass 90,143,76).
- Permit gate: `Business.place Hotel` correctly refused "locked" before Permits.set.
- Ownership tint: owned blocks B22/B33/B44/B55 outline = magenta owner color; unowned = district yellow, transparency 0.75.
- City life caps: LifePlan.LIMITS = 400 people / 120 cars / 6 buses; day pool 320/120/6. Live folder counts 102/54/3 (closed-phase factor — internally consistent).
- Streetscape furniture exists: crosswalks (H+V A/B strips), lane dashes, 22 street-sign posts, park (20 trees, 12 benches, grass), canal + 2 bridges + 3 piers + RailStation.
- Building kit draws real multi-part buildings (32–56 parts: shoppanes, pilasters, awnings+valance, chimney, parapets, roof tiers, signs).

## Blind A/B (5 pairs, all lost by ours — key in `ab/KEY_after_judging.txt`)

| Pair | Ours | Ref | Winner | Margin | Fidelity ours vs ref |
|---|---|---|---|---|---|
| p1 | after-street-intersection-1 | mt_09 | **REF** | dominant | **20%** |
| p2 | after-street-business-row | mt_10 | **REF** | clear | **35%** |
| p3 | after-street-bakery-corner | mt_11 | **REF** | clear | **35%** |
| p4 | after-life-closeup | mt_08 | **REF** | dominant | **15%** |
| p5 | after-aerial-city-45deg | mt_12 | **REF** | clear | **55%** |

Recurring blind-judge language for ours: "blank wall", "no shopfronts, no doors, no awnings, no signs", "pedestrians: 0", "placeholder geometry", "hot-pink glowing outline... artificiality giveaway", "pale blue slab hovers with no visible support", "floating in the sky", "90% monotony".

## Scores & verdicts

| Piece | Score | Verdict |
|---|---|---|
| LTY-23 building kit quality | **4/10** | REJECT |
| LTY-24 / ADR-009 city life | **5/10** | REJECT |
| CORE-07 / LTY-25 lighting | **2/10** | REJECT |
| LTY-26 districts + ownership | **5/10** | REJECT |
| LTY-20-world plaza dressing | **1/10** | REJECT |
| CORE-05/10/11 QA / analytics / audio | **6/10** | REJECT |
| Worldgen aerial composition | **4/10** | REJECT |

Overall: street fidelity **26%**, aerial fidelity **55%** → whole round REJECTED.

## Ranked gaps per rejected piece (builder-executable fixes)

### 1. CORE-07 / LTY-25 Lighting — 2/10
1. **BIGGEST: the rig never builds.** `LightingSystem.init()` dies on `local before = fields.Technology` (read of RobloxScriptSecurity `Lighting.Technology` throws) BEFORE creating Atmosphere/Bloom/Sky. Boot: `[boot] LightingSystem FAILED`. Live Lighting: ClockTime=14 (Studio default), no Atmosphere, no Bloom, no Sky, ambient 0.5. Fix: delete the Technology READ entirely (write-only best-effort inside pcall, keep the `technology=unknown` fallback the module already designed), or move technology detection behind `pcall` and never branch rendering on it. Verify: boot log prints `LightingSystem ok`, `game.Lighting:FindFirstChildOfClass("Atmosphere") ~= nil` during play.
2. **Clock.set doesn't move the sun.** After `Clock.set 22`, `Lighting.ClockTime` stayed 14 and `rig().timeOffset` read 0 via the sandboxed probe — the sun never left the default. Fix: after removing the boot crash, re-verify `LightingSystem.clockTime()` tracks `QACommands.state.timeOffset` (require `script.Parent.QACommands`, not a re-require through a different path) and that `Clock.set` visibly relights the city within ~2s.
3. **Golden hour / night are unverifiable.** All three "17h"/"22h" captures are pixel-identical default-noon light (kept in shots/ as evidence). Fix: re-shoot `after-golden-hour-17h-*` and `after-night-22h-*` after the two fixes above and confirm the warm 17:00 grade and the dark-blue + stars + window-Neon night from the §7 rig table.

### 2. LTY-20-world Plaza — 1/10
1. **BIGGEST: nothing was built.** `PlazaSystem.luau` is the untouched placeholder stub (`[PlazaSystem] placeholder ready - builder replaces this body`). No leaderboard walls, auction board, advisor kiosk, benches, lamps, planters exist — only WorldGen's 24×24 `PlazaPad`. Fix: implement the stub per GAME_SPEC §7: raised cream pad + brass rim at spawn (280,208), 2 leaderboard wall slabs with SurfaceGui frames, auction board, advisor kiosk, 4+ benches, 6 lamps, planters; keep `PlazaSystem.init()` idempotent.
2. Anchor the plaza pieces to the pad with collision-off, server-owned parts and a rotation so the two leaderboard walls face the spawn point.
3. Add a `[PlazaSystem] ready — N props` boot print so the next critic can verify without reading source.

### 3. Worldgen aerial composition — 4/10
1. **BIGGEST: red/slate checkerboard confirmed blind** ("terracotta red-orange and slate blue-gray alternating block-by-block... 90% monotony") — this is exactly the user's complaint. The plots-first revision (design/DECISIONS.md 2026-12-01b: ~90% buyable plots + ~10% permanent ambience buildings) is NOT implemented. Fix in WorldGenPlan.plan(): per block, draw owner-able slabs as EMPTY plot plates (paved, curb-lined, small for-sale sign) instead of full filler buildings; pick ~10% of blocks (deterministic seed) to receive 1–3 permanent kit buildings each; drop per-slab filler buildings to the ambience blocks only. This alone kills the checkerboard: empty plots read as block interiors, not alternating colored roofs.
2. **Zero height variance / no landmark.** Blind: "no focal point, no skyline". Fix: among the ~10% ambience buildings, force one tallest structure (35–48 studs, kit's Cinema/Hotel identity) per quadrant (4 total) plus one church/tower near OldTown so the aerial silhouette has anchors.
3. **Ownership visibility: floating plates lose to the MT road carpet.** Ours reads as "glowing pink curb line" and a "hovering slab" (plate y=2.2 floats 1–2 studs). In refs (mt_10/mt_12) the ownership color runs along the ROAD between blocks with the street name printed in it. Recommendation: REPLACE the floating outline plates with flat in-road carpet strips (thin colored band, y≈0.05, on the road sections bounding each block, street-name text as SurfaceGui/Decal on the band), keep the plate only for the map screen. Also drop unowned-plate yellow to a subtle curb tint — at street level it currently reads as road paint.

### 4. LTY-23 Building kit — 4/10
1. **BIGGEST: shopfronts don't face the street.** Every street pose shows blank slab walls — "not one door, no display window, no awnings, no signs" — even on placed businesses. The kit parts exist (ShopPane/Door/Awning verified in instances) but face a fixed axis (or into the block) on S11 corner slabs. Fix in BuildingKit: compute the facade direction per slab from the slab's position toward the nearest road (edge slabs face that edge; corner slabs face the diagonal or the higher-traffic road), and rotate the whole part list around the slab center accordingly. Verify: from any street intersection, a placed business shows its shopfront, sign and (if any) awning within the first 30 studs.
2. **Facade variety is a color swap.** Blind: "four materials on repeat... undifferentiated slabs". Fix: give each identity family a 2nd wall material band (brick lower / plaster upper), add window frames with actual reveal depth (2-stud inset boxes), and vary Body height ±1 tier more aggressively within a block so adjacent buildings don't share the same silhouette.
3. **Signage unreadable/absent at street level.** Only the tall Cinema roof sign pole read ("...INOX"). Fix: every archetype gets a fascia sign band above the shopfront with the archetype name in TextLabel (SurfaceGui), plus 1–2 blade signs; make sign plates lit (Neon text) so they read at night once lighting works.

### 5. LTY-24 / ADR-009 City life — 5/10
1. **BIGGEST: no visible moving traffic or crowds from any street camera.** Best read anywhere: 3 peds in single file + 3 parked cars + 0 moving vehicles; typical read: 0/0. Caps and routing exist (54 cars/102 peds live) but density on any one street is invisible. Fix in LifePlan/CityLife: (a) raise street-visible density by weighting more peds onto the 2–3 rings around the viewer's likely positions (park/plaza boost exists — increase PLAZA_BOOST and SHOP_BOOST), (b) make cars concentrate on the main avenues (route weights), (c) verify in a playtest that any street-level camera catches ≥6 peds and ≥2 moving cars in frame.
2. **CityLife ignores the QA clock offset.** `demandSnapshot()` calls `ClockLogic.phaseAt(os.time())` — raw time — so `Clock.set/advanceMinutes` moves settlement + (intended) lighting but NOT the life pools; QA cannot stage a daytime crowd. Fix: thread `QACommands.state.timeOffset` into CityLife's clock reads exactly like LightingSystem/SettlementSystem do.
3. **Night behavior unverifiable** (lighting dead). After the lighting fix, re-verify the 30% night pools + lit windows with `Clock.set 22` screenshots.

### 6. LTY-26 Districts + ownership — 5/10
1. **BIGGEST: ownership presentation reads as a UI glitch.** Blind: "glowing pink line tracing the curb", "hovering slab with no support". Fix = the road-carpet change above (worldgen item 3) + drop plate transparency to ≥0.7 and sink plates to y≈0.3 if plates are kept for any ground use.
2. **Street-level district identity is invisible.** Paving is correct in data but reads only from above; at street level all districts look alike (same filler walls). Fix: per-district kerb material on the ROAD EDGES (brick kerb OldTown, timber edge Docks, grass ring Parkside) so a street camera can tell districts apart.
3. **Park integrity bug (also a data bug):** `BusinessLogic.validatePlace` has no park-center exclusion — QA placed a Cafe at B44:S11 INSIDE the protected 2×2 park, and the aerial shows the pink plot punched into the park. Fix: reject placement where `CityLogic.isParkCenter(row,col)` (in validatePlace params or CitySystem's placement path), and have Slab.grant refuse park-center blocks too.

### 7. CORE-05/10/11 QA / analytics / audio — 6/10
1. **BIGGEST: Clock offset only reaches SettlementSystem.** CityLife (life pools) and effectively LightingSystem (via its boot crash) ignore `QACommands.state.timeOffset`, so the QA clock cannot stage the visual states it exists for. Fix: shared clock module or explicit offset threading (see city-life item 2).
2. **Audio has zero playtest evidence.** Only the boot mix print exists. Fix: verify with client-side `SoundGroup` volume reads + one `AudioSystem` probe command (e.g. `Audio.state`) and a console print when music starts; add a QA command to toggle groups.
3. **Asset error spam:** `ContentId: rbxassetid://203785492 failed due to: Asset type does not match requested type` ×3 at client boot. Fix: find the consumer of 203785492 (likely a Sound used where an Image or vice versa) and correct the id/type.

## Before → after vs round-00
- round-00 (`design/rounds/round-00/shots/before-street-level.jpg`, `before-zoomed-out-45deg.jpg`): unlit night load, empty world, no furniture, no district identity.
- round-01: the deterministic city is fully built (roads+dashes+crosswalks+paving+park+canal+docks+station+22 signs), 4 placed businesses draw real multi-part buildings, life pools and district/ownership data are live. The world skeleton is genuinely better than round-00.
- Not fixed: everything that makes it READ as Monopoly-Tycoon — facade identity at street level, life density, lighting (now actually broken at boot), ownership carpet, aerial variety, plaza.

## Process notes
- The brief's street-camera recipe (execute_luau Client `CameraType=Scriptable`) does NOT stick in Play — the player camera controller reasserts `Custom`. `screen_capture`'s own `camera_position/look_at_position` DO apply in Play. First capture pass discarded (`shots/invalid-default-camera-attempt/`, `ab/invalid-first-attempt/`).
- execute_luau `Server` datamodel runs in a sandboxed VM with FRESH module instances: `CityLife.stats()`, `QACommands.state`, `LightingSystem.rig()` probed that way return uninitialized defaults (stats 0/0/0, timeOffset 0). Workspace reads are live; module-state reads are not. All module-state claims above were cross-checked against Workspace counts, the live Lighting instance, or source on disk.
- City center is (280,208) (city spans ~X 0..560/660, Z 0..416), not the origin the brief claimed; poses in `logs/camera-pose-log.txt` reflect real coordinates.
