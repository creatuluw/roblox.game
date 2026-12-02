--!strict
-- tests/market_logic.spec.luau
-- Hand-computed regression fixtures for the demand/capture engine.
-- Fixture district populations: blocks {Docks 8, OldTown 12, Midtown 12, Uptown 10, Parkside 6}
-- -> largest remainder over 4000: Docks 667, OldTown 1000, Midtown 1000, Uptown 833, Parkside 500.
-- OldTown bandMix {.45, .35, .2} -> bands {450, 350, 200} exactly.

return function(t, m)
	local Market = m["game/MarketLogic"]

	local BLOCKS = { Docks = 8, OldTown = 12, Midtown = 12, Uptown = 10, Parkside = 6 }
	local MIXES = {
		Docks = { low = 0.6, mid = 0.3, high = 0.1 },
		OldTown = { low = 0.45, mid = 0.35, high = 0.2 },
		Midtown = { low = 0.3, mid = 0.4, high = 0.3 },
		Uptown = { low = 0.2, mid = 0.4, high = 0.4 },
		Parkside = { low = 0.1, mid = 0.35, high = 0.55 },
	}
	local CENTERS = {
		Docks = { row = 1, col = 8 },
		OldTown = { row = 1, col = 1 },
		Midtown = { row = 2, col = 4 },
		Uptown = { row = 4, col = 6 },
		Parkside = { row = 6, col = 6 },
	}

	local function bakery(
		row: number,
		col: number,
		staff: number,
		priceMult: number,
		campaign: boolean?
	)
		return {
			index = 1,
			commodity = "food",
			window = "day",
			suggestedPrice = 5,
			priceMult = priceMult,
			qualityBonus = 0,
			staff = staff,
			staffSlots = 2,
			stockCap = 60,
			blockRow = row,
			blockCol = col,
			stars = 2,
			campaignActive = campaign or false,
		}
	end

	t:test("populationByDistrict sums to 4000 with largest remainder", function()
		local pops = Market.populationByDistrict(BLOCKS)
		local sum = 0
		for _, pop in pops do
			sum += pop
		end
		assert(sum == 4000, `population sums to {sum}`)
		assert(pops.OldTown == 1000, `OldTown {pops.OldTown}`)
		assert(pops.Docks == 667, `Docks {pops.Docks} (largest remainder takes the spare unit)`)
		assert(pops.Uptown == 833, `Uptown {pops.Uptown}`)
	end)

	t:test("bandPopulation exact for OldTown", function()
		local b = Market.bandPopulation(1000, MIXES.OldTown)
		assert(b.low == 450 and b.mid == 350 and b.high == 200, `{b.low},{b.mid},{b.high}`)
	end)

	t:test("demandPool: citizen food pool = population (all bands buy food)", function()
		local pool = Market.demandPool({
			districtId = "OldTown",
			window = "day",
			districtPopulation = 1000,
			bandMix = MIXES.OldTown,
			touristPopulation = 0,
		})
		assert(pool.food == 1000, `food {pool.food}`)
	end)

	t:test("demandPool: tourists land only at Docks; lodging only in the night pool", function()
		local docksNight = Market.demandPool({
			districtId = "Docks",
			window = "night",
			districtPopulation = 667,
			bandMix = MIXES.Docks,
			touristPopulation = 300,
		})
		assert(docksNight.lodging == 300, `lodging {docksNight.lodging}`)
		local docksDay = Market.demandPool({
			districtId = "Docks",
			window = "day",
			districtPopulation = 667,
			bandMix = MIXES.Docks,
			touristPopulation = 300,
		})
		assert((docksDay.lodging or 0) == 0, `day lodging {docksDay.lodging or 0}`)
		local oldTownNight = Market.demandPool({
			districtId = "OldTown",
			window = "night",
			districtPopulation = 1000,
			bandMix = MIXES.OldTown,
			touristPopulation = 300,
		})
		assert((oldTownNight.lodging or 0) == 0, "tourists do not pool outside Docks")
		assert(
			oldTownNight.meals == 1000 * 0.5 + 0,
			`no tourist spillover to OldTown meals {oldTownNight.meals}`
		)
	end)

	t:test("healthy full-staff bakery: capacity binds at 60 units, revenue 300", function()
		local r = Market.captureFor({ bakery(1, 1, 2, 1.0) }, { OldTown = 1000 }, MIXES, CENTERS)
		local r1 = r[1]
		assert(r1.capacity == 60, `capacity {r1.capacity}`)
		assert(r1.unitsSold == 60, `units {r1.unitsSold}`)
		assert(r1.revenue == 300, `revenue {r1.revenue}`)
		assert(r1.capturedDemand > 300 and r1.capturedDemand < 450, `captured {r1.capturedDemand}`)
	end)

	t:test("zero staff clamps capacity to 60%", function()
		local r = Market.captureFor({ bakery(1, 1, 0, 1.0) }, { OldTown = 1000 }, MIXES, CENTERS)
		assert(r[1].capacity == 36, `capacity {r[1].capacity}`)
		assert(r[1].unitsSold == 36, `units {r[1].unitsSold}`)
		assert(r[1].revenue == 180, `revenue {r[1].revenue}`)
	end)

	t:test("campaign raises captured demand when capacity is binding", function()
		local plain = Market.captureFor(
			{ bakery(1, 1, 0, 1.0) },
			{ OldTown = 1000 },
			MIXES,
			CENTERS
		)
		local campaigned = Market.captureFor(
			{ bakery(1, 1, 0, 1.0, true) },
			{ OldTown = 1000 },
			MIXES,
			CENTERS
		)
		assert(
			campaigned[1].capturedDemand > plain[1].capturedDemand,
			`{campaigned[1].capturedDemand} !> {plain[1].capturedDemand}`
		)
		-- both clamp to the same capacity-bound units
		assert(campaigned[1].unitsSold == 36, `units {campaigned[1].unitsSold}`)
	end)

	t:test("distance decay: a Docks bakery captures far less of OldTown's pool", function()
		local near = Market.captureFor({ bakery(1, 1, 2, 1.0) }, { OldTown = 1000 }, MIXES, CENTERS)
		local far = Market.captureFor({ bakery(1, 8, 2, 1.0) }, { OldTown = 1000 }, MIXES, CENTERS)
		assert(
			far[1].capturedDemand < near[1].capturedDemand,
			`far {far[1].capturedDemand} !< {near[1].capturedDemand}`
		)
		-- 7 blocks away: only low-band walkers reach it, so units strictly under capacity 60
		assert(far[1].unitsSold < 60 and far[1].unitsSold > 0, `far units {far[1].unitsSold}`)
	end)

	t:test("beyond the low-band travel limit captures nothing", function()
		-- Parkside center (6,6) vs bakery at (1,1): manhattan distance 10 > 8 -> zero
		local r = Market.captureFor({ bakery(1, 1, 2, 1.0) }, { Parkside = 500 }, MIXES, CENTERS)
		assert(r[1].capturedDemand == 0, `captured {r[1].capturedDemand}`)
		assert(r[1].unitsSold == 0, `units {r[1].unitsSold}`)
	end)

	t:test("two identical shops split the pool: each gets strictly less than alone", function()
		local b1 = bakery(1, 1, 2, 1.0)
		b1.index = 1
		local b2 = bakery(1, 1, 2, 1.0)
		b2.index = 2
		local solo = Market.captureFor({ bakery(1, 1, 0, 1.0) }, { OldTown = 100 }, MIXES, CENTERS)
		local duo = Market.captureFor({ b1, b2 }, { OldTown = 100 }, MIXES, CENTERS)
		assert(duo[1].capturedDemand == duo[2].capturedDemand, "symmetric shops must split evenly")
		assert(
			duo[1].capturedDemand < solo[1].capturedDemand,
			"each shop's share thins under competition"
		)
	end)

	t:test("price affinity: cheaper priceMult captures strictly more demand", function()
		local cheap = Market.captureFor(
			{ bakery(1, 1, 0, 0.5) },
			{ OldTown = 1000 },
			MIXES,
			CENTERS
		)
		local pricey = Market.captureFor(
			{ bakery(1, 1, 0, 1.5) },
			{ OldTown = 1000 },
			MIXES,
			CENTERS
		)
		assert(
			cheap[1].capturedDemand > pricey[1].capturedDemand,
			"affinity must favor lower priceMult"
		)
	end)

	t:test("hotel at the Docks sells tourist lodging at night, capacity-bound", function()
		local hotel = {
			index = 1,
			commodity = "lodging",
			window = "all",
			suggestedPrice = 35,
			priceMult = 1.0,
			qualityBonus = 0,
			staff = 4,
			staffSlots = 4,
			stockCap = 20,
			blockRow = 1,
			blockCol = 8,
			stars = 1,
		}
		local r = Market.captureFor({ hotel }, { Docks = 667 }, MIXES, CENTERS)
		-- lodging weight = affinity(1.0) = 0.75, so captured = 300 * 0.75 / (0.75 + 1) = 128.571
		assert(r[1].capturedDemand == 128.571, `captured {r[1].capturedDemand}`)
		assert(r[1].unitsSold == 20, `units {r[1].unitsSold} (capacity binds)`)
		assert(r[1].revenue == 700, `revenue {r[1].revenue}`)
	end)

	t:test("declining factor scales units down", function()
		local healthy = Market.captureFor(
			{ bakery(1, 1, 0, 0.5) },
			{ OldTown = 100 },
			MIXES,
			CENTERS
		)
		local decliningBakery = bakery(1, 1, 0, 0.5)
		decliningBakery.decliningFactor = 0.9
		local declining = Market.captureFor({ decliningBakery }, { OldTown = 100 }, MIXES, CENTERS)
		assert(declining[1].unitsSold < healthy[1].unitsSold, "decline must cut units")
	end)

	-- ── LTY-17 campaigns: R12 price, 24 h window, +25% weight, one at a time (ADR-016) ───────

	--- The settlement clock these cases share; every campaign assertion is relative to it.
	local NOW = 1_700_000_000
	local DAY_SECONDS = 24 * 60 * 60

	t:test("LTY-17: campaign price is 100 x district stars (R12 / §6)", function()
		assert(Market.campaignCost(1) == 100, `Docks ★1 got {Market.campaignCost(1)}`)
		assert(Market.campaignCost(2) == 200, `OldTown ★2 got {Market.campaignCost(2)}`)
		assert(Market.campaignCost(3) == 300, `Midtown ★3 got {Market.campaignCost(3)}`)
		assert(Market.campaignCost(4) == 400, `Uptown ★4 got {Market.campaignCost(4)}`)
		assert(Market.campaignCost(5) == 500, `Parkside ★5 got {Market.campaignCost(5)}`)
		-- junk stars clamp into the ★1..★5 band: a broken input never yields a free campaign
		assert(Market.campaignCost(0) == 100, `★0 got {Market.campaignCost(0)}`)
		assert(Market.campaignCost(9) == 500, `★9 got {Market.campaignCost(9)}`)
		assert(Market.campaignCost(2.4) == 200, `★2.4 got {Market.campaignCost(2.4)}`)
	end)

	t:test("LTY-17-AC1: a Docks bakery with 100 cash buys a 24 h campaign", function()
		local started = Market.startCampaign({
			cash = 100,
			stars = 1,
			campaignUntil = 0,
			nowUnix = NOW,
		})
		assert(started.ok == true, `refused: {tostring(started.reason)}`)
		assert(started.cost == 100, `cost {started.cost}`)
		assert(started.cash == 0, `cash after the charge {started.cash} (expected 100 - 100)`)
		assert(
			started.campaignUntil == NOW + DAY_SECONDS,
			`campaignUntil {started.campaignUntil}, expected now + 24 h`
		)
		assert(started.multiplier == 1.25, `multiplier {started.multiplier}`)
		-- the window is half-open: running right up to the end, over at the end
		assert(Market.campaignActive(started.campaignUntil, NOW) == true, "must be active at once")
		assert(
			Market.campaignActive(started.campaignUntil, started.campaignUntil - 1) == true,
			"must still be active one second before the end"
		)
		assert(
			Market.campaignActive(started.campaignUntil, started.campaignUntil) == false,
			"must be over at the end timestamp"
		)
		assert(Market.campaignActive(nil, NOW) == false, "no campaign stored means no campaign")
		assert(
			Market.campaignShareMultiplier(nil, NOW) == 1,
			"multiplier must be 1 without a campaign"
		)
	end)

	t:test("LTY-17-AC1: an active campaign adds the x1.25 weight in MarketLogic", function()
		local runningUntil = NOW + DAY_SECONDS
		local plain = bakery(1, 1, 0, 1.0)
		plain.campaignUntil = 0
		local advertised = bakery(1, 1, 0, 1.0)
		advertised.campaignUntil = runningUntil

		-- Thin pool + zero staff: capacity does not bind, so captured demand is pure weight.
		local active = Market.captureFor(
			{ plain, advertised },
			{ OldTown = 100 },
			MIXES,
			CENTERS,
			NOW
		)
		assert(active[1].capturedDemand > 0, "the plain shop must still capture something")
		local ratio = active[2].capturedDemand / active[1].capturedDemand
		assert(
			math.abs(ratio - 1.25) < 1e-3,
			`campaign weight ratio {ratio}, expected the R12 x1.25`
		)

		-- The same two shops one second past expiry: the multiplier has reverted to 1.0 and the
		-- advertised shop captures exactly what an identical non-advertising shop captures.
		local expired = Market.captureFor(
			{ plain, advertised },
			{ OldTown = 100 },
			MIXES,
			CENTERS,
			runningUntil
		)
		assert(
			math.abs(expired[2].capturedDemand - expired[1].capturedDemand) < 1e-3,
			`expired shop {expired[2].capturedDemand} != plain shop {expired[1].capturedDemand}`
		)
		assert(
			expired[1].capturedDemand > active[1].capturedDemand,
			`competitor share {expired[1].capturedDemand} must rise from {active[1].capturedDemand}`
		)

		-- The legacy flag path still works: a caller without a clock passes campaignActive = true.
		local flagged = bakery(1, 1, 0, 1.0, true)
		local legacy = Market.captureFor({ plain, flagged }, { OldTown = 100 }, MIXES, CENTERS)
		assert(
			math.abs(legacy[2].capturedDemand / legacy[1].capturedDemand - 1.25) < 1e-3,
			"campaignActive must still apply the x1.25 weight"
		)
	end)

	t:test("LTY-17-AC2: one campaign at a time; after expiry a new one is accepted", function()
		local first = Market.startCampaign({
			cash = 300,
			stars = 2,
			campaignUntil = 0,
			nowUnix = NOW,
		})
		assert(first.ok == true, `first campaign refused: {tostring(first.reason)}`)
		assert(first.cost == 200 and first.cash == 100, `cost {first.cost} cash {first.cash}`)

		-- One hour in, the same player asks again: refused, and nothing is charged or extended.
		local second = Market.startCampaign({
			cash = first.cash,
			stars = 2,
			campaignUntil = first.campaignUntil,
			nowUnix = NOW + 3600,
		})
		assert(second.ok == false and second.reason == "active", `reason {tostring(second.reason)}`)
		assert(second.cash == first.cash, `a refused campaign charged cash: {second.cash}`)
		assert(second.campaignUntil == first.campaignUntil, "a refused campaign moved the window")
		assert(second.multiplier == 1.25, "the running campaign keeps its multiplier")
		assert(second.runningSeconds == 23 * 3600, `runningSeconds {second.runningSeconds}`)

		-- Past expiry: multiplier reverted, and the same request now goes through.
		local expiry = first.campaignUntil
		assert(
			Market.campaignShareMultiplier(first.campaignUntil, expiry) == 1,
			"an expired campaign must revert to x1"
		)
		local third = Market.startCampaign({
			cash = 200,
			stars = 2,
			campaignUntil = first.campaignUntil,
			nowUnix = expiry,
		})
		assert(third.ok == true, `renewal after expiry refused: {tostring(third.reason)}`)
		assert(third.cash == 0, `renewal cash {third.cash}`)
		assert(
			third.campaignUntil == expiry + DAY_SECONDS,
			`renewal must run another 24 h from the new now, got {third.campaignUntil}`
		)
	end)

	t:test("LTY-17: a campaign is refused when cash is below 100 x stars", function()
		local short = Market.startCampaign({
			cash = 99,
			stars = 1,
			campaignUntil = 0,
			nowUnix = NOW,
		})
		assert(short.ok == false and short.reason == "cash", `reason {tostring(short.reason)}`)
		assert(short.cash == 99, "a refused campaign must not charge")
		assert(short.campaignUntil == 0, "a refused campaign must not open a window")
		assert(short.cost == 100, `the panel needs the price even on a refusal, got {short.cost}`)

		local parkside = Market.startCampaign({
			cash = 499,
			stars = 5,
			campaignUntil = 0,
			nowUnix = NOW,
		})
		assert(
			parkside.ok == false and parkside.reason == "cash" and parkside.cost == 500,
			`★5 needs 500, got ok={tostring(parkside.ok)} cost={parkside.cost}`
		)

		-- Order matters: a running campaign is reported as "active" even for a broke player, so
		-- the panel never tells someone to earn cash for a lever that is already running.
		local brokeButRunning = Market.startCampaign({
			cash = 0,
			stars = 1,
			campaignUntil = NOW + 3600,
			nowUnix = NOW,
		})
		assert(
			brokeButRunning.reason == "active",
			`reason {tostring(brokeButRunning.reason)}, expected active first`
		)

		-- A corrupted NaN balance must not read as "infinitely rich" (NaN < x is always false).
		local corrupt = Market.startCampaign({
			cash = 0 / 0,
			stars = 1,
			campaignUntil = 0,
			nowUnix = NOW,
		})
		assert(
			corrupt.ok == false and corrupt.reason == "cash",
			`NaN cash -> {tostring(corrupt.reason)}`
		)
		assert(corrupt.cash == 0, `NaN cash healed to {corrupt.cash}`)
	end)
end
