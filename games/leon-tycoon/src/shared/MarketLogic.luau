--!strict
-- MarketLogic: pure demand-pool + capture-share math (R11: NPC citizens are the ONLY
-- revenue source; players never touch the ledger). Fully deterministic — no RNG, no
-- globals, no os.time: every input is a parameter so offline replay (ADR-002) and Lune
-- specs exercise identical math.
--
-- Model (GAME_SPEC §2 R11, §3 population, §4 MarketSystem):
--  - 4,000 citizens distributed across districts proportional to block count; each
--    district's wealth band mix (low/mid/high) splits its population.
--  - 300 tourists/day arrive by rail at the Docks with their own demand table.
--  - Each district has a DAY and a NIGHT demand pool (same citizen demand per window
--    in v1; lodging demand is tourist-only and lives in the NIGHT pool).
--  - A business joins the pools matching its window ("day", "night", or both for "all")
--    and captures pool * w_i / (SUM(w_j) + 1): the +1 leaves unrealized demand so more
--    shops mean thinner shares (pooled competition, ADR-009) instead of more demand.
--  - Campaigns (R12 / ADR-016, LTY-17) are TIMED, never permanent: an active campaign
--    multiplies the business's store-choice weight by CAMPAIGN_MULTIPLIER (1.25). The price
--    (100 x district stars) and the 24 h window live here so the purchase guard and the
--    demand pass read one contract; the caller owns the cash and the stored `campaignUntil`.
--    Expiry is a pure comparison against the settlement clock, never a scheduled task, so a
--    replayed offline day sees exactly the campaign state that day had (ADR-002).

local MarketLogic = {}

export type BandMix = { low: number, mid: number, high: number }

export type Business = {
	index: number,
	commodity: string,
	window: string, -- "day" | "night" | "all"
	suggestedPrice: number,
	priceMult: number,
	qualityBonus: number, -- 0 | 0.25 | 0.5
	staff: number,
	staffSlots: number,
	stockCap: number,
	blockRow: number,
	blockCol: number,
	stars: number, -- district prestige of the business's block
	campaignActive: boolean?, -- default false (legacy flag; prefer campaignUntil + nowUnix)
	campaignUntil: number?, -- os.time-like end timestamp; wins over campaignActive when nowUnix is given
	decliningFactor: number?, -- default 1; < 1 while declining (R6)
}

export type CaptureResult = {
	unitsSold: number,
	revenue: number,
	capacity: number,
	capturedDemand: number,
}

MarketLogic.CONSTANTS = {
	POPULATION = 4000,
	TOURISTS_PER_DAY = 300,
	DEMAND_UNITS = {
		food = 1.0,
		snacks = 0.4,
		meals = 0.5,
		drinks = 0.5,
		clothing = 0.15,
		books = 0.1,
		papers = 0.3,
		entertainment = 0.5,
	} :: { [string]: number },
	TOURIST_UNITS = {
		meals = 1.0,
		drinks = 0.5,
		entertainment = 1.0,
		lodging = 1.0,
		snacks = 0.3,
		papers = 0.1,
	} :: { [string]: number },
	DECAY_HALF_BLOCKS = 2,
	DECAY_MAX_BLOCKS = 6,
	DECAY_MAX_BLOCKS_LOW = 8,
	CAMPAIGN_MULTIPLIER = 1.25,
	CAMPAIGN_DURATION_SECONDS = 24 * 60 * 60,
	CAMPAIGN_COST_PER_STAR = 100,
	PREFERRED_STARS = { low = 1, mid = 3, high = 5 } :: { [string]: number },
	PRESTIGE_SIGMA = 1.5,
}

local BANDS = { "low", "mid", "high" }

local function quantize(x: number): number
	return math.floor(x * 1000 + 0.5) / 1000
end

-- Largest-remainder rounding so integer splits always sum exactly to the total.
local function largestRemainder(total: number, weights: { number }): { number }
	local sumW = 0
	for _, w in weights do
		sumW += w
	end
	local result = {}
	local claimed = 0
	local remainders = {}
	for i, w in weights do
		local exact = if sumW > 0 then total * w / sumW else 0
		result[i] = math.floor(exact)
		claimed += result[i]
		remainders[i] = exact - result[i]
	end
	local order = {}
	for i in weights do
		table.insert(order, i)
	end
	table.sort(order, function(a, b)
		if remainders[a] == remainders[b] then
			return a < b
		end
		return remainders[a] > remainders[b]
	end)
	local left = total - claimed
	local k = 0
	while left > 0 do
		local idx = order[(k % #order) + 1]
		result[idx] += 1
		left -= 1
		k += 1
	end
	return result
end

--- Distribute POPULATION across districts proportionally to block counts (sums to POPULATION).
function MarketLogic.populationByDistrict(
	blocksPerDistrict: { [string]: number }
): { [string]: number }
	local ids = {}
	local weights = {}
	for id, blocks in blocksPerDistrict do
		table.insert(ids, id)
		table.insert(weights, blocks)
	end
	local parts = largestRemainder(MarketLogic.CONSTANTS.POPULATION, weights)
	local out: { [string]: number } = {}
	for i, id in ids do
		out[id] = parts[i]
	end
	return out
end

--- Split a district's population into low/mid/high wealth bands (sums to districtPopulation).
function MarketLogic.bandPopulation(
	districtPopulation: number,
	bandMix: BandMix
): { low: number, mid: number, high: number }
	local parts = largestRemainder(districtPopulation, { bandMix.low, bandMix.mid, bandMix.high })
	return { low = parts[1], mid = parts[2], high = parts[3] }
end

--- Distance decay: halves every 2 blocks; zero past the band's max travel
--- (low-band citizens walk farther: 8 blocks vs 6).
local function decay(distanceBlocks: number, band: string): number
	local maxBlocks = if band == "low"
		then MarketLogic.CONSTANTS.DECAY_MAX_BLOCKS_LOW
		else MarketLogic.CONSTANTS.DECAY_MAX_BLOCKS
	if distanceBlocks > maxBlocks then
		return 0
	end
	return quantize(0.5 ^ (distanceBlocks / MarketLogic.CONSTANTS.DECAY_HALF_BLOCKS))
end

--- Prestige match: wealth bands prefer districts near their preferred star level.
local function prestigeMatch(band: string, stars: number): number
	local preferred = MarketLogic.CONSTANTS.PREFERRED_STARS[band]
	local sigma = MarketLogic.CONSTANTS.PRESTIGE_SIGMA
	local d = stars - preferred
	return quantize(math.exp(-(d * d) / (2 * sigma * sigma)))
end

--- Demand pool for one district + window. Citizens contribute DEMAND_UNITS in both
--- windows (v1 simplification); tourists (Docks only) add TOURIST_UNITS, with lodging
--- demand landing in the NIGHT pool only. Quantized to 1e-3.
function MarketLogic.demandPool(params: {
	districtId: string,
	window: string,
	districtPopulation: number,
	bandMix: BandMix,
	touristPopulation: number,
}): { [string]: number }
	local pool: { [string]: number } = {}
	local bands = MarketLogic.bandPopulation(params.districtPopulation, params.bandMix)
	for commodity, unitsPerCitizen in MarketLogic.CONSTANTS.DEMAND_UNITS do
		local total = 0
		for _, band in BANDS do
			total += bands[band] * unitsPerCitizen
		end
		pool[commodity] = quantize(total)
	end
	if params.districtId == "Docks" and params.touristPopulation > 0 then
		for commodity, unitsPerTourist in MarketLogic.CONSTANTS.TOURIST_UNITS do
			local isLodging = commodity == "lodging"
			local windowMatches = if isLodging then params.window == "night" else true
			if windowMatches then
				pool[commodity] =
					quantize((pool[commodity] or 0) + params.touristPopulation * unitsPerTourist)
			end
		end
	end
	return pool
end

local function servesWindow(businessWindow: string, poolWindow: string): boolean
	return businessWindow == poolWindow or businessWindow == "all"
end

--- Service capacity from staffing (R14): full staff runs at stockCap; zero staff at 60%.
local function capacityFor(business: Business): number
	return quantize(business.stockCap * math.min(1, 0.6 + 0.2 * business.staff))
end

local function affinityFor(priceMult: number): number
	return math.clamp(1.25 - 0.5 * priceMult, 0, 1)
end

-- ── Campaigns (R12 / ADR-016 / LTY-17) ───────────────────────────────────────────────────────
-- Marketing is the demand-side lever: it shifts a share of the FIXED city pool toward the business
-- that advertises (it never creates demand — ADR-016), and it is bounded in time because a
-- permanent boost would let one player corner the pool forever. Everything below is pure: the
-- caller passes `cash`, the district `stars` and the clock, and gets back the charge + the window.
--
-- A purchase is a one-off cash sink charged at request time (R12 cost `100 x district stars`); the
-- daily ledger carries no marketing line because nothing is owed after the day is paid for, which
-- keeps the ADR-005 `net` formula unchanged. Expiry costs nothing to run: a campaign is over the
-- moment `campaignUntil <= now`, which is the same comparison the settlement clock makes.

local CAMPAIGN_MULTIPLIER = MarketLogic.CONSTANTS.CAMPAIGN_MULTIPLIER
local CAMPAIGN_DURATION_SECONDS = MarketLogic.CONSTANTS.CAMPAIGN_DURATION_SECONDS
local CAMPAIGN_COST_PER_STAR = MarketLogic.CONSTANTS.CAMPAIGN_COST_PER_STAR
-- §3 districts are rated ★1..★5; the price follows the stars, clamped into that band.
local CAMPAIGN_MIN_STARS = 1
local CAMPAIGN_MAX_STARS = 5

--- The end of a campaign bought at `nowUnix` (R12: 24 h).
function MarketLogic.campaignEndsAt(nowUnix: number): number
	return nowUnix + CAMPAIGN_DURATION_SECONDS
end

--- Whether a stored `campaignUntil` is still running at `nowUnix` (R12). nil, 0 or NaN = never
--- bought / unreadable, and a campaign is never active in the past.
function MarketLogic.campaignActive(campaignUntil: number?, nowUnix: number): boolean
	if campaignUntil == nil then
		return false
	end
	if campaignUntil ~= campaignUntil then
		return false
	end
	return campaignUntil > nowUnix
end

--- Seconds left on a stored campaign (0 when none is running), for the panel countdown.
function MarketLogic.campaignRemainingSeconds(campaignUntil: number?, nowUnix: number): number
	if not MarketLogic.campaignActive(campaignUntil, nowUnix) then
		return 0
	end
	return quantize((campaignUntil :: number) - nowUnix)
end

--- Price of one campaign for a business in a district of `stars` prestige (R12: 100 x stars).
--- Docks ★1 = 100 (LTY-17-AC1), Parkside ★5 = 500. Junk input is clamped into ★1..★5 (and NaN to
--- ★1) rather than producing a free or negative campaign.
function MarketLogic.campaignCost(stars: number): number
	local safe = if stars == stars then stars else CAMPAIGN_MIN_STARS
	local tier = math.clamp(math.floor(safe + 0.5), CAMPAIGN_MIN_STARS, CAMPAIGN_MAX_STARS)
	return CAMPAIGN_COST_PER_STAR * tier
end

--- The demand-weight multiplier a business earns while its campaign runs (R11/R12): 1.25 or 1.
function MarketLogic.campaignShareMultiplier(campaignUntil: number?, nowUnix: number): number
	return if MarketLogic.campaignActive(campaignUntil, nowUnix) then CAMPAIGN_MULTIPLIER else 1
end

export type CampaignStartParams = {
	-- the caller's profile balance, server mirror only (never a client number)
	cash: number,
	-- prestige of the district the business stands in (§3)
	stars: number,
	-- the record's current `campaignUntil`; nil or 0 when the business never advertised
	campaignUntil: number?,
	-- the settlement clock (os.time() + the QA offset), so QA can expire a campaign instantly
	nowUnix: number,
}

export type CampaignStartResult = {
	ok: boolean,
	-- "active" (a campaign is already running) | "cash" (balance below the price)
	reason: string?,
	-- price of the campaign the caller asked for, refused or not (the panel shows it either way)
	cost: number,
	-- the value to store in `record.campaignUntil`; the OLD value when refused
	campaignUntil: number,
	-- cash after the charge; the OLD balance when refused
	cash: number,
	-- demand multiplier in force: 1.25 for a running campaign, 1 otherwise
	multiplier: number,
	-- seconds left on the running campaign (0 when idle), for the refusal message
	runningSeconds: number,
}

--- Validate + apply one `CampaignStartRequest(businessId)` (R12, LTY-17-AC1/AC2). Pure: the
--- caller writes `result.cash` / `result.campaignUntil` into the profile only when `result.ok`.
---
--- At most ONE campaign per business (an active one is refused, never extended or re-charged), and
--- an expired campaign does not block the next purchase — expiry is implied by the clock, so the
--- multiplier reverts to 1 and the guard lets a new campaign through in the same statement.
function MarketLogic.startCampaign(params: CampaignStartParams): CampaignStartResult
	local cost = MarketLogic.campaignCost(params.stars)
	local stored = params.campaignUntil or 0
	local running = MarketLogic.campaignActive(params.campaignUntil, params.nowUnix)
	-- A NaN balance (impossible from a settled profile, possible from a corrupted save) must never
	-- read as "infinitely rich": every comparison against NaN is false, so it is healed to 0 here.
	local cash = if params.cash == params.cash then params.cash else 0

	local result: CampaignStartResult = {
		ok = false,
		reason = nil,
		cost = cost,
		campaignUntil = stored,
		cash = cash,
		multiplier = if running then CAMPAIGN_MULTIPLIER else 1,
		runningSeconds = MarketLogic.campaignRemainingSeconds(params.campaignUntil, params.nowUnix),
	}

	if running then
		result.reason = "active"
		return result
	end
	if cash < cost then
		result.reason = "cash"
		return result
	end

	result.ok = true
	result.campaignUntil = MarketLogic.campaignEndsAt(params.nowUnix)
	result.cash = quantize(cash - cost)
	result.multiplier = CAMPAIGN_MULTIPLIER
	return result
end

--- Campaign weight for one business inside a capture pass. When the caller passes the settlement
--- clock (`nowUnix`), the stored `campaignUntil` is the single source of truth — that is what makes
--- an expired campaign revert on its own, online and in a replayed offline day alike. Without a
--- clock the caller's pre-computed `campaignActive` flag is honoured (compatibility call sites).
local function campaignMultiplier(biz: Business, nowUnix: number?): number
	if nowUnix ~= nil and biz.campaignUntil ~= nil then
		return MarketLogic.campaignShareMultiplier(biz.campaignUntil, nowUnix)
	end
	if biz.campaignActive == true then
		return CAMPAIGN_MULTIPLIER
	end
	return 1
end

--- Deterministic capture for every business against every district's day/night pools.
--- businesses: array (index = position). districtPops / bandMixes / districtCenters:
--- keyed by district id (centers = representative block of the district).
--- nowUnix: optional settlement clock; when given, each business's campaign is evaluated from its
--- stored `campaignUntil`, so an expired campaign scores at 1.0 with no bookkeeping pass.
--- Returns table keyed by business position.
function MarketLogic.captureFor(
	businesses: { Business },
	districtPops: { [string]: number },
	bandMixes: { [string]: BandMix },
	districtCenters: { [string]: { row: number, col: number } },
	nowUnix: number?
): { [number]: CaptureResult }
	local tourists = MarketLogic.CONSTANTS.TOURISTS_PER_DAY

	-- pools per district per window, cached
	local pools: { [string]: { [string]: { [string]: number } } } = {}
	for id, pop in districtPops do
		local mix = bandMixes[id]
		if mix and districtCenters[id] then
			pools[id] = {
				day = MarketLogic.demandPool({
					districtId = id,
					window = "day",
					districtPopulation = pop,
					bandMix = mix,
					touristPopulation = tourists,
				}),
				night = MarketLogic.demandPool({
					districtId = id,
					window = "night",
					districtPopulation = pop,
					bandMix = mix,
					touristPopulation = tourists,
				}),
			}
		end
	end

	local districtIds = {}
	for id in pools do
		table.insert(districtIds, id)
	end
	table.sort(districtIds)

	-- per business: capacity once; capturedDemand accumulates across every pool it serves
	local capacity: { [number]: number } = {}
	local captured: { [number]: number } = {}
	for i, biz in businesses do
		capacity[i] = capacityFor(biz)
		captured[i] = 0
	end

	-- REACH: the fraction of a district's matched demand a shop can actually serve.
	-- Distance attenuates the reachable pool itself (absolute), so a lone far shop earns
	-- less than a lone near shop even with zero competition.
	local function reach(
		biz: Business,
		pop: number,
		mix: BandMix,
		center: { row: number, col: number }
	): number
		if biz.commodity == "lodging" then
			return 1 -- tourists concentrate at the rail station; band model does not apply
		end
		local dist = math.abs(biz.blockRow - center.row) + math.abs(biz.blockCol - center.col)
		local weighted = 0
		for _, band in BANDS do
			local bandPop = MarketLogic.bandPopulation(pop, mix)[band]
			local d = decay(dist, band)
			if d > 0 then
				weighted += bandPop * d * prestigeMatch(band, biz.stars)
			end
		end
		return quantize(weighted / pop)
	end

	for _, districtId in districtIds do
		local pop = districtPops[districtId]
		local mix = bandMixes[districtId]
		local center = districtCenters[districtId]
		for _, poolWindow in { "day", "night" } do
			local pool = pools[districtId][poolWindow]
			for commodity, poolAmount in pool do
				if poolAmount <= 0 then
					continue
				end
				-- base weight (affinity x quality x campaign) x reach per serving business
				local strengths: { [number]: number } = {}
				local totalStrength = 0
				for i, biz in businesses do
					if biz.commodity == commodity and servesWindow(biz.window, poolWindow) then
						local affinity = affinityFor(biz.priceMult)
						local campaign = campaignMultiplier(biz, nowUnix)
						local s = affinity
							* (1 + biz.qualityBonus)
							* campaign
							* reach(biz, pop, mix, center)
						strengths[i] = s
						totalStrength += s
					end
				end
				if totalStrength > 0 then
					for i, s in strengths do
						if s > 0 then
							captured[i] =
								quantize(captured[i] + poolAmount * s / (totalStrength + 1))
						end
					end
				end
			end
		end
	end

	local results: { [number]: CaptureResult } = {}
	for i, biz in businesses do
		local declining = biz.decliningFactor or 1
		local units = math.floor(math.min(capacity[i], captured[i]) * declining)
		results[i] = {
			unitsSold = units,
			revenue = quantize(units * biz.suggestedPrice * biz.priceMult),
			capacity = capacity[i],
			capturedDemand = captured[i],
		}
	end
	return results
end

return MarketLogic
