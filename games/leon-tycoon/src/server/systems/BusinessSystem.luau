--!strict
-- src/server/systems/BusinessSystem.luau
-- Business placement and per-business configuration (GAME_SPEC §4 BusinessSystem, R3/R4/R13/R15).
--
-- Owns: BusinessPlaceRequest / BusinessConfigRequest / PermitClaimRequest and the BusinessRecord
-- lifecycle on a slab.
-- The record shape is the locked §5 schema (exported by DataSystem as `BusinessRecord`), so the
-- profile, the city index and the settlement loop all agree on one table.
--
-- Every decision is delegated to the pure BusinessLogic module: this file only gathers the real
-- server-side values (ownership, slab emptiness, permit level, cash, catalog row) and refuses
-- with a reason code. Nothing client-supplied is ever trusted beyond the slab id, the field name
-- and the value being type-checked (R15).
--
-- Remotes:
--   BusinessPlaceRequest(slabId, archetypeId)   -> BusinessPlaceReply
--   BusinessConfigRequest(slabId, field, value) -> BusinessConfigReply
--     field "priceMult" (0.5..1.5), "quality" (1..3, upgrade only, costs Catalog tier price),
--     "stockAuto" (boolean). Anything else is refused.
--   PermitClaimRequest(slot)                    -> PermitClaimReply
--     R4 / ADR-006: slot N+1 unlocks only after the business on slot N posted 3 consecutive
--     profitable NET settlements. The judgement itself is pure (BusinessLogic.claimPermit); this
--     file only gathers the server facts (profile, records) and writes back `permits`. The first
--     successful claim also walks the §12 funnel step `PermitUnlocked2` (target: ≤ 3.5 days).
--   CampaignStartRequest(businessId)            -> CampaignStartReply
--     R12 / ADR-016 (LTY-17): 24 h campaign, price `100 x district stars`, +25% demand weight,
--     at most one running per business. The whole guard is MarketLogic.startCampaign; this file
--     supplies the server facts (own record, cash, the slab's district stars, the OFFSET-AWARE
--     clock) and writes back `cash` + `campaignUntil`. Expiry needs no code: the multiplier is a
--     comparison against the settlement clock, so a campaign ends by itself and the next request
--     is accepted (LTY-17-AC2).
--   UpgradeBuyRequest(businessId, track)        -> UpgradeBuyReply
--     R13 / ADR-016 (LTY-18): permanent, tier-capped cost cuts on one of the three tracks
--     (supplier / utilities / training). Guard is BusinessLogic.buyUpgrade: unknown track,
--     non-tier values, the tier-3 cap (`"cap"`) and a short balance all refuse. Prices come from
--     §6 (1,000 / 5,000 / 20,000) and are read from BusinessLogic so client and server agree.
--
-- Clock: both new handlers price a *timed* thing, so they read the shared QA clock
-- (`QACommands.state.timeOffset`, the same pattern SettlementSystem uses) instead of raw os.time().
-- QA can therefore advance the clock and watch a campaign expire, exactly as the settlement grid
-- does; in production the offset is simply 0.
--
-- Exploit hardening (LTY-22, R15 / AGENTS.md "never trust the client"):
--   * every argument is shape-checked BEFORE the limiter (a forged id costs no profile read) and
--     every value that reaches state is finite and in range — NaN / ±inf / fractional / oversized /
--     wrong-type payloads are refused with a reason code, never clamped into the record;
--   * `field` is bounded too (`FIELD_MAX_LENGTH`): it is echoed back in the reply and compared in
--     the apply branch, so an unbounded string is a memory + echo amplifier for a hostile client;
--   * the park guard is passed to BusinessLogic.validatePlace here as well (defense in depth: the
--     ownership side already refuses park land, but a healed profile from an older save must not be
--     the one path that skips it);
--   * every connection is wrapped in `Net.guard`, so a payload that still makes a handler throw is
--     ONE deduped warning instead of a stack trace per call (no console error spam, AC1).
--
-- LTY-28 juice (SalePop): the economy writes money ONCE a day in SettlementSystem, so the live
-- "cash pop" a player sees during open hours is a cosmetic feed, not a second revenue path. This
-- system schedules it: every `JuicePlan.Tokens.saleTickSeconds` it asks JuicePlan.salePlan for each
-- online player's open businesses and fires ONE batched `SalePop` per player
-- (`{ juice, pops = { { slabId, amount } } }`, at most `popsPerTickMax` per tick). The amount is a
-- real basket at the shop's own price (suggestedPrice x priceMult x charm); the rate is a capped
-- display sample of its trade. Nothing here reads or writes cash — see JuicePlan's header for the
-- honesty rules (a shop whose last settled day took $0 shows no pops at all).
-- The profile's master toggle (§5 settings.juice, default true) is mirrored onto the player
-- attribute "juice" on join, which is how the client layer knows to stay quiet without a settings
-- remote (init.client.luau SYNC GAP 5).
--
-- Building visuals (models/props on placement) belong to BuildingsSystem (LTY-23): after a
-- record is registered this system asks it to draw the model, wrapped in pcall so a cosmetic
-- failure never blocks gameplay. The decorative filler building the slab shipped with
-- (WorldGenPlan "Filler_<slabId>") is then destroyed through FillerClear, so the real business
-- stands alone — also cosmetic, also pcall'd.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = ReplicatedStorage:WaitForChild("Game")
local Net = require(Game:WaitForChild("Net"))
local Catalog = require(Game:WaitForChild("Catalog"))
local CityLogic = require(Game:WaitForChild("CityLogic"))
local BusinessLogic = require(Game:WaitForChild("BusinessLogic"))
local MarketLogic = require(Game:WaitForChild("MarketLogic"))
-- LTY-28: the pure juice plan (sale amounts/rates, the master toggle read).
local JuicePlan = require(Game:WaitForChild("JuicePlan"))
-- LTY-28: the sale tick needs the trading phase, which is the same clock the settlement grid uses.
local ClockLogic = require(Game:WaitForChild("ClockLogic"))

local DataSystem = require(script.Parent.DataSystem)
local CityStore = require(script.Parent.CityStore)
local BuildingsSystem = require(script.Parent.BuildingsSystem)

type ProfileData = DataSystem.ProfileData
type BusinessRecord = DataSystem.BusinessRecord

-- R15: 10 placement attempts and 6 management actions per player per rolling minute.
local PLACE_LIMIT_PER_MINUTE = 10
local CONFIG_LIMIT_PER_MINUTE = 6
-- Permit claims are once-per-3-real-days events; the limiter only exists to stop spam.
local PERMIT_LIMIT_PER_MINUTE = 6
-- R15: campaigns and upgrade purchases are management actions too (6 per business per minute).
-- The window is per player here, like the config limiter, so the shared cap can never be dodged by
-- spreading requests across a player's businesses.
local CAMPAIGN_LIMIT_PER_MINUTE = 6
local UPGRADE_LIMIT_PER_MINUTE = 6
local PROFILE_WAIT_SECONDS = 10
local MAX_QUALITY_TIER = 3
-- R13 track ids are short ("supplier" / "utilities" / "training"); longer strings are junk.
local TRACK_MAX_LENGTH = 16
-- BusinessConfigRequest field ids are the same kind of thing ("priceMult" / "quality" / "stockAuto"):
-- bounded so a forged 10 MB field name is refused instead of echoed back in the reply.
local FIELD_MAX_LENGTH = 16

export type PlaceReply = {
	ok: boolean,
	-- "bad-slab" | "bad-archetype" | "rate" | "no-profile" | "unknown-archetype" | "not-owned"
	-- | "slab-occupied" | "chain" | "locked" | "cash" | "cap"
	reason: string?,
	slabId: string?,
	archetype: string?,
	cash: number?,
}

export type ConfigReply = {
	ok: boolean,
	-- "bad-slab" | "rate" | "no-profile" | "not-owned" | "unknown-field" | "value" | "nan"
	-- | "range" | "tier" | "downgrade" | "same-tier" | "cash"
	reason: string?,
	slabId: string?,
	field: string?,
	priceMult: number?,
	quality: number?,
	stockAuto: boolean?,
	cash: number?,
}

export type PermitClaimReply = {
	ok: boolean,
	-- "slot" (out of order) | "cap" (chain exhausted) | "chain" (3 profitable days missing)
	-- | "rate" | "no-profile"
	reason: string?,
	slot: number?,
	-- permits after the claim (unchanged when refused)
	permits: number?,
	-- the gating business's streak vs the requirement, so the client can say "2/3 profitable days"
	streak: number?,
	required: number?,
	slabId: string?,
}

export type CampaignReply = {
	ok: boolean,
	-- "bad-slab" | "rate" | "no-profile" | "not-owned" | "active" | "cash"
	reason: string?,
	slabId: string?,
	-- price of the campaign that was (or would have been) bought: 100 x district stars
	cost: number?,
	-- district prestige the price came from (§3), so the panel can explain the number
	stars: number?,
	-- os.time-like end of the campaign now stored on the record; the OLD value when refused
	campaignUntil: number?,
	-- demand multiplier in force after the call: 1.25 for a running campaign, 1 otherwise
	multiplier: number?,
	-- seconds left on the running campaign (0 when idle), for the "already running" message
	runningSeconds: number?,
	cash: number?,
}

export type UpgradeReply = {
	ok: boolean,
	-- "bad-slab" | "rate" | "no-profile" | "not-owned" | "track" | "tier" | "cap" | "cash"
	reason: string?,
	slabId: string?,
	-- the track that was (or would have been) upgraded
	track: string?,
	-- tier held after the call; the OLD tier when refused (tier 3 + "cap" is the maxed state)
	tier: number?,
	-- price charged (0 when refused)
	cost: number?,
	-- cost factor the new tier applies to that track (supplier tier 2 -> 0.8, utilities 3 -> 0.55)
	discount: number?,
	cash: number?,
}

type BusinessSystemModule = {
	init: () -> (),
	findBusiness: (data: ProfileData, slabId: string) -> BusinessRecord?,
	-- R4/ADR-006 consistency hook: mark already-claimed chain slots profitable-complete. For QA
	-- (`Permits.set`) and for a join that restored a save written before the chain existed.
	healPermitChain: (data: ProfileData) -> number,
	-- R12/LTY-17 and R13/LTY-18 server bodies, exported so a Studio playtest can fire the exact
	-- remote path server-side (no client script) and read the reply payload back.
	startCampaign: (player: Player, slabId: string) -> CampaignReply,
	buyUpgrade: (player: Player, slabId: string, track: string) -> UpgradeReply,
}

local inited = false
local placeLimiter = Net.limiter(PLACE_LIMIT_PER_MINUTE)
local configLimiter = Net.limiter(CONFIG_LIMIT_PER_MINUTE)
local permitLimiter = Net.limiter(PERMIT_LIMIT_PER_MINUTE)
local campaignLimiter = Net.limiter(CAMPAIGN_LIMIT_PER_MINUTE)
local upgradeLimiter = Net.limiter(UPGRADE_LIMIT_PER_MINUTE)

local placeRequest: RemoteEvent? = nil
local placeReply: RemoteEvent? = nil
local configRequest: RemoteEvent? = nil
local configReply: RemoteEvent? = nil
local permitRequest: RemoteEvent? = nil
local permitReply: RemoteEvent? = nil
local campaignRequest: RemoteEvent? = nil
local campaignReply: RemoteEvent? = nil
local upgradeRequest: RemoteEvent? = nil
local upgradeReply: RemoteEvent? = nil

-- LTY-28: the sale-pop feed (see the module header). One RemoteEvent, one scheduled instant per
-- (player, business), no cash.
local salePop: RemoteEvent? = nil
local saleLoopStarted = false
-- [userId] -> [slabId] -> os.clock() the next pop for that business is due
local nextPopAt: { [number]: { [string]: number } } = {}
-- A shop that is not trading (closed window, no settlement history) is re-planned this rarely: the
-- phase changes on the hour, so 5 s is instant gameplay-wise and 0.2 reads/s per idle shop.
local CLOSED_RECHECK_SECONDS = 5

--- The caller's own record for a slab, or nil. Ownership is decided by the profile, never by the
--- client: a forged slab id simply finds no record.
local function findBusiness(data: ProfileData, slabId: string): BusinessRecord?
	for _, record in data.businesses do
		if record.slabId == slabId then
			return record
		end
	end
	return nil
end

local function replyPlace(player: Player, payload: PlaceReply): ()
	local event = placeReply
	if event == nil then
		return
	end
	event:FireClient(player, payload)
end

local function denyPlace(player: Player, reason: string, slabId: string?): ()
	replyPlace(player, { ok = false, reason = reason, slabId = slabId })
end

local function replyConfig(player: Player, payload: ConfigReply): ()
	local event = configReply
	if event == nil then
		return
	end
	event:FireClient(player, payload)
end

local function denyConfig(player: Player, reason: string, slabId: string?, field: string?): ()
	replyConfig(player, { ok = false, reason = reason, slabId = slabId, field = field })
end

--- §12 funnel step, fired through AnalyticsSystem when it is present. pcall'd: analytics must
--- never be the reason a permit claim fails.
local function analyticsFunnel(player: Player, step: string): ()
	local sibling = script.Parent:FindFirstChild("AnalyticsSystem")
	if sibling == nil or not sibling:IsA("ModuleScript") then
		return
	end
	local loaded, module = pcall(require, sibling :: ModuleScript)
	if not loaded or type(module) ~= "table" then
		return
	end
	local send = (module :: { [string]: unknown }).funnel
	if type(send) ~= "function" then
		return
	end
	pcall(send :: (Player, string) -> boolean, player, step)
end

local function replyClaim(player: Player, payload: PermitClaimReply): ()
	local event = permitReply
	if event == nil then
		return
	end
	event:FireClient(player, payload)
end

local function replyCampaign(player: Player, payload: CampaignReply): ()
	local event = campaignReply
	if event == nil then
		return
	end
	event:FireClient(player, payload)
end

local function replyUpgrade(player: Player, payload: UpgradeReply): ()
	local event = upgradeReply
	if event == nil then
		return
	end
	event:FireClient(player, payload)
end

--- Seconds added to os.time() by Studio QA (QACommands.state.timeOffset); 0 when absent.
--- Same read SettlementSystem makes, so the campaign clock and the settlement clock are ONE clock:
--- advancing QA time expires a campaign for the buyer AND for the demand pass that prices it.
local function qaTimeOffset(): number
	local sibling = script.Parent:FindFirstChild("QACommands")
	if sibling == nil or not sibling:IsA("ModuleScript") then
		return 0
	end
	local loaded, module = pcall(require, sibling :: ModuleScript)
	if not loaded or type(module) ~= "table" then
		return 0
	end
	local qaState = (module :: { [string]: unknown }).state
	if type(qaState) ~= "table" then
		return 0
	end
	local offset = (qaState :: { [string]: unknown }).timeOffset
	if type(offset) ~= "number" then
		return 0
	end
	return offset
end

--- The management clock: real time plus the Studio QA offset (QA only ever accelerates).
local function nowSeconds(): number
	return os.time() + qaTimeOffset()
end

--- Prestige (§3) of the district the slab stands in: the R12 campaign price input. A malformed id
--- can never reach here (Net.check.slabId + CityLogic.isValidSlabId), but a default of ★1 keeps the
--- price finite instead of erroring inside a remote handler.
local function starsFor(slabId: string): number
	local row, col = CityLogic.parseSlabId(slabId)
	if row == nil or col == nil then
		return 1
	end
	local district = CityLogic.districtData(CityLogic.districtForBlock(row, col))
	if district == nil then
		return 1
	end
	return district.stars
end

--- R13 tier owned on one track. Explicit branches on purpose: the §5 `upgrades` table is a fixed
--- shape, so a string index would not type-check under --!strict (and a client key never gets here).
local function tierOf(record: BusinessRecord, track: string): number
	if track == "supplier" then
		return record.upgrades.supplier
	elseif track == "utilities" then
		return record.upgrades.utilities
	elseif track == "training" then
		return record.upgrades.training
	end
	return 0
end

local function setTier(record: BusinessRecord, track: string, tier: number): ()
	if track == "supplier" then
		record.upgrades.supplier = tier
	elseif track == "utilities" then
		record.upgrades.utilities = tier
	elseif track == "training" then
		record.upgrades.training = tier
	end
end

--- A fresh BusinessRecord exactly as design/GAME_SPEC.md §5 types it. Build-time defaults:
--- suggested price (mult 1), auto-stock on, quality tier 1, tier-0 upgrades, no manager.
---
--- §5 schema note (per-instance economics, ADR-002): a record also carries `charm` and `upkeepQuirk`,
--- derived from (archetypeId, slabId) by BusinessLogic.economicsFor and stamped once here. Both are
--- optional in the §5 `BusinessRecord` type (a save written before the feature has no such keys) and
--- every reader heals the absence, so an old profile trades exactly like the same business placed
--- today instead of breaking.
local function newRecord(slabId: string, archetypeId: string, staffSlots: number): BusinessRecord
	local record: BusinessRecord = {
		slabId = slabId,
		archetype = archetypeId,
		priceMult = 1,
		stockAuto = true,
		quality = 1,
		upgrades = { supplier = 0, utilities = 0, training = 0 },
		staff = staffSlots,
		manager = false,
		campaignUntil = 0,
		streak = 0,
		decliningDays = 0,
		ledger = {},
	}
	-- Deterministic, never re-rolled: the same slab rebuilt by the same archetype trades identically,
	-- and two slabs can never be economic twins by accident (the block lattice guarantees it).
	BusinessLogic.stampEconomics(record, archetypeId, slabId)
	return record
end

--- Drop the decorative filler building the purchased slab started with (WorldGenPlan "Filler_*",
--- FillerClear). Cosmetic only: a missing module or a destroyed city must never block a placement
--- that has already been charged, so the call is wrapped and only logged.
local function clearFiller(slabId: string): ()
	local cleared, err = pcall(function(): number
		local FillerClear = require(script.Parent.FillerClear)
		return FillerClear.clearSlab(slabId)
	end)
	if not cleared then
		warn(`[BusinessSystem] filler on {slabId} not cleared: {err}`)
	end
end

--- Keep the stored permit chain consistent with `permits` (R4 / ADR-006). A slot that has already
--- been BOUGHT must not still read as "pending": QA `Permits.set` writes `permits` directly, so a
--- chain that is not healed would show five unearned rungs and read as a broken gate (round-03
--- critic: "Permits.set 5 still does not claim the Hotel slot").
---
--- Two guards keep the heal honest:
---   * only slots BELOW `permits` are patched (a bought rung), never the business standing on
---     `permits` — that one gates the next claim and keeps its real streak so a loss day reads ✗;
---   * only businesses with an EMPTY ledger are patched. A business that has settled even once has
---     a real history, and overwriting its streak would make a loss day (streak 0) read as earned at
---     the next join — the HUD would lie about the gate (ADR-007).
--- Per-slot judgement is pure (BusinessLogic.claimedSlotStreak); the loop is here because the
--- records belong to the profile (§5).
local function healPermitChain(data: ProfileData): number
	local changed = 0
	for index, record in data.businesses do
		if #record.ledger == 0 then
			local patched = BusinessLogic.claimedSlotStreak(index, record.streak, data.permits)
			if patched ~= nil then
				record.streak = patched
				changed += 1
			end
		end
	end
	if changed > 0 then
		print(
			`[BusinessSystem] permit chain healed: {changed} claimed slot(s) marked profitable at `
				.. `permits {data.permits} (R4/ADR-006)`
		)
	end
	return changed
end

local function onPlaceRequest(player: Player, slabId: unknown, archetypeId: unknown): ()
	if not Net.check.slabId(slabId) then
		denyPlace(player, "bad-slab")
		return
	end
	if not Net.check.archetypeId(archetypeId) then
		denyPlace(player, "bad-archetype", slabId :: string)
		return
	end
	local id = slabId :: string
	local archetypeKey = archetypeId :: string

	if not placeLimiter:allow(tostring(player.UserId)) then
		denyPlace(player, "rate", id)
		return
	end
	if not CityLogic.isValidSlabId(id) then
		denyPlace(player, "bad-slab", id)
		return
	end

	local data = DataSystem.waitReady(player, PROFILE_WAIT_SECONDS)
	if data == nil then
		denyPlace(player, "no-profile", id)
		return
	end

	local archetype = Catalog.get(archetypeKey)
	if archetype == nil then
		denyPlace(player, "unknown-archetype", id)
		return
	end

	-- A QA/grant path may have moved `permits` on its own: heal the claimed rungs before the gate
	-- reads them, so a slot that was already bought can never block its own placement.
	healPermitChain(data)

	-- Real server-side facts, not client claims: registry + profile both must say "mine", and
	-- the slab must be free in both places (one business per slab, R3).
	local slabOwned = CityStore.ownerOf(id) == player.UserId and data.slabs[id] == true
	local slabEmpty = CityStore.businessAt(id) == nil and findBusiness(data, id) == nil
	local archetypeUnlocked = archetype.unlockPermit <= data.permits

	local ok, reason = BusinessLogic.validatePlace({
		permit = data.permits,
		cash = data.cash,
		slabOwned = slabOwned,
		slabEmpty = slabEmpty,
		archetypeUnlocked = archetypeUnlocked,
		buildCost = archetype.buildCost,
		businessesCount = #data.businesses,
		-- LTY-22 defense in depth: the layout owns the answer, and a profile healed from an older
		-- save must not be the one path that builds inside the central park.
		parkBlock = CityLogic.isParkSlab(id),
	})
	if not ok then
		denyPlace(player, reason or "invalid", id)
		return
	end

	local record = newRecord(id, archetypeKey, archetype.staffSlots)
	data.cash -= archetype.buildCost
	table.insert(data.businesses, record)
	CityStore.registerBusiness(id, record)

	-- LTY-23: draw the building the new record describes. Visuals are cosmetic, so a failure is
	-- logged and never blocks (or rolls back) a placement that has already charged the player.
	local drawn, modelOrErr = pcall(BuildingsSystem.placeBusiness, id, record)
	if drawn then
		local model = modelOrErr :: Model?
		if model ~= nil then
			-- QA affordance, next to BuildingsSystem's `identityMarker` / `identityAccent` stamps: the two
			-- per-instance modifiers are readable straight off `Biz_<slabId>` in Explorer, so a playtest can
			-- prove two bakeries trade differently WITHOUT reading the profile (ADR-002 uniqueness).
			model:SetAttribute("charm", record.charm)
			model:SetAttribute("upkeepQuirk", record.upkeepQuirk)
		end
	else
		warn(`[BusinessSystem] building for {id} not drawn: {modelOrErr}`)
	end

	-- The real building replaces the filler that shipped with the slab, so the two never overlap.
	clearFiller(id)

	replyPlace(player, { ok = true, slabId = id, archetype = archetypeKey, cash = data.cash })
end

--- priceMult: the ±50% band around the archetype's suggested price (R4/§4).
--- quality: buy-one-way upgrade tiers (Q1 -> Q2 2,500, Q1/Q2 -> Q3 10,000). No downgrade and no
--- refund; the full target tier price is charged, and only the tier move is applied here.
local function applyConfig(
	player: Player,
	data: ProfileData,
	record: BusinessRecord,
	field: string,
	value: unknown
): ()
	if field == "priceMult" then
		if type(value) ~= "number" then
			denyConfig(player, "value", record.slabId, field)
			return
		end
		local ok, reason = BusinessLogic.validatePriceMult(value)
		if not ok then
			denyConfig(player, reason or "value", record.slabId, field)
			return
		end
		record.priceMult = BusinessLogic.clampPriceMult(value)
	elseif field == "quality" then
		if type(value) ~= "number" or not Net.check.int(value, 1, MAX_QUALITY_TIER) then
			denyConfig(player, "tier", record.slabId, field)
			return
		end
		local tier = value :: number
		local ok, reason = BusinessLogic.validateQuality(tier)
		if not ok then
			denyConfig(player, reason or "tier", record.slabId, field)
			return
		end
		if tier == record.quality then
			denyConfig(player, "same-tier", record.slabId, field)
			return
		end
		if tier < record.quality then
			denyConfig(player, "downgrade", record.slabId, field)
			return
		end
		local cost = BusinessLogic.qualityCost(tier)
		if data.cash < cost then
			denyConfig(player, "cash", record.slabId, field)
			return
		end
		data.cash -= cost
		record.quality = tier
	elseif field == "stockAuto" then
		if type(value) ~= "boolean" then
			denyConfig(player, "value", record.slabId, field)
			return
		end
		record.stockAuto = value
	else
		denyConfig(player, "unknown-field", record.slabId, field)
		return
	end

	replyConfig(player, {
		ok = true,
		slabId = record.slabId,
		field = field,
		priceMult = record.priceMult,
		quality = record.quality,
		stockAuto = record.stockAuto,
		cash = data.cash,
	})
end

local function onConfigRequest(
	player: Player,
	businessId: unknown,
	field: unknown,
	value: unknown
): ()
	if not Net.check.slabId(businessId) then
		denyConfig(player, "bad-slab", nil, nil)
		return
	end
	local id = businessId :: string
	-- LTY-22: bounded BEFORE the apply branch and before the echo in the reply. Unknown but short
	-- fields still take the "unknown-field" path, which is the refusal the caller deserves.
	if not Net.check.string(field, FIELD_MAX_LENGTH) then
		denyConfig(player, "unknown-field", id, nil)
		return
	end
	local fieldName = field :: string

	if not configLimiter:allow(tostring(player.UserId)) then
		denyConfig(player, "rate", id, fieldName)
		return
	end

	local data = DataSystem.waitReady(player, PROFILE_WAIT_SECONDS)
	if data == nil then
		denyConfig(player, "no-profile", id, fieldName)
		return
	end

	-- Ownership: the record must be in the CALLER's profile.
	local record = findBusiness(data, id)
	if record == nil then
		denyConfig(player, "not-owned", id, fieldName)
		return
	end

	applyConfig(player, data, record, fieldName, value)
end

--- `PermitClaimRequest(slot)` — R4 / ADR-006. The whole judgement is the pure
--- BusinessLogic.claimPermit; this handler only fetches the server-side facts (the caller's own
--- profile + records, never a client-claimed streak) and writes `permits` back on success.
local function onPermitClaim(player: Player, slot: unknown): ()
	-- 11 is a legal ARGUMENT on purpose: a claim past the cap must be refused with the cap reason
	-- (LTY-11-AC3), not with a shape error that reads like a client bug.
	if not Net.check.int(slot, 1, BusinessLogic.MAX_PERMITS + 1) then
		replyClaim(player, { ok = false, reason = "slot", slot = nil })
		return
	end
	local requested = slot :: number

	if not permitLimiter:allow(tostring(player.UserId)) then
		replyClaim(player, { ok = false, reason = "rate", slot = requested })
		return
	end

	local data = DataSystem.waitReady(player, PROFILE_WAIT_SECONDS)
	if data == nil then
		replyClaim(player, { ok = false, reason = "no-profile", slot = requested })
		return
	end

	healPermitChain(data)

	-- The rung that proves this claim: the business standing on `requested - 1`. A missing record
	-- (empty chain) passes streak 0, so "no business yet" and "no streak yet" refuse identically.
	local gating = data.businesses[requested - 1]
	local result = BusinessLogic.claimPermit({
		permits = data.permits,
		slot = requested,
		streak = if gating ~= nil then gating.streak else 0,
		slabId = if gating ~= nil then gating.slabId else nil,
	})
	if result.ok then
		data.permits = result.permits
		if result.permits == 2 then
			analyticsFunnel(player, "PermitUnlocked2")
		end
	end

	replyClaim(player, {
		ok = result.ok,
		reason = result.reason,
		slot = requested,
		permits = result.permits,
		streak = result.streak,
		required = result.required,
		slabId = result.slabId,
	})
end

--- The `CampaignStartRequest` body (R12 / ADR-016 / LTY-17), minus the argument-shape check and
--- the rate limiter — the remote handler owns both. Pure guard in MarketLogic.startCampaign: price
--- 100 x district stars, 24 h, one at a time. This function only gathers the server facts (the
--- caller's OWN record, the slab's district stars, the shared clock) and writes the charge + the
--- window back. A refusal leaves cash and `campaignUntil` untouched.
---
--- Exported on the module table so a Studio playtest can drive the EXACT server path without a
--- client script (`require(...).startCampaign(player, "B1:S1")`) and read the reply payload back —
--- the same reason healPermitChain is exported for QA. It is not a second code path.
local function startCampaign(player: Player, id: string): CampaignReply
	local data = DataSystem.waitReady(player, PROFILE_WAIT_SECONDS)
	if data == nil then
		return { ok = false, reason = "no-profile", slabId = id }
	end

	-- Ownership is decided by the profile: a forged slab id simply finds no record.
	local record = findBusiness(data, id)
	if record == nil then
		return { ok = false, reason = "not-owned", slabId = id }
	end

	local stars = starsFor(id)
	local result = MarketLogic.startCampaign({
		cash = data.cash,
		stars = stars,
		campaignUntil = record.campaignUntil,
		nowUnix = nowSeconds(),
	})

	if result.ok then
		data.cash = result.cash
		record.campaignUntil = result.campaignUntil
		analyticsFunnel(player, "CampaignStarted")
		print(
			`[BusinessSystem] campaign on {id} ({stars} star district): cost {result.cost}, `
				.. `multiplier x{result.multiplier} until {result.campaignUntil}, cash {result.cash}`
		)
	else
		print(`[BusinessSystem] campaign on {id} refused: {result.reason}`)
	end

	return {
		ok = result.ok,
		reason = result.reason,
		slabId = id,
		cost = result.cost,
		stars = stars,
		campaignUntil = result.campaignUntil,
		multiplier = result.multiplier,
		runningSeconds = result.runningSeconds,
		cash = result.cash,
	}
end

local function onCampaignStart(player: Player, businessId: unknown): ()
	if not Net.check.slabId(businessId) then
		replyCampaign(player, { ok = false, reason = "bad-slab" })
		return
	end
	local id = businessId :: string
	if not campaignLimiter:allow(tostring(player.UserId)) then
		replyCampaign(player, { ok = false, reason = "rate", slabId = id })
		return
	end
	replyCampaign(player, startCampaign(player, id))
end

--- The `UpgradeBuyRequest` body (R13 / ADR-016 / LTY-18), minus the argument shape check and the
--- rate limiter. Pure guard in BusinessLogic.buyUpgrade: unknown track, non-tier values, the tier-3
--- cap and a short balance all refuse, and nothing is charged on a refusal. The tier comes from the
--- SERVER record, never from the client, so a request can only ever buy exactly the next tier of a
--- business the caller owns. Exported for the same playtest reason as `startCampaign`.
local function buyUpgrade(player: Player, id: string, trackName: string): UpgradeReply
	local data = DataSystem.waitReady(player, PROFILE_WAIT_SECONDS)
	if data == nil then
		return { ok = false, reason = "no-profile", slabId = id, track = trackName }
	end

	local record = findBusiness(data, id)
	if record == nil then
		return { ok = false, reason = "not-owned", slabId = id, track = trackName }
	end

	local result = BusinessLogic.buyUpgrade({
		track = trackName,
		tier = tierOf(record, trackName),
		cash = data.cash,
	})

	if result.ok then
		data.cash = result.cash
		setTier(record, trackName, result.tier)
		analyticsFunnel(player, "UpgradeBought")
		print(
			`[BusinessSystem] upgrade on {id}: {trackName} tier {result.tier} (cost {result.cost}, `
				.. `cost factor x{result.discount}), cash {result.cash}`
		)
	else
		print(`[BusinessSystem] upgrade on {id} refused: {result.reason} ({trackName})`)
	end

	return {
		ok = result.ok,
		reason = result.reason,
		slabId = id,
		track = trackName,
		tier = result.tier,
		cost = result.cost,
		discount = result.discount,
		cash = result.cash,
	}
end

local function onUpgradeBuy(player: Player, businessId: unknown, track: unknown): ()
	if not Net.check.slabId(businessId) then
		replyUpgrade(player, { ok = false, reason = "bad-slab" })
		return
	end
	local id = businessId :: string
	if not Net.check.string(track, TRACK_MAX_LENGTH) then
		replyUpgrade(player, { ok = false, reason = "track", slabId = id })
		return
	end
	local trackName = track :: string
	if not upgradeLimiter:allow(tostring(player.UserId)) then
		replyUpgrade(player, { ok = false, reason = "rate", slabId = id, track = trackName })
		return
	end
	replyUpgrade(player, buyUpgrade(player, id, trackName))
end

--- Re-index the player's saved businesses into the city on join. The profile owns the records
--- (§5); the city index only mirrors them so settlement can see the whole city in one pass. The
--- slab's filler is cleared here too, so a rejoin does not draw a building inside its filler.
local function restoreBusinesses(player: Player, data: ProfileData): ()
	-- LTY-28: mirror §5 `settings.juice` (default true) onto the player, so the client juice layer has
	-- a live, server-authoritative master toggle without a settings remote (SYNC GAP 5).
	player:SetAttribute("juice", JuicePlan.juiceEnabled(data.settings))
	-- A save that bought slots without storing the streaks (QA `Permits.set`, or a migration) is
	-- healed before anything reads the chain, so the HUD never shows a bought slot as pending.
	healPermitChain(data)
	for _, record in data.businesses do
		if data.slabs[record.slabId] == true then
			if CityStore.ownerOf(record.slabId) == nil then
				CityStore.claimSlab(record.slabId, player.UserId)
			end
			if CityStore.ownerOf(record.slabId) == player.UserId then
				CityStore.registerBusiness(record.slabId, record)
				clearFiller(record.slabId)
			end
		end
	end
end

-- ── LTY-28: the sale-pop feed ────────────────────────────────────────────────────────────────

--- Last settled day's takings for one business (nil before its first settlement). The pop rate is
--- derived from this, so a shop that trades well pops faster and a shop that does not, pops slowly —
--- both read straight out of the ledger the settlement wrote, never out of a guess.
local function lastRevenueOf(record: BusinessRecord): number?
	local ledger = record.ledger
	local entry = ledger[#ledger]
	if entry == nil then
		return nil
	end
	return entry.revenue
end

--- One pop's unit price: the shop's own market price right now (§3 suggested x record priceMult x
--- the spot's charm), the same three factors SettlementLogic prices the day with.
local function unitPriceOf(record: BusinessRecord, archetype: Catalog.Archetype): number
	local mult = record.priceMult
	if type(mult) ~= "number" or mult ~= mult then
		mult = 1
	end
	local charm = BusinessLogic.economicsOf(record).charm
	return archetype.suggestedPrice * mult * charm
end

--- One sale tick: every online player's due pops, batched into ONE remote call per player.
local function saleTick(): ()
	local now = nowSeconds()
	local phase = ClockLogic.phaseAt(now)
	local clock = os.clock()
	local event = salePop
	for _, player in Players:GetPlayers() do
		if event == nil then
			return
		end
		local data = DataSystem.get(player)
		if data == nil or #data.businesses == 0 then
			continue
		end
		local schedule = nextPopAt[player.UserId]
		if schedule == nil then
			schedule = {}
			nextPopAt[player.UserId] = schedule
		end
		local pops: { { slabId: string, amount: number } } = {}
		for _, record in data.businesses do
			if #pops >= JuicePlan.Tokens.popsPerTickMax then
				break
			end
			local archetype = Catalog.get(record.archetype)
			if archetype == nil then
				continue
			end
			local due = schedule[record.slabId]
			if due ~= nil and clock < due then
				continue
			end
			local plan = JuicePlan.salePlan({
				unitPrice = unitPriceOf(record, archetype),
				stockCap = archetype.stockCap,
				lastRevenue = lastRevenueOf(record),
				window = archetype.window,
				phase = phase,
			})
			if plan == nil then
				-- Closed, unpriceable, or a shop that sold nothing: nothing to show. Re-plan on a slow
				-- backoff instead of every tick, so a closed street costs a fraction of a Catalog read.
				schedule[record.slabId] = clock + CLOSED_RECHECK_SECONDS
				continue
			end
			if due == nil then
				-- First sight: stagger by the slab id, so a street of shops never pops in lockstep and
				-- the same city always pops the same way (JuicePlan.stagger is pure).
				local offset = 0.25 + 0.75 * JuicePlan.stagger(record.slabId)
				schedule[record.slabId] = clock + plan.intervalSeconds * offset
				continue
			end
			table.insert(pops, { slabId = record.slabId, amount = plan.amount })
			schedule[record.slabId] = clock + plan.intervalSeconds
		end
		if #pops > 0 then
			event:FireClient(player, { juice = JuicePlan.juiceEnabled(data.settings), pops = pops })
		end
	end
end

--- Start the sale tick once. 2 Hz on the plan's own token (a pop is at most one per business per
--- tick, which is what keeps the feed inside the <= 2/s per business budget).
local function startSaleTick(): ()
	if saleLoopStarted then
		return
	end
	saleLoopStarted = true
	task.spawn(function()
		while true do
			task.wait(JuicePlan.Tokens.saleTickSeconds)
			if #Players:GetPlayers() == 0 then
				-- Nobody to show anything to: drop the schedules and idle for the price of one call.
				table.clear(nextPopAt)
				continue
			end
			-- xpcall with a capturing handler (the Net.guard pattern): the tick returns nothing, so
			-- this is the shape that keeps both the boolean and the message typed.
			local failure: string? = nil
			local ok = xpcall(saleTick, function(reason: unknown): ()
				failure = tostring(reason)
			end)
			if not ok then
				-- One line per failure and the loop keeps running: this is decoration, never gameplay.
				warn(`[BusinessSystem] sale pop tick failed: {tostring(failure)}`)
			end
		end
	end)
end

--- Wire the remotes and the join re-index. Idempotent.
local function init(): ()
	if inited then
		return
	end
	inited = true

	placeRequest = Net.remote("BusinessPlaceRequest")
	placeReply = Net.remote("BusinessPlaceReply")
	configRequest = Net.remote("BusinessConfigRequest")
	configReply = Net.remote("BusinessConfigReply")
	permitRequest = Net.remote("PermitClaimRequest")
	permitReply = Net.remote("PermitClaimReply")
	campaignRequest = Net.remote("CampaignStartRequest")
	campaignReply = Net.remote("CampaignStartReply")
	upgradeRequest = Net.remote("UpgradeBuyRequest")
	upgradeReply = Net.remote("UpgradeBuyReply")
	-- LTY-28: the cosmetic sale-pop feed (server -> client, batched, see saleTick above).
	salePop = Net.remote("SalePop")

	local place = placeRequest
	if place ~= nil then
		place.OnServerEvent:Connect(Net.guard("BusinessPlaceRequest", onPlaceRequest))
	end
	local config = configRequest
	if config ~= nil then
		config.OnServerEvent:Connect(Net.guard("BusinessConfigRequest", onConfigRequest))
	end
	local permit = permitRequest
	if permit ~= nil then
		permit.OnServerEvent:Connect(Net.guard("PermitClaimRequest", onPermitClaim))
	end
	local campaign = campaignRequest
	if campaign ~= nil then
		campaign.OnServerEvent:Connect(Net.guard("CampaignStartRequest", onCampaignStart))
	end
	local upgrade = upgradeRequest
	if upgrade ~= nil then
		upgrade.OnServerEvent:Connect(Net.guard("UpgradeBuyRequest", onUpgradeBuy))
	end

	local function onPlayerAdded(player: Player)
		task.spawn(function()
			local data = DataSystem.waitReady(player, PROFILE_WAIT_SECONDS)
			if data == nil then
				return
			end
			restoreBusinesses(player, data)
		end)
	end

	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
	-- A leaver's pop schedule is dead weight (and a userId leak in a 100-player city).
	Players.PlayerRemoving:Connect(function(player: Player)
		nextPopAt[player.UserId] = nil
	end)
	startSaleTick()

	print(
		"[BusinessSystem] ready (BusinessPlaceRequest / BusinessConfigRequest / PermitClaimRequest"
			.. " / CampaignStartRequest / UpgradeBuyRequest / SalePop)"
	)
end

local BusinessSystem: BusinessSystemModule = {
	init = init,
	findBusiness = findBusiness,
	healPermitChain = healPermitChain,
	startCampaign = startCampaign,
	buyUpgrade = buyUpgrade,
}

return BusinessSystem
