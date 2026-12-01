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
end
