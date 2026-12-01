--!strict
-- tests/settlement_logic.spec.luau
-- Settlement contract for src/shared/SettlementLogic.luau: the healthy Bakery day from
-- design/GAME_SPEC.md §3 (revenue 300 - stock 120 - wages 40 - utilities 10 - rent 30 = +100),
-- manager and upgrade modifiers, the streak / declining counters (R6, R8), the 7-day ledger
-- ring (R5), spoilage (R10) and the cash / insolvency / surrender rules (R7).
-- Runs headless via `lune run tools/test.luau leon-tycoon`.

return function(t, m)
	local SettlementLogic = m["game/SettlementLogic"]

	-- A healthy Docks Bakery at its suggested price, fully staffed (GAME_SPEC §3).
	local function bakery(overrides: { [string]: any }?)
		local params = {
			day = 1,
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
			streak = 0,
			decliningDays = 0,
		}
		if overrides ~= nil then
			for key, value in overrides do
				params[key] = value
			end
		end
		return params
	end

	-- A day that loses money: 10 revenue, 50 spent on stock, 1 rent.
	local function lossDay(overrides: { [string]: any }?)
		local params = {
			day = 1,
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
			streak = 0,
			decliningDays = 0,
		}
		if overrides ~= nil then
			for key, value in overrides do
				params[key] = value
			end
		end
		return params
	end

	local function check(label: string, got: number, want: number)
		assert(got == want, `{label} is {got}, expected {want}`)
	end

	t:test("tuning constants match the design spec", function()
		check("RENT_RATE", SettlementLogic.RENT_RATE, 0.10)
		check("SPOILAGE", SettlementLogic.SPOILAGE, 0.5)
		check("MANAGER_WAGE", SettlementLogic.MANAGER_WAGE, 60)
		check("DECLINE_THRESHOLD_DAYS", SettlementLogic.DECLINE_THRESHOLD_DAYS, 3)
		check("DECLINE_STEP", SettlementLogic.DECLINE_STEP, 0.9)
		check("INSOLVENCY_CONSECUTIVE", SettlementLogic.INSOLVENCY_CONSECUTIVE, 2)
		check("STARTER_CASH", SettlementLogic.STARTER_CASH, 500)
	end)

	t:test("healthy Bakery day nets +100 (revenue 300 - 200 of costs)", function()
		local result = SettlementLogic.settleBusiness(bakery())
		check("stock", result.stock, 120)
		check("wages", result.wages, 40)
		check("utilities", result.utilities, 10)
		check("rent", result.rent, 30)
		check("net", result.net, 100)
		check("spoilageUnits", result.spoilageUnits, 0)
		assert(#result.spoilageNote > 0, "spoilageNote is empty")
		assert(result.spoilageNote:find("no spoilage") ~= nil, result.spoilageNote)

		local entry = result.ledger[#result.ledger]
		check("ledger day", entry.day, 1)
		check("ledger revenue", entry.revenue, 300)
		check("ledger stock", entry.stock, 120)
		check("ledger wages", entry.wages, 40)
		check("ledger utilities", entry.utilities, 10)
		check("ledger rent", entry.rent, 30)
		check("ledger net", entry.net, 100)
	end)

	t:test("a manager adds a flat 60 wage: the same day nets +40", function()
		local result = SettlementLogic.settleBusiness(bakery({ manager = true }))
		check("wages", result.wages, 100)
		check("net", result.net, 40)
	end)

	t:test("supplier 3 / training 3 / utilities 3 upgrade the same day to net +152.5", function()
		local result = SettlementLogic.settleBusiness(bakery({
			upgrades = { supplier = 3, utilities = 3, training = 3 },
		}))
		check("stock", result.stock, 84)
		check("wages", result.wages, 28)
		check("utilities", result.utilities, 5.5)
		check("rent", result.rent, 30)
		check("net", result.net, 152.5)
	end)

	t:test("rent is always 10% of revenue, regardless of district stars", function()
		local low = SettlementLogic.settleBusiness(bakery({ districtStars = 1, revenue = 1000 }))
		local high = SettlementLogic.settleBusiness(bakery({ districtStars = 5, revenue = 1000 }))
		check("rent (1 star)", low.rent, 100)
		check("rent (5 stars)", high.rent, 100)
	end)

	t:test("three profitable settlements in a row build a streak of 3", function()
		local streak = 0
		local ledger = nil
		for day = 1, 3 do
			local result = SettlementLogic.settleBusiness(bakery({
				day = day,
				streak = streak,
				ledger = ledger,
			}))
			streak = result.streak
			ledger = result.ledger
			assert(result.net > 0, `day {day} was not profitable (net {result.net})`)
			check(`streak after day {day}`, streak, day)
		end
	end)

	t:test("a net <= 0 day resets the streak to 0", function()
		local profit = SettlementLogic.settleBusiness(bakery({ streak = 2 }))
		check("streak after a profit", profit.streak, 3)

		-- Revenue 100, stock 80 (40 units x 2), utilities 10, rent 10 -> net exactly 0.
		local zero = SettlementLogic.settleBusiness(bakery({
			revenue = 100,
			effectivePrice = 10,
			unitsSold = 10,
			stockUnits = 40,
			staff = 0,
			wagePerStaff = 0,
			streak = 3,
		}))
		check("zero-day net", zero.net, 0)
		check("streak after a zero day", zero.streak, 0)

		local loss = SettlementLogic.settleBusiness(lossDay({ streak = 3 }))
		assert(loss.net < 0, `loss day netted {loss.net}`)
		check("streak after a loss", loss.streak, 0)
	end)

	t:test("three consecutive loss days drive decliningDays to 3", function()
		local decliningDays = 0
		local streak = 4 -- a loss must reset the profit streak even mid-decline
		local ledger = nil
		for day = 1, 3 do
			local result = SettlementLogic.settleBusiness(lossDay({
				day = day,
				streak = streak,
				decliningDays = decliningDays,
				ledger = ledger,
			}))
			decliningDays = result.decliningDays
			streak = result.streak
			ledger = result.ledger
			assert(result.net < 0, `day {day} was not a loss (net {result.net})`)
			check(`decliningDays after day {day}`, decliningDays, day)
			check(`streak after loss day {day}`, streak, 0)
		end

		local fourth = SettlementLogic.settleBusiness(lossDay({
			day = 4,
			decliningDays = decliningDays,
			ledger = ledger,
		}))
		check("decliningDays after day 4", fourth.decliningDays, 4)
	end)

	t:test("a profitable day clears decliningDays back to 0", function()
		local result = SettlementLogic.settleBusiness(bakery({ decliningDays = 3 }))
		check("decliningDays", result.decliningDays, 0)
	end)

	t:test("decliningFactor is 1 below the threshold, then -10% compounding", function()
		check("decliningFactor(0)", SettlementLogic.decliningFactor(0), 1)
		check("decliningFactor(1)", SettlementLogic.decliningFactor(1), 1)
		check("decliningFactor(2)", SettlementLogic.decliningFactor(2), 1)
		check("decliningFactor(3)", SettlementLogic.decliningFactor(3), 0.9)
		check("decliningFactor(4)", SettlementLogic.decliningFactor(4), 0.81)
		check("decliningFactor(5)", SettlementLogic.decliningFactor(5), 0.729)
		assert(
			SettlementLogic.decliningFactor(4) < SettlementLogic.decliningFactor(3),
			"decliningFactor is not monotonically falling past the threshold"
		)
	end)

	t:test("spoilage destroys half of the unsold stock", function()
		check("spoilageUnits(80, 60)", SettlementLogic.spoilageUnits(80, 60), 10)
		check("spoilageUnits(60, 60)", SettlementLogic.spoilageUnits(60, 60), 0)
		check("spoilageUnits(7, 10)", SettlementLogic.spoilageUnits(7, 10), 0)
		check("spoilageUnits(1, 0)", SettlementLogic.spoilageUnits(1, 0), 0.5)

		-- Over-ordering the same healthy day: 40 bought, 10 sold -> 15 spoiled, stock cost 80.
		local result = SettlementLogic.settleBusiness(bakery({
			revenue = 100,
			effectivePrice = 10,
			unitsSold = 10,
			stockUnits = 40,
			staff = 0,
			wagePerStaff = 0,
		}))
		check("spoiled units", result.spoilageUnits, 15)
		check("stock cost", result.stock, 80)
		check("net", result.net, 0)
		assert(result.spoilageNote:find("spoiled") ~= nil, result.spoilageNote)
	end)

	t:test("the auto-stock cap limits what is bought and never spoils", function()
		local result = SettlementLogic.settleBusiness(bakery({ stockUnits = 60, stockCap = 45 }))
		check("stock cost", result.stock, 90)
		check("spoiled units", result.spoilageUnits, 0)
		check("net", result.net, 300 - 90 - 40 - 10 - 30)
	end)

	t:test("the ledger ring keeps only the last 7 settlements", function()
		local ledger = nil
		for day = 1, 10 do
			local result = SettlementLogic.settleBusiness(bakery({ day = day, ledger = ledger }))
			ledger = result.ledger
		end
		assert(#ledger == 7, `ledger has {#ledger} entries, expected 7`)
		check("oldest surviving day", ledger[1].day, 4)
		check("newest day", ledger[7].day, 10)
		for index = 1, 7 do
			check(`ledger[{index}].day`, ledger[index].day, index + 3)
		end
		for _, entry in ledger do
			check("entry net in the ring", entry.net, 100)
		end
	end)

	t:test("settling never mutates the caller's ledger", function()
		local first = SettlementLogic.settleBusiness(bakery({ day = 1 }))
		local second = SettlementLogic.settleBusiness(bakery({ day = 2, ledger = first.ledger }))
		assert(#first.ledger == 1, `previous ledger grew to {#first.ledger}`)
		assert(#second.ledger == 2, `new ledger has {#second.ledger} entries, expected 2`)
		check("first entry untouched", first.ledger[1].day, 1)
		check("appended entry", second.ledger[2].day, 2)
	end)

	t:test("one negative settlement leaves cash negative but the player solvent", function()
		local first = SettlementLogic.settleCash(100, { -150 })
		check("cash", first.cash, -50)
		check("negativeStreak", first.negativeStreak, 1)
		assert(first.insolvent == false, "insolvent after a single negative settlement")
	end)

	t:test("a second consecutive negative settlement is insolvency", function()
		local first = SettlementLogic.settleCash(100, { -150 })
		local second = SettlementLogic.settleCash(first.cash, { -50 }, first.negativeStreak)
		check("cash", second.cash, -100)
		check("negativeStreak", second.negativeStreak, 2)
		assert(second.insolvent == true, "two consecutive negative settlements are not insolvent")
	end)

	t:test("a profitable settlement resets the negative streak", function()
		local first = SettlementLogic.settleCash(100, { -150 })
		local rescue = SettlementLogic.settleCash(first.cash, { 200 }, first.negativeStreak)
		check("cash", rescue.cash, 150)
		check("negativeStreak", rescue.negativeStreak, 0)
		assert(rescue.insolvent == false, "a rescued player is still insolvent")
	end)

	t:test("cash 0 exactly is not negative", function()
		local result = SettlementLogic.settleCash(50, { -50 }, 1)
		check("cash", result.cash, 0)
		check("negativeStreak", result.negativeStreak, 0)
		assert(result.insolvent == false, "cash 0 counted as insolvent")
	end)

	t:test("all nets of a settlement day are summed into one cash delta", function()
		local result = SettlementLogic.settleCash(500, { 100, 40.5, -30 }, 0)
		check("cash", result.cash, 610.5)
		check("negativeStreak", result.negativeStreak, 0)
	end)

	t:test("surrender relists slabs, clears businesses and restores the starter package", function()
		local result = SettlementLogic.surrenderValue({ slabs = 4, businesses = 3 })
		assert(result.slabsRelisted == true, "slabs were not relisted")
		assert(result.businessesCleared == true, "businesses were not cleared")
		assert(result.starterRestored == true, "the starter package was not restored")
		check("STARTER_CASH", SettlementLogic.STARTER_CASH, 500)
	end)
end
