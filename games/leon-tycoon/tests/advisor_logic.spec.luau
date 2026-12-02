--!strict
-- tests/advisor_logic.spec.luau
-- LTY-21 contract: the advisor's next-best action and the §9/LTY-21-AC1 budget line.
--
-- The AC verbatim: "cash 700 and a Bakery day-cost ≈ 170 -> 'your day costs ≈ 170; you hold 700'
-- and never recommends an unaffordable action". The day cost is not invented here: it is the
-- ManageViewModel day estimate (stock + wages + utilities), which the spec proves equals
-- BusinessLogic.dailyCosts (the settlement's own arithmetic), so the card cannot quote a number the
-- ledger will not charge.
-- Headless: `lune run tools/test.luau leon-tycoon`.

return function(t, m)
	local AdvisorLogic = m["game/AdvisorLogic"]
	local BusinessLogic = m["game/BusinessLogic"]
	local Catalog = m["game/Catalog"]
	local ManageViewModel = m["game/ManageViewModel"]

	local APPROX = "\u{2248}"
	local BAKERY = Catalog.get("Bakery")
	assert(BAKERY ~= nil, "the catalog must carry the Bakery archetype")

	--- The §9 fixture: a Bakery at the suggested price, full stock, two staff, no manager.
	local function bakeryRecord(staff: number, priceMult: number?, stockAuto: boolean?)
		return {
			slabId = "B11:S11",
			archetype = "Bakery",
			priceMult = priceMult or 1,
			stockAuto = if stockAuto == nil then true else stockAuto,
			quality = 1,
			staff = staff,
			manager = false,
		}
	end

	--- Day cost exactly as the client derives it: the ManageViewModel estimate, minus rent (rent is
	--- a share of revenue, not a fixed daily cost).
	local function dayCostOf(record: { [string]: any }): number
		local estimate = ManageViewModel.estimateDay(BAKERY, record)
		assert(estimate ~= nil, "the estimate must resolve for a real archetype")
		return estimate.stock + estimate.wages + estimate.utilities
	end

	--- One business fact the way init.client builds it.
	local function fact(staff: number, priceMult: number?, stockAuto: boolean?)
		local record = bakeryRecord(staff, priceMult, stockAuto)
		return AdvisorLogic.businessFact({
			slabId = record.slabId,
			name = BAKERY.name,
			priceMult = record.priceMult,
			staff = record.staff,
			staffSlots = BAKERY.staffSlots,
			wagePerStaff = BAKERY.wagePerStaff,
			stockAuto = record.stockAuto,
			dayCost = dayCostOf(record),
			revenue = 300,
			streak = 0,
		})
	end

	--- Every suggestion must be payable right now (the AC's "never recommends an unaffordable
	--- action") and its cost must be a non-negative finite number.
	local function assertAffordable(advice, cash: number, label: string): ()
		assert(#advice.suggestions > 0, `{label}: the advice list must never be empty`)
		for _, suggestion in advice.suggestions do
			assert(
				suggestion.cost >= 0,
				`{label}: "{suggestion.id}" must not carry a negative cost`
			)
			assert(
				suggestion.cost <= math.max(0, cash),
				`{label}: "{suggestion.id}" costs {suggestion.cost} but the player holds {cash}`
			)
			assert(
				type(suggestion.text) == "string" and #suggestion.text > 0,
				`{label}: "{suggestion.id}" must carry a one-line string`
			)
		end
	end

	t:test("AC1: Bakery day cost is 170 and the budget line reads verbatim", function()
		local record = bakeryRecord(2)
		assert(dayCostOf(record) == 170, `expected a 170 day cost, got {dayCostOf(record)}`)

		local advice = AdvisorLogic.nextBestAction({
			cash = 700,
			businesses = { fact(2) },
		}, { nextSlabPrice = 500 })
		assert(
			advice.budget == `your day costs {APPROX} 170; you hold 700`,
			`budget line was "{advice.budget}"`
		)
		assert(
			advice.budget == "your day costs \u{2248} 170; you hold 700",
			"the approximation mark must be U+2248, not an ASCII fallback"
		)
		assert(advice.dayCost == 170, "the advice must report the portfolio day cost")
		assert(advice.canClear == true, "700 cash clears a 170 day")
	end)

	t:test("AC1: the day cost is the settlement's own arithmetic, not a second estimate", function()
		local costs = BusinessLogic.dailyCosts({
			wholesale = BAKERY.wholesale,
			stockCap = BAKERY.stockCap,
			stockUnits = BAKERY.stockCap,
			wagePerStaff = BAKERY.wagePerStaff,
			staff = 2,
			utilityPerDay = BAKERY.utilityPerDay,
			upgrades = { supplier = 0, utilities = 0, training = 0 },
			manager = false,
		})
		assert(costs.total == 170, `BusinessLogic daily cost was {costs.total}, expected 170`)
		assert(
			dayCostOf(bakeryRecord(2)) == costs.total,
			"the advisor's day cost must equal BusinessLogic.dailyCosts.total"
		)
	end)

	t:test("AC1: no suggestion ever costs more than the cash on hand", function()
		local cashGrid = { -50, 0, 1, 90, 170, 500, 700, 4999, 1e9 }
		local priceGrid = { 0, 100, 170, 210, 500, 1200 }
		for _, cash in cashGrid do
			for _, price in priceGrid do
				local advice = AdvisorLogic.nextBestAction({
					cash = cash,
					businesses = { fact(2) },
				}, { nextSlabPrice = price, campaignCost = 100 })
				assertAffordable(advice, cash, `cash {cash}, slab {price}`)
			end
		end
	end)

	t:test("price lever ranks first and names the business", function()
		local advice = AdvisorLogic.nextBestAction(
			{ cash = 700, businesses = { fact(2, 1.2) } },
			{}
		)
		assert(advice.id == "price", `expected the price lever first, got "{advice.id}"`)
		assert(
			string.find(advice.suggestion, "Accept the suggested price at your Bakery") ~= nil,
			`unexpected text: {advice.suggestion}`
		)
		assert(
			string.find(advice.suggestion, "120%", 1, true) ~= nil,
			"the line must say where the price is"
		)
	end)

	t:test(
		"hire-2-staff advice counts the raised wage bill and is skipped when unaffordable",
		function()
			local rich = AdvisorLogic.nextBestAction({ cash = 700, businesses = { fact(0) } }, {})
			assert(rich.id == "staff", `expected the staff lever first, got "{rich.id}"`)
			assert(
				string.find(rich.suggestion, "Hire 2 staff") ~= nil,
				`unexpected text: {rich.suggestion}`
			)
			-- 170 day cost at two staff, so 0 staff costs 130: hiring two raises it by 40.
			assert(
				string.find(rich.suggestion, `{APPROX} 170`) ~= nil,
				"the line must quote the day cost AFTER the hire"
			)

			-- 135 cash covers today's 130 but not the 170 after the hire: the advisor must stay quiet.
			local poor = AdvisorLogic.nextBestAction({ cash = 135, businesses = { fact(0) } }, {})
			for _, suggestion in poor.suggestions do
				assert(
					suggestion.id ~= "staff",
					"hiring must not be advised when the raised day cost breaks the cushion"
				)
			end
		end
	)

	t:test("auto stock-order advice appears only when the switch is off", function()
		local off = AdvisorLogic.nextBestAction(
			{ cash = 700, businesses = { fact(2, 1, false) } },
			{}
		)
		assert(off.id == "stock", `expected the stock lever first, got "{off.id}"`)
		assert(string.find(off.suggestion, "auto stock-order", 1, true) ~= nil, off.suggestion)

		local on = AdvisorLogic.nextBestAction(
			{ cash = 700, businesses = { fact(2, 1, true) } },
			{}
		)
		assert(on.id ~= "stock", "an auto-ordering business must not be told to switch it on")
	end)

	t:test("slab advice keeps one day of costs in reserve", function()
		local tight = AdvisorLogic.nextBestAction({
			cash = 600,
			businesses = { fact(2) },
		}, { nextSlabPrice = 500 })
		for _, suggestion in tight.suggestions do
			assert(suggestion.id ~= "slab", "600 cash - 500 slab leaves too little for the 170 day")
		end

		local roomy = AdvisorLogic.nextBestAction({
			cash = 700,
			businesses = { fact(2) },
		}, { nextSlabPrice = 500 })
		assert(roomy.id == "slab", `expected the slab advice first, got "{roomy.id}"`)
		assert(string.find(roomy.suggestion, "500") ~= nil, roomy.suggestion)
	end)

	t:test("campaign advice needs a profitable portfolio", function()
		local lossless = fact(2)
		lossless.revenue = 100 -- 100 revenue against 170 of costs: a campaign would deepen the loss
		local quiet = AdvisorLogic.nextBestAction({
			cash = 700,
			businesses = { lossless },
		}, { campaignCost = 100 })
		for _, suggestion in quiet.suggestions do
			assert(suggestion.id ~= "campaign", "a loss-making portfolio must not buy demand")
		end

		local loud = AdvisorLogic.nextBestAction({
			cash = 700,
			businesses = { fact(2) },
		}, { campaignCost = 100 })
		assert(loud.id == "campaign", `expected the campaign advice, got "{loud.id}"`)
	end)

	t:test("no business yet: the card points at the first slab, or asks to hold", function()
		local empty = AdvisorLogic.nextBestAction({ cash = 500, businesses = {} }, {
			nextSlabPrice = 500,
		})
		assert(empty.budget == "you hold 500", `budget line was "{empty.budget}"`)
		assert(empty.id == "slab", `expected the first-slab advice, got "{empty.id}"`)
		assert(
			string.find(empty.suggestion, "Buy your first slab for 500") ~= nil,
			empty.suggestion
		)

		local broke = AdvisorLogic.nextBestAction({ cash = 120, businesses = {} }, {
			nextSlabPrice = 500,
		})
		assert(broke.id == "hold", `expected the hold line, got "{broke.id}"`)
		assertAffordable(broke, 120, "no cash, no business")
	end)

	t:test("a day bill above the wallet outranks every lever", function()
		local advice = AdvisorLogic.nextBestAction({
			cash = 90,
			businesses = { fact(2, 1.25) },
		}, { nextSlabPrice = 500 })
		assert(advice.canClear == false, "90 cash cannot clear a 170 day")
		assert(advice.id == "costs", `expected the caution line first, got "{advice.id}"`)
		assert(string.find(advice.suggestion, "raise a price") ~= nil, advice.suggestion)

		-- The fix stays on the list, under the caution: colour is not the only cue here either.
		local sawPrice = false
		for _, suggestion in advice.suggestions do
			if suggestion.id == "price" then
				sawPrice = true
			end
		end
		assert(sawPrice, "the price lever is the fix and must remain available")
		assertAffordable(advice, 90, "red day bill")
	end)

	t:test("NaN and infinity in the facts heal instead of poisoning the card", function()
		local business = fact(2)
		business.dayCost = math.huge
		business.revenue = 0 / 0
		local advice = AdvisorLogic.nextBestAction({
			cash = 0 / 0,
			businesses = { business },
		}, { nextSlabPrice = math.huge, campaignCost = 0 / 0 })
		assert(advice.cash == 0, "a NaN balance must heal to 0")
		assert(advice.dayCost == 0, "an infinite day cost must heal to 0")
		assert(advice.budget == "you hold 0", `budget line was "{advice.budget}"`)
		assertAffordable(advice, 0, "NaN facts")
	end)

	t:test("a negative balance renders with its sign and unlocks nothing paid", function()
		assert(AdvisorLogic.money(-25) == "-25", "negative money must keep its sign")
		local advice = AdvisorLogic.nextBestAction({
			cash = -25,
			businesses = { fact(2) },
		}, { nextSlabPrice = 500, campaignCost = 100 })
		assert(string.find(advice.budget, "you hold -25", 1, true) ~= nil, advice.budget)
		assertAffordable(advice, -25, "negative cash")
	end)

	t:test("money grouping is readable and NaN-safe", function()
		assert(AdvisorLogic.money(0) == "0", "zero must render as 0")
		assert(AdvisorLogic.money(170) == "170", "three digits need no separator")
		assert(AdvisorLogic.money(1250) == "1,250", "thousands must be grouped")
		assert(AdvisorLogic.money(1234567) == "1,234,567", "millions must be grouped")
		assert(AdvisorLogic.money(0 / 0) == "0", "NaN must never reach the card as text")
	end)

	t:test("the suggestion order is deterministic and stable across calls", function()
		local profile = { cash = 700, businesses = { fact(0, 1.3, false) } }
		local first =
			AdvisorLogic.nextBestAction(profile, { nextSlabPrice = 500, campaignCost = 100 })
		local second = AdvisorLogic.nextBestAction(profile, {
			nextSlabPrice = 500,
			campaignCost = 100,
		})
		assert(#first.suggestions == #second.suggestions, "same facts, same list length")
		for index, suggestion in first.suggestions do
			assert(
				suggestion.id == second.suggestions[index].id,
				`order drifted at index {index}: {suggestion.id} vs {second.suggestions[index].id}`
			)
			assert(
				suggestion.priority <= (second.suggestions[index + 1] or suggestion).priority,
				"priorities must ascend"
			)
		end
	end)

	t:test("businessFact heals a forged record into a usable fact", function()
		local healed = AdvisorLogic.businessFact({
			slabId = "B11:S11",
			name = "",
			priceMult = 0 / 0,
			staff = -3,
			staffSlots = 2,
			wagePerStaff = 20,
			stockAuto = nil,
			dayCost = math.huge,
			revenue = -10,
		})
		assert(healed.name == "B11:S11", "an empty name falls back to the slab id")
		assert(healed.priceMult == 1, "a NaN price multiplier heals to the suggested price")
		assert(healed.staff == 0, "negative staff heals to 0")
		assert(healed.stockAuto == true, "an absent switch reads as on (the §5 default)")
		assert(healed.dayCost == 0, "an infinite day cost heals to 0")
		assert(healed.revenue == 0, "negative revenue heals to 0")
	end)

	t:test("the advisor's caps mirror the economy's", function()
		assert(
			AdvisorLogic.MAX_BUSINESSES == BusinessLogic.MAX_BUSINESSES,
			"the slab advice cap must be the R4 business cap"
		)
		assert(AdvisorLogic.TARGET_STAFF == 2, "§9 asks for two staff behind the counter")

		-- At the 10-business cap there is no land advice left, only the campaign/lever lines.
		local many = {}
		for index = 1, 10 do
			local business = fact(2)
			business.slabId = `B11:S1{index % 9 + 1}`
			table.insert(many, business)
		end
		local advice = AdvisorLogic.nextBestAction({ cash = 1e6, businesses = many }, {
			nextSlabPrice = 500,
		})
		for _, suggestion in advice.suggestions do
			assert(suggestion.id ~= "slab", "a 10-business player must not be sent plot hunting")
		end
	end)
end
