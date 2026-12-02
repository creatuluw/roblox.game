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
--                    and `blockId` attributes (the map screen's data, §7), and re-tint to the
--                    OWNER's colour as soon as a block has owned slabs, back to the district
--                    tint when it has none.
--   * owner carpets — the 192 OwnerCarpet strips WorldGenPlan lays in the roads (one per block
--                    edge, tagged OwnerCarpet with a blockId attribute) wear the same owner tint,
--                    with the block's district tint as the fallback. This is the street-level half
--                    of the ownership flip: the plate is the aerial half.
-- One outline/carpet repaint pass (`refreshBlockOutlines`) is idempotent and cheap (48 + 192 parts,
-- no allocation beyond the owner map), so every purchase, release and the 15 s reconcile drive it.
-- Nothing here creates or destroys parts: every change is a Material/Color/Transparency/attribute
-- write on an existing WorldGen part, so the part budget of §13 is untouched.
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
--   CitySync({slabs = {[slabId]: true}, cash, ownerBlockColors, ownerBlocks}) — the receiving
--   player's owned-slab snapshot plus the city's block ownership map (LTY-26). Sent on join and
--   after each claim; the full-city slab sync is M2 scope (one authoritative server per city).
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

local Game = ReplicatedStorage:WaitForChild("Game")
local Net = require(Game:WaitForChild("Net"))
local CityLogic = require(Game:WaitForChild("CityLogic"))
local CityStoreLogic = require(Game:WaitForChild("CityStoreLogic"))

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
-- GAME_SPEC §7 block tags; the outline plate is the block's marker part.
local BLOCK_TAG = "Block"
local DISTRICT_TAG = "District"
local BLOCK_ATTRIBUTE = "blockId"
-- District tint plate transparency before ownership, captured once per plate.
local BASE_TRANSPARENCY_ATTRIBUTE = "baseTransparency"
-- An owned block outline is a little less see-through, so the owner colour reads at zoom.
local OWNED_TRANSPARENCY = 0.55
-- Safety reconcile: a sale path (CityStore.clearPlayer) lives outside this system, so a slow
-- sweep guarantees a released block returns to its district tint even if nobody tells us.
local RECONCILE_SECONDS = 15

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
}

type CitySystemModule = {
	init: () -> (),
	syncPlayer: (player: Player) -> (),
	-- Re-tint every block outline from the city registry (owner colour vs district tint).
	refreshBlockOutlines: () -> (),
	-- R8 / LTY-14: route one settled day's rent to landlords / the city treasury. Idempotent per day.
	settleBlockRent: (day: number) -> RentReport,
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
local function themeSlab(part: BasePart): ()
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
		rgb = CityLogic.districtKerbColor(district)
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

--- Paint one block outline: the owner's colour while the block has owned slabs, its district tint
--- (park green inside the park) while it has none. `owner` also lands as an `owner` attribute, so
--- the ownership of a block is readable in Studio without the sync payload.
local function paintOutline(part: BasePart, owner: number?): ()
	local block = outlineBlock(part)
	if block == nil then
		return
	end
	local row, col = CityLogic.parseBlockId(block)
	if row == nil or col == nil then
		return
	end
	local tint: CityLogic.Rgb
	if owner ~= nil then
		tint = CityLogic.ownerColor(owner)
	else
		tint = CityLogic.blockOutlineColor(row, col)
	end
	local color = colorOf(tint)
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
		transparency = math.min(baseTransparency, OWNED_TRANSPARENCY)
	end
	if part.Transparency ~= transparency then
		part.Transparency = transparency
	end
	if part:GetAttribute("owner") ~= owner then
		part:SetAttribute("owner", owner)
	end
end

-- Last owner map computed by refreshBlockOutlines, so a carpet strip that appears mid-build can be
-- tinted without re-scanning the whole registry (192 strips x N owned slabs would be quadratic).
-- The registry stays the authority: every refresh recomputes it from scratch.
local lastBlockOwners: { [string]: number } = {}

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
local function paintCarpet(part: BasePart, owner: number?): ()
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
		tint = CityLogic.ownerColor(owner)
	else
		tint = CityLogic.blockOutlineColor(row, col)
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

--- Re-tint all 48 block outlines AND all 192 ownership carpet strips from the city registry.
--- Cheap (240 parts, no allocation beyond the owner map) and idempotent, so it is safe to call
--- after every ownership change, on every WorldGen tag and from the 15 s reconcile.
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
end

--- blockId -> owner colour, for the CitySync payload (blocks with no owner are absent).
local function ownerBlockColors(byBlock: { [string]: number }): { [string]: CityLogic.Rgb }
	local colors: { [string]: CityLogic.Rgb } = {}
	for block, owner in byBlock do
		colors[block] = CityLogic.ownerColor(owner)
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

--- Push the player's owned-slab snapshot. Called on join and after a successful claim.
function syncPlayer(player: Player): ()
	local event = citySync
	if event == nil then
		return
	end
	local data = DataSystem.get(player)
	if data == nil then
		return
	end
	local byBlock = currentBlockOwners()
	local payload: SyncPayload = {
		slabs = ownedSnapshot(data),
		cash = data.cash,
		ownerBlockColors = ownerBlockColors(byBlock),
		ownerBlocks = byBlock,
	}
	event:FireClient(player, payload)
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
	-- LTY-26: the bought slab's block outline flips to this player's colour right away.
	refreshBlockOutlines()
	syncPlayer(player)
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
	-- every part WorldGen tags afterwards.
	local tags = { SLAB_TAG, OUTLINE_TAG, CARPET_TAG }
	for _, tag in tags do
		CollectionService:GetInstanceAddedSignal(tag):Connect(onPartTagged)
		for _, instance in CollectionService:GetTagged(tag) do
			onPartTagged(instance)
		end
	end

	-- Safety net for releases that happen outside this system (CityStore.clearPlayer).
	task.spawn(function()
		while true do
			task.wait(RECONCILE_SECONDS)
			refreshBlockOutlines()
		end
	end)

	print("[CitySystem] ready (CityBuySlabRequest / CityBuySlabReply / CitySync, district look)")
end

local CitySystem: CitySystemModule = {
	init = init,
	syncPlayer = syncPlayer,
	refreshBlockOutlines = refreshBlockOutlines,
	settleBlockRent = settleBlockRent,
}

return CitySystem
