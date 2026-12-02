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

	-- ── round-04 #5: price elasticity (unblocks LTY-11 streak reset / LTY-12 declining) ─────
	-- ROUND-03B CRITIC FINDING (a real economy bug, not presentation): "demand shows ZERO price
	-- elasticity: price x1.5 -> revenue exactly x1.5, units UNCHANGED." A capacity-bound shop sold
	-- the same units at every price, so a max-price day could never lose money and ADR-007's streak
	-- reset / declining state had no live lever. These cases pin the fix end to end: the pure
	-- response curve, the capacity clamp, and a genuine loss day through the real settlement.

	local Settlement = m["game/SettlementLogic"]

	--- One shop's money terms, so each elasticity case reads as a shop rather than a wall of fields.
	type ShopMoney = {
		commodity: string,
		window: string,
		suggestedPrice: number,
		priceMult: number,
		staff: number,
		staffSlots: number,
		stockCap: number,
		wholesale: number,
		wagePerStaff: number,
		utilityPerDay: number,
		stars: number,
		-- Round-05 knobs: the archetype's own price exponent (Catalog.priceElasticity) and the quality
		-- tier's score bonus. Both optional, so every pre-round-05 fixture reads exactly as it did.
		priceElasticity: number?,
		qualityBonus: number?,
		-- Per-instance economics (BusinessLogic.economicsFor), so a case can prove the band's edges
		-- cannot flip a verdict.
		charm: number?,
		upkeepQuirk: number?,
	}

	--- Run one day through the SAME pure pipeline the server runs (pooled capture -> §5 ledger),
	--- with the neutral economics pair so these numbers isolate the price lever alone.
	local function settleShop(
		money: ShopMoney,
		population: number,
		streak: number,
		decliningDays: number
	)
		local captured = Market.captureFor({
			{
				index = 1,
				commodity = money.commodity,
				window = money.window,
				suggestedPrice = money.suggestedPrice,
				priceMult = money.priceMult,
				qualityBonus = money.qualityBonus or 0,
				staff = money.staff,
				staffSlots = money.staffSlots,
				stockCap = money.stockCap,
				blockRow = 1,
				blockCol = 1,
				stars = money.stars,
				priceElasticity = money.priceElasticity,
				decliningFactor = Settlement.decliningFactor(decliningDays),
			},
		}, { OldTown = population }, MIXES, CENTERS)[1]

		local result = Settlement.settleBusiness({
			day = 1,
			revenue = captured.revenue,
			effectivePrice = money.suggestedPrice * money.priceMult,
			unitsSold = captured.unitsSold,
			stockUnits = math.min(captured.unitsSold, money.stockCap),
			stockCap = money.stockCap,
			wholesale = money.wholesale,
			staff = money.staff,
			wagePerStaff = money.wagePerStaff,
			utilityPerDay = money.utilityPerDay,
			upgrades = { supplier = 0, utilities = 0, training = 0 },
			manager = false,
			districtStars = money.stars,
			streak = streak,
			decliningDays = decliningDays,
			charm = money.charm,
			upkeepQuirk = money.upkeepQuirk,
		})
		return captured, result
	end

	t:test("round-04 #5: elasticity is pinned per commodity family (1.2..1.5)", function()
		local expected = {
			food = 1.2,
			papers = 1.2,
			lodging = 1.2,
			snacks = 1.3,
			meals = 1.35,
			drinks = 1.45,
			entertainment = 1.45,
			clothing = 1.5,
			books = 1.5,
		}
		for commodity, want in expected do
			local got = Market.elasticityFor(commodity)
			assert(got == want, `{commodity} elasticity {got}, expected {want}`)
			assert(
				got >= 1.2 and got <= 1.5,
				`{commodity} elasticity {got} is outside the pinned 1.2..1.5 band`
			)
			-- At the suggested price the response is exactly 1, i.e. the reference case is a no-op.
			assert(Market.priceResponse(1, commodity) == 1, `{commodity} responds at the ref price`)
		end
		assert(
			Market.CONSTANTS.PRICE_ELASTICITY_DEFAULT == 1.3,
			`default elasticity {Market.CONSTANTS.PRICE_ELASTICITY_DEFAULT}`
		)
		assert(Market.elasticityFor("commodity-from-the-future") == 1.3, "unknown family")
		-- An unknown family must never fall back to 1: that would silently restore the bug.
		for commodity, exponent in expected do
			assert(exponent > 1, `{commodity} elasticity {exponent} is not elastic`)
		end
	end)

	t:test("round-04 #5: price x1.5 sells fewer units and earns less than x1.5", function()
		local base =
			Market.captureFor({ bakery(1, 1, 2, 1.0) }, { OldTown = 1000 }, MIXES, CENTERS)[1]
		local dear =
			Market.captureFor({ bakery(1, 1, 2, 1.5) }, { OldTown = 1000 }, MIXES, CENTERS)[1]

		assert(base.unitsSold == 60 and base.revenue == 300, `base {base.unitsSold}/{base.revenue}`)
		-- 60 x 1.5^-1.2 (food) = 36.93 -> 36 units; the critic's fixture used to sell 60 either way.
		assert(dear.unitsSold == 36, `max-price units {dear.unitsSold}, expected 36`)
		assert(dear.revenue == 270, `max-price revenue {dear.revenue}, expected 270`)
		assert(dear.unitsSold < base.unitsSold, "units must FALL as the price rises")
		assert(dear.revenue < base.revenue * 1.5, "revenue still scales linearly with price")
		assert(dear.revenue < base.revenue, "a max-price day out-earned the suggested price")
		assert(
			math.abs(dear.revenue / base.revenue - 0.9) < 1e-9,
			`max-price revenue ratio {dear.revenue / base.revenue}, expected 0.9`
		)
		assert(dear.unitPrice == 7.5, `unit price {dear.unitPrice}`)
		assert(dear.elasticity == 1.2, `food elasticity {dear.elasticity}`)
	end)

	t:test("round-04 #5: the revenue curve peaks at the suggested price", function()
		local sweep = { 0.5, 0.75, 1.0, 1.25, 1.5 }
		local revenue: { [number]: number } = {}
		local units: { [number]: number } = {}
		local best = -1
		local bestAt = 0
		for _, priceMult in sweep do
			local r = Market.captureFor(
				{ bakery(1, 1, 2, priceMult) },
				{ OldTown = 1000 },
				MIXES,
				CENTERS
			)[1]
			revenue[priceMult] = r.revenue
			units[priceMult] = r.unitsSold
			assert(r.unitsSold <= r.capacity, `{r.unitsSold} units above capacity {r.capacity}`)
			if r.revenue > best then
				best = r.revenue
				bestAt = priceMult
			end
		end

		-- Pinned sweep for a capacity-bound Bakery (300 at the nudge = the §3 fixture).
		assert(revenue[0.5] == 150, `pm 0.5 revenue {revenue[0.5]}, expected 150`)
		assert(revenue[0.75] == 225, `pm 0.75 revenue {revenue[0.75]}, expected 225`)
		assert(revenue[1.0] == 300, `pm 1.0 revenue {revenue[1.0]}, expected 300`)
		assert(revenue[1.25] == 281.25, `pm 1.25 revenue {revenue[1.25]}, expected 281.25`)
		assert(revenue[1.5] == 270, `pm 1.5 revenue {revenue[1.5]}, expected 270`)
		assert(bestAt == 1.0, `peak at {bestAt}, expected the suggested price`)
		-- Revenue falls on BOTH sides, so "charge the maximum" and "charge the minimum" are both
		-- worse than the nudge: the price band has a real interior optimum instead of a corner.
		assert(revenue[0.5] < revenue[1.0] and revenue[1.5] < revenue[1.0], "peak is not interior")
		-- ... and a discount at capacity buys no volume (the clamp), only a smaller margin.
		assert(units[0.5] == 60 and units[1.0] == 60, `{units[0.5]} / {units[1.0]} units`)
	end)

	t:test("round-04 #5: a discount buys volume only up to capacity", function()
		-- A shop that cannot fill its stock responds to a discount (books, e = 1.5)...
		local quiet = Market.unitsSold({
			available = 20,
			capacity = 60,
			commodity = "books",
			priceMult = 1,
		})
		local discounted = Market.unitsSold({
			available = 20,
			capacity = 60,
			commodity = "books",
			priceMult = 0.5,
		})
		assert(quiet == 20, `suggested-price units {quiet}, expected 20`)
		assert(discounted == 56, `discounted units {discounted}, expected 56 (20 x 2.828)`)

		-- ... but the return diminishes into the capacity ceiling, never past it.
		for _, priceMult in { 0.5, 0.6, 0.75 } do
			local unitsSold = Market.unitsSold({
				available = 500,
				capacity = 36,
				commodity = "clothing",
				priceMult = priceMult,
			})
			assert(unitsSold == 36, `pm {priceMult} sold {unitsSold} of 36 seats`)
		end
	end)

	t:test("round-04 #5: a junk price multiplier heals to no response, never NaN units", function()
		for _, junk in { 0 / 0, 0, -1, -math.huge } do
			local response = Market.priceResponse(junk, "books")
			assert(response == 1, `junk multiplier {tostring(junk)} gave a {response} response`)
			local unitsSold = Market.unitsSold({
				available = 20,
				capacity = 60,
				commodity = "books",
				priceMult = junk,
			})
			assert(unitsSold == 20, `junk multiplier {tostring(junk)} sold {unitsSold} units`)
		end

		-- Through the whole capture pass: a corrupted record cannot poison the revenue line.
		local corrupt = bakery(1, 1, 2, 1.0)
		corrupt.priceMult = 0 / 0
		local r = Market.captureFor({ corrupt }, { OldTown = 1000 }, MIXES, CENTERS)[1]
		assert(r.revenue == 300, `NaN multiplier earned {r.revenue}, expected the 300 baseline`)
	end)

	t:test(
		"round-04 #5: a thin high-cost shop posts a real loss day at max price (ADR-007)",
		function()
			-- A staffed Theatre whose evening pool it cannot fill (80 citizens -> 40 entertainment units):
			-- the live shape of a shop that is NOT capacity-bound, which is where over-pricing hurts.
			local theatre: ShopMoney = {
				commodity = "entertainment",
				window = "night",
				suggestedPrice = 18,
				priceMult = 1,
				staff = 3,
				staffSlots = 3,
				stockCap = 60,
				wholesale = 6,
				wagePerStaff = 25,
				utilityPerDay = 25,
				stars = 2,
			}

			local refCaptured, ref = settleShop(theatre, 80, 0, 0)
			assert(refCaptured.unitsSold == 13, `ref units {refCaptured.unitsSold}, expected 13`)
			assert(refCaptured.revenue == 234, `ref revenue {refCaptured.revenue}, expected 234`)
			assert(ref.net == 32.6, `ref net {ref.net}, expected +32.6 (a profitable day)`)
			assert(ref.streak == 1, `ref streak {ref.streak}`)

			-- Same shop, same day, price x1.5: the demand it cannot serve evaporates and the fixed wage
			-- bill does not, so the day genuinely loses money (was: revenue x1.5, net +66).
			theatre.priceMult = 1.5
			local dearCaptured, dear = settleShop(theatre, 80, ref.streak, ref.decliningDays)
			assert(
				dearCaptured.unitsSold == 5,
				`max-price units {dearCaptured.unitsSold}, expected 5`
			)
			assert(dear.revenue == 135, `max-price revenue {dear.revenue}, expected 135`)
			assert(
				dear.revenue < ref.revenue * 1.5,
				`revenue still linear in price ({dear.revenue})`
			)
			assert(dear.net == -8.5, `max-price net {dear.net}, expected -8.5 (a loss day)`)
			assert(dear.streak == 0, `streak {dear.streak}: ADR-007 must reset it on a loss day`)
			assert(dear.decliningDays == 1, `decliningDays {dear.decliningDays}`)

			-- LTY-11's gate reads exactly that streak: the reset refuses the next permit slot.
			local BusinessLogic = m["game/BusinessLogic"]
			local claim = BusinessLogic.claimPermit({ permits = 1, slot = 2, streak = dear.streak })
			assert(claim.ok == false, "a loss day still unlocked the next permit slot")
			assert(
				claim.reason == "chain",
				`claim reason {tostring(claim.reason)}, expected "chain"`
			)
			assert(
				BusinessLogic.streakChip(dear.streak).positive == false,
				"the HUD chip reads positive after a loss day"
			)

			-- Three such days enter the declining state (LTY-12) with no QA command involved.
			local decliningDays = 0
			for day = 1, 3 do
				local _, result = settleShop(theatre, 80, 0, decliningDays)
				assert(result.net < 0, `decline day {day} net {result.net}`)
				decliningDays = result.decliningDays
				assert(decliningDays == day, `decliningDays after day {day} is {decliningDays}`)
			end
			assert(Settlement.isDeclining(decliningDays) == true, "three loss days did not decline")
		end
	)

	t:test(
		"round-04 #5: the §3 healthy Bakery day is bit-identical at the suggested price",
		function()
			local captured, result = settleShop({
				commodity = "food",
				window = "day",
				suggestedPrice = 5,
				priceMult = 1,
				staff = 2,
				staffSlots = 2,
				stockCap = 60,
				wholesale = 2,
				wagePerStaff = 20,
				utilityPerDay = 10,
				stars = 2,
			}, 1000, 0, 0)

			assert(captured.unitsSold == 60, `units {captured.unitsSold}`)
			assert(captured.revenue == 300, `revenue {captured.revenue}`)
			assert(captured.unitPrice == 5 and captured.elasticity == 1.2, "diagnostics")
			assert(
				captured.capturedDemand > 300 and captured.capturedDemand < 450,
				`captured {captured.capturedDemand}`
			)
			-- GAME_SPEC §3: revenue 300 - stock 120 - wages 40 - utilities 10 - rent 30 = +100.
			assert(result.stock == 120, `stock {result.stock}`)
			assert(result.wages == 40, `wages {result.wages}`)
			assert(result.utilities == 10, `utilities {result.utilities}`)
			assert(result.rent == 30, `rent {result.rent}`)
			assert(result.net == 100, `net {result.net}`)
			assert(
				result.streak == 1 and result.declining == false,
				"a healthy day must not decline"
			)
		end
	)

	-- ── round-05 #6: the loss day is REACHABLE on the shop every player owns first ──────────────
	-- ROUND-04 CRITIC: "a Grocer at max price with quality 3 still nets +175/day" - so the price tag was
	-- decorative for the starter trade. The cause is structural: a capacity-bound shop sells
	-- `capacity x priceMult^-e` units, and with a 1.2 exponent a x1.5 price keeps 61.5% of the volume,
	-- which earns MORE per unit than the suggested price. Two rounds of content tuning (a higher fixed
	-- wage bill) can only shift BOTH days down together, never the gap between them, so the archetype
	-- now also carries its own price sensitivity (Catalog.priceElasticity = 4: a grocer's customer walks
	-- to the next counter, the canal stalls, the NPC shops). The Grocer's fixed bill (3 staff x 30 +
	-- 30 utilities) is what turns a volume collapse into a NEGATIVE day while the suggested price stays
	-- comfortably healthy (§6 "breakable by bad pricing (\u00b150%)").
	t:test(
		"round-05: a max-price Grocer day is a real loss, the suggested price is healthy",
		function()
			local Catalog = m["game/Catalog"]
			local grocer = Catalog.get("Grocer")
			assert(grocer ~= nil, "the catalog must carry the Grocer")
			assert(
				grocer.priceElasticity == 4,
				`Grocer priceElasticity {tostring(grocer.priceElasticity)}`
			)
			assert(
				grocer.priceElasticity >= Catalog.PRICE_ELASTICITY_MIN
					and grocer.priceElasticity <= Catalog.PRICE_ELASTICITY_MAX,
				"the override lives inside the healed band"
			)
			-- It is the ONLY archetype with an override: the Bakery anchor and every other trade keep their
			-- commodity family's exponent (1.2..1.5), so no other fixture moves.
			for id, archetype in Catalog.archetypes do
				if id ~= "Grocer" then
					assert(
						archetype.priceElasticity == nil,
						`{id} must not carry a price-elasticity override`
					)
				end
			end

			local shop: ShopMoney = {
				commodity = grocer.commodity,
				window = grocer.window,
				suggestedPrice = grocer.suggestedPrice,
				priceMult = 1,
				staff = grocer.staffSlots, -- default staffing: every slot filled
				staffSlots = grocer.staffSlots,
				stockCap = grocer.stockCap,
				wholesale = grocer.wholesale,
				wagePerStaff = grocer.wagePerStaff,
				utilityPerDay = grocer.utilityPerDay,
				stars = 2, -- Old Town, the Grocer's starter district
				priceElasticity = grocer.priceElasticity,
			}

			-- SUGGESTED PRICE: the §6 healthy shape. 80 units x 6 = 480 revenue, stock 240, wages 90,
			-- utilities 25, rent 48 -> +77.
			local suggestedCaptured, suggested = settleShop(shop, 1000, 0, 0)
			assert(
				suggestedCaptured.unitsSold == 80,
				`suggested units {suggestedCaptured.unitsSold}`
			)
			assert(
				suggestedCaptured.revenue == 480,
				`suggested revenue {suggestedCaptured.revenue}`
			)
			assert(suggestedCaptured.elasticity == 4, `elasticity {suggestedCaptured.elasticity}`)
			assert(suggested.stock == 240, `suggested stock {suggested.stock}`)
			assert(suggested.wages == 90, `suggested wages {suggested.wages}`)
			assert(suggested.utilities == 25, `suggested utilities {suggested.utilities}`)
			assert(suggested.rent == 48, `suggested rent {suggested.rent}`)
			assert(suggested.net == 77, `suggested net {suggested.net}, expected +77`)
			assert(suggested.net >= 40, "the suggested price must stay comfortably healthy")
			assert(suggested.streak == 1 and suggested.decliningDays == 0, "a healthy day streaks")

			-- MAX PRICE (x1.5 with elasticity): 15 units x 9 = 135 revenue, stock 45, the SAME 115 of fixed
			-- costs, rent 13.5 -> -38.5. A real loss day, not a rounding accident.
			shop.priceMult = 1.5
			local dearCaptured, dear =
				settleShop(shop, 1000, suggested.streak, suggested.decliningDays)
			assert(
				dearCaptured.unitsSold == 15,
				`max-price units {dearCaptured.unitsSold}, expected 15`
			)
			assert(
				dearCaptured.revenue == 135,
				`max-price revenue {dearCaptured.revenue}, expected 135`
			)
			assert(dear.net == -38.5, `max-price net {dear.net}, expected -38.5`)
			assert(dear.net < 0, "the max-price day must LOSE money")
			assert(
				dear.net - suggested.net <= -70,
				`the price lever moves net by {dear.net - suggested.net}`
			)
			assert(
				dear.streak == 0,
				`streak {dear.streak}: a loss day resets the permit chain (LTY-11)`
			)
			assert(dear.decliningDays == 1, `decliningDays {dear.decliningDays}`)
			-- The revenue does NOT follow the price tag: x1.5 price, x0.28 takings.
			assert(
				dearCaptured.revenue < suggestedCaptured.revenue,
				"a max-price day out-earned the suggested price"
			)

			-- QUALITY IS NOT A SUBSTITUTE FOR PRICING: the critic's exact fixture (quality 3 = +50% score)
			-- still posts the same loss, because the shop is capacity-bound either way and the gouging
			-- customers never walk in. This is the case that used to read +175.
			shop.qualityBonus = 0.5
			local richCaptured, rich = settleShop(shop, 1000, 0, 0)
			assert(
				richCaptured.capturedDemand > dearCaptured.capturedDemand,
				"quality 3 must capture more demand pool"
			)
			assert(
				richCaptured.unitsSold == dearCaptured.unitsSold,
				"capacity binds at both qualities"
			)
			assert(
				rich.net == dear.net,
				`quality 3 net {rich.net}, expected the same max-price loss`
			)
			assert(rich.net < 0, "quality 3 rescued a gouging price (the round-04 finding)")

			-- ... and the SAME shop at quality 3 on the suggested price is still healthy.
			shop.priceMult = 1
			local _, richSuggested = settleShop(shop, 1000, 0, 0)
			assert(
				richSuggested.net == suggested.net,
				`quality 3 suggested net {richSuggested.net}`
			)
			assert(richSuggested.net >= 40, "quality 3 at the suggested price must stay healthy")

			-- The per-instance charm/upkeep band (x0.95..1.05 / x0.97..1.03) cannot flip either verdict:
			-- the worst roll still loses at max price and still keeps +40 at the suggested one, so a
			-- player's price decision is never decided by their building's hidden flavour roll.
			shop.qualityBonus = nil
			shop.priceMult = 1.5
			shop.charm = 1.05
			shop.upkeepQuirk = 0.97
			local _, bestMax = settleShop(shop, 1000, 0, 0)
			shop.charm = 0.95
			shop.upkeepQuirk = 1.03
			local _, worstMax = settleShop(shop, 1000, 0, 0)
			assert(bestMax.net < 0, `best-roll max-price net {bestMax.net} must still be a loss`)
			assert(worstMax.net < bestMax.net, "the worst roll must earn less than the best one")
			shop.priceMult = 1
			local _, worstSuggested = settleShop(shop, 1000, 0, 0)
			assert(
				worstSuggested.net >= 40,
				`worst-roll suggested net {worstSuggested.net} must stay healthy`
			)
			shop.charm = nil
			shop.upkeepQuirk = nil

			-- Three max-price days reach the ADR-007 declining state with no QA command involved.
			shop.priceMult = 1.5
			local decliningDays = 0
			for day = 1, 3 do
				local _, result = settleShop(shop, 1000, 0, decliningDays)
				assert(result.net < 0, `decline day {day} net {result.net}`)
				decliningDays = result.decliningDays
			end
			assert(Settlement.isDeclining(decliningDays) == true, "three loss days did not decline")
		end
	)

	t:test(
		"round-05: a per-archetype elasticity override is healed into the pinned band",
		function()
			-- Family default (no override) is unchanged everywhere (the Bakery anchor reads 1.2).
			assert(Market.effectiveElasticity("food", nil) == 1.2, "food default")
			assert(Market.effectiveElasticity("books", nil) == 1.5, "books default")
			assert(Market.effectiveElasticity("bogus", nil) == 1.3, "unknown commodity default")

			-- An override inside the band is applied as given.
			assert(Market.effectiveElasticity("food", 4) == 4, "the Grocer's 4.0 exponent")
			assert(Market.priceResponse(1.5, "food", 4) == 0.198, "1.5^-4 quantized")
			assert(Market.priceResponse(1, "food", 4) == 1, "the reference price is a no-op")

			-- Junk is healed, never trusted: a save cannot make a shop price-blind (which would restore the
			-- round-03b bug) nor make it stop selling at a 1.01 price.
			for _, junk in { 0, -3, 0 / 0, -math.huge } do
				local healed = Market.effectiveElasticity("food", junk)
				assert(
					healed == 1.2,
					`junk override {tostring(junk)} healed to {healed}, expected 1.2`
				)
			end
			assert(Market.effectiveElasticity("food", 99) == 4, "an absurd override clamps to 4")
			assert(Market.effectiveElasticity("food", 3.0004) == 3, "overrides are 1e-3 quantized")

			-- Through the capture pass: the override is carried by the business record, not by the commodity.
			local plain = bakery(1, 1, 2, 1.5)
			local steep = bakery(1, 1, 2, 1.5)
			steep.priceElasticity = 4
			local captured = Market.captureFor({ plain, steep }, { OldTown = 1000 }, MIXES, CENTERS)
			assert(captured[1].elasticity == 1.2, `plain elasticity {captured[1].elasticity}`)
			assert(captured[2].elasticity == 4, `overridden elasticity {captured[2].elasticity}`)
			assert(
				captured[2].unitsSold < captured[1].unitsSold,
				"the steeper shop must sell fewer units at the same price"
			)
		end
	)

	t:test("round-04 #5: elasticity is deterministic and quantized to 1e-3", function()
		local cases = { { 1.5, "food" }, { 0.75, "books" }, { 1.25, "clothing" }, { 1.5, "bogus" } }
		for _, case in cases do
			local first = Market.priceResponse(case[1], case[2])
			local second = Market.priceResponse(case[1], case[2])
			assert(first == second, `{case[2]} response is not reproducible`)
			assert(
				math.abs(first * 1000 - math.floor(first * 1000 + 0.5)) < 1e-9,
				`{case[2]} response {first} is not 1e-3 quantized`
			)
		end
		assert(Market.priceResponse(1.5, "food") == 0.615, "food @1.5")
		assert(Market.priceResponse(0.5, "clothing") == 2.828, "clothing @0.5")

		local shops = {
			bakery(1, 1, 2, 1.0),
			{
				index = 2,
				commodity = "books",
				window = "day",
				suggestedPrice = 12,
				priceMult = 1.5,
				qualityBonus = 0,
				staff = 1,
				staffSlots = 1,
				stockCap = 30,
				blockRow = 1,
				blockCol = 2,
				stars = 2,
			},
			{
				index = 3,
				commodity = "clothing",
				window = "day",
				suggestedPrice = 20,
				priceMult = 0.75,
				qualityBonus = 0.25,
				staff = 2,
				staffSlots = 2,
				stockCap = 25,
				blockRow = 1,
				blockCol = 4,
				stars = 2,
			},
		}
		local one = Market.captureFor(shops, { OldTown = 1000 }, MIXES, CENTERS)
		local two = Market.captureFor(shops, { OldTown = 1000 }, MIXES, CENTERS)
		for i = 1, 3 do
			assert(one[i].unitsSold == two[i].unitsSold, `shop {i} units diverged`)
			assert(one[i].revenue == two[i].revenue, `shop {i} revenue diverged`)
			assert(one[i].capturedDemand == two[i].capturedDemand, `shop {i} capture diverged`)
			assert(one[i].unitPrice == two[i].unitPrice, `shop {i} unit price diverged`)
			assert(one[i].elasticity == two[i].elasticity, `shop {i} elasticity diverged`)
		end
		-- The over-priced book shop sells less than the same shop at the nudge; the discounted
		-- clothes shop is clamped by its 25-unit stock, so it cannot sell its way to free money.
		assert(one[2].unitsSold < 30, `over-priced books sold {one[2].unitsSold} of 30`)
		assert(
			one[3].unitsSold == 25,
			`discounted clothes sold {one[3].unitsSold}, expected the 25 cap`
		)
	end)
end
