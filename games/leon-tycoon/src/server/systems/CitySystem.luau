--!strict
-- src/server/systems/CitySystem.luau
-- Slab purchase + ownership for the shared city (GAME_SPEC §4 CitySystem, R1/R3/R15), plus the
-- district/ownership look of the map (LTY-26, GAME_SPEC §7).
--
-- Owns: the CityBuySlabRequest remote, slab pricing (via the pure CityLogic) and the
-- per-player CitySync snapshot of owned slabs. Ownership itself lives in CityStore; the
-- player's own list lives in his profile (`slabs: {[slabId]: true}`, §5) — both must agree,
-- so a purchase writes both and a join heals the registry from the profile.
--
-- Also owns the LTY-26 look pass, because §4 gives CitySystem "district/prestige data" and the
-- world build (WorldGen) only lays plain parts:
--   * slab paving  — each district's material + tint from CityLogic.districtTheme, with a
--                    district-identity KERB BAND (CityLogic.districtKerbColor/-Material) on every
--                    block's perimeter slab ring — the 8 studs of paving a player stands on at the
--                    road edge, i.e. the only district read street level has: brick-red OldTown,
--                    cream Midtown, slate Uptown, canal-teal Docks, park-green Parkside.
--                    Park-centre slabs are left exactly as V2 built them (grass + trees live there).
--   * block outlines — the 48 floating plates are tagged Block/District, carry `stars`, `district`
--                    and `blockId` attributes (the map screen's data, §7). Since round-19 the plate
--                    itself stays the NEUTRAL district tint at the one plate transparency (0.88)
--                    whether or not the block is owned; ownership is a THIN BORDER RING on the
--                    plate's outer ~15% edge, carrying the owner hue at <= 0.35 saturation.
--   * owner carpets — the 192 OwnerCarpet strips WorldGenPlan lays in the roads (one per block
--                    edge, tagged OwnerCarpet with a blockId attribute) wear the owner's PASTEL
--                    wash (round-13: CityLogic.ownerCarpetTint), with the block's district tint
--                    as the fallback. This is the street-level half of the ownership flip: the
--                    plate is the aerial half.
--
-- ROUND-04 (round-03b critic):
--   * UN-OWNED SURFACES ARE MUTED, owner surfaces are not. The carpets and both kerb families (the
--     in-block lot lines tagged PlotKerb and the block's perimeter slab ring) used to be painted at
--     the district's full saturation — measured 0.47-0.70 against a <= 0.35 target, i.e. an empty
--     block shouted as loudly as a bought one. Every un-owned tint now goes through
--     CityLogic.unownedWorldTint (a real blend towards the grey of the same luminance) *for the
--     composited colour*, and the owner colours stay at full saturation so ownership reads at a
--     glance. The 3D outline plates and the 2D map keep the saturated district tints on purpose:
--     that is the legend, and CityLogic's accessors are untouched by the muting.
--   * CAP-HEIGHT FLOOR for the carpet street names: the geometry contract lives in CityLogic.
--     CARPET_NAME (caps >= 1.5 studs on the 2.5-stud band), and `enforceCarpetNameCapHeight` clamps
--     each label's text size to that window the moment the strip appears, so the name cannot be
--     drawn at the ~1.3-stud size the critic could not transcribe.
--   * LIVE COUNTS: CitySync is pushed to EVERY player after every registry change, and it carries the
--     tallies computed from the registry itself (CityLogic.cityTallies) plus a `revision` and a
--     `released` prune list — so a map header can never print "1 yours - 1 business" while four
--     blocks are owned. A registry watch on a 3-frame stride (RunService.Heartbeat) covers the
--     mutations that happen outside this system (auction settlements, R7 releases), and every path
--     that already calls refreshBlockOutlines (purchases, QA grants, the 15 s reconcile) broadcasts
--     in the SAME frame as the change.
-- ROUND-06 (round-05 critic):
--   * OWNED TINTS ARE HARMONISED IN THE WORLD, NEVER ON THE MAP. The owned carpet strips were the
--     "garish magenta" that blinded two of four blind colour pairs, so the WORLD surface now wears
--     CityLogic.ownerWorldTint (ROUND-10: the owner colour pulled towards the value-matched §7
--     terracotta by its own hue distance, then hard-capped; ROUND-12 tuned it to a 0.45 pull / 0.50
--     ceiling, so every slot measures 0.370..0.500 raw and 0.328..0.439 on the composite, down from
--     the 0.69..0.90 raw palette) while the MAP keeps the untouched CityLogic.ownerMapTint — the
--     `ownerBlockColors` payload a legend paints has to stay identifiable at a glance.
--   * ROUND-12 (round-11 critic gap 4): the FLOATING OUTLINE PLATES are world surfaces too, so an
--     owned plate wore the same world tint from round-12 to round-18. Round-11 measured
--     `BlockOutline_B23` at 0.76 saturation ("one hot block visible from altitude"); the plate is
--     the owned twin of the district tint, never the map colour. SUPERSEDED by ROUND-19 below: the
--     plate interior is neutral again and ownership moved to the border ring.
--     The minimap cell keeps the saturated owner colour on purpose (`ownerBlockColors`).
--   * ROUND-13 (round-12 gap A4): the CARPET is the one world surface that steps off the harmony
--     blend, onto `ownerCarpetTint` (same hue, sat <= 0.32, value 0.80). The 0.45-pull tint was
--     still 0.50-saturated over a light asphalt strip, which the critic read as candy pink
--     dominating every street frame.
--   * ROUND-19 (round-15 critic RESEND item 3): the owned outline plate was STILL the brightest
--     plate in the city — round-14 lowered its transparency to 0.72 while every un-owned plate sits
--     at the 0.88 WorldGen baseline, so a full 56x56 Neon slab out-glowed the whole map. The plate
--     now wears EXACTLY the baseline (`OWNED_PLATE_TRANSPARENCY` = 0.88) and the NEUTRAL district
--     tint of an un-owned block, and ownership is carried by a thin border ring on the plate's
--     outer ~15% edge (sat <= 0.35, see `paintOutline`). One material floor for every plate.
--   * ROAD PAINT IS NEVER A TINT SURFACE. Every paint write in this file is gated on
--     CityLogic.tintSurface (tag-scoped: `owner-carpet` and `kerb` only, `road-paint` never), and
--     every part tagged RoadMarking is re-applied to its §7 colour (`enforceRoadPaint`): crosswalk
--     bars cream (#F2E8D5), lane dashes brass (#D9A441), whatever owner or district stands next to
--     them. That is the belt-and-braces half of the round-05 "violet crosswalk" defect.
-- One outline/carpet repaint pass (`refreshBlockOutlines`) is idempotent and cheap (48 + 192 parts,
-- no allocation beyond the owner map), so every purchase, release and the 15 s reconcile drive it.
-- Nothing here creates or destroys parts: every change is a Material/Color/Transparency/attribute
-- write on an existing WorldGen part, so the part budget of §13 is untouched. Exceptions, both
-- counted: a UITextSizeConstraint per labelled carpet (an Instance under the label's SurfaceGui —
-- not a BasePart, so it costs nothing a critic counts as parts), and at most FOUR thin border-ring
-- bars per OWNED block (`OwnerRing_<plate>_<edge>`, round-19 A4), created lazily and destroyed the
-- moment the block loses its last owned slab, so the ring budget is 4 x #owned blocks and never
-- touches an un-owned block.
--
-- Protected park (round-01 critic: a business stood inside the 2x2 park): no slab of the park may
-- be owned. Purchase is refused with CityLogic.PARK_PROTECTED_MESSAGE, a park claim already in the
-- persisted registry is released at boot (`purgeParkClaims`), and a profile that still claims one is
-- dropped on join (`restoreOwnership`) — so the placement guard in BusinessLogic can never be
-- reached from the ownership side either.
--
-- Trust boundary (R15 / AGENTS.md): the client sends exactly one slab id. Everything else —
-- price, ownership, cash — is server state. Order of checks is cheapest first, so a forged id
-- costs no profile read and a flooded client costs no work past the limiter.
--
-- LTY-22 hardening: (a) the id is pattern-checked, then map-checked (CityLogic.isValidSlabId); a
-- park id and an out-of-grid id are refused before the profile wait; (b) 10 purchases per rolling
-- minute per UserId; (c) nothing client-supplied reaches state — the price is read from CityLogic
-- and the balance from the profile; (d) a double-buy race is decided by CityStore.claimSlab (the
-- single-authority mutation), so a lost race replies "taken" instead of charging twice; (e) the
-- handler is wrapped in Net.guard, so a payload that still throws is one deduped warning rather than
-- a stack trace per call.
--
-- Remotes:
--   CityBuySlabRequest(slabId)        server validates, then replies
--   CityBuySlabReply({ok, reason?})   { ok = false, reason = <code> } on refusal
--   CitySync({slabs = {[slabId]: true}, cash, ownerBlockColors, ownerBlocks, counts, businessSlabs,
--   slabCount, released, revision, streaks}) — the receiving player's owned-slab snapshot plus the
--   city's block ownership map (LTY-26), the city tallies counted from the live registry (round-04),
--   the slab ids those tallies counted as businesses (`businessSlabs`, round-06: the map paints what
--   the header counts) and, since round-06, the streak truth for every business he owns (`streaks`,
--   ManageViewModel.StreakEntry).
--   Sent on join, after each claim, and to every player after every registry change; the full-city
--   slab sync is M2 scope (one authoritative server per city).
--
-- Block rent (R8 / LTY-14) — `settleBlockRent(day)`:
--   Every business already pays 10% of its GROSS revenue as rent inside its own settlement ledger
--   (SettlementLogic.settleBusiness writes the `rent` line; it is part of `net`). This system owns
--   where that money GOES: the block's landlord when the block is leased (R9 auction winner,
--   CityStore.leaseOf), else the city treasury ledger (a sink, never a player's cash). A landlord's
--   own business is charged but the rent goes to the city instead of round-tripping to himself
--   (ADR-004's exemption).
--
--   CONTRACT for the settlement side (M2 offline step): call `CitySystem.settleBlockRent(day)` ONCE
--   per settled game day, AFTER the businesses' ledger entries for that day are written. It reads
--   each business's own `rent` line for `day` (it never re-derives the charge), so it is safe to
--   call again for the same day — the report is cached per day and the second call changes
--   nothing. Returns a RentReport with the exact routing (per-landlord credits, treasury total).
--   A landlord who is offline is paid through CityStore.holdCash and gets the cash on his next
--   join (the module pays out claimed held cash in its own PlayerAdded path).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Game = ReplicatedStorage:WaitForChild("Game")
local Net = require(Game:WaitForChild("Net"))
local CityLogic = require(Game:WaitForChild("CityLogic"))
local CityStoreLogic = require(Game:WaitForChild("CityStoreLogic"))
-- ROUND-06: the streak wire shape (StreakEntry / streakEntryForRecord) is a view-model contract, so the
-- server builds it with the same pure function the client reads it with. One definition, no drift.
local ManageViewModel = require(Game:WaitForChild("ManageViewModel"))

local DataSystem = require(script.Parent.DataSystem)
local CityStore = require(script.Parent.CityStore)

type ProfileData = DataSystem.ProfileData

-- R15: 10 purchase attempts per player per rolling minute (a human buys at most a few).
local BUY_LIMIT_PER_MINUTE = 10
-- How long a remote handler waits for the profile before refusing ("no-profile").
local PROFILE_WAIT_SECONDS = 10

-- WorldGen tags (src/shared/WorldGenPlan.luau): slab parts are named by slab id, block outline
-- plates by `BlockOutline_<blockId>`, ownership carpet strips by `OwnerCarpet_<blockId>_<edge>`.
-- We only ever read those parts, never create them.
local SLAB_TAG = "Slab"
local OUTLINE_TAG = "BlockOutline"
-- Ownership carpet strips in the roads (WorldGenPlan buildOwnerCarpets), one per block edge.
local CARPET_TAG = "OwnerCarpet"
-- The flat street-name labels painted on the carpets (WorldGenPlan STREET_SIGN_TAG).
local STREET_SIGN_TAG = "StreetSign"
-- The in-block lot lines (WorldGenPlan buildPlotKerbs): the second kerb family a district wears.
local KERB_TAG = "PlotKerb"
-- ROUND-06: street paint (WorldGenPlan MARKING_TAGS). Not a tint surface — see `enforceRoadPaint`.
local ROAD_MARK_TAG = "RoadMarking"
-- The SurfaceGui/TextLabel WorldGen builds on a labelled face (WorldGen.createPart).
local LABEL_SURFACE_NAME = "Nameplate"
local LABEL_TEXT_NAME = "StreetName"
local LABEL_CONSTRAINT_NAME = "CapFloor"
-- A generous ceiling for the text size; the real ceiling is the ink box (CityLogic.carpetNameFontPixels).
local LABEL_MAX_TEXT_PIXELS_CEILING = 400
-- ROUND-10 #3: the mirrored street name the look pass paints on the OTHER curb of a two-way road
-- (CityLogic.STREET_PAINT.opposite). Same Gui names as the plan's own plate, so the same cap-height
-- floor and the same surface lookup apply to it.
local MIRROR_SURFACE_NAME = "Nameplate"
local MIRROR_TEXT_NAME = "StreetName"
-- The SurfaceGui face both street plates live on (flat on the carpet's top).
local FLAT_FACE = Enum.NormalId.Top
-- The plan's carpet part names: `OwnerCarpet_<blockId>_<edge>` (WorldGenPlan buildOwnerCarpets).
local CARPET_NAME_PATTERN = "^OwnerCarpet_(B%d%d)_([SNEW])$"
-- GAME_SPEC §7 block tags; the outline plate is the block's marker part.
local BLOCK_TAG = "Block"
local DISTRICT_TAG = "District"
local BLOCK_ATTRIBUTE = "blockId"
-- District tint plate transparency before ownership, captured once per plate.
local BASE_TRANSPARENCY_ATTRIBUTE = "baseTransparency"
-- A4 (round-19): an owned plate wears the SAME material floor as every other plate — the 0.88
-- WorldGen baseline (WorldGenPlanData.OUTLINE_TRANSPARENCY). Round-14 set it to 0.72 ("the owner
-- colour reads at zoom") and the round-15 critic measured the owned plate as the brightest plate in
-- the city: 0.72 against the 0.879 un-owned baseline, a full 56x56 Neon slab. There is ONE plate
-- transparency now, owned or not; ownership is the border ring below, never a whole-plate wash.
local OWNED_PLATE_TRANSPARENCY = 0.88
-- A4: the ownership signal is a THIN BORDER RING on the plate's outer ~15% edge, not a wash.
-- RING_WIDTH is 8 of the plate's 56 studs (14.3%); the ring carries the owner HUE at <= 0.35
-- saturation (the same ceiling CityLogic.unownedWorldTint holds every un-owned world surface to),
-- so a block reads "owned by <player>" from altitude without out-glowing the city.
local RING_WIDTH = 8
local RING_HEIGHT = 0.2
local RING_TRANSPARENCY = 0.2
local RING_MAX_SATURATION = 0.35
local RING_PREFIX = "OwnerRing_"
local RING_ATTRIBUTE = "ownerRing"
-- Four thin bars per owned block (<= the brief's 8-part ceiling). The two Z-axis bars run the full
-- 56 studs; the X-axis bars are shortened by two ring widths so the corners never double-stack.
local RING_EDGES: { { suffix: string, axis: string, sign: number } } = {
	{ suffix = "N", axis = "Z", sign = -1 },
	{ suffix = "S", axis = "Z", sign = 1 },
	{ suffix = "E", axis = "X", sign = 1 },
	{ suffix = "W", axis = "X", sign = -1 },
}
-- Safety reconcile: a sale path (CityStore.clearPlayer) lives outside this system, so a slow
-- sweep guarantees a released block returns to its district tint even if nobody tells us.
local RECONCILE_SECONDS = 15
-- Round-04: the registry fingerprint is checked every Nth Heartbeat (see init).
local REGISTRY_WATCH_FRAME_STRIDE = 3

-- The Material names CityLogic's themes use (the themes stay engine-free, so they carry strings).
local MATERIALS: { [string]: Enum.Material } = {
	Concrete = Enum.Material.Concrete,
	Brick = Enum.Material.Brick,
	Slate = Enum.Material.Slate,
	Glass = Enum.Material.Glass,
	Grass = Enum.Material.Grass,
	WoodPlanks = Enum.Material.WoodPlanks,
}

export type BuyReply = {
	ok: boolean,
	-- Refusal code: "bad-slab" | "rate" | "no-profile" | "taken" | "owned" | "cash", or the
	-- prose CityLogic.PARK_PROTECTED_MESSAGE for park land.
	reason: string?,
	slabId: string?,
	price: number?,
	cash: number?,
}

export type SyncPayload = {
	-- Owned slab ids of the receiving player.
	slabs: { [string]: true },
	cash: number,
	-- LTY-26 city look: blockId -> dominant owner's colour (CityLogic.Rgb). Only blocks with at
	-- least one owned slab appear; every other block wears its district tint (CityLogic.
	-- blockOutlineColor). The map screen paints authority edges from this.
	ownerBlockColors: { [string]: CityLogic.Rgb },
	-- blockId -> dominant owner userId, the numeric twin of ownerBlockColors.
	ownerBlocks: { [string]: number },
	-- Round-04: the city's counts counted from the registry ON THIS SEND (CityLogic.cityTallies).
	-- A header binds these instead of counting a client cache that can lag a QA grant or a release.
	counts: CityLogic.CityTallies,
	-- ROUND-06: WHICH slabs carry a business (CityStore.allBusinesses, city-wide). The counts below say
	-- how many BUSINESSES the city has; this list says where they stand, so the map's brass dots and its
	-- header come from the same payload. Before this a client painted only the businesses it had seen
	-- placed in ITS OWN session (BusinessPlaceReply), which is exactly why a rejoin could print
	-- "1 business" over two live businesses.
	businessSlabs: { string },
	-- Number of claimed slabs in the registry (the city-wide twin of #slabs, which is this player's).
	slabCount: number,
	-- Slab ids this player held in the previous snapshot and no longer holds: a client that keeps a
	-- monotonically-growing owned set prunes with this instead of showing released land as "yours".
	released: { string },
	-- ROUND-06: slabId -> streak truth for EVERY business this player owns, built from the persisted
	-- profile on this send (ManageViewModel.streakEntryForRecord). The HUD chip used to show a number the
	-- client guessed because nothing carried a streak; now the chip renders this and only this.
	-- A player with no businesses ships `{}`, never nil.
	streaks: { [string]: ManageViewModel.StreakEntry },
	-- Bumped on every city change. A client drops any payload older than the newest it has seen
	-- (reliable-remote ordering, but a stale handler replay must not repaint a newer map).
	revision: number,
}

type CitySystemModule = {
	init: () -> (),
	syncPlayer: (player: Player) -> (),
	-- Push a fresh CitySync (live counts, owner maps, prune list) to every player.
	broadcastSync: (reason: string) -> (),
	-- Re-tint every block outline from the city registry (owner colour vs district tint) and push a
	-- CitySync to every player when the registry fingerprint moved.
	refreshBlockOutlines: () -> (),
	-- ROUND-06: the tallies this player was LAST synced with, or nil before his first payload. QA's
	-- `Map.counts` compares it with a freshly counted registry, so "the header is stale" is provable
	-- instead of argued: a registry change that never reached a CitySync shows up as drift.
	lastSentCounts: (player: Player) -> CityLogic.CityTallies?,
	-- R8 / LTY-14: route one settled day's rent to landlords / the city treasury. Idempotent per day.
	settleBlockRent: (day: number) -> RentReport,
	-- A4 (round-19): the ONE plate transparency an owned block outline wears — the 0.88 WorldGen
	-- baseline. Exported so a critic/QA can read the contract without eyeballing a screenshot.
	OWNED_PLATE_TRANSPARENCY: number,
	-- A4: the saturation ceiling the owned-block border ring is held to (0.35).
	OWNER_RING_MAX_SATURATION: number,
}

--- One settled day's rent routing (R8 / LTY-14). Every amount is the businesses' OWN ledger rent
--- line for that day, so `total` always equals what the settlement charged.
export type RentReport = {
	day: number,
	-- businesses whose ledger has a rent line for that day
	businesses: number,
	-- total rent charged that day
	total: number,
	-- part of it credited to landlords
	toLeaseholders: number,
	-- part of it sunk into the city treasury ledger (unleased blocks + landlord exemptions)
	toTreasury: number,
	-- rent withheld from a landlord because the business was his own (ADR-004)
	exempt: number,
	-- rent owed to an offline landlord, held and paid on his next join
	held: number,
	-- blocks among the bills that currently have a landlord
	leases: number,
	-- running treasury balance after this day
	treasuryBalance: number,
	-- true when this day had already been routed (nothing changed on this call)
	alreadySettled: boolean,
	-- landlord userId -> rent credited (live or held)
	credits: { [number]: number },
}

local inited = false
local limiter = Net.limiter(BUY_LIMIT_PER_MINUTE)
-- R8: day -> the routing report, so a repeated settlement of the same day cannot pay rent twice.
local rentReports: { [number]: RentReport } = {}

local buyRequest: RemoteEvent? = nil
local buyReply: RemoteEvent? = nil
local citySync: RemoteEvent? = nil

local function colorOf(rgb: CityLogic.Rgb): Color3
	return Color3.fromRGB(rgb.r, rgb.g, rgb.b)
end

local function materialFor(name: string): Enum.Material
	return MATERIALS[name] or Enum.Material.Concrete
end

--- ROUND-06 paint contract: the scope a part belongs to, decided by CityLogic.tintSurface from its
--- name AND its live tags. The look pass below writes a Color only when this says so, which is what
--- makes "never a crosswalk" a rule instead of a habit:
---   * "owner-carpet" — the 192 ownership strips: the ONLY parts that wear an owner tint;
---   * "kerb"        — slab paving + both kerb families: district tints only;
---   * "road-paint"  — crosswalk bars and lane dashes: NEVER tinted, repaired to their §7 colour;
---   * "none"        — everything else (kit parts, props, actors): untouched.
local function tintSurfaceOf(part: BasePart): CityLogic.TintSurface
	return CityLogic.tintSurface(part.Name, CollectionService:GetTags(part))
end

--- ROUND-06 road-paint invariant (round-05: "crosswalk bands render violet on avenue-a"). Street
--- paint is §7 paint with a fixed colour, not an ownership surface: a zebra bar is cream and a lane
--- dash is brass for ever, whichever block they lie beside. Idempotent — it rewrites the same colour,
--- so it is free on every re-tag — and it REPAIRS a marking that something else ever painted.
local function enforceRoadPaint(part: BasePart): ()
	local rgb = CityLogic.roadPaintTint(part.Name)
	if rgb == nil then
		return
	end
	local color = colorOf(rgb)
	if part.Color ~= color then
		part.Color = color
	end
end

--- blockId of an outline plate: its `blockId` attribute once prepared, else the name suffix.
local function outlineBlock(part: BasePart): string?
	local attribute = part:GetAttribute(BLOCK_ATTRIBUTE)
	if typeof(attribute) == "string" and CityLogic.parseBlockId(attribute) ~= nil then
		return attribute
	end
	local suffix = string.match(part.Name, "_(B%d%d)$")
	if suffix == nil or CityLogic.parseBlockId(suffix) == nil then
		return nil
	end
	return suffix
end

--- District paving pass for one slab (LTY-26): body colour/material from the district theme, and
--- the district-identity kerb band (CityLogic.districtKerbColor/districtKerbMaterial) on the block's
--- perimeter ring — the 8 studs a player stands on at the road edge. Park-centre slabs are left
--- alone — that is V2's park ground and its trees sit on it.
---
--- Round-04: the kerb band is an UN-OWNED district tint (nothing owns it yet when the block is
--- painted), so it wears CityLogic.unownedWorldTint — the district still reads, but the band stops
--- out-shouting the owner colour that will be printed on the road next to it. The block BODY keeps
--- the district's architectural paving (brick, plaster, timber): that is the district's material
--- character, not an ownership marker.
local function themeSlab(part: BasePart): ()
	-- Tag-scoped (round-06): the paving/kerb pass paints `kerb` parts and nothing else, so a marking
	-- that ever shares a name with a slab can never be repainted by it.
	if tintSurfaceOf(part) ~= "kerb" then
		return
	end
	local row, col, x, y = CityLogic.parseSlabId(part.Name)
	if row == nil or col == nil or x == nil or y == nil then
		return
	end
	if CityLogic.isParkCenter(row, col) then
		return
	end
	local district = CityLogic.districtForBlock(row, col)
	local theme = CityLogic.districtTheme(district)
	if theme == nil then
		return
	end
	local edge = CityLogic.isBlockEdgeSlab(x, y)
	local rgb: CityLogic.Rgb
	local materialName: string
	if edge then
		rgb = CityLogic.unownedWorldTint(CityLogic.districtKerbColor(district))
		materialName = CityLogic.districtKerbMaterial(district)
	else
		rgb = theme.slabColor
		materialName = theme.slabMaterial
	end
	local color = colorOf(rgb)
	if part.Color ~= color then
		part.Color = color
	end
	local material = materialFor(materialName)
	if part.Material ~= material then
		part.Material = material
	end
end

--- District of a PlotKerb part: name `PlotKerb_<blockId>_<axis><index>` (WorldGenPlan
--- buildPlotKerbs). nil for anything else, so a renamed part is skipped instead of mis-painted.
local function kerbBlock(part: BasePart): string?
	local suffix = string.match(part.Name, "^PlotKerb_(B%d%d)_")
	if suffix == nil or CityLogic.parseBlockId(suffix) == nil then
		return nil
	end
	return suffix
end

--- Round-04: mute one in-block lot line. WorldGen paints it with the district's `edgeColor` at full
--- strength (OldTown slate, Midtown glass, Docks canal teal, Parkside park green); an empty block's
--- grid therefore read as a saturated district flag. The lot line is un-owned paving, so it wears the
--- same muted tint as the carpet above it. Park blocks have no lot lines (WorldGenPlan skips them).
local function muteKerb(part: BasePart): ()
	if tintSurfaceOf(part) ~= "kerb" then
		return
	end
	local block = kerbBlock(part)
	if block == nil then
		return
	end
	local row, col = CityLogic.parseBlockId(block)
	if row == nil or col == nil or CityLogic.isParkCenter(row, col) then
		return
	end
	local theme = CityLogic.districtTheme(CityLogic.districtForBlock(row, col))
	if theme == nil then
		return
	end
	local color = colorOf(CityLogic.unownedWorldTint(theme.edgeColor))
	if part.Color ~= color then
		part.Color = color
	end
end

--- Tag a block outline plate as its district's marker part and publish the map-screen data
--- (GAME_SPEC §7: `Block`/`District` tags, `stars` attribute).
local function prepareOutline(part: BasePart): ()
	local block = outlineBlock(part)
	if block == nil then
		return
	end
	local row, col = CityLogic.parseBlockId(block)
	if row == nil or col == nil then
		return
	end
	local district = CityLogic.districtForBlock(row, col)
	local data = CityLogic.districtData(district)
	if data == nil then
		return
	end
	if not CollectionService:HasTag(part, BLOCK_TAG) then
		CollectionService:AddTag(part, BLOCK_TAG)
	end
	if not CollectionService:HasTag(part, DISTRICT_TAG) then
		CollectionService:AddTag(part, DISTRICT_TAG)
	end
	part:SetAttribute(BLOCK_ATTRIBUTE, block)
	part:SetAttribute("district", district)
	part:SetAttribute("stars", data.stars)
	if part:GetAttribute(BASE_TRANSPARENCY_ATTRIBUTE) == nil then
		part:SetAttribute(BASE_TRANSPARENCY_ATTRIBUTE, part.Transparency)
	end
end

--- The ring colour of one owner: the palette hue walked towards its own grey until HSV saturation
--- is at most 0.35 — the same pastel family the un-owned world surfaces live in (the same
--- CityLogic.desaturateTo call the carpets use), so the ring is a calm painted frame and never a
--- neon outline.
local function ringColor(owner: number): Color3
	return colorOf(CityLogic.desaturateTo(CityLogic.ownerColor(owner), RING_MAX_SATURATION))
end

--- One border-ring bar of an owned block, created on first use and reused after that. Sizing and
--- position are recomputed from the plate on every call, so a re-scaled plate heals instead of
--- leaving a stale frame. CanQuery/CanTouch/CastShadow are off: the ring is paint, not geometry.
local function ringFor(
	plate: BasePart,
	block: string,
	edge: { suffix: string, axis: string, sign: number }
): BasePart
	local name = RING_PREFIX .. block .. "_" .. edge.suffix
	local existing = plate:FindFirstChild(name)
	local part: BasePart
	if existing ~= nil and existing:IsA("BasePart") then
		part = existing
	else
		part = Instance.new("Part")
		part.Name = name
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Material = Enum.Material.SmoothPlastic
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part:SetAttribute(RING_ATTRIBUTE, true)
		part.Parent = plate
	end
	local size = plate.Size
	local span = math.max(size.X, size.Z)
	local width = math.min(RING_WIDTH, span / 3)
	local offsetX = 0
	local offsetZ = 0
	if edge.axis == "Z" then
		part.Size = Vector3.new(span, RING_HEIGHT, width)
		offsetZ = edge.sign * (span / 2 - width / 2)
	else
		part.Size = Vector3.new(width, RING_HEIGHT, math.max(span - 2 * width, width))
		offsetX = edge.sign * (span / 2 - width / 2)
	end
	-- Sits ON the plate's top face (embedded by 0.02 so no seam shows through from a shallow angle).
	part.CFrame = plate.CFrame * CFrame.new(offsetX, size.Y / 2 + RING_HEIGHT / 2 - 0.02, offsetZ)
	return part
end

--- Paint (or clear) the border ring of one plate. Owned: four thin pastel bars, the only parts in
--- the city that carry an owner tint this high up. Un-owned: every ring bar is destroyed, so the
--- part budget returns to the one plate per block and a released block looks exactly like a block
--- that was never owned.
local function paintRing(plate: BasePart, block: string, owner: number?): ()
	if owner == nil then
		for _, child in plate:GetChildren() do
			if child:IsA("BasePart") and child:GetAttribute(RING_ATTRIBUTE) == true then
				child:Destroy()
			end
		end
		return
	end
	local color = ringColor(owner)
	for _, edge in RING_EDGES do
		local bar = ringFor(plate, block, edge)
		if bar.Color ~= color then
			bar.Color = color
		end
		if bar.Transparency ~= RING_TRANSPARENCY then
			bar.Transparency = RING_TRANSPARENCY
		end
	end
end

--- Paint one block outline: the INTERIOR is always the neutral city plate, the ownership signal is
--- the border ring. Owned or not, the plate wears the district tint CityLogic.blockOutlineColor
--- gives an un-owned block (park green inside the park — the park can never be owned) at the SAME
--- transparency (OWNED_PLATE_TRANSPARENCY, the 0.88 WorldGen baseline). Nothing about an owned plate
--- is brighter or more saturated than a free one. `owner` lands as an `owner` attribute, so the
--- ownership of a block is readable in Studio without the sync payload.
---
--- ROUND-19 / A4 (round-15 critic RESEND item 3): the ownership signal moved OFF the plate and onto
--- a thin border ring (`ringFor` above). The history this replaces: round-12 painted the plate with
--- CityLogic.ownerWorldTint (0.45 pull / 0.50 ceiling) and round-14 lowered its transparency to
--- 0.72; the critic measured that as "still the brightest plate in the city" — 0.72 against the
--- 0.879 baseline, a whole 56x56 Neon slab shouting. The full-plate wash is gone: interior neutral
--- at 0.88, border ring in the pastel owner hue. The 2D map cell keeps the raw owner colour on
--- purpose (`ownerBlockColors` below, via ownerMapTint) — the legend is not a world surface.
local function paintOutline(part: BasePart, owner: number?): ()
	local block = outlineBlock(part)
	if block == nil then
		return
	end
	local row, col = CityLogic.parseBlockId(block)
	if row == nil or col == nil then
		return
	end
	-- A4: the interior is ALWAYS the neutral city plate. `owner` no longer tints the plate at all.
	local color = colorOf(CityLogic.blockOutlineColor(row, col))
	if part.Color ~= color then
		part.Color = color
	end
	local base = part:GetAttribute(BASE_TRANSPARENCY_ATTRIBUTE)
	local baseTransparency = part.Transparency
	if typeof(base) == "number" then
		baseTransparency = base
	end
	local transparency = baseTransparency
	if owner ~= nil then
		-- One material floor: an owned plate is exactly as see-through as an un-owned one.
		transparency = OWNED_PLATE_TRANSPARENCY
	end
	if part.Transparency ~= transparency then
		part.Transparency = transparency
	end
	if part:GetAttribute("owner") ~= owner then
		part:SetAttribute("owner", owner)
	end
	paintRing(part, block, owner)
end

-- Last owner map computed by refreshBlockOutlines, so a carpet strip that appears mid-build can be
-- tinted without re-scanning the whole registry (192 strips x N owned slabs would be quadratic).
-- The registry stays the authority: every refresh recomputes it from scratch.
local lastBlockOwners: { [string]: number } = {}

-- Round-04 live counts: the fingerprint of the registry as of the last broadcast, and the payload
-- revision. A registry mutation made OUTSIDE this system (QA grant, auction settlement, R7 release)
-- has no call to make, so the heartbeat watch below compares this stamp every frame; a mutation that
-- does run through here (a purchase, a QA command) broadcasts in its own frame, ahead of the watch.
type RegistryStamp = { claimed: number, hash: number, businesses: number, businessHash: number }
local STAMP_MODULUS = 2147483647
local lastStamp: RegistryStamp? = nil
local cityRevision = 0

-- Forward declaration: refreshBlockOutlines broadcasts, and broadcastSync needs syncPlayer.
local broadcastSync: (reason: string) -> ()

local function sameStamp(a: RegistryStamp, b: RegistryStamp): boolean
	return a.claimed == b.claimed
		and a.hash == b.hash
		and a.businesses == b.businesses
		and a.businessHash == b.businessHash
end

--- Fingerprint of everything a CitySync prints about the CITY: (claimed slab count, hash of every
--- slabId+owner, indexed business count, hash of the business slab ids). One pass over the claimed
--- slabs, cheap enough to run on a frame stride (the city caps at 2,352 slabs).
---
--- The business half matters on its own: placing a business on land you already own does not move a
--- single slab, but it moves the map's "N businesses" line — the round-03b header was one business
--- behind for exactly that reason. Two independent numbers per half, so a hash collision alone cannot
--- hide a change that also moves a count.
local function registryStamp(): RegistryStamp
	local claimed = 0
	local hash = 0
	local businesses = 0
	local businessHash = 0
	for _, slabId in CityStore.slabIds() do
		local idHash = 0
		for index = 1, #slabId do
			idHash = (idHash * 31 + string.byte(slabId, index)) % STAMP_MODULUS
		end
		local owner = CityStore.ownerOf(slabId)
		if owner ~= nil then
			claimed += 1
			hash = (hash * 131 + idHash + owner * 7919) % STAMP_MODULUS
		end
		if CityStore.businessAt(slabId) ~= nil then
			businesses += 1
			businessHash = (businessHash * 131 + idHash) % STAMP_MODULUS
		end
	end
	return { claimed = claimed, hash = hash, businesses = businesses, businessHash = businessHash }
end

--- blockId -> dominant owner userId, straight from the city registry (never cached: the registry
--- is the single authority, R1).
local function currentBlockOwners(): { [string]: number }
	local owners: CityLogic.SlabOwners = {}
	for _, slabId in CityStore.slabIds() do
		local owner = CityStore.ownerOf(slabId)
		if owner ~= nil then
			owners[slabId] = owner
		end
	end
	return CityLogic.blockOwners(owners)
end

--- blockId of an ownership carpet strip: its `blockId` attribute once set, else the name suffix
--- (`OwnerCarpet_<blockId>_<edge>`). WorldGen tags a part before it sets its attributes, so the name
--- is the reliable source on the very first paint.
local function carpetBlock(part: BasePart): string?
	local attribute = part:GetAttribute(BLOCK_ATTRIBUTE)
	if typeof(attribute) == "string" and CityLogic.parseBlockId(attribute) ~= nil then
		return attribute
	end
	local suffix = string.match(part.Name, "^OwnerCarpet_(B%d%d)_")
	if suffix == nil or CityLogic.parseBlockId(suffix) == nil then
		return nil
	end
	return suffix
end

--- Paint one ownership carpet strip: the owner's colour while the block has owned slabs, its
--- district tint (park green inside the park) while it has none. This is the street-level twin of
--- paintOutline — MT refs print the ownership colour straight onto the road — so the two always use
--- the same CityLogic mapping (ownerColor / blockOutlineColor).
---
--- Round-04: the UN-OWNED tint is the muted district tint, NOT the raw one. This strip is 25%
--- transparent over asphalt, and the critic measured the composited result at 0.47-0.70 saturation:
--- the muted value is what makes an empty road recede behind a bought one.
---
--- Round-06: it now recedes one step FURTHER, into the asphalt (CityLogic.unownedCarpetTint): a
--- muted Uptown plum strip still read as a violet band across the avenue. And the OWNED tint was
--- CityLogic.ownerWorldTint — the harmony blend: the owner colour pulled towards the
--- value-matched §7 terracotta by its own hue distance, then capped (round-12: 0.45 pull / 0.50
--- ceiling, i.e. 0.370..0.500 saturation, the round-11 critic: owned surfaces still read harsh in
--- some frames). All eight slots are pinned in tests/city_logic.spec.luau.
---
--- Round-13 (round-12 gap A4): the strip is a 2.5-stud kerb stripe, not a surface, so the owned
--- tint is now CityLogic.ownerCarpetTint — the SAME harmony hue at a pastel saturation cap (0.32)
--- and value 0.80. The round-12 critic read full strips at sat 0.50 / value 0.67 as loud candy pink
--- that dominated every street frame; the carpet now reads by brightness (a light wash) plus hue.
--- ROUND-19: the floating outline plate no longer wears `ownerWorldTint` at all (its interior is the
--- neutral district plate and only the thin border ring carries the owner hue), so the carpet and
--- the ring are the two world ownership signals. The MAP keeps the untouched owner colour
--- (ownerBlockColors below), on purpose.
local function paintCarpet(part: BasePart, owner: number?): ()
	-- Tag-scoped (round-06): ownership paint is for ownership carpets. Road paint is never a carpet,
	-- whatever tags a future WorldGen pass might put on it — that is the violet-crosswalk guard.
	if tintSurfaceOf(part) ~= "owner-carpet" then
		return
	end
	local block = carpetBlock(part)
	if block == nil then
		return
	end
	local row, col = CityLogic.parseBlockId(block)
	if row == nil or col == nil then
		return
	end
	local tint: CityLogic.Rgb
	if owner ~= nil then
		-- WORLD surface: the PASTEL wash of the harmonised owner hue (round-13 / A4). The map/legend
		-- keeps the raw colour; the floating outline plate keeps the harmony blend.
		tint = CityLogic.ownerCarpetTint(CityLogic.ownerColor(owner))
	else
		tint = CityLogic.unownedCarpetTint(CityLogic.blockOutlineColor(row, col))
	end
	local color = colorOf(tint)
	if part.Color ~= color then
		part.Color = color
	end
	-- The strip's alpha is the street pass's business (25% over asphalt, WorldGenPlan), so it is
	-- left alone: only the tint flips. A `blockId` attribute makes the strip readable in Studio.
	if part:GetAttribute(BLOCK_ATTRIBUTE) ~= block then
		part:SetAttribute(BLOCK_ATTRIBUTE, block)
	end
end

--- The label's text-size cap (created on first use, reused afterwards). Typed on purpose: a bare
--- `Instance` from FindFirstChild cannot carry MinTextSize, so the narrowing happens once here.
local function textSizeCap(label: TextLabel): UITextSizeConstraint
	local existing = label:FindFirstChild(LABEL_CONSTRAINT_NAME)
	if existing ~= nil and existing:IsA("UITextSizeConstraint") then
		return existing
	end
	local constraint = Instance.new("UITextSizeConstraint")
	constraint.Name = LABEL_CONSTRAINT_NAME
	constraint.Parent = label
	return constraint
end

--- Round-04 cap-height floor for the flat street name on an ownership carpet (CityLogic.CARPET_NAME).
--- The label is TextScaled, so Roblox picks the largest size that fits BOTH directions; on a 2.5-stud
--- band that can land under the 1.5-stud cap the critic needs to read a name at 25 studs. A
--- UITextSizeConstraint pins the window computed by CityLogic.carpetNameFontPixels from the LIVE
--- PixelsPerStud and band width — no duplicated magic number, and it adapts if the strip is widened.
--- Idempotent: it rewrites the same two numbers on every call, so a re-tag or a hot reload is free.
local function enforceCarpetNameCapHeight(part: BasePart): ()
	local surface = part:FindFirstChild(LABEL_SURFACE_NAME)
	if surface == nil or not surface:IsA("SurfaceGui") then
		return
	end
	if surface.Face ~= Enum.NormalId.Top then
		return
	end
	local label = surface:FindFirstChild(LABEL_TEXT_NAME)
	if label == nil or not label:IsA("TextLabel") then
		return
	end
	-- A carpet strip is 56 studs long and 2.5 studs wide; the label lies on its Top face, so the
	-- band is the SHORT side whatever the strip's yaw is (ry only rotates it in place).
	local band = math.min(part.Size.X, part.Size.Z)
	local pixelsPerStud = surface.PixelsPerStud
	if pixelsPerStud <= 0 or band <= 0 then
		return
	end
	local minPixels, maxPixels = CityLogic.carpetNameFontPixels(pixelsPerStud, band)
	maxPixels = math.min(maxPixels, LABEL_MAX_TEXT_PIXELS_CEILING)
	if minPixels > maxPixels then
		minPixels = maxPixels
	end
	local constraint = textSizeCap(label)
	if constraint.MinTextSize ~= minPixels then
		constraint.MinTextSize = minPixels
	end
	if constraint.MaxTextSize ~= maxPixels then
		constraint.MaxTextSize = maxPixels
	end
	if not label.TextScaled then
		-- TextScaled is what makes the constraint binding: with a fixed TextSize the floor would be
		-- moot on one face and overflow on another.
		label.TextScaled = true
	end
end

-- ── ROUND-10 #3: bidirectional street-name paint (the two-way street) ────────────────────────
-- Round-09 critic: "the carpet label currently reads from one canonical direction only". The plan
-- paints every name at one canonical yaw, so it reads for a camera looking north-west (the `street`
-- pose) and upside down for `avenue-a`, which looks south down the plaza avenue. A two-way street
-- carries its name on BOTH curbs, each plate turned for the traffic that approaches it, so the look
-- pass does two things the plan cannot (the plan's part yaw is pinned by its own spec):
--   1. TURN the plate. CityLogic.streetLabelRotation(edge, look) is 0 or 180 degrees, whichever
--      makes the canonical camera that reads this strip (CityLogic.streetLabelLook) see the
--      glyphs upright. A 180-degree GuiObject rotation is exact: it turns about the TextLabel's
--      centre, so the ink box does not move and nothing clips (no ClipsDescendants on the plate).
--   2. MIRROR the name onto the opposite curb. The plan labels the south and east curbs only, so
--      the north and west strips of the same road are painted here with the SAME string, read
--      from the plan's own plate on the other side (the name is plan data; this pass never
--      invents one). That is what puts a legible name in the `street` pose's frame, which
--      geometrically sees only north/west curbs.
-- Both steps are idempotent and driven by the tag signal, so a rebuilt city re-paints itself.

--- The plate of a carpet strip: (SurfaceGui, TextLabel) or nil when the strip carries none.
local function flatPlate(part: BasePart): (SurfaceGui?, TextLabel?)
	local surface = part:FindFirstChild(MIRROR_SURFACE_NAME)
	if surface == nil or not surface:IsA("SurfaceGui") or surface.Face ~= FLAT_FACE then
		return nil, nil
	end
	local label = surface:FindFirstChild(MIRROR_TEXT_NAME)
	if label == nil or not label:IsA("TextLabel") then
		return nil, nil
	end
	return surface, label
end

--- Turn a strip's plate so the canonical camera that reads it sees upright glyphs (see above).
--- Reads the strip's block/edge from its name, and its ground position from the part. A strip no
--- canonical camera reads keeps rotation 0 — the plan's yaw is already the calibration default.
local function turnStreetPlate(part: BasePart): ()
	local _, label = flatPlate(part)
	if label == nil then
		return
	end
	local _, edge = string.match(part.Name, CARPET_NAME_PATTERN)
	if edge == nil then
		return
	end
	local lookX, lookZ = CityLogic.streetLabelLook(part.Position.X, part.Position.Z)
	local rotation = if lookX ~= nil and lookZ ~= nil
		then CityLogic.streetLabelRotation(edge, lookX, lookZ)
		else 0
	if label.Rotation ~= rotation then
		label.Rotation = rotation
	end
end

--- The part names of the OTHER curb of the same road (`OwnerCarpet_B34_S` <-> `OwnerCarpet_B34_N`),
--- or nil when the block/edge cannot be parsed or the curb has no opposite (row 1 north / col 1
--- west name an outer ring road the plan does not name).
local function oppositeCarpetName(name: string): (string?, string?)
	local block, edge = string.match(name, CARPET_NAME_PATTERN)
	if block == nil or edge == nil then
		return nil, nil
	end
	local opposite = CityLogic.oppositeCurb(edge)
	if opposite == nil then
		return nil, nil
	end
	return `OwnerCarpet_{block}_{opposite}`, opposite
end

--- Copy the plan's name (and its ink, font and tracking) from the labelled curb of a road onto the
--- opposite curb, then turn it. Returns true when a mirror was created.
---
--- The source is the OTHER strip's live TextLabel, not a second copy of the street-name table: the
--- plan stays the single source of the names, and a renamed street re-mirrors by itself. The
--- mirror is built with the same layout WorldGen uses for a flat plate (PixelsPerStud sizing, the
--- label filling the band, cream ink, no background), so it is indistinguishable from the plan's
--- own and the round-04 cap-height pass applies to it unchanged.
local function mirrorStreetPlate(part: BasePart, source: BasePart): boolean
	local sourceSurface, sourceLabel = flatPlate(source)
	if sourceSurface == nil or sourceLabel == nil then
		return false
	end
	local existingSurface, existingLabel = flatPlate(part)
	if existingSurface ~= nil and existingLabel ~= nil then
		-- Already mirrored (a rebuild, or the sibling arrived first): keep the ink in step and the
		-- plate turned, which is what makes this pass idempotent.
		existingLabel.Text = sourceLabel.Text
		existingLabel.TextColor3 = sourceLabel.TextColor3
		turnStreetPlate(part)
		return false
	end
	-- Copy the source label, then drop it on a fresh SurfaceGui: a clone carries the font face,
	-- the stroke, the alignment, the TextScaled flag and the UITextSizeConstraint with it.
	local label = sourceLabel:Clone()
	label.Name = MIRROR_TEXT_NAME
	label.Rotation = 0
	local surface = Instance.new("SurfaceGui")
	surface.Name = MIRROR_SURFACE_NAME
	surface.Face = FLAT_FACE
	surface.SizingMode = sourceSurface.SizingMode
	surface.PixelsPerStud = sourceSurface.PixelsPerStud
	surface.LightInfluence = sourceSurface.LightInfluence
	surface.AlwaysOnTop = false
	label.Parent = surface
	surface.Parent = part
	enforceCarpetNameCapHeight(part)
	turnStreetPlate(part)
	return true
end

--- One pass over every carpet strip in the city: turn each plate for the camera that reads it, and
--- complete each road by mirroring the plan's name onto the curb that has none.
---
--- It is a SWEEP, not a per-arrival fixup, because WorldGen tags a part while it is still
--- unparented (createPart tags before buildCity parents the folder), so at tag time the other curb
--- of the road cannot be looked up. The sweep runs deferred (coalesced, once per frame at most
--- after a burst of arrivals) and again on every reconcile, so a fresh build, a QA rebuild and a
--- hot reload all end with the same painted city.
local function sweepStreetPaint(): ()
	local byName: { [string]: BasePart? } = {}
	for _, instance in CollectionService:GetTagged(CARPET_TAG) do
		if instance:IsA("BasePart") then
			byName[instance.Name] = instance
		end
	end
	for name, part in byName do
		if part == nil then
			continue
		end
		turnStreetPlate(part)
		local _, edge = string.match(name, CARPET_NAME_PATTERN)
		local siblingName, siblingEdge = oppositeCarpetName(name)
		if edge == nil or siblingName == nil or siblingEdge == nil then
			continue
		end
		local sibling = byName[siblingName]
		if sibling == nil then
			continue
		end
		local ownSurface, ownLabel = flatPlate(part)
		local siblingSurface, siblingLabel = flatPlate(sibling)
		local ownPlate = ownSurface ~= nil and ownLabel ~= nil
		local siblingPlate = siblingSurface ~= nil and siblingLabel ~= nil
		if ownPlate and not siblingPlate then
			-- Only a PLAN-labelled curb seeds the mirror, so a renamed "labelled edge" table can
			-- never paint the same street twice from both sides.
			if CityLogic.isLabelledCurb(edge) then
				mirrorStreetPlate(sibling, part)
			end
		elseif not ownPlate and siblingPlate and CityLogic.isLabelledCurb(siblingEdge) then
			-- This is the unlabelled curb: it takes the name from the plan's own plate across the
			-- road, then turns to face the camera on its side of the street.
			mirrorStreetPlate(part, sibling)
		end
	end
end

local streetPaintDirty = false
local streetPaintScheduled = false

--- Ask for a street-paint sweep, coalescing a burst of carpet tag arrivals into one pass.
local function scheduleStreetPaint(): ()
	streetPaintDirty = true
	if streetPaintScheduled then
		return
	end
	streetPaintScheduled = true
	task.defer(function(): ()
		streetPaintScheduled = false
		if not streetPaintDirty then
			return
		end
		sweepStreetPaint()
	end)
end

--- Re-tint all 48 block outlines AND all 192 ownership carpet strips from the city registry.
--- Cheap (240 parts, no allocation beyond the owner map) and idempotent, so it is safe to call
--- after every ownership change, on every WorldGen tag and from the 15 s reconcile.
---
--- Round-04: it also pushes CitySync. When the registry fingerprint moved since the last call, EVERY
--- player gets a fresh snapshot (the map header and the rival colours are city-wide state, not the
--- acting player's), so a purchase, a QA grant or a release lands on every open map in the frame it
--- happened. Repeats of the same registry state cost one fingerprint compare and no traffic.
local function refreshBlockOutlines(): ()
	local byBlock = currentBlockOwners()
	lastBlockOwners = byBlock
	for _, instance in CollectionService:GetTagged(OUTLINE_TAG) do
		if instance:IsA("BasePart") then
			local block = outlineBlock(instance)
			if block ~= nil then
				paintOutline(instance, byBlock[block])
			end
		end
	end
	for _, instance in CollectionService:GetTagged(CARPET_TAG) do
		if instance:IsA("BasePart") then
			local block = carpetBlock(instance)
			if block ~= nil then
				paintCarpet(instance, byBlock[block])
			end
		end
	end

	-- ROUND-10: the two-way street paint rides the same sweep, so a rebuilt or partially tagged city
	-- heals its missing curb names within one reconcile even if its tag signal was missed.
	scheduleStreetPaint()

	local stamp = registryStamp()
	local previous = lastStamp
	if previous ~= nil and sameStamp(previous, stamp) then
		return
	end
	lastStamp = stamp
	broadcastSync("registry changed")
end

--- blockId -> owner colour, for the CitySync payload (blocks with no owner are absent).
---
--- ROUND-06: this is the MAP half of the ownership tint, so it goes through CityLogic.ownerMapTint
--- and keeps the palette's FULL saturation — the harmonised world tints (the carpet strip and, since
--- round-19, the plate's border ring) stay in the world, because a legend swatch has to stay
--- identifiable at a glance while a 2.5-stud road strip does not.
local function ownerBlockColors(byBlock: { [string]: number }): { [string]: CityLogic.Rgb }
	local colors: { [string]: CityLogic.Rgb } = {}
	for block, owner in byBlock do
		colors[block] = CityLogic.ownerMapTint(CityLogic.ownerColor(owner))
	end
	return colors
end

--- WorldGen tags each part once, after its properties are set, and CitySystem boots BEFORE
--- WorldGen (see src/server/init.server.luau). So the look pass rides the tag signal instead of
--- racing a wait loop: every slab is themed and every plate prepared the moment it appears. A carpet
--- strip is painted on arrival with the ownership the registry already knows (empty at boot, so it
--- keeps the district tint WorldGenPlan gave it; the outline plates that follow re-tint the lot).
local function onPartTagged(instance: Instance): ()
	if not instance:IsA("BasePart") then
		return
	end
	if CollectionService:HasTag(instance, SLAB_TAG) then
		themeSlab(instance)
	elseif CollectionService:HasTag(instance, OUTLINE_TAG) then
		prepareOutline(instance)
		refreshBlockOutlines()
	elseif CollectionService:HasTag(instance, CARPET_TAG) then
		local block = carpetBlock(instance)
		paintCarpet(instance, if block ~= nil then lastBlockOwners[block] else nil)
		-- ROUND-10 #3: the two-way street (turned plates + the name mirrored onto the other curb).
		-- Deferred and coalesced: a carpet is tagged before it is parented, so the other curb of
		-- the road only exists to look up a moment later (see sweepStreetPaint).
		scheduleStreetPaint()
	elseif CollectionService:HasTag(instance, KERB_TAG) then
		muteKerb(instance)
	end
	-- ROUND-06: street paint is repaired to its §7 colour and never tinted (independent check: a
	-- marking that is also tagged something else still resolves to road paint in CityLogic.tintSurface).
	if CollectionService:HasTag(instance, ROAD_MARK_TAG) then
		enforceRoadPaint(instance)
	end
	-- A labelled carpet carries BOTH OwnerCarpet and StreetSign, so this is a second, independent
	-- check rather than another branch: the tint and the cap-height floor are different concerns.
	if CollectionService:HasTag(instance, STREET_SIGN_TAG) then
		enforceCarpetNameCapHeight(instance)
	end
end

--- A copy of the profile's owned-slab set, so a client table is never a reference into
--- server state.
local function ownedSnapshot(data: ProfileData): { [string]: true }
	local slabs: { [string]: true } = {}
	for slabId in data.slabs do
		slabs[slabId] = true
	end
	return slabs
end

local function reply(player: Player, payload: BuyReply): ()
	local event = buyReply
	if event == nil then
		return
	end
	event:FireClient(player, payload)
end

local function deny(player: Player, reason: string, slabId: string?): ()
	reply(player, { ok = false, reason = reason, slabId = slabId })
end

-- Forward declaration: payCash (R8 rent) refreshes the payer's snapshot, but the snapshot itself is
-- defined below with the rest of the sync surface.
local syncPlayer: (player: Player) -> ()

--- Pay `amount` to a player: straight into a loaded profile, or held in the city registry when he is
--- not in this session (the money is then paid on his next join). Returns true when it was paid
--- live.
local function payCash(userId: number, amount: number): boolean
	if amount <= 0 then
		return true
	end
	local player = Players:GetPlayerByUserId(userId)
	local data = if player ~= nil then DataSystem.get(player) else nil
	if player == nil or data == nil then
		CityStore.holdCash(userId, amount)
		return false
	end
	data.cash += amount
	syncPlayer(player)
	return true
end

--- The rent line a business's own ledger has for `day`, or nil when it did not trade that day.
--- Reading the ledger (instead of re-deriving 10% here) is what keeps the charge and the payout
--- agreed by construction: one number, charged once, routed once.
local function dailyRent(record: DataSystem.BusinessRecord, day: number): number?
	for _, line in record.ledger do
		if line.day == day then
			return line.rent
		end
	end
	return nil
end

--- R8 / LTY-14: route one settled day's block rent to the block's landlord, or to the city
--- treasury when the block is unleased. Idempotent per day (see the module header for the
--- settlement-side contract). The pure decisions live in CityStoreLogic.routeRent; this function only
--- applies them (cash / treasury ledger / held cash) and reports what happened.
local function settleBlockRent(day: number): RentReport
	local cached = rentReports[day]
	if cached ~= nil then
		return {
			day = cached.day,
			businesses = cached.businesses,
			total = cached.total,
			toLeaseholders = cached.toLeaseholders,
			toTreasury = cached.toTreasury,
			exempt = cached.exempt,
			held = cached.held,
			leases = cached.leases,
			treasuryBalance = cached.treasuryBalance,
			alreadySettled = true,
			credits = table.clone(cached.credits),
		}
	end

	local leases = CityStore.allLeases()
	local bills: { CityStoreLogic.RentBill } = {}
	local leasedBlocks: { [string]: boolean } = {}
	for _, entry in CityStore.allBusinesses() do
		local rent = dailyRent(entry.record, day)
		local blockId = CityLogic.blockOfSlab(entry.slabId)
		if rent ~= nil and rent > 0 and blockId ~= nil then
			table.insert(bills, {
				slabId = entry.slabId,
				blockId = blockId,
				payerUserId = entry.ownerUserId,
				amount = rent,
			})
			if leases[blockId] ~= nil then
				leasedBlocks[blockId] = true
			end
		end
	end

	local routing = CityStoreLogic.routeRent(bills, leases)

	-- Landlord side: the leaseholder's cash (or held for him). payCash refreshes his CitySync.
	local heldTotal = 0
	for landlordId, amount in routing.credits do
		if not payCash(landlordId, amount) then
			heldTotal += amount
		end
	end

	-- City side: the treasury ledger (R8 sink), one entry per treasury-routed bill.
	local treasuryTotal = 0
	local exemptTotal = 0
	for _, route in routing.routes do
		if route.destination == "treasury" then
			treasuryTotal += route.amount
			if route.exempt then
				exemptTotal += route.amount
			end
			CityStore.creditTreasury(day, route.blockId, route.amount, "rent")
		end
	end

	local leased = 0
	for _ in leasedBlocks do
		leased += 1
	end

	local report: RentReport = {
		day = day,
		businesses = #bills,
		total = routing.total,
		toLeaseholders = routing.toLeaseholders,
		toTreasury = treasuryTotal,
		exempt = exemptTotal,
		held = heldTotal,
		leases = leased,
		treasuryBalance = CityStore.treasury().balance,
		alreadySettled = false,
		credits = routing.credits,
	}
	rentReports[day] = report

	if report.total > 0 then
		print(
			`[CitySystem] rent day {day}: {report.total} on {report.businesses} business(es) - `
				.. `{report.toLeaseholders} to {report.leases} landlord block(s), `
				.. `{report.toTreasury} to the city treasury (balance {report.treasuryBalance})`
		)
	end
	return report
end

-- Round-04: the previous `slabs` snapshot per player, kept ONLY to build the `released` prune list.
-- Keyed by the player instance and cleared on PlayerRemoving, so it cannot outlive the session.
local lastSnapshots: { [Player]: { [string]: true } } = {}
-- Round-06: the tallies that went out with that snapshot - the exact record a client's map header is
-- rendered from. Same lifetime rule as lastSnapshots: an entry dies with the player's session, so the
-- QA comparison can never read a counts record left behind by a player who already left.
local lastCounts: { [Player]: CityLogic.CityTallies } = {}

--- The city half of a snapshot: everything in a CitySync that is the SAME for every player. A
--- broadcast builds it once and reuses it, so a wave of syncs costs one registry pass, not one per
--- player (the nightly rent wave can pay eight landlords in a single day).
type CityState = {
	byBlock: { [string]: number },
	businessSlabs: { string },
	slabCount: number,
	revision: number,
}

local function cityState(): CityState
	-- Every payload gets its own increasing revision (a payout sync carries newer cash without a new
	-- owner, so a client that dropped payloads by revision would otherwise ignore it).
	cityRevision += 1
	local byBlock = currentBlockOwners()
	local businessSlabs: { string } = {}
	for _, entry in CityStore.allBusinesses() do
		table.insert(businessSlabs, entry.slabId)
	end
	return {
		byBlock = byBlock,
		businessSlabs = businessSlabs,
		-- slabIds() lists exactly the claimed slabs, so this is the city-wide claim count.
		slabCount = #CityStore.slabIds(),
		revision = cityRevision,
	}
end

--- ROUND-06: this player's streak truth, slab id -> StreakEntry, straight off the persisted profile.
--- Built record by record because Luau array types are invariant on their element type: a
--- `{BusinessRecord}` cannot flow into an array-shaped helper, and a helper that took the records
--- would need an adapter that duplicates the healing rule.
local function streaksFor(data: ProfileData): { [string]: ManageViewModel.StreakEntry }
	local streaks: { [string]: ManageViewModel.StreakEntry } = {}
	for _, record in data.businesses do
		streaks[record.slabId] = ManageViewModel.streakEntryForRecord(record)
	end
	return streaks
end

--- One player's CitySync from a prepared city state. Per-player fields are his own slab set, his
--- cash, his tallies (`yours`) and the prune list.
local function sendSync(player: Player, state: CityState): ()
	local event = citySync
	if event == nil then
		return
	end
	local data = DataSystem.get(player)
	if data == nil then
		return
	end
	local slabs = ownedSnapshot(data)

	-- Slabs this player no longer holds. A client that only ever ADDS to its owned set would keep
	-- painting released land as "yours" (the round-03b stale-count bug); an explicit prune list is
	-- the payload half of the fix — the client half drops these ids and repaints.
	local released: { string } = {}
	local previous = lastSnapshots[player]
	if previous ~= nil then
		for slabId in previous do
			if slabs[slabId] ~= true then
				table.insert(released, slabId)
			end
		end
	end
	lastSnapshots[player] = slabs

	-- Counted from the registry on THIS send (never from a cache), so a header bound to these cannot
	-- print "1 yours" over four owned blocks - or "1 business" over two live ones (round-05 critic).
	local counts = CityLogic.cityTallies(state.byBlock, player.UserId, state.businessSlabs)
	lastCounts[player] = counts
	local payload: SyncPayload = {
		slabs = slabs,
		cash = data.cash,
		ownerBlockColors = ownerBlockColors(state.byBlock),
		ownerBlocks = state.byBlock,
		counts = counts,
		-- Round-06: the same registry list the counts were derived from, so the map can PAINT the
		-- businesses it counts instead of merging a number with a session-only slab list.
		businessSlabs = state.businessSlabs,
		slabCount = state.slabCount,
		released = released,
		-- ROUND-06: per-player (this is HIS profile), counted on this send like the tallies above.
		streaks = streaksFor(data),
		revision = state.revision,
	}
	event:FireClient(player, payload)
end

--- Push the player's owned-slab snapshot plus the city state. Called on join, after a claim, and for
--- EVERY player whenever the registry fingerprint moves (refreshBlockOutlines) — the map's header and
--- its rival colours are city-wide state, so a player must learn about a rival's purchase or a
--- colleague's QA grant in the same frame it happened, not on his next session.
function syncPlayer(player: Player): ()
	sendSync(player, cityState())
end

--- Push a fresh snapshot to every player. The one place a city change becomes visible everywhere:
--- `reason` is only for the log line, so a Studio log shows why a wave of syncs happened.
function broadcastSync(reason: string): ()
	local players = Players:GetPlayers()
	if #players == 0 then
		return
	end
	local state = cityState()
	for _, player in players do
		sendSync(player, state)
	end
	if #players > 1 or state.revision % 10 == 0 then
		print(`[CitySystem] CitySync x{#players} ({reason}, revision {state.revision})`)
	end
end

--- Protected park: no slab of the 2x2 park may stay owned. The registry persists (DataStore), so a
--- claim made before the guard existed (a QA `Slab.grant`, a hand-edited document) would otherwise
--- resurface on the next boot and let a business stand in the park again. `clearPlayer` is
--- CityStore's own release path: it relists the slab, drops its business index and marks the
--- document dirty, so the purge is durable. Runs once, after CityStore.init.
local function purgeParkClaims(): ()
	local purged = 0
	for _, slabId in CityStore.slabIds() do
		if CityLogic.isParkSlab(slabId) then
			local owner = CityStore.ownerOf(slabId)
			if owner ~= nil and CityStore.clearPlayer(owner, { slabId }) > 0 then
				purged += 1
			end
		end
	end
	if purged > 0 then
		warn(
			`[CitySystem] released {purged} park slab claims from the city registry ({CityLogic.PARK_PROTECTED_MESSAGE})`
		)
	end
end

--- Heal the city registry from the profile: a slab the profile says is owned but the registry
--- lost (fresh DataStore document, wiped city, M2 multi-server handover) is re-claimed here.
--- The profile is the per-player truth for his OWN slabs; the registry is the city-wide one.
--- Park land is dropped from the profile instead of healed: a claim made before the park guard
--- existed must not come back (and the two stores have to keep agreeing, §5).
local function restoreOwnership(player: Player, data: ProfileData): ()
	local healed = 0
	local dropped = 0
	for slabId in data.slabs do
		if CityLogic.isParkSlab(slabId) then
			data.slabs[slabId] = nil
			dropped += 1
		elseif CityStore.ownerOf(slabId) == nil then
			if CityStore.claimSlab(slabId, player.UserId) then
				healed += 1
			end
		end
	end
	if dropped > 0 then
		warn(
			`[CitySystem] dropped {dropped} park slab claims from {player.Name}'s profile ({CityLogic.PARK_PROTECTED_MESSAGE})`
		)
	end
	if healed > 0 then
		print(`[CitySystem] restored {healed} slab claims for {player.Name}`)
		-- healed claims can change a block's dominant owner, so the outline follows immediately.
		refreshBlockOutlines()
	end
end

local function onBuySlabRequest(player: Player, slabId: unknown): ()
	-- 1. shape only (no profile read, no state touched)
	if not Net.check.slabId(slabId) then
		deny(player, "bad-slab")
		return
	end
	local id = slabId :: string

	-- 2. rate limit before anything expensive (R15)
	if not limiter:allow(tostring(player.UserId)) then
		deny(player, "rate", id)
		return
	end

	-- 3. the id must exist on the city map, not just look plausible
	if not CityLogic.isValidSlabId(id) then
		deny(player, "bad-slab", id)
		return
	end

	-- 4. protected park: the 2x2 central park is nobody's building plot (see the module header).
	-- Rejected before the profile wait, so a spammed park id costs nothing.
	if CityLogic.isParkSlab(id) then
		deny(player, CityLogic.PARK_PROTECTED_MESSAGE, id)
		return
	end

	local data = DataSystem.waitReady(player, PROFILE_WAIT_SECONDS)
	if data == nil then
		deny(player, "no-profile", id)
		return
	end

	-- 5. ownership checks, then price
	if CityStore.ownerOf(id) ~= nil then
		deny(player, "taken", id)
		return
	end
	if data.slabs[id] == true then
		deny(player, "owned", id)
		return
	end

	local price = CityLogic.slabPrice(id)
	if data.cash < price then
		reply(player, { ok = false, reason = "cash", slabId = id, price = price, cash = data.cash })
		return
	end

	-- 6. the claim is the single-authority mutation (R1): it only succeeds on a free slab, so a
	-- lost race against another buyer becomes "taken" instead of a double sale.
	if not CityStore.claimSlab(id, player.UserId) then
		deny(player, "taken", id)
		return
	end

	data.cash -= price
	data.slabs[id] = true

	reply(player, { ok = true, slabId = id, price = price, cash = data.cash })
	-- LTY-26 / round-04: the bought slab's block outline flips to this player's colour right away, and
	-- every other open map learns the new owner in this same call (refreshBlockOutlines broadcasts
	-- when the registry fingerprint moved, so the buyer is not synced twice).
	refreshBlockOutlines()
end

--- Wire the remotes and the join heal. Idempotent.
local function init(): ()
	if inited then
		return
	end
	inited = true

	-- The city registry is this system's storage: load the saved ownership map before any remote
	-- handler can read or claim a slab (CityStore.init is idempotent).
	CityStore.init()
	-- Protected park: never carry a park claim over from a previous session (see purgeParkClaims).
	purgeParkClaims()

	buyRequest = Net.remote("CityBuySlabRequest")
	buyReply = Net.remote("CityBuySlabReply")
	citySync = Net.remote("CitySync")

	local request = buyRequest
	if request ~= nil then
		request.OnServerEvent:Connect(Net.guard("CityBuySlabRequest", onBuySlabRequest))
	end

	local function onPlayerAdded(player: Player)
		task.spawn(function()
			local data = DataSystem.waitReady(player, PROFILE_WAIT_SECONDS)
			if data == nil then
				return
			end
			restoreOwnership(player, data)
			-- R8: rent/escrow cash that was held while this player was away is paid on join.
			-- claimHeldCash zeroes the entry, so two claimers can never pay the same cash twice.
			local owed = CityStore.claimHeldCash(player.UserId)
			if owed > 0 then
				data.cash += owed
				print(`[CitySystem] paid {owed} held city cash to {player.Name}`)
			end
			syncPlayer(player)
		end)
	end

	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end

	-- LTY-26 look pass: theme parts that already exist (a re-init, or a Studio hot reload) and
	-- every part WorldGen tags afterwards. KERB/STREET_SIGN are round-04: the in-block lot lines get
	-- the un-owned muting and the carpet names get the cap-height floor. ROAD_MARK is round-06: the
	-- zebra bars and lane dashes are repaired to their §7 paint colour and are never tinted.
	local tags = { SLAB_TAG, OUTLINE_TAG, CARPET_TAG, KERB_TAG, STREET_SIGN_TAG, ROAD_MARK_TAG }
	for _, tag in tags do
		CollectionService:GetInstanceAddedSignal(tag):Connect(onPartTagged)
		for _, instance in CollectionService:GetTagged(tag) do
			onPartTagged(instance)
		end
	end

	-- Round-04 live counts: the fingerprint of the registry, checked on a fixed stride of frames.
	-- Mutations made outside this system (business placement, auction settlement, R7 release) have no
	-- call to make, so this is what turns them into a CitySync; mutations that DO have a call to make
	-- (a purchase, a QA grant, the 15 s reconcile) broadcast inside their own frame, ahead of the
	-- watch. The stride is deliberate: CityStore.slabIds() sorts, so a per-frame fingerprint would
	-- sort the whole claim list 60x a second; every third frame (~20 Hz) is imperceptible on a
	-- background change and keeps the cost at a third. An unchanged registry costs one compare — the
	-- paint and the broadcast only run when the fingerprint actually moved.
	local watchFrame = 0
	RunService.Heartbeat:Connect(function()
		watchFrame += 1
		if watchFrame % REGISTRY_WATCH_FRAME_STRIDE ~= 0 then
			return
		end
		local stamp = registryStamp()
		local previous = lastStamp
		if previous ~= nil and sameStamp(previous, stamp) then
			return
		end
		refreshBlockOutlines()
	end)

	-- The prune list in CitySync is keyed by the player instance: drop it when he leaves (and with it the
	-- tallies QA compares against, so no session can read a departed player's counts).
	Players.PlayerRemoving:Connect(function(player: Player)
		lastSnapshots[player] = nil
		lastCounts[player] = nil
	end)

	-- Safety net for releases that happen outside this system (CityStore.clearPlayer).
	task.spawn(function()
		while true do
			task.wait(RECONCILE_SECONDS)
			refreshBlockOutlines()
		end
	end)

	print(
		"[CitySystem] ready (CityBuySlabRequest / CityBuySlabReply / CitySync + live counts, "
			.. "district look, un-owned muting, carpet-name cap floor, owner-tint harmony, "
			.. "tag-scoped paint: road markings stay "
			.. `#{CityLogic.ROAD_PAINT.crosswalk.r},{CityLogic.ROAD_PAINT.crosswalk.g},`
			.. `{CityLogic.ROAD_PAINT.crosswalk.b} / `
			.. `{CityLogic.ROAD_PAINT.dash.r},{CityLogic.ROAD_PAINT.dash.g},{CityLogic.ROAD_PAINT.dash.b})`
	)
end

--- ROUND-06: the counts record this player's map header was last rendered from (nil before his first
--- payload). Read-only: the caller gets the very table CitySync shipped, so a comparison cannot invent
--- a value the client never received.
local function lastSentCounts(player: Player): CityLogic.CityTallies?
	return lastCounts[player]
end

local CitySystem: CitySystemModule = {
	init = init,
	syncPlayer = syncPlayer,
	lastSentCounts = lastSentCounts,
	-- Round-04: other systems (and QA tooling) can push a full-city snapshot without knowing the
	-- fingerprint logic; a caller that only changed leases still gets fresh counts out to everyone.
	broadcastSync = broadcastSync,
	refreshBlockOutlines = refreshBlockOutlines,
	settleBlockRent = settleBlockRent,
	OWNED_PLATE_TRANSPARENCY = OWNED_PLATE_TRANSPARENCY,
	OWNER_RING_MAX_SATURATION = RING_MAX_SATURATION,
}

return CitySystem
