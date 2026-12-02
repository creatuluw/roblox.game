--!strict
-- tests/business_logic.spec.luau
-- Contract for src/shared/BusinessLogic.luau: the placement guard (R4/R15), price/quality
-- validation, the R13 upgrade ladder, the R5 daily-cost breakdown (must reproduce the spec's
-- "your day costs ≈ 170" fixture from GAME_SPEC §9) and the staff helpers.
-- Pure module, so every case runs headless: `lune run tools/test.luau leon-tycoon`.

return function(t, m)
	local BusinessLogic = m["game/BusinessLogic"]

	--- A placement request that passes every guard; individual cases break one field at a time.
	--- `permit = 2` with one business already placed: slot 2 has been claimed, which is what the
	--- R4 chain gate requires (businessesCount + 1 <= permit). Cases that place a different
	--- number of businesses override both fields together.
	local function placeParams(overrides: { [string]: any }?): any
		local params = {
			permit = 2,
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
		-- nine businesses is still one slot short of the cap, so slot 10 may place once claimed
		local okNine = BusinessLogic.validatePlace(placeParams({
			businessesCount = 9,
			permit = 10,
		}))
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

	t:test("upgradeCost follows the §6 ladder: 1,000 / 5,000 / 20,000 per track", function()
		assert(BusinessLogic.upgradeCost(1) == 1000, `tier 1 got {BusinessLogic.upgradeCost(1)}`)
		assert(BusinessLogic.upgradeCost(2) == 5000, `tier 2 got {BusinessLogic.upgradeCost(2)}`)
		-- tier 3 is the cap-tuned §6 value (25,000 before tuning), the last tier of the track
		assert(BusinessLogic.upgradeCost(3) == 20000, `tier 3 got {BusinessLogic.upgradeCost(3)}`)
		-- the exported ladder is the same numbers the management panel shows
		assert(BusinessLogic.UPGRADE_COSTS[1] == 1000, "UPGRADE_COSTS[1] must be the tier-1 price")
		assert(BusinessLogic.UPGRADE_COSTS[3] == 20000, "UPGRADE_COSTS[3] must be the tier-3 price")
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

	-- --- R13 cost-optimization tracks (LTY-18) ----------------------------------------------

	t:test("isUpgradeTrack accepts exactly the three R13 tracks", function()
		assert(#BusinessLogic.UPGRADE_TRACKS == 3, `{#BusinessLogic.UPGRADE_TRACKS} tracks`)
		for _, track in BusinessLogic.UPGRADE_TRACKS do
			assert(BusinessLogic.isUpgradeTrack(track) == true, `{track} must be a track`)
		end
		assert(BusinessLogic.isUpgradeTrack("marketing") == false, "marketing is not a cost track")
		assert(BusinessLogic.isUpgradeTrack("Supplier") == false, "track ids are case-sensitive")
		assert(BusinessLogic.isUpgradeTrack("") == false, "the empty string is not a track")
	end)

	t:test("upgradeDiscount is the R13 linear per-tier chain, capped at tier 3", function()
		-- supplier / training -10% per tier, utilities -15% per tier (R13 caps -30% / -45% / -30%).
		-- Linear, not geometric: LTY-18-AC1 reads supplier tier 2 as x0.8 and utilities tier 3 as
		-- x0.55, which is exactly this chain (0.8^2 = 0.64 and 0.55^3 = 0.166 would fail the AC).
		local expected: { [string]: { number } } = {
			supplier = { 1, 0.9, 0.8, 0.7 },
			utilities = { 1, 0.85, 0.7, 0.55 },
			training = { 1, 0.9, 0.8, 0.7 },
		}
		for track, factors in expected do
			for tier = 0, BusinessLogic.MAX_UPGRADE_TIER do
				local got = BusinessLogic.upgradeDiscount(track, tier)
				assert(
					got == factors[tier + 1],
					`{track} tier {tier} factor {got}, expected {factors[tier + 1]}`
				)
			end
		end
		-- a corrupted save heals into the capped factor instead of going negative
		assert(BusinessLogic.upgradeDiscount("utilities", 9) == 0.55, "tier 9 must clamp to tier 3")
		-- an unknown track is a content bug, never a silent 1.0
		local ok = pcall(function()
			BusinessLogic.upgradeDiscount("marketing", 1)
		end)
		assert(ok == false, "an unknown track must error")
	end)

	t:test(
		"LTY-18-AC1: supplier 2 + utilities 3 cut stock to x0.8 and utilities to x0.55, wages untouched",
		function()
			local costs = BusinessLogic.dailyCosts(dailyParams({
				upgrades = { supplier = 2, utilities = 3, training = 0 },
			}))
			-- §3 healthy Bakery day: 60 units x wholesale 2 = 120 stock, 2 x 20 = 40 wages, 10 utilities
			assert(costs.stock == 96, `stock got {costs.stock}, expected 120 * 0.8`)
			assert(costs.utilities == 5.5, `utilities got {costs.utilities}, expected 10 * 0.55`)
			assert(costs.wages == 40, `wages got {costs.wages}, expected the FULL 40 (training 0)`)
			assert(costs.total == 141.5, `total got {costs.total}, expected 96 + 40 + 5.5`)

			-- supplier 2 is exactly -20%, which is what "cap -30%" leaves at the top tier
			assert(
				BusinessLogic.upgradeDiscount("supplier", 2) == 0.8,
				"supplier tier 2 must be 0.8"
			)
			assert(
				BusinessLogic.upgradeDiscount("utilities", 3) == 0.55,
				"utilities tier 3 must be 0.55"
			)
		end
	)

	t:test("buyUpgrade buys exactly the next tier and charges the §6 price", function()
		local first = BusinessLogic.buyUpgrade({ track = "supplier", tier = 0, cash = 1500 })
		assert(first.ok == true, `tier 1 refused: {tostring(first.reason)}`)
		assert(first.tier == 1, `tier {first.tier}`)
		assert(first.cost == 1000, `cost {first.cost}`)
		assert(first.cash == 500, `cash {first.cash}`)
		assert(first.discount == 0.9, `discount {first.discount}`)

		local second = BusinessLogic.buyUpgrade({ track = "supplier", tier = 1, cash = 5000 })
		assert(second.ok == true and second.tier == 2 and second.cost == 5000, "tier 2 price")
		assert(
			second.cash == 0 and second.discount == 0.8,
			`cash {second.cash} discount {second.discount}`
		)

		local last = BusinessLogic.buyUpgrade({ track = "utilities", tier = 2, cash = 20000 })
		assert(last.ok == true and last.tier == 3 and last.cost == 20000, "tier 3 price")
		assert(last.cash == 0, `cash {last.cash}`)
		assert(last.discount == 0.55, `discount {last.discount}`)
	end)

	t:test(
		"LTY-18-AC1: a tier-3 purchase beyond the cap is rejected and charges nothing",
		function()
			local capped =
				BusinessLogic.buyUpgrade({ track = "supplier", tier = 3, cash = 1000000 })
			assert(capped.ok == false, "a maxed track must not sell another tier")
			assert(capped.reason == "cap", `reason {tostring(capped.reason)}`)
			assert(capped.tier == 3, `tier {capped.tier}: a refusal must not move the tier`)
			assert(capped.cost == 0, `cost {capped.cost}: a refusal must not charge`)
			assert(capped.cash == 1000000, `cash {capped.cash}: a refusal must not spend`)
			-- the cap is checked BEFORE the balance: a broke player at tier 3 is told "cap", not "cash"
			assert(
				BusinessLogic.buyUpgrade({ track = "training", tier = 3, cash = 0 }).reason == "cap",
				"the cap must outrank the balance check"
			)
		end
	)

	t:test("buyUpgrade refuses an unknown track, a non-tier value and a short balance", function()
		local track = BusinessLogic.buyUpgrade({ track = "marketing", tier = 0, cash = 100000 })
		assert(track.ok == false and track.reason == "track", `reason {tostring(track.reason)}`)
		assert(track.cost == 0 and track.cash == 100000, "an unknown track must not charge")

		for _, bad in { 0.5, -1, 4, 0 / 0 } do
			local refused =
				BusinessLogic.buyUpgrade({ track = "supplier", tier = bad, cash = 100000 })
			assert(
				refused.ok == false and refused.reason == "tier",
				`tier {tostring(bad)} -> {tostring(refused.reason)}`
			)
		end

		local poor = BusinessLogic.buyUpgrade({ track = "training", tier = 1, cash = 4999 })
		assert(poor.ok == false and poor.reason == "cash", `reason {tostring(poor.reason)}`)
		assert(poor.cash == 4999, `cash {poor.cash}: a short balance must not be docked`)
		assert(poor.tier == 1, `tier {poor.tier}: a short balance must not move the tier`)

		-- A corrupted NaN balance must not read as "infinitely rich" (NaN < price is always false).
		local corrupt = BusinessLogic.buyUpgrade({ track = "supplier", tier = 0, cash = 0 / 0 })
		assert(
			corrupt.ok == false and corrupt.reason == "cash",
			`NaN cash -> {tostring(corrupt.reason)}`
		)
		assert(corrupt.cash == 0, `NaN cash healed to {corrupt.cash}`)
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
	-- --- R4 permit chain (LTY-11 / ADR-006 / ADR-007) ----------------------------------------

	local SettlementLogic = m["game/SettlementLogic"]

	--- One healthy Bakery settlement day (GAME_SPEC §3: net +100), chained onto the streak and
	--- ledger of the day before, so these tests drive the REAL settlement code that writes streaks.
	local function profitDay(day: number, streak: number, ledger: any): any
		return SettlementLogic.settleBusiness({
			day = day,
			revenue = 300,
			effectivePrice = 5,
			unitsSold = 60,
			stockUnits = 60,
			wholesale = 2,
			staff = 2,
			wagePerStaff = 20,
			utilityPerDay = 10,
			upgrades = { supplier = 0, utilities = 0, training = 0 },
			manager = false,
			districtStars = 1,
			streak = streak,
			decliningDays = 0,
			ledger = ledger,
		})
	end

	t:test(
		"LTY-18-AC1: a settled Bakery with supplier 2 + utilities 3 pays x0.8 stock and x0.55 utilities",
		function()
			-- The REAL settlement path (SettlementLogic.settleBusiness), not just the cost model: the
			-- AC reads "when a settlement runs", so the ledger line itself has to move.
			local settled = SettlementLogic.settleBusiness({
				day = 7,
				revenue = 300,
				effectivePrice = 5,
				unitsSold = 60,
				stockUnits = 60,
				wholesale = 2,
				staff = 2,
				wagePerStaff = 20,
				utilityPerDay = 10,
				upgrades = { supplier = 2, utilities = 3, training = 0 },
				manager = false,
				districtStars = 1,
				streak = 0,
				decliningDays = 0,
				ledger = {},
			})
			assert(settled.stock == 96, `settled stock {settled.stock}, expected 120 * 0.8`)
			assert(
				settled.utilities == 5.5,
				`settled utilities {settled.utilities}, expected 10 * 0.55`
			)
			assert(settled.wages == 40, `settled wages {settled.wages}, expected the full 40`)
			assert(settled.rent == 30, `settled rent {settled.rent}`)
			assert(
				settled.net == 128.5,
				`settled net {settled.net}, expected 300 - 96 - 40 - 5.5 - 30`
			)

			-- The pure model the panel previews agrees with the settlement line-for-line, so the price
			-- the player is shown can never drift from the money that leaves the account.
			local costs = BusinessLogic.dailyCosts({
				wholesale = 2,
				stockCap = 60,
				stockUnits = 60,
				wagePerStaff = 20,
				staff = 2,
				utilityPerDay = 10,
				upgrades = { supplier = 2, utilities = 3, training = 0 },
				manager = false,
			})
			assert(
				costs.stock == settled.stock,
				`model stock {costs.stock} != settled {settled.stock}`
			)
			assert(
				costs.utilities == settled.utilities,
				`model utilities {costs.utilities} != settled {settled.utilities}`
			)
			assert(
				costs.wages == settled.wages,
				`model wages {costs.wages} != settled {settled.wages}`
			)

			-- ...and after that settlement the utilities track is maxed, so its fourth tier is refused.
			local capped =
				BusinessLogic.buyUpgrade({ track = "utilities", tier = 3, cash = 100000 })
			assert(
				capped.ok == false and capped.reason == "cap",
				`reason {tostring(capped.reason)}`
			)
		end
	)

	t:test("the R4 constants are the designed gate and cap", function()
		assert(
			BusinessLogic.PERMIT_STREAK_DAYS == 3,
			`PERMIT_STREAK_DAYS {BusinessLogic.PERMIT_STREAK_DAYS}`
		)
		assert(BusinessLogic.MAX_PERMITS == 10, `MAX_PERMITS {BusinessLogic.MAX_PERMITS}`)
		assert(
			BusinessLogic.MAX_PERMITS == BusinessLogic.MAX_BUSINESSES,
			"the permit chain cap and the business cap must be the same number (R4)"
		)
	end)

	t:test(
		"LTY-11-AC1: a claim at streak 2 is refused, then succeeds after the 3rd profit day",
		function()
			-- business 1 posts two profitable net settlements
			local streak, ledger = 0, nil
			for day = 1, 2 do
				local result = profitDay(day, streak, ledger)
				streak, ledger = result.streak, result.ledger
			end
			assert(streak == 2, `streak is {streak}, expected 2`)

			local refused = BusinessLogic.claimPermit({
				permits = 1,
				slot = 2,
				streak = streak,
				slabId = "B11:S11",
			})
			assert(refused.ok == false, "a claim at streak 2 must be refused")
			assert(refused.reason == "chain", `refusal reason is {tostring(refused.reason)}`)
			assert(refused.permits == 1, `refused claim moved permits to {refused.permits}`)
			assert(refused.streak == 2, `refusal reports streak {refused.streak}, expected 2`)
			assert(refused.required == 3, `refusal requires {refused.required}, expected 3`)
			assert(
				refused.slabId == "B11:S11",
				`refusal lost the gating slab: {tostring(refused.slabId)}`
			)

			-- the very same request, after the 3rd consecutive profitable settlement
			local third = profitDay(3, streak, ledger)
			assert(third.streak == 3, `streak after day 3 is {third.streak}, expected 3`)

			local accepted = BusinessLogic.claimPermit({
				permits = 1,
				slot = 2,
				streak = third.streak,
				slabId = "B11:S11",
			})
			assert(accepted.ok == true, `claim refused with {tostring(accepted.reason)}`)
			assert(
				accepted.reason == nil,
				`accepted claim carries reason {tostring(accepted.reason)}`
			)
			assert(accepted.permits == 2, `permits is {accepted.permits}, expected 2`)
		end
	)

	t:test("LTY-11-AC2: a net<=0 day resets the streak to 0 and the chip shows X", function()
		-- a business that had earned its 3 days, then posts a loss
		local loss = SettlementLogic.settleBusiness({
			day = 4,
			revenue = 10,
			effectivePrice = 2,
			unitsSold = 5,
			stockUnits = 5,
			wholesale = 10,
			staff = 0,
			wagePerStaff = 0,
			utilityPerDay = 0,
			upgrades = { supplier = 0, utilities = 0, training = 0 },
			manager = false,
			streak = 3,
			decliningDays = 0,
		})
		assert(loss.net < 0, `loss day netted {loss.net}`)
		assert(loss.streak == 0, `streak after a loss is {loss.streak}, expected 0`)

		local chip = BusinessLogic.streakChip(loss.streak)
		assert(chip.positive == false, "the chip still claims a positive streak")
		assert(chip.glyph == "\u{2717}", `the chip glyph is {chip.glyph}, expected the X glyph`)
		assert(chip.label == "0/3 profitable days", `the chip label is {chip.label}`)

		-- and the gate really is closed again: a claim at streak 0 is refused
		local refused = BusinessLogic.claimPermit({ permits = 1, slot = 2, streak = loss.streak })
		assert(
			refused.ok == false and refused.reason == "chain",
			"a reset streak reopened the gate"
		)

		-- the chip for a business that DID post a profit reads the check glyph
		local profitable = profitDay(5, 2, nil)
		local okChip = BusinessLogic.streakChip(profitable.streak)
		assert(okChip.positive == true, "a profitable business reads as negative")
		assert(
			okChip.glyph == "\u{2713}",
			`the chip glyph is {okChip.glyph}, expected the check glyph`
		)
		assert(okChip.label == "3/3 profitable days", okChip.label)
	end)

	t:test(
		"LTY-11-AC3: the 10th permit succeeds, the 11th is refused with the cap reason",
		function()
			-- nine businesses, every one of them profitable-complete, nine slots claimed
			local permits = 9
			local tenth = BusinessLogic.claimPermit({ permits = permits, slot = 10, streak = 3 })
			assert(tenth.ok == true, `the 10th claim was refused: {tostring(tenth.reason)}`)
			assert(tenth.permits == 10, `permits is {tenth.permits}, expected 10`)
			permits = tenth.permits

			local eleventh = BusinessLogic.claimPermit({ permits = permits, slot = 11, streak = 3 })
			assert(eleventh.ok == false, "an 11th permit was granted")
			assert(
				eleventh.reason == "cap",
				`reason is {tostring(eleventh.reason)}, expected "cap"`
			)
			assert(eleventh.permits == 10, `a refused claim changed the cap to {eleventh.permits}`)
		end
	)

	t:test("permit claims cannot skip a rung of the chain", function()
		local skipped = BusinessLogic.claimPermit({ permits = 1, slot = 4, streak = 3 })
		assert(skipped.ok == false and skipped.reason == "slot", tostring(skipped.reason))

		-- the starter slot is never claimed: it is granted by the starting package (ADR-012)
		local starter = BusinessLogic.claimPermit({ permits = 1, slot = 1, streak = 3 })
		assert(starter.ok == false and starter.reason == "slot", tostring(starter.reason))

		-- a fractional slot is not a slot
		local fraction = BusinessLogic.claimPermit({ permits = 1, slot = 2.5, streak = 3 })
		assert(fraction.ok == false and fraction.reason == "slot", tostring(fraction.reason))
	end)

	t:test("the placement gate is the chain: business n needs slot n claimed", function()
		-- slot 1 is granted, so the first business needs no claim
		local first = BusinessLogic.validatePlace(placeParams({ permit = 1, businessesCount = 0 }))
		assert(first == true, "the starter business must be placeable with permits 1")

		-- a second business needs slot 2 claimed
		local second, reason = BusinessLogic.validatePlace(placeParams({
			permit = 1,
			businessesCount = 1,
		}))
		assert(second == false, "a second business was placeable without claiming slot 2")
		assert(reason == "chain", `reason is {tostring(reason)}, expected "chain"`)

		local claimed = BusinessLogic.validatePlace(placeParams({
			permit = 2,
			businessesCount = 1,
		}))
		assert(claimed == true, "a claimed slot 2 must be buildable")
	end)

	t:test(
		"QA Permits.set is consistent: bought slots read complete, the gating slot does not",
		function()
			-- The round-03 critic: `Permits.set 5` left the chain reading unearned. Three businesses
			-- with no history at permits 3: the two BOUGHT rungs are marked profitable, and the business
			-- on slot 3 (which gates slot 4) keeps its real streak.
			local streaks = { 0, 0, 0 }
			local healedSlots = 0
			for slot = 1, #streaks do
				local healed = BusinessLogic.claimedSlotStreak(slot, streaks[slot], 3)
				if healed ~= nil then
					streaks[slot] = healed
					healedSlots += 1
				end
			end
			assert(healedSlots == 2, `{healedSlots} slots healed, expected 2`)
			assert(streaks[1] == 3 and streaks[2] == 3, "claimed slots were not marked complete")
			assert(
				streaks[3] == 0,
				"the gating slot was healed: a loss day would read as profitable"
			)

			-- the healed chain unlocks nothing extra: slot 4 still needs slot 3's real 3-day streak
			local next4 = BusinessLogic.claimPermit({ permits = 3, slot = 4, streak = streaks[3] })
			assert(next4.ok == false and next4.reason == "chain", tostring(next4.reason))

			-- and the heal is a no-op once a slot is genuinely complete
			assert(
				BusinessLogic.claimedSlotStreak(1, 3, 3) == nil,
				"a complete slot was healed again"
			)
			assert(BusinessLogic.claimedSlotStreak(1, 5, 3) == nil, "a longer streak was shortened")

			-- chainEntry: the HUD rung for the same state (bought and earned are separate facts)
			local bought = BusinessLogic.chainEntry(2, 3, 3)
			assert(
				bought.claimed == true and bought.complete == true,
				"slot 2 must read bought+earned"
			)

			local gating = BusinessLogic.chainEntry(3, 1, 3)
			assert(gating.claimed == true, "slot 3 is claimed")
			assert(gating.complete == false, "a 1-day streak must not read as complete")
		end
	)

	-- ── Per-instance economics (charm / upkeep quirk, ADR-002) ────────────────────────────────────
	--
	-- USER REQUIREMENT: no two businesses earn EXACTLY the same, even two of one archetype. The hard
	-- half is ADR-002: the modifiers may not be drawn at placement time, because an offline replay has
	-- to reproduce the ledger bit for bit. So they are a pure function of the instance IDENTITY
	-- (archetype id + slab id), which is exactly what this block pins.

	--- Every slab of the real city grid (6 block rows x 8 block cols x 7x7 slabs = 2,352 ids), built
	--- from the same "B<row><col>:S<x><y>" shape CityLogic.slabId produces — spelled out here so this
	--- spec stays require-free like the module under test.
	local function citySlabs(): { string }
		local ids: { string } = {}
		for row = 1, 6 do
			for col = 1, 8 do
				for x = 1, 7 do
					for y = 1, 7 do
						table.insert(ids, `B{row}{col}:S{x}{y}`)
					end
				end
			end
		end
		return ids
	end

	--- Thousandths of a modifier, for grid assertions (0.965 -> 965).
	local function milli(value: number): number
		return math.floor(value * 1000 + 0.5)
	end

	t:test("economics derive from the identity, never from placement-time randomness", function()
		local first = BusinessLogic.economicsFor("Bakery", "B21:S14")
		local second = BusinessLogic.economicsFor("Bakery", "B21:S14")
		assert(first.charm == second.charm, "charm changed between two identical calls")
		assert(
			first.upkeepQuirk == second.upkeepQuirk,
			"upkeepQuirk changed between two identical calls"
		)

		-- The identity is the PAIR: the same corner trading something else is a different draw.
		local grocer = BusinessLogic.economicsFor("Grocer", "B21:S14")
		assert(
			grocer.charm ~= first.charm or grocer.upkeepQuirk ~= first.upkeepQuirk,
			"two archetypes on one slab landed on the same economics"
		)

		-- Sold and rebuilt on the same slab: a fresh record is stamped with the SAME modifiers, which is
		-- what makes a rebuilt shop's first day replay identically to the original's.
		local rebuilt: { charm: number?, upkeepQuirk: number? } = {}
		local stamped = BusinessLogic.stampEconomics(rebuilt, "Bakery", "B21:S14")
		assert(rebuilt.charm == first.charm, `rebuilt charm {tostring(rebuilt.charm)}`)
		assert(rebuilt.upkeepQuirk == first.upkeepQuirk, "rebuilt upkeepQuirk differs")
		assert(stamped.charm == first.charm, "stampEconomics returned a different charm")
	end)

	t:test("charm and upkeep quirk stay inside their bands, on the 0.001 grid", function()
		local slabs = citySlabs()
		assert(#slabs == 2352, `{#slabs} city slabs, expected 2352`)
		local lowCharm, highCharm = 2, 0
		local lowQuirk, highQuirk = 2, 0
		for _, id in { "Bakery", "Bar", "Hotel", "Pottery", "Newsstand", "Cinema" } do
			for _, slab in slabs do
				local economics = BusinessLogic.economicsFor(id, slab)
				assert(
					economics.charm >= BusinessLogic.CHARM_MIN
						and economics.charm <= BusinessLogic.CHARM_MAX,
					`charm {economics.charm} outside the band on {slab}`
				)
				assert(
					economics.upkeepQuirk >= BusinessLogic.QUIRK_MIN
						and economics.upkeepQuirk <= BusinessLogic.QUIRK_MAX,
					`upkeepQuirk {economics.upkeepQuirk} outside the band on {slab}`
				)
				assert(
					math.abs(economics.charm * 1000 - milli(economics.charm)) < 1e-6,
					`charm {economics.charm} is off the 0.001 grid`
				)
				assert(
					math.abs(economics.upkeepQuirk * 1000 - milli(economics.upkeepQuirk)) < 1e-6,
					`upkeepQuirk {economics.upkeepQuirk} is off the 0.001 grid`
				)
				lowCharm = math.min(lowCharm, economics.charm)
				highCharm = math.max(highCharm, economics.charm)
				lowQuirk = math.min(lowQuirk, economics.upkeepQuirk)
				highQuirk = math.max(highQuirk, economics.upkeepQuirk)
			end
		end
		-- The bands are actually USED: a derivation that hugged 1.000 would pass the bounds and still be
		-- the bug this feature exists to fix.
		assert(lowCharm <= 0.951, `lowest charm {lowCharm} never reaches the bottom of the band`)
		assert(highCharm >= 1.049, `highest charm {highCharm} never reaches the top of the band`)
		assert(lowQuirk <= 0.971, `lowest quirk {lowQuirk} never reaches the bottom of the band`)
		assert(highQuirk >= 1.029, `highest quirk {highQuirk} never reaches the top of the band`)
	end)

	t:test("every charm and quirk step appears somewhere in the city", function()
		-- The band is 101 charm values (0.950..1.050) and 61 quirk values (0.970..1.030): full coverage is
		-- the honest form of "the variation is real", because it cannot be satisfied by a clamped or
		-- quantized-to-nothing derivation.
		local charms: { [number]: boolean } = {}
		local quirks: { [number]: boolean } = {}
		local charmCount, quirkCount = 0, 0
		for _, id in { "Bakery", "Bar", "Cinema", "Tailor", "Grocer", "Deli" } do
			for _, slab in citySlabs() do
				local economics = BusinessLogic.economicsFor(id, slab)
				local charmKey = milli(economics.charm)
				local quirkKey = milli(economics.upkeepQuirk)
				if not charms[charmKey] then
					charms[charmKey] = true
					charmCount += 1
				end
				if not quirks[quirkKey] then
					quirks[quirkKey] = true
					quirkCount += 1
				end
			end
		end
		assert(
			charmCount == BusinessLogic.CHARM_STEPS + 1,
			`{charmCount} charm values, expected 101`
		)
		assert(
			quirkCount == BusinessLogic.QUIRK_STEPS + 1,
			`{quirkCount} quirk values, expected 61`
		)
	end)

	t:test("all 49 slabs of a block get different charm values", function()
		-- Neighbours are the comparison a player actually makes, so this one is a GUARANTEE (the in-block
		-- lattice), not a probability: a pure hash of two adjacent slab ids collides ~1% of the time, and
		-- the round-03 clerk-visual gap was exactly that shape.
		for _, id in { "Bakery", "Grocer", "Hotel" } do
			for row = 1, 6 do
				for col = 1, 8 do
					local seen: { [number]: boolean } = {}
					local distinct = 0
					for x = 1, 7 do
						for y = 1, 7 do
							local charm =
								BusinessLogic.economicsFor(id, `B{row}{col}:S{x}{y}`).charm
							local key = milli(charm)
							if not seen[key] then
								seen[key] = true
								distinct += 1
							end
						end
					end
					assert(
						distinct == 49,
						`block B{row}{col} ({id}) has {distinct} distinct charms, expected 49`
					)
				end
			end
		end
	end)

	t:test("two instances of one archetype are almost never twins", function()
		-- 101 charm bins exist, so "100 samples -> 95 distinct CHARM values" is arithmetically out of reach
		-- (the birthday bound tops out near 64); what the requirement is after is that two shops are not
		-- economic twins. Measured on the real grid: 59 distinct charm values and 100/100 distinct
		-- (charm, quirk) pairs, so the joint assertion below is the strong one and the charm floor is set
		-- where a regression to "clamped/identical" would fail it.
		local slabs = citySlabs()
		local charms: { [number]: boolean } = {}
		local pairs: { [string]: boolean } = {}
		local charmCount, pairCount = 0, 0
		for index = 1, 100 do
			-- Deterministic sampling (a stride permutation of the real slab list), so this test cannot
			-- flake on the runner's RNG seed.
			local slab = slabs[(index * 977) % #slabs + 1]
			local economics = BusinessLogic.economicsFor("Bakery", slab)
			local charmKey = milli(economics.charm)
			local pairKey = `{milli(economics.charm)}/{milli(economics.upkeepQuirk)}`
			if not charms[charmKey] then
				charms[charmKey] = true
				charmCount += 1
			end
			if not pairs[pairKey] then
				pairs[pairKey] = true
				pairCount += 1
			end
		end
		assert(charmCount >= 55, `{charmCount}/100 distinct charm values (expected >= 55)`)
		assert(pairCount >= 95, `{pairCount}/100 distinct (charm, quirk) pairs (expected >= 95)`)
	end)

	t:test("no instance is economically vanilla (charm 1.000 with upkeep 1.000)", function()
		-- The one combination that would leave the arithmetic untouched, i.e. a shop the feature never
		-- reaches. The derivation nudges it one quirk step, so the sweep must come back empty.
		local vanilla = 0
		local total = 0
		for _, id in { "Bakery", "Grocer", "Cafe", "Bar", "Hotel", "Pottery" } do
			for _, slab in citySlabs() do
				local economics = BusinessLogic.economicsFor(id, slab)
				total += 1
				if economics.charm == 1 and economics.upkeepQuirk == 1 then
					vanilla += 1
				end
			end
		end
		assert(total == 14112, `{total} instances swept, expected 14112`)
		assert(vanilla == 0, `{vanilla} instances trade the exact unmodified arithmetic`)
	end)

	t:test("three bakeries on three adjacent slabs trade differently", function()
		-- The critic's QA fixture: B21:S14, B21:S24 and B21:S34 are three slabs in one row of one block.
		local a = BusinessLogic.economicsFor("Bakery", "B21:S14")
		local b = BusinessLogic.economicsFor("Bakery", "B21:S24")
		local c = BusinessLogic.economicsFor("Bakery", "B21:S34")
		assert(a.charm ~= b.charm, `S14 and S24 share charm {a.charm}`)
		assert(b.charm ~= c.charm, `S24 and S34 share charm {b.charm}`)
		assert(a.charm ~= c.charm, `S14 and S34 share charm {a.charm}`)
		assert(
			a.upkeepQuirk ~= b.upkeepQuirk or b.upkeepQuirk ~= c.upkeepQuirk,
			"the three neighbours share one upkeep quirk"
		)
	end)

	t:test("a record without the fields heals to its derivation; no identity means x1", function()
		local derived = BusinessLogic.economicsFor("Bakery", "B21:S14")

		-- 1. Old save (identity present, modifiers absent): trades exactly like the same business placed
		--    today, so uniqueness reaches saves written before the feature instead of freezing them at 1.0.
		local healed = BusinessLogic.economicsOf({ slabId = "B21:S14", archetype = "Bakery" })
		assert(healed.charm == derived.charm, `healed charm {healed.charm}`)
		assert(healed.upkeepQuirk == derived.upkeepQuirk, `healed quirk {healed.upkeepQuirk}`)

		-- 2. Stored values win: the record is the answer, never re-derived.
		local stored = BusinessLogic.economicsOf({
			slabId = "B21:S14",
			archetype = "Bakery",
			charm = 1.02,
			upkeepQuirk = 0.99,
		})
		assert(stored.charm == 1.02, `stored charm {stored.charm}`)
		assert(stored.upkeepQuirk == 0.99, `stored quirk {stored.upkeepQuirk}`)

		-- 3. Junk heals: a NaN / out-of-band cached value cannot reach the money.
		local nanCharm = BusinessLogic.economicsOf({
			slabId = "B21:S14",
			archetype = "Bakery",
			charm = 0 / 0,
			upkeepQuirk = 0.99,
		})
		assert(nanCharm.charm == derived.charm, "a NaN charm must re-derive, not propagate")

		-- 4. No identity at all: the literal "absent fields = 1.000" legacy arithmetic.
		local none = BusinessLogic.economicsOf({})
		assert(none.charm == 1 and none.upkeepQuirk == 1, "an identity-less record must be neutral")
		local niln = BusinessLogic.economicsOf(nil)
		assert(niln.charm == 1 and niln.upkeepQuirk == 1, "nil must be neutral")
		local baseline = BusinessLogic.economicsBaseline()
		assert(baseline.charm == 1 and baseline.upkeepQuirk == 1, "baseline must be neutral")
	end)

	t:test("hashId is the same pinned byte-sum hash BuildingKit uses", function()
		-- Both modules own a copy (neither may require the other — they are loaded before anything else),
		-- so the two must agree: a shop's seed and its visual seed are two draws from one hash.
		local BuildingKit = m["game/BuildingKit"]
		for _, value in { "Bakery", "B21:S14", "", "Tailor", "z" } do
			assert(
				BusinessLogic.hashId(value) == BuildingKit.hashId(value),
				`hashId("{value}") differs between BusinessLogic and BuildingKit`
			)
		end
	end)
end
