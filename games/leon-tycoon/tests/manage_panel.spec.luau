--!strict
-- tests/manage_panel.spec.luau
-- Headless contract for the Manage Business panel's PURE half (GAME_SPEC §8, LTY-09).
--
-- The panel itself (src/client/ui/ManagePanel.luau) draws Instances and is therefore Studio-only;
-- every string, enabled flag and ledger row it renders comes from src/shared/ManageViewModel.luau,
-- which is engine-free and loads here through the runner's module map (`m["game/..."]`).
--
-- What the specs pin down:
--   * money / percent formatting (a ledger that reads "+100.0000001" is a bug the player sees),
--   * the price band: heal junk (nil/NaN/±inf), clamp to 0.5..1.5, snap to the 0.05 step grid,
--   * the §6 healthy Bakery day reproduced exactly by estimateDay (300 − 120 − 40 − 10 − 30 = +100),
--   * the 7-day ledger table: always 7 rows, placeholders (never errors) for unknown days,
--     a glyph per day so colour is never the only cue,
--   * ROUND-06: the streak wire shape (StreakEntry / streakEntryForRecord / streakEntry) and the
--     three-state chip
--     (fresh / down / up) — a brand new business must never wear a cross, and the glyphs must be
--     plain ASCII because no bundled font carries U+2713 (the round-05 tofu bug),
--   * the economy constants cannot drift from BusinessLogic / SettlementLogic.
--
-- Run: `lune run tools/test.luau leon-tycoon`.

return function(t, m)
	local VM = m["game/ManageViewModel"]
	local BusinessLogic = m["game/BusinessLogic"]
	local SettlementLogic = m["game/SettlementLogic"]
	local Catalog = m["game/Catalog"]

	local bakery = Catalog.get("Bakery")

	--- Plain (non-pattern) substring test: ids and money text carry Lua pattern magic (b-03, $40).
	local function has(text: string, needle: string): boolean
		return string.find(text, needle, 1, true) ~= nil
	end

	--- Plain ASCII only: no byte above 0x7F. This is the whole point of the round-06 glyph change —
	--- a code point a bundled family may not carry is a tofu box waiting to happen.
	local function isAscii(text: string): boolean
		for index = 1, #text do
			if string.byte(text, index) > 127 then
				return false
			end
		end
		return true
	end

	--- A complete, minimal client-side business record (§5 subset the client can know).
	local function state(overrides: { [string]: unknown }?): { [string]: unknown }
		local base: { [string]: unknown } = {
			slabId = "b-03-04-02",
			archetype = "Bakery",
			priceMult = 1,
			stockAuto = true,
			quality = 1,
			staff = 2,
			manager = false,
			streak = 0,
			decliningDays = 0,
		}
		if overrides ~= nil then
			for key, value in overrides do
				base[key] = value
			end
		end
		return base
	end

	-- ── Economy constants ──────────────────────────────────────────────────────────────────────

	t:test("constants mirror the economy modules", function()
		assert(
			VM.MANAGER_WAGE == BusinessLogic.MANAGER_WAGE,
			"manager wage drifts from BusinessLogic"
		)
		assert(VM.RENT_RATE == SettlementLogic.RENT_RATE, "rent rate drifts from SettlementLogic")
		assert(
			VM.LEDGER_DAYS == SettlementLogic.LEDGER_SIZE,
			"ledger length drifts from SettlementLogic"
		)
		assert(VM.MAX_QUALITY == 3, "VM.MAX_QUALITY == 3")
		assert(
			VM.PRICE_MIN == BusinessLogic.PRICE_MULT_MIN,
			"VM.PRICE_MIN == BusinessLogic.PRICE_MULT_MIN"
		)
		assert(
			VM.PRICE_MAX == BusinessLogic.PRICE_MULT_MAX,
			"VM.PRICE_MAX == BusinessLogic.PRICE_MULT_MAX"
		)
	end)

	-- ── Formatting ─────────────────────────────────────────────────────────────────────────────

	t:test("moneyText groups thousands and keeps cents only when they matter", function()
		assert(VM.moneyText(2500) == "$2,500", "VM.moneyText(2500) == '$2,500'")
		assert(VM.moneyText(6.25) == "$6.25", "VM.moneyText(6.25) == '$6.25'")
		assert(VM.moneyText(0) == "$0", "VM.moneyText(0) == '$0'")
		assert(VM.moneyText(-40) == "-$40", "VM.moneyText(-40) == '-$40'")
		assert(VM.moneyText(1234567) == "$1,234,567", "VM.moneyText(1234567) == '$1,234,567'")
		assert(VM.moneyText(0 / 0) == "$-", "NaN must render as an empty money placeholder")
	end)

	t:test("amount always carries the sign of a net", function()
		assert(VM.amount(100) == "+$100", "VM.amount(100) == '+$100'")
		assert(VM.amount(-45) == "-$45", "VM.amount(-45) == '-$45'")
		assert(VM.amount(0) == "0", "VM.amount(0) == '0'")
		assert(VM.amount(99.9999) == "+$100", "float noise must not leak into the ledger")
		assert(VM.amount(0 / 0) == "-", "a junk net is the placeholder glyph, not a crash")
	end)

	t:test("percent renders a multiplier the way the player reads it", function()
		assert(VM.percent(1) == "100%", "VM.percent(1) == '100%'")
		assert(VM.percent(1.25) == "125%", "VM.percent(1.25) == '125%'")
		assert(VM.percent(0.5) == "50%", "VM.percent(0.5) == '50%'")
		assert(VM.percent(0 / 0) == "100%", "junk heals to the suggested price")
	end)

	-- ── Price band ────────────────────────────────────────────────────────────────────────────

	t:test("healMult clamps the ±50% band and heals junk", function()
		assert(VM.healMult(nil) == 1, "VM.healMult(nil) == 1")
		assert(VM.healMult(0 / 0) == 1, "VM.healMult(0 / 0) == 1")
		assert(VM.healMult(math.huge) == 1, "VM.healMult(math.huge) == 1")
		assert(VM.healMult(5) == 1.5, "VM.healMult(5) == 1.5")
		assert(VM.healMult(0.1) == 0.5, "VM.healMult(0.1) == 0.5")
		assert(VM.healMult(1.25) == 1.25, "VM.healMult(1.25) == 1.25")
	end)

	t:test("stepMult snaps to the 0.05 grid and never leaves the band", function()
		assert(VM.stepMult(1, 0.05) == 1.05, "VM.stepMult(1, 0.05) == 1.05")
		assert(VM.stepMult(1, -0.05) == 0.95, "VM.stepMult(1, -0.05) == 0.95")
		assert(VM.stepMult(1.48, 0.05) == 1.5, "a step past the band clamps, never overflows")
		assert(VM.stepMult(0.5, -0.05) == 0.5, "VM.stepMult(0.5, -0.05) == 0.5")
		assert(VM.stepMult(1.47, 0.05) == 1.5, "1.52 clamps to 1.5")
	end)

	t:test("the slider maps ratio <-> multiplier both ways", function()
		assert(VM.multAtRatio(0) == 0.5, "VM.multAtRatio(0) == 0.5")
		assert(VM.multAtRatio(1) == 1.5, "VM.multAtRatio(1) == 1.5")
		assert(VM.multAtRatio(0.5) == 1, "VM.multAtRatio(0.5) == 1")
		assert(VM.multAtRatio(-3) == 0.5, "a drag outside the track still lands in the band")
		assert(VM.multAtRatio(7) == 1.5, "VM.multAtRatio(7) == 1.5")
		assert(math.abs(VM.ratioOf(1.25) - 0.75) < 1e-9, "math.abs(VM.ratioOf(1.25) - 0.75) < 1e-9")
		assert(
			math.abs(VM.ratioOf(VM.multAtRatio(0.3)) - 0.3) < 1e-9,
			"math.abs(VM.ratioOf(VM.multAtRatio(0.3)) - 0.3) < 1e-9"
		)
		assert(
			math.abs(VM.SUGGESTED_RATIO - 0.5) < 1e-9,
			"math.abs(VM.SUGGESTED_RATIO - 0.5) < 1e-9"
		)
	end)

	-- ── Healthy-day estimate (§6) ─────────────────────────────────────────────────────────────

	t:test("estimateDay reproduces the §6 healthy Bakery day exactly", function()
		local estimate = VM.estimateDay(bakery, state())
		assert(estimate ~= nil, "estimate ~= nil")
		assert(estimate.revenue == 300, `revenue {estimate.revenue}`)
		assert(estimate.stock == 120, "estimate.stock == 120")
		assert(estimate.wages == 40, "estimate.wages == 40")
		assert(estimate.utilities == 10, "estimate.utilities == 10")
		assert(estimate.rent == 30, "estimate.rent == 30")
		assert(estimate.net == 100, `net {estimate.net}`)
		assert(estimate.units == 60, "estimate.units == 60")
	end)

	t:test("estimateDay scales with the price multiplier", function()
		local estimate = VM.estimateDay(bakery, state({ priceMult = 1.25 }))
		assert(estimate ~= nil, "estimate ~= nil")
		assert(estimate.revenue == 375, "estimate.revenue == 375")
		assert(estimate.rent == 37.5, "estimate.rent == 37.5")
		assert(estimate.net == 167.5, "estimate.net == 167.5")
	end)

	t:test("estimateDay folds the manager wage and upgrades into the day", function()
		local withManager = VM.estimateDay(bakery, state({ manager = true }))
		assert(
			withManager ~= nil and withManager.wages == 100,
			"withManager ~= nil and withManager.wages == 100"
		)
		assert(
			withManager ~= nil and withManager.net == 40,
			"withManager ~= nil and withManager.net == 40"
		)

		local upgraded = VM.estimateDay(
			bakery,
			state({ upgrades = { supplier = 1, utilities = 1, training = 1 } })
		)
		assert(upgraded ~= nil, "upgraded ~= nil")
		assert(upgraded.stock == 108, "supplier tier 1 is -10% wholesale")
		assert(upgraded.utilities == 8.5, "utilities tier 1 is -15% fees")
		assert(upgraded.wages == 36, "training tier 1 is -10% wages")
	end)

	t:test("estimateDay is nil-safe for an unknown archetype and junk config", function()
		assert(VM.estimateDay(nil, state()) == nil, "VM.estimateDay(nil, state()) == nil")
		local junk = VM.estimateDay(bakery, state({ priceMult = 0 / 0, staff = 0 }))
		assert(junk ~= nil, "junk ~= nil")
		assert(junk ~= nil and junk.wages == 0, "junk ~= nil and junk.wages == 0")
		assert(junk ~= nil and junk.revenue == 300, "a NaN multiplier heals to the suggested price")
	end)

	-- ── Section models ────────────────────────────────────────────────────────────────────────

	t:test("price model shows the price, the multiplier and the ±% band", function()
		local model = VM.price(bakery, state({ priceMult = 1.25 }))
		assert(model.label == "Price $6.25", model.label)
		assert(model.bandText == "+25% vs suggested", model.bandText)
		assert(model.mult == 1.25, "model.mult == 1.25")
		assert(model.canUp and model.canDown, "model.canUp and model.canDown")

		local top = VM.price(bakery, state({ priceMult = 1.5 }))
		assert(top.canUp == false and top.canDown, "top.canUp == false and top.canDown")
		local bottom = VM.price(bakery, state({ priceMult = 0.5 }))
		assert(bottom.canDown == false and bottom.canUp, "bottom.canDown == false and bottom.canUp")
		local suggested = VM.price(bakery, state())
		assert(suggested.bandText == "suggested price", "suggested.bandText == 'suggested price'")
	end)

	t:test("price model degrades cleanly without an archetype", function()
		local model = VM.price(nil, state())
		assert(model.label == "Price --", "model.label == 'Price --'")
		assert(has(model.detail, "unknown archetype"), "has(model.detail, 'unknown archetype')")
		assert(model.mult == 1, "model.mult == 1")
	end)

	t:test("header names the business and shows streak with a glyph, not only colour", function()
		local model = VM.header(bakery, state({ streak = 4 }))
		assert(model.title == "Bakery", "model.title == 'Bakery'")
		assert(has(model.subtitle, "b-03-04-02"), "has(model.subtitle, 'b-03-04-02')")
		assert(has(model.subtitle, "streak 4 " .. VM.GLYPH_OK), model.subtitle)
		local zero = VM.header(bakery, state())
		assert(has(zero.subtitle, "streak 0"), "has(zero.subtitle, 'streak 0')")
		local unknown = VM.header(nil, state({ archetype = "MoonBase" }))
		assert(unknown.title == "MoonBase", "unknown.title == 'MoonBase'")
		assert(
			VM.header(nil, state({ archetype = "" })).title == "Business",
			"VM.header(nil, state({ archetype = '' })).title == 'Business'"
		)
	end)

	t:test("stock toggle reads ON/OFF with a hint for each state", function()
		assert(
			VM.stock(state()).label == "Auto-stock: ON",
			"VM.stock(state()).label == 'Auto-stock: ON'"
		)
		assert(VM.stock(state()).on == true, "VM.stock(state()).on == true")
		local off = VM.stock(state({ stockAuto = false }))
		assert(off.label == "Auto-stock: OFF", "off.label == 'Auto-stock: OFF'")
		assert(off.on == false, "off.on == false")
		assert(off.detail ~= "", "off.detail ~= ''")
	end)

	t:test("staff model reports count, slots and the daily wage line", function()
		local full = VM.staff(bakery, state())
		assert(full.label == "Staff 2 / 2", full.label)
		assert(full.canHire == false, "cannot hire past the slots")
		assert(full.canFire == true, "full.canFire == true")
		assert(has(full.detail, "$40/day"), full.detail)

		local empty = VM.staff(bakery, state({ staff = 0 }))
		assert(empty.label == "Staff 0 / 2", "empty.label == 'Staff 0 / 2'")
		assert(empty.canHire and empty.canFire == false, "empty.canHire and empty.canFire == false")

		local withManager = VM.staff(bakery, state({ manager = true }))
		assert(withManager.wageText == "$100", "manager wage rides in the wage line")
	end)

	t:test("manager toggle explains the flat daily wage", function()
		local off = VM.manager(state())
		assert(off.label == "Manager: OFF", "off.label == 'Manager: OFF'")
		assert(has(off.detail, "$60/day"), "has(off.detail, '$60/day')")
		assert(
			VM.manager(state({ manager = true })).label == "Manager: ON",
			"VM.manager(state({ manager = true })).label == 'Manager: ON'"
		)
	end)

	t:test("quality model prices the next tier and stops at the top", function()
		local first = VM.quality(state(), Catalog.qualityCost)
		assert(first.label == "Quality Q1 / 3", first.label)
		assert(first.canBuy, "first.canBuy")
		assert(has(first.detail, "$2,500"), first.detail)

		local second = VM.quality(state({ quality = 2 }), Catalog.qualityCost)
		assert(second.canBuy, "second.canBuy")
		assert(has(second.detail, "$10,000"), second.detail)

		local top = VM.quality(state({ quality = 3 }), Catalog.qualityCost)
		assert(top.canBuy == false, "top.canBuy == false")
		assert(has(top.detail, "top tier"), "has(top.detail, 'top tier')")

		local noCost = VM.quality(state(), nil)
		assert(noCost.canBuy == false, "without a price there is nothing to buy")

		local junk = VM.quality(state({ quality = 0 / 0 }), Catalog.qualityCost)
		assert(junk.label == "Quality Q1 / 3", "junk.label == 'Quality Q1 / 3'")
	end)

	t:test("campaign control is an explicit M2 scaffold unless a campaign is running", function()
		local scaffold = VM.campaign(state(), 1_700_000_000)
		assert(scaffold.active == false, "scaffold.active == false")
		assert(scaffold.label == "Campaign: M2", "scaffold.label == 'Campaign: M2'")
		assert(scaffold.detail ~= "", "scaffold.detail ~= ''")

		local running = VM.campaign(state({ campaignUntil = 1_700_000_000 + 7200 }), 1_700_000_000)
		assert(running.active, "running.active")
		assert(has(running.label, "RUNNING"), "has(running.label, 'RUNNING')")
	end)

	t:test("upgrade rows show the owned tier and the next price, all scaffolded", function()
		local rows = VM.upgrades(state(), function(tier: number): number
			return BusinessLogic.upgradeCost(tier)
		end)
		assert(#rows == 3, `expected 3 upgrade tracks, got {#rows}`)
		assert(
			rows[1].track == "supplier"
				and rows[2].track == "training"
				and rows[3].track == "utilities",
			"rows[1].track == 'supplier' and rows[2].track == 'training' and rows[3"
		)
		assert(rows[1].label == "Supplier tier 0 / 3", "rows[1].label == 'Supplier tier 0 / 3'")
		-- §6 ladder: the first purchase of a track is 1,000 (tier 2 is 5,000, tier 3 20,000).
		assert(has(rows[1].detail, "$1,000"), rows[1].detail)
		for _, row in rows do
			assert(row.canBuy == false, "no UpgradeRequest remote exists in v1 (M2)")
		end

		local maxed = VM.upgrades(state({ upgrades = { supplier = 3 } }), BusinessLogic.upgradeCost)
		assert(maxed[1].label == "Supplier tier 3 / 3", "maxed[1].label == 'Supplier tier 3 / 3'")
		assert(maxed[1].detail == "max tier", "maxed[1].detail == 'max tier'")

		local noCost = VM.upgrades(state(), nil)
		assert(#noCost == 3, "#noCost == 3")
		assert(has(noCost[1].detail, "M2"), "has(noCost[1].detail, 'M2')")
	end)

	-- ── 7-day ledger ──────────────────────────────────────────────────────────────────────────

	t:test("ledger always renders seven rows and never raises on a missing ledger", function()
		local rows = VM.ledgerRows(state())
		assert(#rows == 7, `expected 7 ledger rows, got {#rows}`)
		for _, row in rows do
			assert(row.placeholder, "no history -> every slot is a placeholder")
			assert(row.glyph == "-", "placeholder glyph is ASCII so it cannot become tofu")
			assert(row.netText == "-", "row.netText == '-'")
			assert(row.dayText == "-", "row.dayText == '-'")
			assert(row.revenueText == "-", "row.revenueText == '-'")
		end
		assert(
			#VM.ledgerRows(state({ ledger = {} })) == 7,
			"#VM.ledgerRows(state({ ledger = {} })) == 7"
		)
	end)

	t:test("ledger rows carry net + ✓/✗ for real settlements, newest last", function()
		local withLedger = state({
			ledger = {
				{
					day = 11,
					revenue = 300,
					stock = 120,
					wages = 40,
					rent = 30,
					utilities = 10,
					net = 100,
				},
				{
					day = 12,
					revenue = 250,
					stock = 120,
					wages = 40,
					rent = 25,
					utilities = 10,
					net = -45,
				},
			},
		})
		local rows = VM.ledgerRows(withLedger)
		assert(#rows == 7, "#rows == 7")
		assert(
			rows[1].placeholder and rows[5].placeholder,
			"rows[1].placeholder and rows[5].placeholder"
		)
		assert(rows[6].dayText == "day 11", "rows[6].dayText == 'day 11'")
		assert(rows[6].revenueText == "$300", "rows[6].revenueText == '$300'")
		assert(rows[6].netText == "+$100", "rows[6].netText == '+$100'")
		assert(rows[6].glyph == VM.GLYPH_OK, "rows[6].glyph == VM.GLYPH_OK")
		assert(rows[6].positive, "rows[6].positive")
		assert(rows[7].dayText == "day 12", "rows[7].dayText == 'day 12'")
		assert(rows[7].netText == "-$45", "rows[7].netText == '-$45'")
		assert(rows[7].glyph == VM.GLYPH_BAD, "rows[7].glyph == VM.GLYPH_BAD")
		assert(rows[7].positive == false, "rows[7].positive == false")
	end)

	t:test("ledger keeps only the last seven days", function()
		local history = {}
		for day = 1, 12 do
			table.insert(history, {
				day = day,
				revenue = 100,
				stock = 10,
				wages = 10,
				rent = 10,
				utilities = 10,
				net = day,
			})
		end
		local rows = VM.ledgerRows(state({ ledger = history }))
		assert(#rows == 7, "#rows == 7")
		assert(rows[1].dayText == "day 6", rows[1].dayText)
		assert(rows[7].dayText == "day 12", "rows[7].dayText == 'day 12'")
		assert(rows[7].netText == "+$12", "rows[7].netText == '+$12'")
	end)

	t:test("junk ledger entries cost a row, never the panel", function()
		local rows = VM.ledgerRows(state({
			ledger = {
				"not a line",
				42,
				{},
				{ day = 4, revenue = 0 / 0, net = 0 / 0 },
				{
					day = 5,
					revenue = 120,
					net = 30,
				},
			},
		}))
		assert(#rows == 7, "#rows == 7")
		local found = false
		for index, row in rows do
			if not row.placeholder then
				found = true
				assert(row.dayText == "day 5", row.dayText)
				assert(row.netText == "+$30", "row.netText == '+$30'")
				assert(index == 7, "the one usable day lands in the newest slot")
			end
		end
		assert(found, "the usable settlement must still render")
	end)

	t:test("ledger caption distinguishes real history from the placeholder state", function()
		local empty = VM.ledgerCaption(state(), bakery)
		assert(has(empty, "no settlements yet"), empty)
		assert(has(empty, "+$100"), "the estimate still gives the player a target")
		assert(has(empty, "$300"), "the §6 Bakery revenue is derivable without a ledger payload")

		local real =
			VM.ledgerCaption(state({ ledger = { { day = 3, revenue = 300, net = 100 } } }), bakery)
		assert(has(real, "last 7 settlements"), real)
		assert(has(real, VM.GLYPH_OK), "has(real, VM.GLYPH_OK)")
		assert(has(real, VM.GLYPH_BAD), "the legend must name both glyphs")
	end)

	t:test("a state with every optional field nil renders", function()
		local bare: { [string]: unknown } = {
			slabId = "x",
			archetype = "Grocer",
			priceMult = 1,
			stockAuto = false,
			quality = 1,
			staff = 0,
			manager = false,
		}
		assert(
			VM.header(Catalog.get("Grocer"), bare).title == "Grocer",
			"VM.header(Catalog.get('Grocer'), bare).title == 'Grocer'"
		)
		assert(
			VM.price(Catalog.get("Grocer"), bare).label == "Price $6",
			"VM.price(Catalog.get('Grocer'), bare).label == 'Price $6'"
		)
		assert(#VM.ledgerRows(bare) == 7, "#VM.ledgerRows(bare) == 7")
		assert(
			VM.estimateDay(Catalog.get("Grocer"), bare) ~= nil,
			"VM.estimateDay(Catalog.get('Grocer'), bare) ~= nil"
		)
		assert(#VM.upgrades(bare, nil) == 3, "#VM.upgrades(bare, nil) == 3")
		assert(VM.campaign(bare, 0).active == false, "VM.campaign(bare, 0).active == false")
		assert(
			VM.staff(Catalog.get("Grocer"), bare).canFire == false,
			"VM.staff(Catalog.get('Grocer'), bare).canFire == false"
		)
	end)

	-- ── Streak truth (ROUND-06) ───────────────────────────────────────────────

	t:test("streak glyphs are ASCII: no bundled font can turn them into tofu", function()
		local glyphs = { VM.GLYPH_OK, VM.GLYPH_BAD, VM.GLYPH_NONE }
		for _, glyph in glyphs do
			assert(#glyph > 0, "an empty glyph is not a cue")
			assert(isAscii(glyph), `glyph "{glyph}" is not plain ASCII (round-05 tofu bug)`)
		end
		-- The three states are distinguishable without colour (§8): three different glyphs.
		assert(VM.GLYPH_OK ~= VM.GLYPH_BAD, "OK and X must differ")
		assert(
			VM.GLYPH_NONE ~= VM.GLYPH_OK and VM.GLYPH_NONE ~= VM.GLYPH_BAD,
			"the dash is its own state"
		)
	end)

	t:test("streakEntry heals a record into the wire shape", function()
		local fresh = VM.streakEntryForRecord(state())
		assert(fresh.settledDays == 0, "a new record has no settled days")
		assert(fresh.streak == 0 and fresh.decliningDays == 0, "a new record has no counts")
		assert(fresh.lastNet == nil, "no ledger means no last net")

		local ledger = { { day = 1, net = 40 }, { day = 2, net = -12.5 } }
		local settled =
			VM.streakEntryForRecord(state({ streak = 2.9, decliningDays = -3, ledger = ledger }))
		assert(settled.streak == 2, `streak floors to 2, got {settled.streak}`)
		assert(settled.decliningDays == 0, "a negative counter heals to 0")
		assert(settled.settledDays == 2, `settledDays should be 2, got {settled.settledDays}`)
		assert(
			type(settled.lastNet) == "number" and settled.lastNet == -12.5,
			`lastNet should be -12.5, got {tostring(settled.lastNet)}`
		)

		local junk = VM.streakEntryForRecord(
			state({ streak = 0 / 0, decliningDays = math.huge, ledger = 7 })
		)
		assert(junk.streak == 0 and junk.decliningDays == 0, "NaN and inf heal to 0")
		assert(junk.settledDays == 0, "a ledger that is not a table means no history")
	end)

	t:test("the wire entry carries exactly the fields the client reads", function()
		-- The payload contract itself: CitySystem (CitySync) and SettlementSystem (SettlementDigest)
		-- each build their `streaks` map with this entry, and the client's applyStreaks reads exactly
		-- these keys. A rename on either side fails here instead of silently emptying a chip.
		local entry =
			VM.streakEntryForRecord(state({ streak = 1, ledger = { { day = 1, net = 3 } } }))
		local expected = {
			archetype = "string",
			streak = "number",
			decliningDays = "number",
			settledDays = "number",
			lastNet = "number",
		}
		local seen = 0
		for key, kind in expected do
			local value = entry[key]
			assert(value ~= nil, `wire field {key} is missing`)
			assert(type(value) == kind, `wire field {key} is a {type(value)}, not a {kind}`)
			seen += 1
		end
		local count = 0
		for key in entry do
			assert(expected[key] ~= nil, `unexpected wire field {key}`)
			count += 1
		end
		assert(count == seen, `the entry carries {count} fields, expected {seen}`)
	end)
	t:test("the wire entry round-trips through the client rebuild", function()
		-- The client heals the WIRE entry it receives (no ledger: the count and the net are already on
		-- it). That must round-trip exactly, or every CitySync would reset the chips to "not settled".
		local wire = VM.streakEntryForRecord(
			state({ streak = 3, ledger = { { day = 1, net = 7 }, { day = 2, net = 48 } } })
		)
		local rebuilt = VM.streakEntry({
			slabId = "b-03-04-02",
			archetype = wire.archetype,
			streak = wire.streak,
			decliningDays = wire.decliningDays,
			settledDays = wire.settledDays,
			lastNet = wire.lastNet,
		})
		assert(rebuilt.settledDays == 2, `settledDays round-trips as {rebuilt.settledDays}`)
		assert(rebuilt.streak == 3, `streak round-trips as {rebuilt.streak}`)
		assert(rebuilt.lastNet == 48, `lastNet round-trips as {tostring(rebuilt.lastNet)}`)
		-- A junk payload can only cost detail, never state.
		local junk = VM.streakEntry({
			slabId = "b-03-04-02",
			archetype = "Bakery",
			streak = 0 / 0,
			decliningDays = math.huge,
			settledDays = -4,
			lastNet = math.huge,
		})
		assert(junk.streak == 0 and junk.decliningDays == 0, "NaN/inf heal to 0")
		assert(junk.settledDays == 0, "a negative count heals to 0")
		assert(junk.lastNet == nil, "a non-finite net heals to nil")
		assert(VM.streakChip("Bakery", junk).state == VM.STREAK_FRESH, "junk reads as no verdict")
		-- The state is still right for a real entry: the count is what separates fresh from down.
		assert(
			VM.streakChip("Bakery", rebuilt).state == VM.STREAK_UP,
			"a healed wire entry stays up"
		)
	end)

	t:test("chip is NEUTRAL for a fresh business, never a cross", function()
		local fresh = VM.streakChip("Bakery", VM.streakEntryForRecord(state()))
		assert(fresh.state == VM.STREAK_FRESH, `fresh state is {fresh.state}`)
		assert(fresh.muted == true and fresh.positive == false, "a fresh chip claims nothing")
		assert(fresh.glyph == VM.GLYPH_NONE, `fresh glyph is {fresh.glyph}`)
		assert(has(fresh.detail, "not settled yet"), fresh.detail)
		-- An entry that never arrived is the same state: a guess is worse than no claim.
		local missing = VM.streakChip("Bakery", nil)
		assert(missing.state == VM.STREAK_FRESH and missing.muted == true, "nil entry is fresh")
		-- An unknown name still renders something a player can read.
		assert(VM.streakChip("", nil).label == "Business", "an unnamed chip falls back")
	end)

	t:test("chip is a cross only after a settled loss day", function()
		local down = VM.streakChip(
			"Bakery",
			VM.streakEntryForRecord(
				state({ streak = 0, decliningDays = 1, ledger = { { day = 1, net = -12 } } })
			)
		)
		assert(down.state == VM.STREAK_DOWN, `down state is {down.state}`)
		assert(down.positive == false and down.muted == false, "down is a claim, not a mute")
		assert(down.glyph == VM.GLYPH_BAD, `down glyph is {down.glyph}`)
		assert(has(down.detail, "streak 0"), down.detail)
		assert(has(down.detail, "-$12"), `the loss must be named: {down.detail}`)
	end)

	t:test("chip is a check from the first profitable day", function()
		local up = VM.streakChip(
			"Bakery",
			VM.streakEntryForRecord(
				state({ streak = 2, ledger = { { day = 1, net = 40 }, { day = 2, net = 48 } } })
			)
		)
		assert(up.state == VM.STREAK_UP, `up state is {up.state}`)
		assert(up.positive == true and up.muted == false, "up is a positive claim")
		assert(up.glyph == VM.GLYPH_OK, `up glyph is {up.glyph}`)
		assert(has(up.detail, "streak 2"), up.detail)
		assert(has(up.detail, "+$48"), `the newest net must be named: {up.detail}`)
	end)

	t:test("header is neutral before the first settlement, a cross after a loss", function()
		local fresh = VM.header(bakery, state())
		assert(has(fresh.subtitle, "streak 0 " .. VM.GLYPH_NONE), fresh.subtitle)
		local lost = VM.header(bakery, state({ ledger = { { day = 1, net = -5 } } }))
		assert(has(lost.subtitle, "streak 0 " .. VM.GLYPH_BAD), lost.subtitle)
		local won = VM.header(bakery, state({ streak = 2, ledger = { { day = 1, net = 5 } } }))
		assert(has(won.subtitle, "streak 2 " .. VM.GLYPH_OK), won.subtitle)
	end)
end
