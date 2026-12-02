# ROUND-03B — CRITIC VERDICT (round-03 visual fixes judged for the FIRST time + UI wave + M2 wave + identity/economics)

Date: 2026-12-02. Fresh playtest #4 of the round-m2-id build. Sync PROVEN: boot prints
`[sync] code state round-03b-2026-12-02`, `[client] ready (7 controllers: Hud, ManagePanel,
CityMap, LifeView, SettingsPanel, CameraRig, InputMap)`, `[LifeView] CityLife consumer draining
batches - 446 actors`. Gate green 422 specs / 20 files (claimed; all committed + pushed, tag round-m2-id).

**Headline: 3 of 20 pieces ACCEPT (UI LifeView/HUD, advisor, economics uniqueness) — 17 REJECT.**
The M2 economics core is real and verified to the digit (charm 1.017/0.962/1.008, rent to
treasury, deterministic offline replay). The round-03 visual claims are STILL NOT IN THE PIXELS:
roof variety is marginally better, but the horizon ring, canal rim, readable clock face, >=3
street-level signs on business streets, desaturated unowned tints and a warm golden cast are all
absent from the fresh captures. One M2 piece is dead code: **AuctionSystem never boots** — it is
absent from the boot ORDER, creates no remotes, prints nothing, and cannot be bid on.

## Process notes (read first)

- Studio MCP `execute_luau` runs in an ISOLATED VM with its own require cache. Early in the round
  every QA call silently mutated a COPY (state dumps said "profile not loaded", Clock.set moved
  nothing). Root-caused and documented in `logs/runtime-state-finding.md`; every later QA call
  went through the REAL remote (`ReplicatedStorage.Remotes.QACommand:InvokeServer` from the
  Client datamodel). Evidence below is all real-server-path unless marked. An earlier draft of
  the runtime note alleged a DataSystem profile bug — retracted, it was the sandbox.
- The keyboard-injection tool stopped delivering input to the game mid-round (proven with
  console-marker windows: M/O/Esc/P presses produced zero lines after ~17:05). P was verified
  working earlier (3x `[input] action=manage handled=true`). M/O/Esc verdicts are therefore
  UNVERIFIED-BY-TOOL, not proven broken; the CAS bindings exist (`LeonTycoon.map/back/settings`
  in GetAllBoundActionInfo). Panels were force-rendered for content judging (disclosed).
- Blind A/B: per-side scoring with an identical rubric through the zai vision route; sides fixed
  before judging; key in `ab/KEY_after_judging.txt` (written after judging).
- Screenshots were initially corrupted by a minimized Studio window (frozen frame, identical
  hashes) — caught via md5 comparison and re-captured with the window restored (keeper.ps1).

## Blind A/B (4 pairs)

| Pair | Ours | Ref | Aspect sums (comp/facade/light/life/text) | Winner | Fidelity ours vs ref |
|---|---|---|---|---|---|
| p1 avenue-a | 17 | mt_09 = 23 | 4-2-4-5-2 vs 5-4-4-4-6 | **REF** | **~70%** (ours ahead on life: 13-15 peds + queued traffic vs ref's zero peds; ref has big readable street-name banners and we have zero readable signs here) |
| p2 business-row | 13 | mt_10 = 20 | 3-2-3-1-4 vs 4-4-4-3-5 | **REF** | **~65%** (plots-first vacancy: ~70% of our frame is empty plots; 1 readable sign "CAFE"; 1 ped, 0 cars) |
| p3 bakery-corner | 18 | mt_11 = 17 | 4-3-5-2-4 vs 4-3-3-3-4 | **OURS** (marginal) | **~90%** (3 readable signs: BEAUTY PARLOR / SHOPPING / BOOK-STORE; ref still richer in material detail) |
| p4 aerial | 10 | mt_12 = 17 | 2-2-1-4-1 vs 5-3-3-4-2 | **REF** decisively | **~60%** (roads dead-end into void, featureless teal horizon, no rim, roofs still uniform at zoom; only 1 tower breaks the roofline) |

Street fidelity ~70-90%, aerial ~60%. The aerial stays the weakest composition by far.

## Claim verification (claimed -> observed)

| # | Claim | Verdict | Evidence |
|---|---|---|---|
| 1 | Per-slab roof variety kills the checkerboard; 4 quadrant landmarks + OldTown clock tower with readable face; horizon hills ring + canal shoreline rims | **FAIL (3 of 4)** | Aerial: roofs now show a second treatment (rust-red roof bits) — "effectively 2 distinct treatments, not enough to break the repeated-boxes impression"; no parapets/AC/chimneys discernible at zoom; +-15deg yaw not visible. Only ONE structure breaks the roofline in the aerial; clock face is a "small pale white patch" at street distance and "no hands, dial markings" — never readable. Horizon: "completely flat, featureless teal plane" in every judged frame — hills ring NOT in frame. Canal edges: "bare and flat — no rim, quay wall, embankment" |
| 2 | ~10% ambience shops with full facades; fascia text >=1.2-stud caps, >=3 signs transcribable at 25 studs; +-40% height jitter; 2-band walls | **FAIL (2 of 4)** | business-row: 2-4 of 12-14 buildings have ANY ground-floor treatment; exactly ONE readable sign ("CAFE"); avenue-a: 0 full facades, 0 readable signs; bakery-corner: 3 readable signs (the good corner). Heights varied (2-4 stories + tower). 2-band walls: "No building with two horizontal color bands" |
| 3 | Golden 17:00 warm cast ~RGB(255,190,130) + shadows >=2x noon; night ambient (34,44,62)/(58,72,96) readable; Technology=Future | **HALF** | Golden: **FAIL in pixels** — "no warm orange/amber cast anywhere... walls slightly BLUE-leaning... shadows barely extend past the object footprint... sun a large white diffuse disk" (rig values: Ambient (85,64,48) warm-brown but lit surfaces show none of it; Bucket="golden", Warmth=1.0). Night: **PASS** — ambient (22,32,44), outdoor (44,58,80); canopies/lawns/road edges stay readable; lit windows + lamp glow present. Technology: unreadable (RobloxScriptSecurity); LightingSystem's own boot line still says it is not script-writable — no rojo-$properties evidence observable |
| 4 | Unowned carpet/kerb tints <=0.35 saturation; owned vivid; street names bigger | **FAIL** | Ground truth from the live parts: unowned carpets sat 0.47-0.70 HSL saturation (B11 0.70, B14 0.47, B17 0.67) vs the <=0.35 claim; owned B21 0.76 (vivid, correct). Street shots still read "hot-pink/magenta" strips; street names on carpets: "no legible street names" from street distance |
| 5 | Clock.set 22 -> immediate restage + `[CityLife] phase day->night: people 320->96, cars 120->54` print; ~30% at night, back up at day; density poses >=4 cars + >=6 peds | **PASS on restage, FAIL on density** | Print VERIFIED (actual format is two hops: `phase day->closed: people 320->96, cars 120->54` then `closed->night`; reverse `night->day: people 96->320, cars 54->120`; counts live in Workspace: night 96/54/3, day 320/120/6; motion: 120/120 cars moving, 10.2-11.5 studs/s over 4s). Density: avenue-a 13-15 peds + 7-9 moving/queued cars OK; business-row 1 ped + 0 cars FAIL; old-town 1-2 peds + 2 cars FAIL |
| 6 | Business.place {blockId="B44"} -> refused "park blocks are protected"; Permits.set claims chain slots (Hotel unlockable); boot descendant scan line for asset 203785492 | **HALF** | Park refusal: **FIXED and verified** ("park blocks are protected"). Permits chain: **VERIFIED** (Bakery #2 refused "placement refused: chain" at permits 1; Permits.set 3 unlocked slots 2-3). Descendant scan line: **ABSENT** in all boot logs this round; the 3x ContentId asset error also did not fire this boot (unexplained improvement, no scan line to explain it) |
| 7 | Plaza: advisor kiosk legibly labeled; leaderboard wall headers | **HALF** | "PLAZA MAYOR" nameplate readable; kiosk/board header exists as a gold-on-navy strip but is NOT transcribable ("CANTIN-EROD" best-effort); big wall header "BUSINESS COUNT" IS readable verbatim at closer range; rows unreadable from the street |
| 8 | ZERO OnClientEvent warnings after 60s; clock chip countdown, no mojibake, no dangling string | **PASS** | ZERO warnings across 35+ min (was 8192 dropped in round-03). Chip renders "next settlement / in 17h 59m" -> live countdown counting GAME time; no mojibake in the chip. (A separate missing-glyph tofu box appears in the advisor "Bakery streak..." toast — noted, not the chip) |
| 9 | ManagePanel: price +-50% slider, staff rows, manager toggle, quality, campaign, upgrades, 7-day ledger; Back/close works | **HALF** | Panel opens via P (verified `[input] action=manage handled=true`) with a real business; sections ALL EXIST in the live tree (Price/Stock/Staff/Manager/Quality/Campaign/Upgrades/Ledger), slider 50%..150% with current price, price + breakdown line ("revenue $300 - stock $120 - wages $40 - rent $30 - utilities $10"), Auto-stock ON, staff 2/2 + Fire/Hire, ledger section with honest "no settlements yet" empty state, X close button. **DEFECT: the panel clips off the bottom of the screen** (scrollable, canvas 560x1758, but Manager/Quality/Campaign/Upgrades/Ledger are below the fold at the default window). Back (Esc) close: UNVERIFIED (keyboard tool dead); X click: no mouse tool. Subtitle renders a dangling "streak 0 -" |
| 10 | CityMap: 48 tiles, saturated owner colors, star legend, color-key legend, block detail on click | **HALF** | 48 tiles (6x8 + docks strip), header "48 blocks - 43 for sale - 1 yours - 1 business", legend fully readable ("You are #7 of 8 owner colours", 1-5 star district prices 500/1500/4000/10000/25000, "Park land - protected", For sale/Plots/Business key), owned tile saturated pink. Block-detail panel exists ("< Prev / Next >") but shows placeholder "Tap a block" — actual click UNVERIFIABLE (no mouse). Header counts stale vs actual state (4 owned slabs, 4 businesses — shows 1/1) |
| 11 | Camera/Input/Settings: wheel zoom caps 15/160, pitch 20-75deg, refuses when CameraType Scriptable; M/P/O keys + prints; Settings 4 sliders w/ readback; Esc closes | **HALF** | Settings panel: 4 mix sliders (Master 90 / Music 55 / SFX 80 / UI 70) matching the boot `[settings] mix:` line, Reset, camera section with live readout "62 studs - pitch 46 deg" and caps text "Wheel/pinch zooms 15-160, pitch 20-75". M/O/Esc: NO RESPONSE via the tool (marker-window proven zero delivery — see process note; bindings exist). P: VERIFIED. Zoom-caps behavior and the Scriptable-camera refusal: UNVERIFIED live. Screenshot camera was never disturbed |
| 12 | Permits: set 2 -> Hotel placeable; streak reset on loss day; permit #11 rejected | **HALF** | #11 rejected ("args.value is outside [1, 10]"). Chain gate verified live. Streak reset on loss day: **NOT VERIFIABLE** — price x1.5 produced revenue EXACTLY x1.5 (457.65 vs 305.10), units unchanged — zero demand elasticity, so no loss day could be forced in this fixture |
| 13 | Rent 10% (treasury/leaseholder); AuctionSystem boot print; start+bid flow (bid 1000 wins, loser escrow released); force-auction cooldown refusals | **HALF** | Rent: **VERIFIED** — `[CitySystem] rent day 2: 89.61 on 3 business(es) - 0 to 0 landlord block(s), 89.61 to the city treasury (balance 89.61)`. Auctions: **DEAD CODE** — AuctionSystem is NOT in init.server ORDER, is required by nothing, creates no `AuctionStartRequest/AuctionBidRequest/AuctionReply/AuctionSync` remotes, printed nothing at boot; the plaza "AUCTION BOARD" is a static prop. No bid flow or cooldown is testable |
| 14 | Offline.simulate 72h -> {days, totalNet} + replay determinism; join digest | **PASS** | {ok, days=3, firstDay=3, lastDay=5, totalNet=883.35, seed=21637613}; three replayed days are byte-identical (same net, same lines) = deterministic; join digest prints at boot |
| 15 | Campaign -100 -> x1.25 share 24h; upgrade tier-1; tier-3+ rejected | **PASS (one caveat)** | Campaign: {ok, cost=200 (=100 x 2-star district), multiplier=1.25, campaignUntil +24h, cash charged}. Upgrades: tier1 1000/x0.9, tier2 5000/x0.8, tier3 20000/x0.7 (the brief's "x0.8 tier-1" matches supplier-tier2 — per-track table, mechanic intact). 4th purchase refused "rate" — the tier-3 CAP could not be reached because the rate limiter window rejected retries at +7s and +12s despite the advertised 6/min |
| 16 | Leaderboard walls top-25 w/ headers; Studio = "STUDIO PREVIEW" in-memory PASS; avg board excludes 1-business players | **HALF** | Panel: 2 boards, 12 ranked rows each, real values (YOU = 3 businesses; avg $98.15); in-world wall header "BUSINESS COUNT" readable, rows unreadable from street. "STUDIO PREVIEW" banner NOT found in the panel. Footer bug: "YOU #1 OF 1" while 12 rows are shown. Avg-excludes-1-business: unverifiable (player has 4) |
| 17 | Advisor budget line "your day costs ~170; you hold 700"; no unaffordable recommendation, caution line first | **PASS** | Budget line renders VERBATIM ("your day costs ≈ 170; you hold 19,278" at the standard fixture). At cash 90: card shows "Your day costs ≈ 170 beat the 90 you hold - raise a price or drop a hire" + "you hold 90" — caution first, no unaffordable suggestion. Note: the advisor refreshes on config/staff/place replies, not on cash-only changes |
| 18 | hardening() -> validators {checked=11, refused=11}, burst 60->6; BusinessConfigRequest NaN/1e9/oversize fuzz -> no state change, <=1 console line | **HALF** | Live fuzz: 5 hostile payloads (NaN, 1e9, 5000-char, -500, forged slab) from the CLIENT real remote path -> cash/state byte-identical, ZERO console lines. The hardening() report itself is NOT remotely callable (no QA command exposes it; the critic cannot require the real server module — sandbox isolation) — the validator/burst counts rest on the Lune gate only |
| 19 | 3 Bakeries -> 3 DIFFERENT buildings sharing family resemblance; each archetype recognizable (marker + accent distinct) | **HALF** | 3 bakeries on B21:S14/S24/S34 render as 3 clearly different buildings (2/3/4 stories, 1/2/3 accent bands, one brick shopfront w/ door + cyan glazing + striped awning + gold fascia + green sphere emblem) with a shared family look. But: NO readable label on any of them, marker visible on only one building, nothing says "bakery"; across-archetype distinctness untested (only one archetype placed) |
| 20 | Economics uniqueness: the 3 bakeries' charm values DIFFER; digest notes; no 1.000+1.000 pair | **PASS** | charm 1.017 / 0.962 / 1.008 with notes "charm +1.7% / -3.8% / +0.8%", upkeepQuirk 1.001/1.020/0.991 — EXACTLY the claimed example values, per (archetype, slabId), stable across replay |

## Scores & verdicts (stingy; ACCEPT = >=9/10; fidelity >=90% where it applies)

| Piece | R-03 | R-03B | Verdict |
|---|---|---|---|
| A1 worldgen aerial composition | 5 | **5/10** | REJECT |
| A2 ambience kit facades | 5 | **5/10** | REJECT |
| A3 lighting (golden/night) | 7 | **6/10** | REJECT |
| A4 districts + ownership tints | 6 | **4/10** | REJECT |
| A5 city life restage + density | 7 | **7/10** | REJECT |
| A6 QA fixes (park/chain/scan) | 6 | **7/10** | REJECT |
| A7 plaza (kiosk/walls) | 8 | **6/10** | REJECT |
| B8 LifeView + HUD clock chip | 3 | **9/10** | **ACCEPT** (fidelity n/a) |
| B9 ManagePanel + ledger | 5 | **7/10** | REJECT |
| B10 CityMap | 6 | **7/10** | REJECT |
| B11 Camera/Input/Settings | 1 | **5/10** | REJECT (part unjudgeable: keyboard tool dead) |
| C12 permits/chain/streak | — | **6/10** | REJECT |
| C13 rent/auctions | — | **4/10** | REJECT |
| C14 offline catch-up | — | **8/10** | REJECT |
| C15 campaigns/upgrades | — | **8/10** | REJECT |
| C16 leaderboards | — | **6/10** | REJECT |
| C17 advisor | — | **9/10** | **ACCEPT** |
| C18 hardening | — | **6/10** | REJECT |
| D19 archetype identity | — | **6/10** | REJECT |
| D20 economics uniqueness | — | **9/10** | **ACCEPT** |

## Ranked gaps per REJECT (biggest first; each with a builder-executable fix)

### C13 rent/auctions — 4/10

1. **BIGGEST: AuctionSystem never boots.** It is not in `init.server.luau` ORDER, nothing
   requires it, its remotes (`AuctionStartRequest`/`AuctionBidRequest`/`AuctionReply`/
   `AuctionSync`) never exist at runtime, and the claimed boot print is absent. Fix: add
   "AuctionSystem" to the boot ORDER (after CitySystem, before SettlementSystem), and give the
   critic a QA command (`Auction.start { blockId=..., floor=... }` / `Auction.bid`) so the flow
   is drivable end-to-end with printed escrow evidence.
2. The claimed "start+bid flow (bid 1000 wins, loser escrow released)" has no evidence path at
   all — once it boots, add a QA script that starts one auction, places two bids, settles it and
   prints the escrow movements.
3. The plaza AUCTION BOARD is a static prop — wire a ProximityPrompt on it to open the auction
   panel or remove the sign until the system exists.

### A1 worldgen aerial — 5/10

1. **BIGGEST: the horizon ring is not in any frame — the city still reads as a floating
   diorama.** Fix: place the hill/tree ring so it is visible at the aerial pose
   (636,420,508)->(336,0,208) — beyond the X>560 / Z>416 edges but inside the frame — or extend
   the canal band to the frame edge so the shoreline rim carries the edge instead.
2. The clock face is never readable (street: "small pale patch"; aerial: nothing). Fix: give the
   OldTown tower a >=4-stud white dial with dark numerals/hands and verify from BOTH poses.
3. Roof variety still collapses to 2 treatments at aerial zoom. Fix: raise the dressing contrast
   (actual roof material COLOR changes, not just tiny red bits) and verify from the aerial pose.

### A4 districts — 4/10

1. **BIGGEST: the desaturation claim is numerically false** — unowned carpets measure 0.47-0.70
   HSL saturation (target <=0.35). Fix: multiply unowned carpet/kerb RGB ~halfway toward the
   block grey and add a Lune assertion `saturation(unowned) <= 0.35` over generated colors.
2. Street names on carpets are not legible from street distance. Fix: double the TextLabel size
   again and test from the round-02 street poses.
3. The map header counts are stale vs reality (shows "1 yours - 1 business" with 4/4 owned) —
   re-sync CitySync after every QA/state change or count from the live registry.

### C12 permits/streak — 6/10

1. **BIGGEST: streak reset on a loss day has no live evidence and can't be forced** because
   demand shows ZERO price elasticity: price x1.5 -> revenue exactly x1.5, units unchanged. Fix
   the demand model so units fall with price (elasticity), THEN a max-price loss day exists and
   the ADR-007 reset is testable live.
2. Hotel unlockability was only tested at the chain-gate level (Bakery #2). Add a QA sequence
   that walks permits 2 -> Hotel place with a fresh profile and prints each gate result.
3. The upgrade rate limiter rejects at +7s/+12s despite "6 per minute" — measure and print the
   real window; the tier-3 cap could not be reached through it.

### A2 facades — 5/10

1. **BIGGEST: >=3 transcribable signs at 25 studs fails on 2 of 3 street poses** (business-row:
   1 sign; avenue-a: 0). Fix: guarantee a minimum fascia cap height and place at least 3 labeled
   facades per judged street pose; verify per-pose, not world-wide.
2. Full-facade coverage is ~15-30% of buildings (2-4 of 12-14). Fix: raise the ambience facade
   share on business-row-adjacent blocks, and give player businesses street-side facades (B21's
   own shops are blank from the street).
3. 2-band walls: absent everywhere. Fix: paint the wall band split per kit recipe and verify.

### A3 lighting — 6/10

1. **BIGGEST: golden hour does not read warm** — lit surfaces show no amber; the sun disk is
   white. Fix: tint the sun/atmosphere toward (255,190,130) at warmth~1, bias the sun elevation
   lower in the golden bucket, and JUDGE FROM THE STREET POSE, not the rig values.
2. Shadows >=2x noon still fails (shadows barely extend past footprints).
3. Technology=Future: still no observable evidence — print the actual Lighting.Technology from a
   plugin-context boot note or drop the claim.

### B11 camera/input/settings — 5/10

1. **BIGGEST: M/O/Esc could not be driven at all** (keyboard tool died mid-round — proven), so
   the map/settings/back behaviors remain unjudged; only P is proven. Fix: keep the bindings and
   add a QA-reachable input path (e.g. QACommand "Input.fire" -> api.fire(name)) so the critic
   can drive actions without OS keyboard.
2. Zoom caps 15/160, pitch 20-75 and the Scriptable-camera refusal: unverified live — add
   console evidence prints on cap/refusal and a QA hook to drive the rig.
3. The map scrim can coexist with the manage scrim (panels not exclusive) — make openPanel close
   the others.

### B9 ManagePanel — 7/10

1. **BIGGEST: the panel clips below the screen** — Manager/Quality/Campaign/Upgrades/Ledger are
   under the fold at the default window. Fix: cap the card height, keep the ScrollingFrame, and
   add a visible scroll affordance; or shrink section heights.
2. Esc-close: unverified (tool); X-click: unverified (no mouse). Add a QA `Input.fire("back")`
   and verify close via scrim state.
3. Subtitle "streak 0 -" dangles a dash — complete or drop the trailing segment.

### B10 CityMap — 7/10

1. **BIGGEST: block-click detail unverified** (no mouse tool) — the detail card shows placeholder
   "Tap a block". Add a QA command that simulates a block selection into the panel and prints the
   rendered detail text.
2. Header counts stale (1 yours/1 business vs 4/4) — re-sync on any state change.
3. Label the dock strip column in the legend so the right-edge column is not ambiguous.

### C16 leaderboards — 6/10

1. **BIGGEST: footer bug** — "YOU #1 OF 1" while 12 rows render. Fix the footer denominator.
2. The "STUDIO PREVIEW" banner the boot log promises is not in the panel — render it when
   OrderedDataStore is unavailable so the pass evidence is visible in pixels.
3. Rows are unreadable from street distance on the 3D walls — bump row text size or declare the
   panel the readable surface in the design doc.

### C18 hardening — 6/10

1. **BIGGEST: the hardening() report is not runnable by any reviewer** — expose it as a QA
   command (`QA.hardening`) that prints the {checked=11, refused=11} + burst report on demand.
2. The rate limiter's real window contradicts the advertised 6/min (refusals at +7s/+12s) —
   print the limiter state with each refusal.
3. Silent drops are good (0 console lines) but one rate-limited debug line per DISTINCT hostile
   payload would give reviewers countable evidence without flooding.

### A5 city life — 7/10

1. **BIGGEST: business-row and old-town density poses fail** (1 ped/0 cars; 1-2 peds/2 cars).
   Fix: route car loops through the business-row street and park-ring streets, and bias citizen
   walks toward owned business blocks; assert >=4 cars + >=6 peds per pose via position sampling.
2. Night citizens: 96 exist at night but only a handful read in the night street frame — cluster
   night actors near lit windows so they read at night.
3. The claimed print format says `phase day->night` — the actual two-hop format is fine, but
   update the design doc so the acceptance string matches reality.

### A6 QA fixes — 7/10

1. **BIGGEST: the boot descendant scan line for asset 203785492 is still absent** (every boot
   this round). Implement the one-time scan print and name the asset-error consumer; this boot
   the error did not fire at all — good, but unexplained.
2. Permits.set claims chain slots but Hotel placement was not walked end-to-end (see C12).
3. `QACommands.hardening()` not reachable (see C18).

### A7 plaza — 6/10

1. **BIGGEST: the kiosk/board labels are not legible** — header strips exist but no text
   transcribes. Fix: same treatment as fascia signs (bigger text, higher contrast), verified
   from the spawn pose.
2. Leaderboard rows unreadable at street distance (see C16).
3. The advisor kiosk's purpose should read at a glance ("ADVISOR" label missing).

### B8 (ACCEPT) — remaining nit

- The advisor toast renders a tofu box (missing glyph) — swap the glyph or drop it. This is the
  only thing between B8 and a clean 10.

### C14/C15 (REJECT at 8) — nits

- Offline: print the catch-up seed and per-day nets as a console evidence line during live
  settlement, not only inside the QA reply payload.
- Upgrades: verify the tier-3 cap once the rate limiter window is measured (see C12).

### D19 archetype identity — 6/10

1. **BIGGEST: the archetype is not identifiable** — no label, no fascia text, marker on one of
   three buildings. Fix: put the archetype fascia band + marker on the STREET side of every
   player business at placement (S34 already has the right idea — make it the default, not the
   exception), and label the marker ("BAKERY" on the fascia).
2. Across-archetype distinctness untested — place one each of 2-3 archetypes and shoot one row.
3. The 3-bakery family look is good — keep it; add the identity layer on top.

## Before -> after vs round-03

- Fixed and VERIFIED this round: OnClientEvent flood (8192 -> 0), clock chip countdown (dangling
  string -> honest "in 17h 59m"), park-block Business.place refusal, permit chain gate live,
  CityLife phase restage print, night readability (kept from round-03), LifeView consumer
  actually running, ambience heights now varied.
- Still NOT visible after two rounds of claims: horizon ring, canal shoreline rim, readable
  clock face, >=3 street-level readable signs per business street, warm golden cast, <=0.35
  unowned tint saturation (measured 0.47-0.70), 2-band walls, legible kiosk label.
- New regressions/gaps found this round: AuctionSystem dead code (never boots); zero price
  elasticity in the demand model (blocks the loss-day/streak-reset mechanics); leaderboard
  footer "#1 OF 1"; ManagePanel bottom clipping; advisor tofu glyph; stale map header counts;
  upgrade rate-limiter window wider than advertised.

## RESEND list (what comes back next round)

1. **C13 auctions**: boot the system, add QA drive, prove start/bid/escrow/cooldown end-to-end.
2. **A1 aerial**: horizon ring in-frame, canal rim, readable clock face, roof-contrast bump —
   re-judge blind vs mt_12 (currently ~60%).
3. **A4 districts**: numeric desaturation <=0.35 (asserted in a spec) + legible street names.
4. **A2 facades**: >=3 readable signs per judged street pose + full-facade coverage bump.
5. **A3 lighting**: warm golden cast + long shadows, judged from pixels.
6. **C12**: demand elasticity (or another loss lever) -> live streak-reset evidence.
7. **B9/B10/B11**: panel clipping, block-click via QA hook, Input.fire QA hook so M/O/Esc/caps
   become judgeable.
8. **D19**: street-side archetype identity (fascia label + marker on every player business).
9. **C16**: footer fix + STUDIO PREVIEW banner.
10. **A6**: the 203785492 boot scan line.

## Evidence index

- `shots/` — 18 after-* captures (day 12 aerial/streets, golden 17:00, night 22:00, docks, plaza,
  UI manage/map/settings, 3-bakery rows both sides)
- `ab/` — 4 blind pairs + `KEY_after_judging.txt` (written after judging)
- `logs/` — `console-boot.txt` (fresh boot incl. canary + controller line), `qa-transcript.txt`
  (full QA flow), `runtime-state-finding.md` (sandbox isolation + retracted profile allegation),
  `vision-audit-reports.txt` (per-shot audits)
- `data/` — `qa-state.json` (state dump, settlements, charm table, lighting probes, carpet
  saturations, CityLife counts, fuzz results), `scores.json` (score table, machine-readable)
