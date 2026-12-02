--!strict
-- tests/business_logic.spec.luau
-- Contract for src/shared/BusinessLogic.luau: the placement guard (R4/R15), price/quality
-- validation, the R13 upgrade ladder, the R5 daily-cost breakdown (must reproduce the spec's
-- "your day costs ≈ 170" fixture from GAME_SPEC §9) and the staff helpers.
-- Pure module, so every case runs headless: `lune run tools/test.luau leon-tycoon`.

return function(t, m)
	local BusinessLogic = m["game/BusinessLogic"]

	--- A placement request that passes every guard; individual cases break one field at a time.
	local function placeParams(overrides: { [string]: any }?): any
		local params = {
			permit = 1,
			cash = 700,
			slabOwned = true,
			slabEmpty = true,
			archetypeUnlocked = true,
			buildCost = 500,
			businessesCount = 1,
			-- The caller's CityLogic.isParkCenter answer for the slab's block; false = buildable land.
			parkBlock = false,
		}
		if overrides then
			for key, value in overrides do
				params[key] = value
			end
		end
		return params
	end

	--- the spec's healthy Bakery day: 60 units at wholesale 2, 2 staff at 20, utilities 10.
	local function dailyParams(overrides: { [string]: any }?): any
		local params = {
			wholesale = 2,
			stockCap = 60,
			stockUnits = 60,
			wagePerStaff = 20,
			staff = 2,
			utilityPerDay = 10,
			upgrades = { supplier = 0, utilities = 0, training = 0 },
			manager = false,
		}
		if overrides then
			for key, value in overrides do
				params[key] = value
			end
		end
		return params
	end

	t:test("MAX_BUSINESSES and MAX_UPGRADE_TIER are the designed caps", function()
		assert(BusinessLogic.MAX_BUSINESSES == 10, `MAX_BUSINESSES {BusinessLogic.MAX_BUSINESSES}`)
		assert(
			BusinessLogic.MAX_UPGRADE_TIER == 3,
			`MAX_UPGRADE_TIER {BusinessLogic.MAX_UPGRADE_TIER}`
		)
	end)

	t:test("validatePlace accepts a legal request", function()
		local ok, reason = BusinessLogic.validatePlace(placeParams())
		assert(ok == true, `expected acceptance, got {tostring(reason)}`)
		assert(reason == nil, `reason must be nil on success, got {tostring(reason)}`)
	end)

	t:test("validatePlace rejects at the 10-business cap", function()
		local ok, reason = BusinessLogic.validatePlace(placeParams({ businessesCount = 10 }))
		assert(ok == false and reason == "cap", `got {tostring(ok)} / {tostring(reason)}`)
		-- nine businesses is still one slot short of the cap, so it may place
		local okNine = BusinessLogic.validatePlace(placeParams({ businessesCount = 9 }))
		assert(okNine == true, "9 businesses must still be allowed")
	end)

	t:test("validatePlace rejects a slab the player does not own", function()
		local ok, reason = BusinessLogic.validatePlace(placeParams({ slabOwned = false }))
		assert(ok == false and reason == "not-owned", `got {tostring(ok)} / {tostring(reason)}`)
	end)

	t:test("validatePlace rejects an occupied slab (one business per slab)", function()
		local ok, reason = BusinessLogic.validatePlace(placeParams({ slabEmpty = false }))
		assert(ok == false and reason == "slab-occupied", `got {tostring(ok)} / {tostring(reason)}`)
	end)

	t:test("validatePlace rejects a locked archetype", function()
		local ok, reason = BusinessLogic.validatePlace(placeParams({ archetypeUnlocked = false }))
		assert(ok == false and reason == "locked", `got {tostring(ok)} / {tostring(reason)}`)
	end)

	t:test("validatePlace rejects insufficient cash, but not exact payment", function()
		local broke, brokeReason = BusinessLogic.validatePlace(placeParams({ cash = 499 }))
		assert(
			broke == false and brokeReason == "cash",
			`got {tostring(broke)} / {tostring(brokeReason)}`
		)
		local exact = BusinessLogic.validatePlace(placeParams({ cash = 500, buildCost = 500 }))
		assert(exact == true, "cash == buildCost must be affordable")
	end)

	t:test("validatePlace reports the first failure in check order", function()
		-- everything is broken: the cap is reported, because it is checked first.
		local ok, reason = BusinessLogic.validatePlace(placeParams({
			businessesCount = 10,
			parkBlock = true,
			slabOwned = false,
			slabEmpty = false,
			archetypeUnlocked = false,
			cash = 0,
		}))
		assert(ok == false and reason == "cap", `expected "cap" first, got {tostring(reason)}`)

		-- with a slot free, the protected park outranks every ownership problem: a QA run that
		-- "fixes" a "not-owned" refusal by granting the slab must not end up building in the park.
		local parkOk, parkReason = BusinessLogic.validatePlace(placeParams({
			parkBlock = true,
			slabOwned = false,
			slabEmpty = false,
			archetypeUnlocked = false,
			cash = 0,
		}))
		assert(
			parkOk == false and parkReason == BusinessLogic.PARK_PROTECTED_MESSAGE,
			`expected the park guard second, got {tostring(parkReason)}`
		)
	end)

	t:test("validatePlace refuses park blocks with the shared protection message", function()
		-- Round-01 critic: a Café stood inside the protected 2x2 park. `parkBlock` is the caller's
		-- CityLogic.isParkCenter(row, col) of the target slab's block.
		local ok, reason = BusinessLogic.validatePlace(placeParams({ parkBlock = true }))
		assert(ok == false, "a park block was accepted")
		assert(
			reason == "park blocks are protected",
			`park refusal is "{tostring(reason)}", expected "park blocks are protected"`
		)
		assert(
			BusinessLogic.PARK_PROTECTED_MESSAGE == reason,
			"the exported message and the returned reason disagree"
		)

		-- The layout owns the wording; the two modules must never drift apart, because the same
		-- sentence is shown for a refused purchase (CitySystem) and a refused placement (here).
		local CityLogic = m["game/CityLogic"]
		assert(
			CityLogic.PARK_PROTECTED_MESSAGE == BusinessLogic.PARK_PROTECTED_MESSAGE,
			"CityLogic and BusinessLogic park messages have drifted apart"
		)

		-- A park refusal survives a rich, unlocked player: nothing but the map closes it.
		local richOk, richReason = BusinessLogic.validatePlace(placeParams({
			parkBlock = true,
			cash = 1000000,
			businessesCount = 0,
		}))
		assert(
			richOk == false and richReason == BusinessLogic.PARK_PROTECTED_MESSAGE,
			`a rich player built in the park: {tostring(richOk)} / {tostring(richReason)}`
		)

		-- Every park slab of the layout resolves to `parkBlock = true` through the public helper,
		-- and every non-park slab to false: the guard reads what CityLogic says, not a copy of it.
		local parkSlabs = 0
		for _, block in CityLogic.allBlockIds() do
			for _, slab in CityLogic.slabsOfBlock(block) do
				local isPark = CityLogic.isParkSlab(slab)
				if isPark then
					parkSlabs += 1
				end
				local verdict = BusinessLogic.validatePlace(placeParams({ parkBlock = isPark }))
				assert(
					verdict == not isPark,
					`{slab} park={isPark} but validatePlace said {tostring(verdict)}`
				)
			end
		end
		assert(parkSlabs == 196, `{parkSlabs} park slabs, expected 196`)
	end)

	t:test("validatePlace still accepts a caller that does not resolve the park flag", function()
		-- `parkBlock` is optional so a caller wired before the guard existed keeps working; only an
		-- explicit true closes the map, and a missing flag must not turn into a refusal.
		local params = placeParams()
		params.parkBlock = nil
		local ok, reason = BusinessLogic.validatePlace(params)
		assert(ok == true, `a missing park flag refused a legal placement: {tostring(reason)}`)
	end)

	t:test("clampPriceMult heals junk into the legal band", function()
		assert(BusinessLogic.clampPriceMult(nil) == 1, "nil must become the suggested price")
		assert(BusinessLogic.clampPriceMult(0 / 0) == 1, "NaN must become the suggested price")
		assert(BusinessLogic.clampPriceMult(1.6) == 1.5, "1.6 must clamp to 1.5")
		assert(BusinessLogic.clampPriceMult(0.3) == 0.5, "0.3 must clamp to 0.5")
		assert(BusinessLogic.clampPriceMult(1.0) == 1.0, "1.0 must pass through")
		assert(BusinessLogic.clampPriceMult(0.5) == 0.5, "0.5 is the lower bound and legal")
		assert(BusinessLogic.clampPriceMult(1.5) == 1.5, "1.5 is the upper bound and legal")
	end)

	t:test("validatePriceMult rejects NaN and out-of-range values", function()
		local nanOk, nanReason = BusinessLogic.validatePriceMult(0 / 0)
		assert(nanOk == false and nanReason == "nan", `NaN got {tostring(nanReason)}`)

		local highOk, highReason = BusinessLogic.validatePriceMult(1.6)
		assert(highOk == false and highReason == "range", `1.6 got {tostring(highReason)}`)

		local lowOk, lowReason = BusinessLogic.validatePriceMult(0.4)
		assert(lowOk == false and lowReason == "range", `0.4 got {tostring(lowReason)}`)

		local infOk, infReason = BusinessLogic.validatePriceMult(math.huge)
		assert(infOk == false and infReason == "nan", `inf got {tostring(infReason)}`)
	end)

	t:test("validatePriceMult accepts both band edges and the middle", function()
		local lowOk, lowReason = BusinessLogic.validatePriceMult(0.5)
		assert(lowOk == true and lowReason == nil, `0.5 got {tostring(lowReason)}`)

		local highOk, highReason = BusinessLogic.validatePriceMult(1.5)
		assert(highOk == true and highReason == nil, `1.5 got {tostring(highReason)}`)

		local midOk, midReason = BusinessLogic.validatePriceMult(1.0)
		assert(midOk == true and midReason == nil, `1.0 got {tostring(midReason)}`)
	end)

	t:test("validateQuality accepts tiers 1..3 and nothing else", function()
		for tier = 1, 3 do
			local ok, reason = BusinessLogic.validateQuality(tier)
			assert(ok == true and reason == nil, `tier {tier} rejected with {tostring(reason)}`)
		end
		for _, tier in { 0, 4, 1.5, -1 } do
			local ok, reason = BusinessLogic.validateQuality(tier)
			assert(ok == false and reason == "tier", `tier {tier} got {tostring(reason)}`)
		end
	end)

	t:test("qualityCost is 0 / 2,500 / 10,000 and errors on an unknown tier", function()
		assert(BusinessLogic.qualityCost(1) == 0, `Q1 got {BusinessLogic.qualityCost(1)}`)
		assert(BusinessLogic.qualityCost(2) == 2500, `Q2 got {BusinessLogic.qualityCost(2)}`)
		assert(BusinessLogic.qualityCost(3) == 10000, `Q3 got {BusinessLogic.qualityCost(3)}`)

		local ok = pcall(function()
			BusinessLogic.qualityCost(4)
		end)
		assert(ok == false, "an unknown quality tier must error, not return a price")
	end)

	t:test("upgradeCost follows the 1000 * 5^tier ladder", function()
		assert(BusinessLogic.upgradeCost(1) == 5000, `tier 1 got {BusinessLogic.upgradeCost(1)}`)
		assert(BusinessLogic.upgradeCost(2) == 25000, `tier 2 got {BusinessLogic.upgradeCost(2)}`)
		assert(BusinessLogic.upgradeCost(3) == 125000, `tier 3 got {BusinessLogic.upgradeCost(3)}`)
	end)

	t:test("upgradeCost errors outside 1..MAX_UPGRADE_TIER", function()
		for _, tier in { 0, 4 } do
			local ok = pcall(function()
				BusinessLogic.upgradeCost(tier)
			end)
			assert(ok == false, `tier {tier} must error (tier 0 is free at build time)`)
		end
	end)

	t:test("dailyCosts matches the spec's ~170 day-cost fixture", function()
		local costs = BusinessLogic.dailyCosts(dailyParams())
		assert(costs.stock == 120, `stock got {costs.stock}`)
		assert(costs.wages == 40, `wages got {costs.wages}`)
		assert(costs.utilities == 10, `utilities got {costs.utilities}`)
		assert(costs.managerWage == 0, `managerWage got {costs.managerWage}`)
		assert(costs.total == 170, `total got {costs.total}`)
	end)

	t:test("dailyCosts applies supplier tier 3 as -30% wholesale", function()
		local costs = BusinessLogic.dailyCosts(dailyParams({
			upgrades = { supplier = 3, utilities = 0, training = 0 },
		}))
		assert(costs.stock == 84, `stock got {costs.stock}, expected 120 * 0.7`)
		assert(costs.total == 134, `total got {costs.total}`)
	end)

	t:test("dailyCosts applies training tier 3 as -30% wages", function()
		local costs = BusinessLogic.dailyCosts(dailyParams({
			upgrades = { supplier = 0, utilities = 0, training = 3 },
		}))
		assert(costs.wages == 28, `wages got {costs.wages}, expected 40 * 0.7`)
		assert(costs.total == 158, `total got {costs.total}`)
	end)

	t:test("dailyCosts applies utilities tier 3 as -45% fees", function()
		local costs = BusinessLogic.dailyCosts(dailyParams({
			upgrades = { supplier = 0, utilities = 3, training = 0 },
		}))
		assert(costs.utilities == 5.5, `utilities got {costs.utilities}, expected 10 * 0.55`)
		assert(costs.total == 165.5, `total got {costs.total}`)
	end)

	t:test("dailyCosts adds the manager wage on top", function()
		local costs = BusinessLogic.dailyCosts(dailyParams({ manager = true }))
		assert(costs.managerWage == BusinessLogic.MANAGER_WAGE, "manager wage must be charged")
		assert(costs.managerWage == 60, `managerWage got {costs.managerWage}`)
		assert(costs.total == 230, `total got {costs.total}`)
	end)

	t:test("dailyCosts with zero stock and zero staff is only utilities", function()
		local costs = BusinessLogic.dailyCosts(dailyParams({ stockUnits = 0, staff = 0 }))
		assert(costs.stock == 0, `stock got {costs.stock}`)
		assert(costs.wages == 0, `wages got {costs.wages}`)
		assert(costs.total == 10, `total got {costs.total}`)
	end)

	t:test("rentFor is 10% of revenue, quantized to 1e-3", function()
		assert(BusinessLogic.rentFor(300) == 30, `300 got {BusinessLogic.rentFor(300)}`)
		assert(BusinessLogic.rentFor(1000) == 100, `1000 got {BusinessLogic.rentFor(1000)}`)
		-- 10% of 123.4567 = 12.34567 -> quantized to 12.346
		assert(
			BusinessLogic.rentFor(123.4567) == 12.346,
			`123.4567 got {BusinessLogic.rentFor(123.4567)}`
		)
		assert(BusinessLogic.rentFor(0) == 0, `0 got {BusinessLogic.rentFor(0)}`)
	end)

	t:test("canHire keeps the staff count inside [0, slots]", function()
		assert(BusinessLogic.canHire(2, 2, 1) == false, "hiring past the slot count must fail")
		assert(BusinessLogic.canHire(1, 2, 1) == true, "hiring into a free slot must pass")
		assert(BusinessLogic.canHire(1, 2, -2) == false, "firing below zero must fail")
		assert(BusinessLogic.canHire(2, 2, 0) == true, "a no-op change must pass")
		assert(BusinessLogic.canHire(2, 2, -2) == true, "firing down to zero must pass")
	end)

	t:test("maxAffordableStaff is the largest n with n * wage <= cash", function()
		assert(BusinessLogic.maxAffordableStaff(20, 45) == 2, "45 / 20 must floor to 2")
		assert(BusinessLogic.maxAffordableStaff(20, 0) == 0, "no cash hires nobody")
		assert(BusinessLogic.maxAffordableStaff(20, -5) == 0, "negative cash hires nobody")
		assert(BusinessLogic.maxAffordableStaff(20, 40) == 2, "exact multiple must be affordable")
		assert(BusinessLogic.maxAffordableStaff(0, 100) == 0, "a zero wage must not divide by zero")
	end)
end
