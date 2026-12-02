# ROUND-02 — CRITIC VERDICT (re-judging after round-02 fix builders)

Date: 2026-12-02. Fresh Studio playtest (restart, Rojo live, window visible). All captures in `shots/` (13), blind pairs + key in `ab/`, console + QA transcript + pose log in `logs/`, state + scores in `data/`.

**Headline: 0 of 7 pieces ACCEPT (7 REJECT, all scores UP from round-01).** Street fidelity 26% → **56%**, aerial 55% → **80%**. Round-01's two integrity failures are fixed (lighting rig now builds and the clock actually moves the sun; the plaza is genuinely built). Round-01's most damaging visual complaint — floating hot-pink plates — is gone from the aerial. But the round is still rejected: the claimed checkerboard fix does NOT hold (blind aerial still reads checkerboard), the claimed 4 landmarks + clock tower are not on the skyline (1 tower visible, no clock face readable), ambience-kit buildings still read as blank placeholder boxes from the street, and the Business.place half of the park-guard claim is false. Two new bugs found: a client `Remotes.CityLife` event queue exhausting (1024+ events dropped, no OnClientEvent consumer) and the asset error 203785492 still firing with NO consumer findable by script_grep.

## Claim verification (claimed → observed)

| # | Claim | Verdict | Evidence |
|---|---|---|---|
| 1 | Lighting rig builds first, no Technology read, Clock.set moves sun ≤4s, boot prints | **VERIFIED** | Boot: `rig ready: Atmosphere 0.35, Bloom 0.3/24, stars=3000`, `cycle running`. Live Lighting: ClockTime 5.53→12.00→17.00→22.00 each within ≤5s of Clock.set; console prints `[QA] Clock.set before/after … [LightingSystem] QA clock offset +… -> sun 12:00 (day)` exactly as claimed. Technology is write-only pcall w/ boot note advising place-level Future. |
| 2 | Plaza fully built, 151 props, boot print | **VERIFIED** | `[PlazaSystem] plaza ready - 151 props`; Workspace Plaza folder = 151 BaseParts. Vision: octagonal terrace, brass rim, "PLAZA MAYOR" gold sign plate, AUCTION BOARD labeled, 2nd board wall, ~5 benches, ~6 lamps, 4-6 planters, spawn pad on plaza, NPCs loitering. "Looks like a finished civic space, not a stub." Advisor kiosk NOT identifiable in the shot. |
| 3a | ~90% empty plots w/ kerbs + for-sale plates | **VERIFIED (aerial)** | Aerial reads as plot grid w/ colored lot plates + tiny buildings; no floating/glowing plates ("colored plates are flat, ground-level lot markers; nothing visibly hovers"). |
| 3b | Ambience kit buildings w/ real facades + fascia labels | **PARTIAL / FAIL at street level** | OldTown ambience rows from the avenue: "blank white boxes… no doors, no awnings, no fascia details… placeholder boxes"; fascia text unreadable except ONE "CAFE" sign. |
| 3c | 4 quadrant landmark towers (35-48s) + OldTown clock tower | **FAIL** | Aerial: "Only 1 clearly tall tower visible… No clock tower — no clock face is visible on any structure." |
| 3d | Road carpets, district tint → owner magenta on purchase, street names on carpets | **VERIFIED (data) / PARTIAL (readability)** | 192 tagged `OwnerCarpet` parts; owned B11/B22 = magenta (0.878,0.208,0.608) t=0.25, unowned B12 = district star tint. Street names printed on carpets exist (tiny white road text seen) but "far too small/blurry to transcribe" at street distance. |
| 4 | Facades face nearest road (yaw verified on 2352 slabs), fascia SurfaceGui + blade signs, window reveals, height jitter, ground-floor variation | **PARTIAL** | Placed businesses face the street (CAFE building: door, awning strip, windows face viewer); BUT the right-side row of ambience buildings shows "blank white walls toward the road — read as backs or unactivated plots". Variety: "identical template… differentiation comes almost entirely from colored sign panels". Window reveals ARE visible on bakery corner (multi-pane, sills, brick coursing, wood-grain door). |
| 5 | ≥60% cars on avenue loops at 10 studs/s; crowds demand-weighted; Clock.set stages life pools | **PARTIAL / FAIL** | Avenue shots: ~8 cars queued on-road (avenue-a), ~6-7 (avenue-b); peds 5-12 per street shot. Motion still unprovable in stills. Life pools: night 22h workspace count 101 citizens vs 96 at boot closed phase — **no night reduction observed**; claimed clock-staging of CityLife NOT verified. |
| 6 | Park guard: Slab.grant AND Business.place refuse park blocks | **HALF TRUE** | Slab.grant B44/B45 → `park blocks are protected` ✓. Business.place with blockId B44 → NOT refused; silently places on first free owned slab (B11:S11). The claimed refusal path does not exist. |
| 7 | 18 QA commands; Clock.set prints before/after; State.dump; Audio.state/setVolume | **VERIFIED** | help lists 18; all prints seen in console; State.dump + Audio.state returned live values; Settlement.run {day 0, 3 businesses, net 801}. |

## Blind A/B (5 pairs; sides randomized; judge labels re-mapped via unambiguous evidence — see `logs/vision-AB-verdicts.txt`)

| Pair | Ours | Ref | Winner | Margin | Fidelity ours vs ref |
|---|---|---|---|---|---|
| p1 avenue-a | after-street-avenue-a | mt_09 | **REF** | clear | **40%** |
| p2 business-row | after-street-business-row | mt_10 | **REF** | clear | **45%** |
| p3 bakery-corner | after-street-bakery-corner | mt_11 | **OURS** | clear | **70%** (ref = low-quality capture) |
| p4 avenue-b | after-street-avenue-b | mt_08 | **OURS** | clear | **70%** (ref = low-quality capture) |
| p5 aerial | after-aerial-45deg | mt_12 | **OURS** | dominant | **80%** (ref = flat map render, not gameplay) |

Street fidelity **≈56%** (was 26%). Aerial fidelity **≈80%** (was 55%).

Day/night verification: noon vs 17h aerials **differ visibly** (sky + global exposure darken) — but the judge classifies the change as *dusk*, NOT golden hour: "no warm/orange cast… sun angle / shadow length: NO VISIBLE CHANGE". Night 22h: genuinely atmospheric — star field, lit windows (5-8, teal + magenta), glowing lamp with bloom, "has depth and mood rather than looking like a daytime scene with a dark filter".

## Scores & verdicts (stingy; 9 = would ship, ACCEPT needs ≥9 AND ≥90% fidelity)

| Piece | Round-01 | Round-02 | Verdict |
|---|---|---|---|
| LTY-23 building kit quality | 4 | **5/10** | REJECT |
| LTY-24 / ADR-009 city life | 5 | **6/10** | REJECT |
| CORE-07 / LTY-25 lighting | 2 | **7/10** | REJECT |
| LTY-26 districts + ownership | 5 | **6/10** | REJECT |
| LTY-20-world plaza dressing | 1 | **8/10** | REJECT |
| CORE-05/10/11 QA / analytics / audio | 6 | **6/10** | REJECT |
| Worldgen aerial composition | 4 | **5/10** | REJECT |

Overall: street fidelity 56%, aerial 80% → **whole round REJECTED** (0 accepts, but every piece is at or above round-01; the trajectory is real).

## Ranked gaps per rejected piece (builder-executable)

### 1. Worldgen aerial composition — 5/10
1. **BIGGEST: the checkerboard claim does not hold.** Blind aerial judge: "Checkerboard monotony: YES, pronounced. Buildings are near-identical small white/grey boxes repeated block after block; color is applied at district scale… rather than varied per plot." The plots-first revision landed the EMPTY plates but the ~10% ambience buildings all render as the same white box from above, so block interiors still read as one repeated unit. Fix in WorldGenPlan/BuildingKit: give ambience buildings roof-level variety the aerial can actually see — 2-3 roof materials (slate, terracotta, tar-gravel) + parapet/AC-unit/chimney clusters selected per-slab hash, and vary footprint orientation ±15°. Judge evidence: "the single tall tower proves the renderer supports them."
2. **4 landmarks + clock tower are not on the skyline.** Vision: only 1 tall tower visible, no clock face anywhere. Either the landmarks were not built, they are shorter than the claim (35-48 studs), or they sit outside the aerial's visible quadrant. Fix: verify all 5 structures exist in Workspace, raise them above the surrounding roofline by ≥20 studs, and give the OldTown tower an actual clock face (SurfaceGui with hands) readable from ≥150 studs.
3. **The city slab floats on a flat teal void.** Aerial: "the whole city sits on a dark slab over a completely flat teal void, which gives an artificial board-game feel." Fix: surround the city with low-poly terrain/horizon context (distant tree line or fog-matched skydome) or blend the canal water into a real shoreline.

### 2. LTY-23 building kit — 5/10
1. **BIGGEST: ambience buildings are still blank boxes from the street.** Avenue evidence: "blank white boxes — no discernible doors, windows toward the viewer, or fascia details… zero surface articulation," and the business-row right side shows "blank white walls toward the road — read as backs or unactivated plots." The facade-yaw fix works for PLACED businesses but the ~90% ambience population does not get it (or gets the wrong facing). Fix: apply the same facingFor rotation + facade dressing to the ambience kit path; verify by walking two different streets.
2. **Fascia text is unreadable beyond ~15 studs.** Vision: "Beyond roughly 15-20 studs, fascia text fails to read… If legible signage at distance is a design goal, the sign meshes need larger text, higher contrast, or greater pixel density." Only ONE sign ("CAFE") was readable in any street shot. Fix: double fascia label height, max out SurfaceGui pixel density, and switch text to pure black-on-brass for contrast; verify with a 25-stud street shot that ≥3 signs are transcribable.
3. **Variety is still a color swap.** Vision: "identical template… one-to-two stories, near-identical footprints and heights… The street reads as uniform." Fix: ±25% height jitter is claimed but not visible — widen to ±40% within a block, and add the 2nd wall material band (brick lower / plaster upper) from round-01's gap list, which was not implemented.

### 3. CORE-07 / LTY-25 lighting — 7/10
1. **BIGGEST: golden hour is actually early dusk.** Noon-vs-17h blind check: the images DO differ (claimed fix works — round-01 they were identical), but "no warm/orange cast… overall brightness dimmer… reads as dusk, not golden hour," and "sun angle / shadow length: NO VISIBLE CHANGE." Fix in the rig's 17:00 entry: push the directional light color to warm (≈1.0, 0.75, 0.5), lower sun elevation so shadows stretch ≥2× the noon length, and dim ambient LESS than directional (currently ambient drops and directional doesn't visibly change).
2. **Night crushes foreground to black.** Night street: "tree canopies and large lawn areas crush to near-uniform black with little ambient fill." Fix: raise the 22:00 Ambient slightly (≈0.12→0.18) or add a faint blue hemisphere fill so silhouettes keep readable edges.
3. **Technology remains place-default.** Boot note says the engine probe needs Technology=Future set on the place (Studio setting / rojo $properties). Nobody did it. Fix: set it once in the place file so the shadow-mapped renderer actually engages; re-shoot one golden-hour street after.

### 4. CORE-05/10/11 QA / analytics / audio — 6/10
1. **BIGGEST: asset error 203785492 still fires (3× at client boot) and script_grep finds NO consumer.** The consumer is not in any synced script — it lives in the place file (a decal/texture/sound id baked into an instance) or in an unsynced Studio-only script. Fix: enumerate `game:GetDescendants()` for any property containing `203785492` in a live playtest and correct the asset type; if it is a place-file instance, fix it in Studio and re-save.
2. **NEW BUG: Remotes.CityLife client queue exhausted — 1024+ events dropped.** Console floods `did you forget to implement OnClientEvent?` from boot onward. The client boot log shows no CityLife subscriber. Fix: wire the client CityLife handler (Hud crowd/demand readout) or rate-limit the server broadcast to dirty-on-change; as-is it is a wasted-network red flag a real player will notice in the developer console.
3. **Hotel stays locked after Permits.set 5.** The permit-chain QA override does not unlock the next archetype (Cinema unlocked, Hotel did not). Fix: make Permits.set actually claim the chain slot the way ADR-006 describes, or document why the chain ignores it.

### 5. LTY-26 districts + ownership — 6/10
1. **BIGGEST: Business.place does not refuse park blocks.** Claimed and NOT true: with blockId=B44 and a free owned slab + cash, QA placed the Bakery on B11:S11, silently ignoring the park blockId. The protection chain holds only because Slab.grant refuses park grants. Fix: in the QA command (and any player-facing path that accepts an explicit blockId), resolve the block FIRST and return the park refusal; never silently substitute a different slab when the caller named one.
2. **District kerbs read as color clash at street level.** p1 blind: "magenta/violet sidewalk strips and hot-pink flowerbed patches clash hard against the green/blue palette… look like placeholder zoning, not pavement." The per-district kerb colors are too saturated for ground-level surfaces. Fix: desaturate the unowned carpet/kerb tint to ≤0.35 saturation (keep the saturated version for the map legend) so ownership reads without screaming.
3. **Street names on carpets are unreadable.** Claimed printed on carpets; evidence: tiny white road text "far too small/blurry to transcribe" even at street level, and the aerial judge found street names "absent in both." Fix: raise the SurfaceGui text height on the carpet band to match MT's stenciled road names (large, letterspaced, low-contrast) and rotate the text along the road axis so it reads from a moving camera.

### 6. LTY-24 / ADR-009 city life — 6/10
1. **BIGGEST: night staging of life pools does not work.** Claim 5 says CityLife reads the QA offset fresh so Clock.set stages day/night; at 22:00 the workspace still held 101 citizen models (boot day count: 96) — no night reduction. Fix: verify the offset threading in CityLife's pool selector and add a boot/phase console print (like LightingSystem's) so the next round can check `phase` at each staged hour; re-verify night count drops to ≈30%.
2. **Moving-ness is still unproven and density is uneven.** Avenue-a shows ~8 cars queued (plausible motion) but business-row reads 1 clear car + 3 specks, and old town blocks show bare pavement with peds only near the park. Fix: pick 3 canonical camera poses (avenue, business row, old-town lane) and tune route weights until each has ≥4 on-road cars and ≥6 peds in frame; capture a 2-frame sequence (video_capture) to finally prove motion.
3. **Peds cluster only where the camera aims.** Round-01's boost concern persists: the crowds the judge counted (10-12) were all on the park ring; the old-town avenue-a frame had buildings but sparse street life. Fix: distribute the SHOP_BOOST across placed-business fronts, not just the park/plaza rings.

### 7. LTY-20-world plaza — 8/10 (biggest single jump, 1→8)
1. **BIGGEST remaining: the advisor kiosk is not identifiable.** Vision: "Advisor kiosk: ❌ Not clearly identifiable from pixels." Claim says it exists among the 151 props. Fix: give the kiosk a labeled sign (SurfaceGui "ADVISOR") and a distinct silhouette (counter + roof), then re-verify in a spawn shot.
2. Leaderboard panels are illegible: the left board's panels "one partially legible, reading something like '...OWNED BUIL...'" — the leaderboard SurfaceGuis render placeholder/dark panels. Fix: populate the 3 panels per wall with real top-player data (or a demo placeholder pass at QA start) so the walls read as leaderboards, not dark slabs.
3. Night lighting on plaza lamps: night-plaza shot captured but not independently judged this round — verify all 10 lamps actually emit at 22:00 (the night street judge found only 1 lit lamp in frame; the plaza's claim of night-lit lamps is unconfirmed from pixels).

## Before → after vs round-01 (paths)
- Lighting (`round-01/shots/after-night-22h-*.jpg` were pixel-identical default-noon): now the 12/17/22 states differ visibly, night has stars + lit windows + bloom (`round-02/shots/after-night-22h-street.jpg`).
- Plaza (`round-01/shots/after-plaza-spawn.jpg` = bare WorldGen pad): now a finished civic space with terrace/brass rim/boards/benches/lamps (`round-02/shots/after-plaza-spawn.jpg`).
- Floating plates (`round-01` "hovering slab with no support", "hot-pink glowing outline"): gone from the aerial; carpets now carry ownership (`round-02/shots/after-aerial-45deg.jpg`).
- Life (`round-01` best read 3 peds / 0 moving cars): now 5-12 peds + 4-12 on-road cars per street frame.
- NOT moved: checkerboard (round-01 blind said "90% monotony", round-02 says "pronounced"), landmark skyline, ambience facades at street level, fascia readability beyond 15 studs.

## Process notes
- The vision-agent sub-agent route receives stripped image attachments in this session ("model does not support images"); judging ran through `mcp__zai_mcp_server__ui_diff_check` (two-image) and `analyze_image` (single-image) instead — same blind protocol, evidence-driven re-mapping documented in `logs/vision-AB-verdicts.txt`.
- `script_grep "203785492"` → "No matches found" — the asset error's consumer is NOT in synced scripts (place-file instance or Studio-only script).
- Night life-pool count: 101 citizen models at 22:00 vs 96 at boot (closed phase) — no staging.
