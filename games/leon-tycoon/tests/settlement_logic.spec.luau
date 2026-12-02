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
	-- --- ADR-007 declining state + quality decay (LTY-12) --------------------------------------

	t:test(
		"LTY-12-AC1: 3 loss days enter declining, quality decays 10% compounding, a profit restores it",
		function()
			-- Five consecutive loss days: the first three cross the threshold, the next two decay further.
			local streak, decliningDays, ledger = 0, 0, nil
			local days = {}
			for day = 1, 5 do
				local result = SettlementLogic.settleBusiness(lossDay({
					day = day,
					streak = streak,
					decliningDays = decliningDays,
					ledger = ledger,
				}))
				assert(result.net < 0, `day {day} was not a loss (net {result.net})`)
				streak, decliningDays, ledger = result.streak, result.decliningDays, result.ledger
				days[day] = result
				assert(
					result.declining == SettlementLogic.isDeclining(result.decliningDays),
					`day {day} disagree on the declining flag`
				)
			end

			check("decliningDays after five losses", decliningDays, 5)
			assert(days[2].declining == false, "a business declined after only 2 loss days")
			assert(days[3].declining == true, "3 loss days did not enter the declining state")
			assert(days[5].declining == true, "the declining state lapsed while still losing")

			-- Effective quality: -10% compounding per declining day (day 3 = -10%, day 4 = -19%, ...).
			check("effectiveQuality(base 1, 0 days)", SettlementLogic.effectiveQuality(1, 0), 1)
			check("effectiveQuality(base 1, 2 days)", SettlementLogic.effectiveQuality(1, 2), 1)
			check("effectiveQuality(base 1, 3 days)", SettlementLogic.effectiveQuality(1, 3), 0.9)
			check("effectiveQuality(base 1, 4 days)", SettlementLogic.effectiveQuality(1, 4), 0.81)
			check("effectiveQuality(base 1, 5 days)", SettlementLogic.effectiveQuality(1, 5), 0.729)
			assert(
				SettlementLogic.effectiveQuality(1, 5) < SettlementLogic.effectiveQuality(1, 4),
				"the decay is not compounding"
			)
			-- A Q2 tier (score 1.25) decays on the same curve, not from zero.
			assert(
				SettlementLogic.effectiveQuality(1.25, 3) < 1.25,
				"a higher tier did not decay below its base score"
			)
			assert(
				SettlementLogic.effectiveQuality(1.25, 3) > SettlementLogic.effectiveQuality(1, 3),
				"the decay erased the quality tier instead of scaling it"
			)

			-- ADR-007: declining is recoverable and NEVER removes the business. Every settlement above
			-- wrote a full record (streak / decliningDays / ledger) — nothing was ejected, and the
			-- building keeps trading through the decline.
			local last = days[5]
			check("ledger entries after five losses", #last.ledger, 5)
			check("last ledger net", last.ledger[#last.ledger].net, last.net)

			-- The next net>=0 day clears the decline and restores quality in full.
			local recovered =
				SettlementLogic.settleBusiness(bakery({ decliningDays = decliningDays }))
			check("decliningDays after a profitable day", recovered.decliningDays, 0)
			assert(recovered.declining == false, "the decline survived a profitable day")
			check(
				"restored effectiveQuality",
				SettlementLogic.effectiveQuality(1, recovered.decliningDays),
				1
			)
			assert(
				SettlementLogic.effectiveQuality(1, recovered.decliningDays)
					> SettlementLogic.effectiveQuality(1, decliningDays),
				"recovery did not restore the decayed quality"
			)
		end
	)

	-- --- R7 insolvency + starter package (LTY-13 / ADR-007 / ADR-012) ----------------------------

	t:test(
		"LTY-13-AC1: two consecutive negative settlements surrender to the starter package",
		function()
			check("INSOLVENCY_CONSECUTIVE", SettlementLogic.INSOLVENCY_CONSECUTIVE, 2)

			-- cash driven below zero before the first settlement
			local warning = SettlementLogic.settleCash(100, { -150 }, 0)
			check("cash after the first negative settlement", warning.cash, -50)
			check("negativeStreak after the first settlement", warning.negativeStreak, 1)
			assert(
				warning.insolvent == false,
				"one negative settlement already surrendered the player"
			)

			-- the second consecutive negative settlement is the forced-loss event
			local surrendered =
				SettlementLogic.settleCash(warning.cash, { -50 }, warning.negativeStreak)
			check("cash after the second negative settlement", surrendered.cash, -100)
			check("negativeStreak", surrendered.negativeStreak, 2)
			assert(
				surrendered.insolvent == true,
				"two consecutive negative settlements are not insolvent"
			)

			-- ADR-012 starter package: cash 500, permit slot 1, a free star-1 slab entitlement.
			local starter = SettlementLogic.starterPackage()
			check("starter cash", starter.cash, 500)
			check("starter permits", starter.permits, 1)
			check("starter slab stars", starter.starterSlabStars, 1)
			check(
				"starter signing bonus (granted at first placement, not here)",
				starter.signingBonus,
				0
			)
			check("STARTER_CASH", SettlementLogic.STARTER_CASH, starter.cash)
			check("STARTER_PERMITS", SettlementLogic.STARTER_PERMITS, starter.permits)

			-- The surrender marker the city layer acts on: relist slabs, clear businesses, grant starter.
			local outcome = SettlementLogic.surrenderValue({ slabs = 3, businesses = 2 })
			assert(outcome.slabsRelisted == true, "slabs were not relisted")
			assert(outcome.businessesCleared == true, "businesses were not cleared")
			assert(outcome.starterRestored == true, "the starter package was not restored")
			check("surrender cash", outcome.cash, 500)
			check("surrender permits", outcome.permits, 1)
			check("surrender starter slab stars", outcome.starterSlabStars, 1)
			assert(outcome.cash == outcome.cash, "surrender cash is not finite")
		end
	)

	t:test(
		"LTY-13-AC2: one negative settlement then a positive cash day never surrenders",
		function()
			local warning = SettlementLogic.settleCash(100, { -150 }, 0)
			check("negativeStreak after the warning", warning.negativeStreak, 1)
			assert(
				warning.insolvent == false,
				"a single negative settlement surrendered the player"
			)

			-- next settlement is positive: the window closes and nothing is seized
			local rescued =
				SettlementLogic.settleCash(warning.cash, { 200 }, warning.negativeStreak)
			check("cash after the rescuing day", rescued.cash, 150)
			check("negativeStreak after the rescuing day", rescued.negativeStreak, 0)
			assert(rescued.insolvent == false, "a rescued player counted as insolvent")

			-- A deep single loss is still only a warning: the window is about CONSECUTIVE settlements.
			local deep = SettlementLogic.settleCash(1000, { -1800 }, 0)
			check("cash after a deep single loss", deep.cash, -800)
			check("negativeStreak after a deep single loss", deep.negativeStreak, 1)
			assert(deep.insolvent == false, "one deep settlement surrendered the player")

			-- ADR-007 reads "negative cash at two consecutive settlements", not "two loss days": a
			-- positive day that still leaves the balance below zero keeps the window open.
			local carried = SettlementLogic.settleCash(-800, { 100 }, 1)
			check("cash after the partial recovery", carried.cash, -700)
			check("negativeStreak while still in the red", carried.negativeStreak, 2)
			assert(
				carried.insolvent == true,
				"still-negative cash at a second settlement is not insolvency"
			)
		end
	)
	t:test(
		"LTY-12: a declining business is never evicted and a net-0 day also ends the decline",
		function()
			-- Ten consecutive loss days: the decline deepens every day, the record survives every day.
			local streak, decliningDays, ledger = 0, 0, nil
			for day = 1, 10 do
				local result = SettlementLogic.settleBusiness(lossDay({
					day = day,
					streak = streak,
					decliningDays = decliningDays,
					ledger = ledger,
				}))
				streak, decliningDays, ledger = result.streak, result.decliningDays, result.ledger
				assert(result.declining == true or day < 3, `day {day} lost but did not decline`)
			end
			check("decliningDays after ten losses", decliningDays, 10)
			check("ledger ring stays at 7 entries", #ledger, 7)
			check("newest ledger day", ledger[#ledger].day, 10)
			assert(
				SettlementLogic.effectiveQuality(1, 10) < SettlementLogic.effectiveQuality(1, 3),
				"the tenth declining day is not worse than the third"
			)

			-- R6 reads "a day with net <= 0 resets the streak" and ADR-007 restores on the next day that
			-- is not a loss: a exactly-zero day ends the decline too (a business that covers its costs
			-- is not decaying).
			local zero = SettlementLogic.settleBusiness(bakery({
				revenue = 100,
				effectivePrice = 10,
				unitsSold = 10,
				stockUnits = 40,
				staff = 0,
				wagePerStaff = 0,
				streak = 0,
				decliningDays = 10,
			}))
			check("zero-day net", zero.net, 0)
			check("streak after a zero day", zero.streak, 0)
			check("decliningDays after a zero day", zero.decliningDays, 0)
			assert(zero.declining == false, "a break-even day left the business declining")
			check(
				"quality restored by the break-even day",
				SettlementLogic.effectiveQuality(1, 0),
				1
			)
		end
	)

	t:test("LTY-11 x LTY-12: a declining business cannot gate the next permit slot", function()
		local BusinessLogic = m["game/BusinessLogic"]

		-- Three loss days left the business at streak 0 and declining.
		local result = SettlementLogic.settleBusiness(lossDay({ decliningDays = 3, streak = 0 }))
		check("streak while declining", result.streak, 0)
		assert(result.declining == true, "the business is not declining")

		local claim = BusinessLogic.claimPermit({ permits = 1, slot = 2, streak = result.streak })
		assert(claim.ok == false, "a declining business unlocked the next slot")
		assert(claim.reason == "chain", `reason is {tostring(claim.reason)}, expected "chain"`)
		check("permits unchanged", claim.permits, 1)

		-- The chip the HUD shows for it: 0/3 and the ✗ glyph (colour is never the only cue, §8).
		local chip = BusinessLogic.streakChip(result.streak)
		assert(chip.positive == false, "the declining chip reads positive")
		assert(chip.label == "0/3 profitable days", chip.label)
	end)

	-- --- offline catch-up + settlement digest (LTY-16 / ADR-002) --------------------------------

	-- A three-shop Docks city, simulated through the SAME pure pipeline the server runs (MarketLogic
	-- pooled capture -> SettlementLogic.settleBusiness -> settleCash). Deliberately small and pure,
	-- so an "offline replay" and a "continuous run" are two orderings of one code path.
	local Market = m["game/MarketLogic"]
	local POPS = { Docks = 667 }
	local MIXES = { Docks = { low = 0.6, mid = 0.3, high = 0.1 } }
	local CENTERS = { Docks = { row = 1, col = 1 } }

	local function newCity(): { any }
		local records = {}
		for index = 1, 3 do
			table.insert(records, {
				slabId = `B1:S{index}`,
				archetype = "Bakery",
				priceMult = 1,
				quality = 1,
				upgrades = { supplier = 0, utilities = 0, training = 0 },
				staff = 2,
				manager = false,
				streak = 0,
				decliningDays = 0,
				ledger = {},
			})
		end
		return records
	end

	local function cloneCity(records: { any }): { any }
		local copy = {}
		for _, record in records do
			local ledger = {}
			for _, line in record.ledger do
				table.insert(ledger, {
					day = line.day,
					revenue = line.revenue,
					stock = line.stock,
					wages = line.wages,
					rent = line.rent,
					utilities = line.utilities,
					net = line.net,
				})
			end
			table.insert(copy, {
				slabId = record.slabId,
				archetype = record.archetype,
				priceMult = record.priceMult,
				quality = record.quality,
				upgrades = {
					supplier = record.upgrades.supplier,
					utilities = record.upgrades.utilities,
					training = record.upgrades.training,
				},
				staff = record.staff,
				manager = record.manager,
				streak = record.streak,
				decliningDays = record.decliningDays,
				ledger = ledger,
			})
		end
		return copy
	end

	-- Settle one day for the whole mini city and return the summed net (the cash delta).
	local function settleDay(records: { any }, day: number): number
		local market = {}
		for index, record in records do
			table.insert(market, {
				index = index,
				commodity = "food",
				window = "day",
				suggestedPrice = 5,
				priceMult = record.priceMult,
				qualityBonus = 0,
				staff = record.staff,
				staffSlots = 2,
				stockCap = 60,
				blockRow = 1,
				blockCol = index,
				stars = 1,
				campaignActive = false,
				decliningFactor = SettlementLogic.decliningFactor(record.decliningDays),
			})
		end
		local captures = Market.captureFor(market, POPS, MIXES, CENTERS)

		local nets = {}
		for index, record in records do
			local captured = captures[index]
			local result = SettlementLogic.settleBusiness({
				day = day,
				revenue = captured.revenue,
				effectivePrice = 5 * record.priceMult,
				unitsSold = captured.unitsSold,
				stockUnits = math.min(captured.unitsSold, 60),
				stockCap = 60,
				wholesale = 2,
				staff = record.staff,
				wagePerStaff = 20,
				utilityPerDay = 10,
				upgrades = record.upgrades,
				manager = record.manager,
				streak = record.streak,
				decliningDays = record.decliningDays,
				ledger = record.ledger,
			})
			record.streak = result.streak
			record.decliningDays = result.decliningDays
			record.ledger = result.ledger
			table.insert(nets, result.net)
		end
		local net = 0
		for _, value in nets do
			net += value
		end
		return SettlementLogic.quantize(net)
	end

	--- ADR-002's "quantize floats 1e-3": two runs agree when every term agrees at 1e-3.
	local function sameMoney(label: string, got: number, want: number)
		assert(
			SettlementLogic.quantize(got) == SettlementLogic.quantize(want),
			`{label}: {got} /= {want} at 1e-3`
		)
	end

	t:test(
		"LTY-16: catch-up window is contiguous, bounded and collapses only the oldest days",
		function()
			check("CATCH_UP_MAX_DAYS", SettlementLogic.CATCH_UP_MAX_DAYS, 30)
			check("CATCH_UP_WALL_SECONDS", SettlementLogic.CATCH_UP_WALL_SECONDS, 2)
			check("CATCH_UP_BUDGET_MS", SettlementLogic.CATCH_UP_BUDGET_MS, 8)
			check("DIGEST_DAYS", SettlementLogic.DIGEST_DAYS, 7)

			local plan = SettlementLogic.catchUpWindow(1000, 1003)
			check("missed days", plan.missed, 3)
			check("replayed days", #plan.days, 3)
			check("collapsed", plan.collapsed, 0)
			check("firstDay", plan.firstDay, 1001)
			check("lastDay", plan.lastDay, 1003)
			for index = 1, 3 do
				check(`days[{index}]`, plan.days[index], 1000 + index)
			end

			-- The cap keeps the most RECENT days and reports the rest as lost, never half-settles them.
			local capped = SettlementLogic.catchUpWindow(1000, 1003, 2)
			check("capped replayed days", #capped.days, 2)
			check("capped first day", capped.days[1], 1002)
			check("capped collapsed", capped.collapsed, 1)
			check("capped missed", capped.missed, 3)

			local month = SettlementLogic.catchUpWindow(1000, 1400)
			check("month-window days", #month.days, SettlementLogic.CATCH_UP_MAX_DAYS)
			check(
				"month-window first day",
				month.days[1],
				1400 - SettlementLogic.CATCH_UP_MAX_DAYS + 1
			)
			check("month-window last day", month.days[#month.days], 1400)
			check(
				"month-window collapsed",
				month.collapsed,
				400 - SettlementLogic.CATCH_UP_MAX_DAYS
			)

			-- Nothing to replay: already settled today, or a first-ever session.
			check("up-to-date days", #SettlementLogic.catchUpWindow(1003, 1003).days, 0)
			check("up-to-date missed", SettlementLogic.catchUpWindow(1003, 1003).missed, 0)
			check("first-session days", #SettlementLogic.catchUpWindow(0, 1003).days, 0)
			check("fresh marker firstDay", SettlementLogic.catchUpWindow(0, 1003).firstDay, 1004)
		end
	)

	t:test("LTY-16-AC1: a 52 h absence replays exactly the settlement times it crossed", function()
		local ClockLogic = m["game/ClockLogic"]
		local DAY = 86400

		-- Count the settlement instants between two wall-clock readings, the way the design counts
		-- them (one settlement per 06:00 grid point), then compare to the replay window.
		local function settlementsBetween(leftAt: number, rejoinAt: number): number
			local count = 0
			local cursor = leftAt
			while true do
				local nextAt = ClockLogic.nextSettlementAt(cursor)
				if nextAt > rejoinAt then
					return count
				end
				count += 1
				cursor = nextAt
			end
		end

		local anchor = ClockLogic.ANCHOR
		for _, offset in { 3600, DAY - 3600 } do
			local leftAt = anchor + 500 * DAY + offset
			local rejoinAt = leftAt + 52 * 3600
			local lastDay = ClockLogic.dayIndexAt(leftAt)
			local currentDay = ClockLogic.dayIndexAt(rejoinAt)
			local crossed = settlementsBetween(leftAt, rejoinAt)
			local plan = SettlementLogic.catchUpWindow(lastDay, currentDay)

			check(`crossed settlements ({offset})`, crossed, currentDay - lastDay)
			check(`replayed settlements ({offset})`, #plan.days, crossed)
			assert(crossed >= 2 and crossed <= 3, `a 52 h absence crossed {crossed} settlements`)
		end
	end)

	t:test(
		"LTY-16: chunking preserves every day, in order, and the wall budget stops a replay",
		function()
			local days = { 11, 12, 13, 14, 15 }
			local one = SettlementLogic.chunkDays(days, 1)
			check("one-day chunks", #one, 5)
			for index, chunk in one do
				check(`chunk {index} size`, #chunk, 1)
				check(`chunk {index} day`, chunk[1], days[index])
			end

			local pairsOfDays = SettlementLogic.chunkDays(days, 2)
			check("two-day chunks", #pairsOfDays, 3)
			local flat = {}
			for _, chunk in pairsOfDays do
				assert(#chunk <= 2, `a chunk has {#chunk} days`)
				for _, day in chunk do
					table.insert(flat, day)
				end
			end
			assert(#flat == #days, `chunking dropped days ({#flat} of {#days})`)
			for index, day in days do
				check(`flattened day {index}`, flat[index], day)
			end

			local zero = SettlementLogic.chunkDays(days, 0)
			check("a 0 chunk size falls back to one day", #zero, #days)
			check("an empty replay has no chunks", #SettlementLogic.chunkDays({}, 1), 0)

			-- ADR-002 wall budget: under 2 s the replay continues, at/over it the rest is deferred.
			assert(
				SettlementLogic.catchUpExhausted(0.5) == false,
				"0.5 s already exhausted the budget"
			)
			assert(
				SettlementLogic.catchUpExhausted(1.999) == false,
				"1.999 s exhausted a 2 s budget"
			)
			assert(SettlementLogic.catchUpExhausted(2) == true, "2 s did not exhaust the budget")
			assert(SettlementLogic.catchUpExhausted(9, 10) == false, "a 10 s budget stopped at 9 s")
		end
	)

	t:test(
		"LTY-16: the replay seed is stable for one window and differs per player/window",
		function()
			local a = SettlementLogic.catchUpSeed(42, 1001, 1003)
			local again = SettlementLogic.catchUpSeed(42, 1001, 1003)
			local otherUser = SettlementLogic.catchUpSeed(43, 1001, 1003)
			local otherWindow = SettlementLogic.catchUpSeed(42, 1001, 1004)
			check("same inputs, same seed", again, a)
			assert(otherUser ~= a, "two players got the same replay seed")
			assert(otherWindow ~= a, "two windows got the same replay seed")
			assert(a == math.floor(a) and a >= 0, `seed {a} is not a non-negative integer`)
		end
	)

	t:test("LTY-16-AC1: a 3-day offline replay equals a continuous 3-day run bit-exact", function()
		local leftDay = 1000
		local rejoinDay = 1003
		local startCity = newCity()
		local startCash = 700

		-- Control: the player was online every day (three live 06:00 settlements).
		local control = cloneCity(startCity)
		local controlCash = startCash
		local controlDays = {}
		for day = leftDay + 1, rejoinDay do
			controlCash =
				SettlementLogic.settleCash(controlCash, { settleDay(control, day) }, 0).cash
			table.insert(controlDays, day)
		end

		-- Replay: he was away, so the same days arrive from the catch-up plan, chunked one day per
		-- heartbeat exactly as SettlementSystem applies them.
		local replay = cloneCity(startCity)
		local replayCash = startCash
		local plan = SettlementLogic.catchUpWindow(leftDay, rejoinDay)
		local applied = 0
		for _, chunk in SettlementLogic.chunkDays(plan.days, 1) do
			for _, day in chunk do
				replayCash =
					SettlementLogic.settleCash(replayCash, { settleDay(replay, day) }, 0).cash
				applied += 1
			end
		end

		check("settlements applied", applied, #controlDays)
		check("settlements applied vs plan", applied, rejoinDay - leftDay)
		sameMoney("cash after the replay", replayCash, controlCash)

		for index, controlRecord in control do
			local replayRecord = replay[index]
			check(`business {index} ledger length`, #replayRecord.ledger, #controlRecord.ledger)
			assert(
				controlRecord.ledger[1].revenue > 0,
				`business {index} sold nothing: the replay comparison would be vacuous`
			)
			check(`business {index} streak`, replayRecord.streak, controlRecord.streak)
			check(
				`business {index} decliningDays`,
				replayRecord.decliningDays,
				controlRecord.decliningDays
			)
			for lineIndex, controlLine in controlRecord.ledger do
				local replayLine = replayRecord.ledger[lineIndex]
				check(`day {lineIndex} day index`, replayLine.day, controlLine.day)
				sameMoney(`day {lineIndex} revenue`, replayLine.revenue, controlLine.revenue)
				sameMoney(`day {lineIndex} stock`, replayLine.stock, controlLine.stock)
				sameMoney(`day {lineIndex} wages`, replayLine.wages, controlLine.wages)
				sameMoney(`day {lineIndex} rent`, replayLine.rent, controlLine.rent)
				sameMoney(`day {lineIndex} utilities`, replayLine.utilities, controlLine.utilities)
				sameMoney(`day {lineIndex} net`, replayLine.net, controlLine.net)
			end
		end
	end)

	t:test(
		"LTY-16: the digest lists one line per business per settled day with the ledger money",
		function()
			local city = newCity()
			local cash = 700
			local netsByDay = {}
			for day = 1, 2 do
				local net = settleDay(city, day)
				netsByDay[day] = net
				cash = SettlementLogic.settleCash(cash, { net }, 0).cash
			end

			local sources = {}
			for _, record in city do
				table.insert(sources, {
					slabId = record.slabId,
					archetype = record.archetype,
					ledger = record.ledger,
					streak = record.streak,
					decliningDays = record.decliningDays,
				})
			end

			local days = SettlementLogic.recentLedgerDays(sources, SettlementLogic.DIGEST_DAYS)
			check("digest days", #days, 2)
			check("digest day order", days[1], 1)
			check("digest newest day", days[2], 2)

			local digest = SettlementLogic.digestFor(days, sources)
			check("digest day entries", #digest.days, 2)
			check("digest settlements", digest.settlements, 6)
			for _, day in digest.days do
				sameMoney(`digest day {day.day} net`, day.net, netsByDay[day.day])
				check(`day {day.day} lines`, #day.lines, 3)
				assert(
					day.lines[1].slabId < day.lines[3].slabId,
					"digest lines are not ordered by slab"
				)
				for _, line in day.lines do
					assert(line.revenue > 0, `{line.slabId} has no revenue in the digest`)
					sameMoney(`line {line.slabId} costs + net`, line.revenue - line.costs, line.net)
					assert(
						line.streakOk == (line.net > 0),
						`{line.slabId} streak glyph disagrees with net {line.net}`
					)
				end
			end
			assert(digest.totalNet == digest.totalNet, "digest total is not finite")
			for _, day in digest.days do
				sameMoney(
					`digest total after day {day.day}`,
					digest.totalNet,
					netsByDay[1] + netsByDay[2]
				)
			end
		end
	)

	t:test("LTY-16: the digest skips a business that did not trade that day", function()
		local settled = SettlementLogic.settleBusiness(bakery({ day = 1 }))
		local sources = {
			{
				slabId = "B1:S1",
				archetype = "Bakery",
				ledger = settled.ledger,
				streak = settled.streak,
				decliningDays = settled.decliningDays,
			},
			{
				-- placed after the settlement: no ledger line for day 1
				slabId = "B1:S2",
				archetype = "Diner",
				ledger = {},
				streak = 0,
				decliningDays = 0,
			},
		}

		local digest = SettlementLogic.digestFor({ 1, 2 }, sources)
		check("digest days", #digest.days, 2)
		check("day 1 lines", #digest.days[1].lines, 1)
		check("day 1 line slab", digest.days[1].lines[1].slabId, "B1:S1")
		check("day 1 profitable count", digest.days[1].profitable, 1)
		check("day 2 lines", #digest.days[2].lines, 0)
		sameMoney("day 2 net", digest.days[2].net, 0)
		check("settlements across the digest", digest.settlements, 1)
		sameMoney("digest totalNet", digest.totalNet, settled.net)

		-- The digest window is the ledger ring: only the newest 7 settled days survive.
		local ledger = {}
		for day = 1, 10 do
			ledger = SettlementLogic.settleBusiness(bakery({ day = day, ledger = ledger })).ledger
		end
		local ring = {
			{
				slabId = "B1:S1",
				archetype = "Bakery",
				ledger = ledger,
				streak = 10,
				decliningDays = 0,
			},
		}
		local window = SettlementLogic.recentLedgerDays(ring, SettlementLogic.DIGEST_DAYS)
		check("digest window size", #window, 7)
		check("digest window oldest day", window[1], 4)
		check("digest window newest day", window[#window], 10)
	end)

	-- ── Per-instance economics (charm / upkeep quirk, ADR-002) ─────────────────────────────────
	-- net = round((gross x charm) - (stock + wages + utilities) x quirk - rent, 3), rent = 10% of the
	-- CHARMED revenue. charm/quirk x1 is byte-identical to the pre-feature arithmetic (the healthy-day
	-- test above proves that), so this block pins the adjusted cases and the replay guarantee.

	local function same(label: string, got: number, want: number)
		assert(got == want, `{label} is {got}, expected {want}`)
	end

	t:test("the modifier bands match BusinessLogic (one economy, two modules)", function()
		local BusinessLogic = m["game/BusinessLogic"]
		same("CHARM_MIN", SettlementLogic.CHARM_MIN, BusinessLogic.CHARM_MIN)
		same("CHARM_MAX", SettlementLogic.CHARM_MAX, BusinessLogic.CHARM_MAX)
		same("QUIRK_MIN", SettlementLogic.QUIRK_MIN, BusinessLogic.QUIRK_MIN)
		same("QUIRK_MAX", SettlementLogic.QUIRK_MAX, BusinessLogic.QUIRK_MAX)
	end)

	t:test("charm scales gross revenue and the rent it owes", function()
		local result = SettlementLogic.settleBusiness(bakery({ charm = 1.02 }))
		same("gross", result.gross, 300)
		same("revenue", result.revenue, 306)
		same("rent", result.rent, 30.6)
		same("stock", result.stock, 120)
		same("wages", result.wages, 40)
		same("utilities", result.utilities, 10)
		same("net", result.net, 105.4)
		same("charm", result.charm, 1.02)
		same("ledger revenue", result.ledger[#result.ledger].revenue, 306)
		same("ledger net", result.ledger[#result.ledger].net, 105.4)
	end)

	t:test("the upkeep quirk scales the cost block, not the takings", function()
		local result = SettlementLogic.settleBusiness(bakery({ upkeepQuirk = 1.03 }))
		same("revenue", result.revenue, 300)
		same("stock", result.stock, 123.6)
		same("wages", result.wages, 41.2)
		same("utilities", result.utilities, 10.3)
		same("rent", result.rent, 30)
		same("net", result.net, 94.9)
		same("upkeepQuirk", result.upkeepQuirk, 1.03)
	end)

	t:test("charm and quirk compose, and the manager wage carries the quirk", function()
		local result = SettlementLogic.settleBusiness(bakery({
			charm = 1.02,
			upkeepQuirk = 1.03,
			manager = true,
		}))
		same("revenue", result.revenue, 306)
		same("stock", result.stock, 123.6)
		same("wages", result.wages, 103)
		same("utilities", result.utilities, 10.3)
		same("rent", result.rent, 30.6)
		same("net", result.net, 38.5)
	end)

	t:test("two bakeries on two slabs settle two different net lines", function()
		local BusinessLogic = m["game/BusinessLogic"]
		local first = BusinessLogic.economicsFor("Bakery", "B21:S14")
		local second = BusinessLogic.economicsFor("Bakery", "B21:S24")

		local a = SettlementLogic.settleBusiness(bakery({
			charm = first.charm,
			upkeepQuirk = first.upkeepQuirk,
		}))
		local b = SettlementLogic.settleBusiness(bakery({
			charm = second.charm,
			upkeepQuirk = second.upkeepQuirk,
		}))
		assert(a.net ~= b.net, `both bakeries settle net {a.net}`)

		-- Each net is the formula, not a coincidence.
		same("A revenue", a.revenue, SettlementLogic.quantize(300 * first.charm))
		same("A stock", a.stock, SettlementLogic.quantize(120 * first.upkeepQuirk))
		same("A wages", a.wages, SettlementLogic.quantize(40 * first.upkeepQuirk))
		same("A utilities", a.utilities, SettlementLogic.quantize(10 * first.upkeepQuirk))
		same("A rent", a.rent, SettlementLogic.quantize(a.revenue * 0.1))
		same(
			"A net",
			a.net,
			SettlementLogic.quantize(a.revenue - a.stock - a.wages - a.utilities - a.rent)
		)

		-- Every term is on the 1e-3 grid: no "83.99999999999999" can reach a player's ledger.
		for label, value in { revenue = a.revenue, stock = a.stock, wages = a.wages, rent = a.rent } do
			assert(
				math.abs(value * 1000 - math.floor(value * 1000 + 0.5)) < 1e-6,
				`{label} {value} is off the 1e-3 grid`
			)
		end
	end)

	t:test("a full replay of the same day is bit-identical", function()
		local BusinessLogic = m["game/BusinessLogic"]
		local economics = BusinessLogic.economicsFor("Bakery", "B21:S34")
		local params = bakery({
			charm = economics.charm,
			upkeepQuirk = economics.upkeepQuirk,
			day = 4,
			streak = 2,
			decliningDays = 0,
		})
		local first = SettlementLogic.settleBusiness(params)
		local second = SettlementLogic.settleBusiness(params)

		same("replay net", second.net, first.net)
		same("replay gross", second.gross, first.gross)
		same("replay revenue", second.revenue, first.revenue)
		same("replay stock", second.stock, first.stock)
		same("replay wages", second.wages, first.wages)
		same("replay utilities", second.utilities, first.utilities)
		same("replay rent", second.rent, first.rent)
		same("replay streak", second.streak, first.streak)
		same("replay ledger length", #second.ledger, #first.ledger)
		assert(second.charmNote == first.charmNote, "charmNote differs across a replay")
		for index = 1, #first.ledger do
			same(`replay ledger[{index}].net`, second.ledger[index].net, first.ledger[index].net)
			same(
				`replay ledger[{index}].revenue`,
				second.ledger[index].revenue,
				first.ledger[index].revenue
			)
		end
	end)

	t:test("the ledger note states the adjustment (charm +2.1% / upkeep +0.3%)", function()
		assert(SettlementLogic.charmNote(1.021) == "charm +2.1%", SettlementLogic.charmNote(1.021))
		assert(SettlementLogic.charmNote(0.986) == "charm -1.4%", SettlementLogic.charmNote(0.986))
		assert(SettlementLogic.charmNote(1.05) == "charm +5%", SettlementLogic.charmNote(1.05))
		assert(SettlementLogic.charmNote(1) == "charm exact", SettlementLogic.charmNote(1))
		assert(SettlementLogic.charmNote(nil) == "charm exact", SettlementLogic.charmNote(nil))
		assert(
			SettlementLogic.upkeepNote(1.003) == "upkeep +0.3%",
			SettlementLogic.upkeepNote(1.003)
		)
		assert(SettlementLogic.upkeepNote(0.97) == "upkeep -3%", SettlementLogic.upkeepNote(0.97))

		local result =
			SettlementLogic.settleBusiness(bakery({ charm = 1.021, upkeepQuirk = 1.003 }))
		assert(result.charmNote == "charm +2.1%", result.charmNote)
		assert(result.upkeepNote == "upkeep +0.3%", result.upkeepNote)

		local plain = SettlementLogic.settleBusiness(bakery())
		assert(plain.charmNote == "charm exact", plain.charmNote)
		assert(plain.upkeepNote == "upkeep exact", plain.upkeepNote)
	end)

	t:test("a junk stored modifier heals instead of multiplying the economy", function()
		same("nil charm", SettlementLogic.charmFactor(nil), 1)
		same("NaN charm", SettlementLogic.charmFactor(0 / 0), 1)
		same("infinite charm", SettlementLogic.charmFactor(math.huge), 1)
		same("oversized charm", SettlementLogic.charmFactor(4), SettlementLogic.CHARM_MAX)
		same("undersized charm", SettlementLogic.charmFactor(0.1), SettlementLogic.CHARM_MIN)
		same("oversized quirk", SettlementLogic.upkeepFactor(9), SettlementLogic.QUIRK_MAX)
		same("negative quirk", SettlementLogic.upkeepFactor(-2), SettlementLogic.QUIRK_MIN)

		local healed = SettlementLogic.settleBusiness(bakery({ charm = 0 / 0, upkeepQuirk = 4 }))
		same("healed charm", healed.charm, 1)
		same("healed quirk", healed.upkeepQuirk, SettlementLogic.QUIRK_MAX)
	end)

	t:test("the join digest states each business's adjustment", function()
		local settled = SettlementLogic.settleBusiness(bakery({ charm = 1.02, upkeepQuirk = 0.99 }))
		local digest = SettlementLogic.digestFor({ 1 }, {
			{
				slabId = "B21:S14",
				archetype = "Bakery",
				ledger = settled.ledger,
				streak = settled.streak,
				decliningDays = 0,
				charm = 1.02,
				upkeepQuirk = 0.99,
			},
		})
		local line = digest.days[1].lines[1]
		same("line charm", line.charm, 1.02)
		same("line quirk", line.upkeepQuirk, 0.99)
		assert(line.charmNote == "charm +2%", line.charmNote)
		assert(line.upkeepNote == "upkeep -1%", line.upkeepNote)
		same("line net", line.net, settled.net)

		-- A source that does not carry the modifiers (an older payload) reads as "exact", never as a
		-- silently wrong number.
		local bare = SettlementLogic.digestFor({ 1 }, {
			{
				slabId = "B21:S14",
				archetype = "Bakery",
				ledger = settled.ledger,
				streak = settled.streak,
				decliningDays = 0,
			},
		})
		assert(bare.days[1].lines[1].charmNote == "charm exact", bare.days[1].lines[1].charmNote)
	end)

	t:test("the panel estimate agrees with the settled day under charm and quirk", function()
		local BusinessLogic = m["game/BusinessLogic"]
		local VM = m["game/ManageViewModel"]
		local economics = BusinessLogic.economicsFor("Bakery", "B21:S14")

		-- The catalogue row the panel reads (§6 healthy Bakery: price 5, wholesale 2, cap 60, wage 20).
		local archetype = {
			id = "Bakery",
			name = "Bakery",
			window = "morning",
			wholesale = 2,
			suggestedPrice = 5,
			stockCap = 60,
			staffSlots = 2,
			wagePerStaff = 20,
			utilityPerDay = 10,
		}
		local state = {
			slabId = "B21:S14",
			archetype = "Bakery",
			priceMult = 1,
			stockAuto = true,
			quality = 1,
			staff = 2,
			manager = false,
			charm = economics.charm,
			upkeepQuirk = economics.upkeepQuirk,
		}

		local estimate = VM.estimateDay(archetype, state)
		assert(estimate ~= nil, "estimate ~= nil")
		local settled = SettlementLogic.settleBusiness(bakery({
			charm = economics.charm,
			upkeepQuirk = economics.upkeepQuirk,
		}))
		same("estimate revenue", estimate.revenue, settled.revenue)
		same("estimate gross", estimate.gross, settled.gross)
		same("estimate stock", estimate.stock, settled.stock)
		same("estimate wages", estimate.wages, settled.wages)
		same("estimate utilities", estimate.utilities, settled.utilities)
		same("estimate rent", estimate.rent, settled.rent)
		same("estimate net", estimate.net, settled.net)

		-- The panel model states the same fact in words, and its bands mirror BusinessLogic's.
		local model = VM.economics(state)
		same("model charm", model.charm, economics.charm)
		same("model quirk", model.upkeepQuirk, economics.upkeepQuirk)
		assert(model.flavor:find("spot") ~= nil, model.flavor)
		same("VM.CHARM_MIN", VM.CHARM_MIN, BusinessLogic.CHARM_MIN)
		same("VM.QUIRK_MAX", VM.QUIRK_MAX, BusinessLogic.QUIRK_MAX)

		-- ... and an absent modifier is neutral, so every existing estimate is unchanged.
		local plain = VM.estimateDay(archetype, {
			slabId = "B21:S14",
			archetype = "Bakery",
			priceMult = 1,
			stockAuto = true,
			quality = 1,
			staff = 2,
			manager = false,
		})
		assert(plain ~= nil, "plain ~= nil")
		same("plain net", plain.net, 100)
		same("plain charm", plain.charm, 1)
	end)
end
