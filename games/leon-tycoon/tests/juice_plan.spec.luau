--!strict
-- tests/juice_plan.spec.luau
-- Headless contract for the PURE half of LTY-28 (juice: settlement toast, sale pops, build-up).
--
-- The drawing half (src/client/juice/Juice.luau) is Studio-only: it makes Instances and tweens.
-- Everything it decides - the durations and caps, the toast text, the pop amount, which pops survive
-- the 12-pop cap, the dust ring - lives in src/shared/JuicePlan.luau and is pinned here, because a
-- juice layer that lies about money or throws on a junk payload is worse than no juice at all.
--
-- What the specs pin down:
--   * the acceptance numbers (toast 8 s / queue 3, pop 1.2 s / 12 concurrent, build-up 0.6 s from
--     -4 studs, 6 dust parts, 2 Hz sale tick, 2..8 s pop interval),
--   * §7 palette hexes (the juice theme tokens cannot drift from the art direction),
--   * the money formatters being byte-identical to ManageViewModel's (a pop that reads "$5.00" next
--     to a panel that reads "$5" is a bug the player sees),
--   * the sale plan: a real basket at the shop's own price, a rate driven by the last settled day,
--     silence when the shop is closed or sold nothing,
--   * the two hostile-payload decoders (SalePop batch, SettlementToast) - never throw, drop junk,
--     cap the batch, and keep the master toggle default-on,
--   * the toast text for a real SettlementLogic digest (same numbers, end to end).
--
-- Run: `lune run tools/test.luau leon-tycoon`.

return function(t, m)
	local fs = require("@lune/fs")
	local process = require("@lune/process")
	local luau = require("@lune/luau")

	local JuicePlan = m["game/JuicePlan"]
	local ManageViewModel = m["game/ManageViewModel"]
	local SettlementLogic = m["game/SettlementLogic"]
	local Catalog = m["game/Catalog"]

	local TOKENS = JuicePlan.Tokens

	local function isAscii(text: string): boolean
		for index = 1, #text do
			if string.byte(text, index) > 127 then
				return false
			end
		end
		return true
	end

	-- ── tokens (the acceptance numbers) ──────────────────────────────────────────────────────────

	t:test("tokens: toast 8 s, queue 3, and the card stays inside a phone width", function()
		assert(TOKENS.toastSeconds == 8, `toast seconds {TOKENS.toastSeconds}`)
		assert(TOKENS.toastQueueMax == 3, `queue max {TOKENS.toastQueueMax}`)
		assert(
			TOKENS.toastWidth <= 360,
			`toast width {TOKENS.toastWidth} wider than a 390 px phone`
		)
		assert(TOKENS.toastLineMax >= 1 and TOKENS.toastLineMax <= 6, "line cap must stay readable")
	end)

	t:test("tokens: pop 1.2 s rise, cap 12 concurrent", function()
		assert(TOKENS.popSeconds == 1.2, `pop seconds {TOKENS.popSeconds}`)
		assert(TOKENS.popCap == 12, `pop cap {TOKENS.popCap}`)
		assert(TOKENS.popRiseStuds > 0 and TOKENS.popRiseStuds <= 6, "a pop must rise, not fly")
		assert(TOKENS.popTextSize >= 18, "§8: never below 18 px, including a floating number")
	end)

	t:test("tokens: build-up 0.6 s from -4 studs with a 6-part dust puff", function()
		assert(TOKENS.buildUpSeconds == 0.6, `build-up seconds {TOKENS.buildUpSeconds}`)
		assert(TOKENS.buildUpDropStuds == 4, `drop {TOKENS.buildUpDropStuds}`)
		assert(TOKENS.dustParts == 6, `dust parts {TOKENS.dustParts}`)
		assert(TOKENS.dustSeconds > 0 and TOKENS.dustSeconds <= 1.5, "dust must clear quickly")
		assert(
			TOKENS.dustStartTransparency > 0 and TOKENS.dustStartTransparency < 1,
			"dust starts faint"
		)
	end)

	t:test("tokens: the sale tick is 2 Hz and paces pops 2..8 s apart", function()
		assert(TOKENS.saleTickSeconds == 0.5, `tick {TOKENS.saleTickSeconds}`)
		-- <= 2 pops per second per business: one tick, one pop
		assert(1 / TOKENS.saleTickSeconds <= 2, "tick faster than the <= 2/s pop budget")
		assert(TOKENS.minIntervalSeconds == 2, `min interval {TOKENS.minIntervalSeconds}`)
		assert(TOKENS.maxIntervalSeconds == 8, `max interval {TOKENS.maxIntervalSeconds}`)
		assert(TOKENS.minIntervalSeconds < TOKENS.maxIntervalSeconds, "interval band inverted")
		assert(TOKENS.popsPerTickMax >= 1 and TOKENS.popsPerTickMax <= 16, "batch cap out of range")
		assert(TOKENS.basketMax >= 1 and TOKENS.basketMax <= 5, `basket max {TOKENS.basketMax}`)
		assert(
			TOKENS.freshShare > 0 and TOKENS.freshShare < 1,
			"a fresh shop trades, but not flat out"
		)
	end)

	t:test(
		"tokens: sound slots are wired but ship empty (no audio asset in the repo yet)",
		function()
			assert(type(TOKENS.sounds) == "table", "the three sound slots must exist")
			assert(type(TOKENS.sounds.pop) == "string", "pop slot")
			assert(type(TOKENS.sounds.buildUp) == "string", "build-up slot")
			assert(type(TOKENS.sounds.toast) == "string", "toast slot")
			assert(
				TOKENS.soundVolume > 0 and TOKENS.soundVolume <= 1,
				"volume must be a usable level"
			)
			-- Unset slots must resolve to nil (silence), never to a broken Sound that errors per pop.
			assert(JuicePlan.soundId("") == nil, "an empty slot is silence")
			assert(JuicePlan.soundId("rbxassetid://1234567") == "rbxassetid://1234567", "a real id")
			assert(JuicePlan.soundId("1234567") == nil, "an id without the scheme is refused")
			assert(JuicePlan.soundId("rbxassetid://notanumber") == nil, "junk is refused")
		end
	)

	t:test("tokens: the palette is the §7 art direction verbatim", function()
		local hex = TOKENS.hex
		assert(hex.brick == "#B5482F", `brick {hex.brick}`)
		assert(hex.cream == "#F2E8D5", `cream {hex.cream}`)
		assert(hex.slate == "#4A5568", `slate {hex.slate}`)
		assert(hex.canal == "#2E8B8B", `canal {hex.canal}`)
		assert(hex.park == "#5A8F4C", `park {hex.park}`)
		assert(hex.brass == "#D9A441", `brass {hex.brass}`)
		assert(hex.asphalt == "#3A3F46", `asphalt {hex.asphalt}`)
		for name, value in hex do
			assert(string.match(value, "^#%x%x%x%x%x%x$") ~= nil, `{name} is not a hex colour`)
		end
	end)

	-- ── money text (cross-checked against the panel formatter) ──────────────────────────────────

	--- The client theme is outside the runner's module map (it lives under src/client), so it is read
	--- from disk and loaded directly - its load-time half is engine-free hex strings by design
	--- (tests/life_view.spec.luau does the same). This is the cross-check that keeps the juice tokens
	--- from drifting away from the one design system the rest of the UI paints with.
	local function resolvePath(relative: string): string
		local candidates = { `{process.cwd}/{relative}`, `{process.cwd}/../../{relative}` }
		for _, candidate in candidates do
			if fs.isFile(candidate) then
				return candidate
			end
		end
		error(`cannot find {relative} from {process.cwd}`)
	end

	local function loadClient(relative: string)
		local chunk = luau.load(fs.readFile(resolvePath(relative)), { debugName = relative })
		return chunk()
	end

	t:test("juice tokens agree with Theme: same §7 hexes, same chip/text scale", function()
		local Theme = loadClient("games/leon-tycoon/src/client/ui/Theme.luau")
		for name, value in TOKENS.hex do
			assert(
				Theme.Hex[name] == value,
				`juice {name} {value} drifted from Theme.Hex {tostring(Theme.Hex[name])}`
			)
		end
		-- A pop label is a piece of UI: it must not undercut the §8 18 px floor the theme sets.
		assert(TOKENS.popTextSize >= Theme.Text.min, "juice text below the Theme minimum")
	end)

	t:test("moneyText and amountText match ManageViewModel byte for byte", function()
		local values = { 0, 1, 5, 12, 100, 340, 1250, 999, 1000, 1234.56, 6.25, 0.5, -40, -1250 }
		for _, value in values do
			assert(
				JuicePlan.moneyText(value) == ManageViewModel.moneyText(value),
				`moneyText({value}): {JuicePlan.moneyText(value)} vs {ManageViewModel.moneyText(
					value
				)}`
			)
			assert(
				JuicePlan.amountText(value) == ManageViewModel.amount(value),
				`amountText({value}): {JuicePlan.amountText(value)} vs {ManageViewModel.amount(
					value
				)}`
			)
		end
	end)

	t:test("moneyText heals junk into a dash instead of erroring", function()
		assert(JuicePlan.moneyText(0 / 0) == "$-", "NaN must not render a number")
		assert(JuicePlan.moneyText(math.huge) == "$-", "inf must not render a number")
		assert(JuicePlan.amountText(0 / 0) == "$-", "NaN must not render a signed amount")
	end)

	t:test("popText: signed whole dollars, thousands grouped, zero and junk healed", function()
		assert(JuicePlan.popText(5) == "+$5", JuicePlan.popText(5))
		assert(JuicePlan.popText(12.4) == "+$12", JuicePlan.popText(12.4))
		assert(JuicePlan.popText(12.6) == "+$13", JuicePlan.popText(12.6))
		assert(JuicePlan.popText(1200) == "+$1,200", JuicePlan.popText(1200))
		assert(JuicePlan.popText(0) == "+$0", JuicePlan.popText(0))
		assert(JuicePlan.popText(-8) == "-$8", JuicePlan.popText(-8))
		assert(JuicePlan.popText(0 / 0) == "+$0", "NaN must not render a label")
		assert(isAscii(JuicePlan.popText(105)), "a pop is ASCII on every bundled font")
	end)

	t:test("spacedName agrees with every Catalog display name", function()
		for _, id in
			{
				"Bakery",
				"Grocer",
				"Cafe",
				"Butcher",
				"Newsstand",
				"Diner",
				"ClothesStore",
				"BookStore",
				"Bar",
				"Cinema",
				"Theatre",
				"Hotel",
			}
		do
			local archetype = Catalog.get(id)
			assert(archetype ~= nil, `Catalog lost {id}`)
			assert(
				JuicePlan.spacedName(id) == archetype.name,
				`spacedName({id}) = {JuicePlan.spacedName(id)}, Catalog says {archetype.name}`
			)
		end
	end)

	-- ── sale plan ───────────────────────────────────────────────────────────────────────────────

	local bakery = Catalog.get("Bakery")

	t:test("isOpen mirrors the trading windows", function()
		assert(JuicePlan.isOpen("day", "day"))
		assert(not JuicePlan.isOpen("day", "night"), "day shop at night")
		assert(not JuicePlan.isOpen("day", "closed"), "day shop in the lull")
		assert(JuicePlan.isOpen("night", "night"))
		assert(JuicePlan.isOpen("all", "closed"), "a 24 h venue trades even at the lull")
		assert(not JuicePlan.isOpen("whenever", "day"), "an unknown window must not spawn a pop")
	end)

	t:test("sellThrough reads the last settled day, defaulting a fresh shop to half", function()
		assert(JuicePlan.sellThrough(nil, 5, 60) == TOKENS.freshShare, "no history is not zero")
		assert(JuicePlan.sellThrough(300, 5, 60) == 1, "a sold-out day is share 1")
		assert(JuicePlan.sellThrough(150, 5, 60) == 0.5, "half a day is share 0.5")
		assert(JuicePlan.sellThrough(0, 5, 60) == 0, "a day that took nothing")
		assert(JuicePlan.sellThrough(900, 5, 60) == 1, "over-capacity clamps to 1")
		assert(JuicePlan.sellThrough(-50, 5, 60) == 0, "negative revenue clamps to 0")
		assert(JuicePlan.sellThrough(300, 0, 60) == 0, "a zero price cannot be measured")
		assert(JuicePlan.sellThrough(300, 5, 0) == 0, "a zero cap cannot be measured")
		assert(
			JuicePlan.sellThrough(0 / 0, 5, 60) == TOKENS.freshShare,
			"NaN history heals to fresh"
		)
	end)

	t:test("salePlan prices a real basket at the shop's own price", function()
		-- §3 healthy Bakery day: 60 units x $5 = $300 revenue on a 60 unit cap -> sold out.
		local plan = JuicePlan.salePlan({
			unitPrice = bakery.suggestedPrice,
			stockCap = bakery.stockCap,
			lastRevenue = 300,
			window = "day",
			phase = "day",
		})
		assert(plan ~= nil, "a sold-out open bakery must pop")
		assert(plan.sellThrough == 1, `share {plan.sellThrough}`)
		assert(plan.basketUnits == TOKENS.basketMax, `basket {plan.basketUnits}`)
		assert(plan.amount == 15, `amount {plan.amount} (3 units x $5)`)
		assert(plan.intervalSeconds == TOKENS.minIntervalSeconds, "a sold-out shop pops fastest")
	end)

	t:test("salePlan: half a day pops slower and cheaper, a zero day is silent", function()
		local half = JuicePlan.salePlan({
			unitPrice = 5,
			stockCap = 60,
			lastRevenue = 150,
			window = "day",
			phase = "day",
		})
		assert(half ~= nil, "a half day still trades")
		assert(half.amount == 10, `half-day basket {half.amount}`)
		assert(half.intervalSeconds == 5, `half-day interval {half.intervalSeconds}`)

		local dead = JuicePlan.salePlan({
			unitPrice = 5,
			stockCap = 60,
			lastRevenue = 0,
			window = "day",
			phase = "day",
		})
		assert(dead == nil, "a shop whose last settled day took $0 shows no sale pops")
	end)

	t:test("salePlan refuses closed shops, wrong windows and unpriceable shops", function()
		local base = {
			unitPrice = 5,
			stockCap = 60,
			lastRevenue = nil,
			window = "day",
			phase = "night",
		}
		assert(JuicePlan.salePlan(base) == nil, "closed window")
		local night = table.clone(base)
		night.phase = "day"
		night.window = "night"
		assert(JuicePlan.salePlan(night) == nil, "night venue at noon")
		local junkPrice = table.clone(base)
		junkPrice.phase = "day"
		junkPrice.unitPrice = 0 / 0
		assert(JuicePlan.salePlan(junkPrice) == nil, "NaN price")
		local zeroCap = table.clone(base)
		zeroCap.phase = "day"
		zeroCap.stockCap = 0
		assert(JuicePlan.salePlan(zeroCap) == nil, "zero capacity")
	end)

	t:test("salePlan always stays inside the interval band and the basket range", function()
		for _, revenue in { nil, 0, 1, 30, 150, 300, 3000 } do
			local plan = JuicePlan.salePlan({
				unitPrice = 5,
				stockCap = 60,
				lastRevenue = revenue,
				window = "all",
				phase = "day",
			})
			if plan ~= nil then
				assert(
					plan.intervalSeconds >= TOKENS.minIntervalSeconds
						and plan.intervalSeconds <= TOKENS.maxIntervalSeconds,
					`interval {plan.intervalSeconds} outside the band`
				)
				assert(
					plan.basketUnits >= 1 and plan.basketUnits <= TOKENS.basketMax,
					`basket {plan.basketUnits} outside 1..{TOKENS.basketMax}`
				)
				assert(plan.amount >= 1 and plan.amount % 1 == 0, "a pop is whole dollars")
			end
		end
	end)

	t:test("a real settlement line drives the pop price (no drift from the economy)", function()
		-- The Bakery's charm is per-spot, so the price a pop claims is suggested x priceMult x charm,
		-- the same three factors SettlementLogic prices the day with.
		local charm = 1.05
		local revenue = 300 * charm
		local plan = JuicePlan.salePlan({
			unitPrice = 5 * 1 * charm,
			stockCap = 60,
			lastRevenue = revenue,
			window = "day",
			phase = "day",
		})
		assert(plan ~= nil, "a charming bakery still pops")
		assert(plan.sellThrough > 0.99, `share {plan.sellThrough}`)
		assert(plan.amount == 16, `basket priced with charm: {plan.amount}`)
	end)

	t:test("stagger is deterministic, in [0,1) and slab-specific", function()
		local a = JuicePlan.stagger("B12:S34")
		local b = JuicePlan.stagger("B12:S34")
		local c = JuicePlan.stagger("B12:S35")
		assert(a == b, "the same slab must stagger the same way (ADR-002: no RNG in state)")
		assert(a ~= c, "different slabs must not pop in lockstep")
		for _, slabId in { "B1:S1", "B12:S34", "B99:S99", "B7:S8" } do
			local value = JuicePlan.stagger(slabId)
			assert(value >= 0 and value < 1, `stagger({slabId}) = {value}`)
		end
	end)

	-- ── the wire: SalePop ───────────────────────────────────────────────────────────────────────

	t:test("decodeSalePop heals junk payloads and keeps the toggle default-on", function()
		for _, payload in { nil, "nope", 42, true } do
			local batch = JuicePlan.decodeSalePop(payload)
			assert(batch.juice == true, "junk must not mute the layer")
			assert(#batch.pops == 0, "junk must not spawn pops")
		end
		local missing = JuicePlan.decodeSalePop({ pops = {} })
		assert(missing.juice == true, "absent flag is default-on (§5)")
		local off = JuicePlan.decodeSalePop({ juice = false, pops = {} })
		assert(off.juice == false, "the master toggle must be obeyed")
		local junkFlag = JuicePlan.decodeSalePop({ juice = "off", pops = {} })
		assert(junkFlag.juice == true, "a non-boolean flag heals to on")
	end)

	t:test("decodeSalePop drops forged pops and keeps real ones", function()
		local batch = JuicePlan.decodeSalePop({
			pops = {
				{ slabId = "B12:S34", amount = 5 },
				{ slabId = "not-a-slab", amount = 5 },
				{ slabId = "B1:S1", amount = 0 / 0 },
				{ slabId = "B1:S2", amount = -5 },
				{ slabId = "B1:S3", amount = 0 },
				{ slabId = "B1:S4", amount = 1e9 },
				{ slabId = "B1:S5", amount = "5" },
				{ slabId = 12, amount = 5 },
				42,
				{ slabId = "B2:S2", amount = 15 },
			},
		})
		assert(#batch.pops == 2, `kept {#batch.pops} pops, expected 2`)
		assert(batch.pops[1].slabId == "B12:S34" and batch.pops[1].amount == 5, "first pop")
		assert(batch.pops[2].slabId == "B2:S2" and batch.pops[2].amount == 15, "second pop")
	end)

	t:test("decodeSalePop caps the batch at the token ceiling", function()
		local pops = {}
		for index = 1, 40 do
			pops[index] = { slabId = `B1:S{index}`, amount = 5 }
		end
		local batch = JuicePlan.decodeSalePop({ pops = pops })
		assert(#batch.pops == TOKENS.popsPerTickMax, `cap {#batch.pops}`)
		local wide = JuicePlan.decodeSalePop({ pops = "not a list" })
		assert(#wide.pops == 0 and wide.juice == true, "a non-list pops field is empty, not fatal")
	end)

	-- ── the wire: SettlementToast ───────────────────────────────────────────────────────────────

	t:test("describeSettlement refuses payloads it cannot date", function()
		assert(JuicePlan.describeSettlement(nil) == nil, "nil")
		assert(JuicePlan.describeSettlement("day 3") == nil, "string")
		assert(JuicePlan.describeSettlement({ net = 100 }) == nil, "no day")
		assert(JuicePlan.describeSettlement({ day = 0 / 0 }) == nil, "NaN day")
		assert(JuicePlan.describeSettlement({ day = -3 }) == nil, "negative day")
		assert(JuicePlan.describeSettlement({ day = 2.5 }) == nil, "fractional day")
	end)

	t:test("describeSettlement builds the acceptance headline and one row per business", function()
		local toast = JuicePlan.describeSettlement({
			day = 12,
			net = 340,
			juice = true,
			lines = {
				{
					slabId = "B12:S34",
					archetype = "Bakery",
					net = 100,
					streak = 3,
					streakOk = true,
				},
				{
					slabId = "B12:S35",
					archetype = "ClothesStore",
					net = -40,
					streak = 0,
					streakOk = false,
				},
				{ slabId = "B12:S36", archetype = "Bar", net = 0, streak = 0, streakOk = false },
			},
		})
		assert(toast ~= nil, "a well-formed payload must produce a card")
		assert(toast.headline == "Day 12 settled - net +$340", toast.headline)
		assert(toast.netText == "+$340", toast.netText)
		assert(toast.glyph == "OK", `total glyph {toast.glyph}`)
		assert(#toast.lines == 3, `lines {#toast.lines}`)
		assert(toast.lineCount == 3, `lineCount {toast.lineCount}`)
		-- sorted by slab id, so the card does not shuffle between sends
		assert(toast.lines[1].slabId == "B12:S34", "first row")
		assert(toast.lines[1].name == "Bakery", toast.lines[1].name)
		assert(toast.lines[1].text == "+$100", toast.lines[1].text)
		assert(toast.lines[1].glyph == "OK", "a profitable day is OK")
		assert(toast.lines[2].name == "Clothes Store", "camel archetype expands")
		assert(toast.lines[2].text == "-$40", toast.lines[2].text)
		assert(toast.lines[2].glyph == "X", "a loss day is a cross")
		assert(toast.lines[3].glyph == "-", "a flat day is a dash")
		assert(isAscii(toast.headline), "the headline is ASCII on every bundled font")
	end)

	t:test("describeSettlement drops junk lines, caps the card and counts the rest", function()
		local lines = {}
		for index = 1, 9 do
			lines[index] = {
				slabId = `B1:S{index}`,
				archetype = "Bakery",
				net = 10,
				streak = 1,
				streakOk = true,
			}
		end
		lines[10] = { slabId = "B1:S99", archetype = "Bakery", net = 0 / 0 }
		lines[11] = { slabId = "B1:S98", archetype = "", net = 10 }
		lines[12] = "junk"
		local toast = JuicePlan.describeSettlement({ day = 4, net = 90, lines = lines })
		assert(toast ~= nil, "the card must still arrive")
		assert(#toast.lines == TOKENS.toastLineMax, `card lists {#toast.lines}`)
		assert(toast.lineCount == 9, `lineCount {toast.lineCount} (junk lines are not counted)`)
	end)

	t:test("describeSettlement heals a NaN net and obeys the master toggle", function()
		local toast =
			JuicePlan.describeSettlement({ day = 7, net = 0 / 0, juice = false, lines = {} })
		assert(toast ~= nil, "a real day with a junk net still toasts")
		assert(toast.net == 0, `net {toast.net}`)
		assert(toast.netText == "0", toast.netText)
		assert(toast.glyph == "-", `glyph {toast.glyph}`)
		assert(toast.juice == false, "the toggle rides the payload")
	end)

	t:test("rowText reads like a ledger row and drops an empty streak", function()
		local row = {
			slabId = "B12:S34",
			archetype = "Bakery",
			name = "Bakery",
			net = 100,
			text = "+$100",
			glyph = "OK",
			streak = 3,
		}
		assert(JuicePlan.rowText(row) == "Bakery  +$100  3d OK", JuicePlan.rowText(row))
		local fresh = {
			slabId = "B12:S35",
			archetype = "Bar",
			name = "Bar",
			net = -40,
			text = "-$40",
			glyph = "X",
			streak = 0,
		}
		assert(JuicePlan.rowText(fresh) == "Bar  -$40  X", JuicePlan.rowText(fresh))
		assert(isAscii(JuicePlan.rowText(row)), "a row is ASCII on every bundled font")
	end)

	t:test("verdict is the round-06 three-state ASCII rule", function()
		assert(JuicePlan.verdict(100, true) == "OK", "profit day")
		assert(
			JuicePlan.verdict(100, false) == "OK",
			"profit is OK even if the payload says otherwise"
		)
		assert(JuicePlan.verdict(-100, false) == "X", "loss day")
		assert(JuicePlan.verdict(0, false) == "-", "flat day")
	end)

	t:test("a real settlement digest becomes a toast with the same numbers", function()
		-- The §3 healthy Bakery day, settled through the pure logic, then read by the toast builder:
		-- the card and the ledger must agree to the dollar (this is the whole point of LTY-28's toast).
		local sources = {
			{
				slabId = "B12:S34",
				archetype = "Bakery",
				ledger = {
					{
						day = 5,
						revenue = 300,
						stock = 120,
						wages = 40,
						rent = 30,
						utilities = 10,
						net = 100,
					},
				},
				streak = 3,
				decliningDays = 0,
			},
		}
		local digest = SettlementLogic.digestFor({ 5 }, sources)
		local day = digest.days[1]
		assert(day ~= nil, "the digest must carry day 5")
		local toast = JuicePlan.describeSettlement({ day = 5, net = day.net, lines = day.lines })
		assert(toast ~= nil, "a digest day must toast")
		assert(toast.headline == "Day 5 settled - net +$100", toast.headline)
		assert(#toast.lines == 1, `lines {#toast.lines}`)
		assert(toast.lines[1].text == "+$100", toast.lines[1].text)
		assert(toast.lines[1].streak == 3, `streak {toast.lines[1].streak}`)
	end)

	-- ── build-up geometry ───────────────────────────────────────────────────────────────────────

	t:test("dustRing is an even, unit-radius ring of dust parts", function()
		local ring = JuicePlan.dustRing(TOKENS.dustParts)
		assert(#ring == TOKENS.dustParts, `ring {#ring}`)
		for index, point in ring do
			local radius = math.sqrt(point.x * point.x + point.z * point.z)
			assert(math.abs(radius - 1) < 1e-9, `point {index} radius {radius}`)
		end
		-- evenly spaced: the first two sit 360/6 = 60 degrees apart
		local dot = ring[1].x * ring[2].x + ring[1].z * ring[2].z
		assert(math.abs(dot - math.cos(math.pi * 2 / TOKENS.dustParts)) < 1e-9, `dot {dot}`)
		assert(
			#JuicePlan.dustRing(0) == 1,
			"a zero count still yields one mote rather than an error"
		)
		assert(#JuicePlan.dustRing(-4) == 1, "a negative count is healed")
	end)

	-- ── nearest-first pop cap ──────────────────────────────────────────────────────────────────

	t:test("nearestFirst orders by planar distance and keeps ties stable", function()
		local points = {
			{ x = 100, z = 0 },
			{ x = 0, z = 0 },
			{ x = 10, z = 0 },
			{ x = 0, z = 10 },
		}
		local order = JuicePlan.nearestFirst(points, 0, 0)
		assert(#order == 4, `order {#order}`)
		assert(order[1] == 2, "the camera's own point is first")
		assert(order[2] == 3, "then the 10-stud point")
		assert(order[3] == 4, "ties keep index order")
		assert(order[4] == 1, "the far point is last")
		assert(#JuicePlan.nearestFirst({}, 0, 0) == 0, "no pops, no order")
	end)

	t:test("the 12-pop cap keeps the nearest pops", function()
		local points = {}
		for index = 1, 20 do
			points[index] = { x = index * 10, z = 0 }
		end
		local order = JuicePlan.nearestFirst(points, 0, 0)
		local kept: { [number]: boolean } = {}
		for index = 1, TOKENS.popCap do
			kept[order[index]] = true
		end
		local keptCount = 0
		for _ in kept do
			keptCount += 1
		end
		assert(keptCount == TOKENS.popCap, `kept {keptCount}`)
		assert(kept[1] == true, "the closest pop always survives")
		assert(kept[20] == nil, "the farthest pop is the one that goes")
	end)

	-- ── master toggle ──────────────────────────────────────────────────────────────────────────

	t:test("juiceEnabled defaults on and only an explicit false mutes it", function()
		assert(JuicePlan.juiceEnabled(nil) == true, "§5 default is on")
		assert(JuicePlan.juiceEnabled({}) == true, "missing key is on")
		assert(
			JuicePlan.juiceEnabled({ music = true, sfx = true }) == true,
			"other settings untouched"
		)
		assert(JuicePlan.juiceEnabled({ juice = true }) == true, "explicit on")
		assert(JuicePlan.juiceEnabled({ juice = false }) == false, "the player turned it off")
		assert(JuicePlan.juiceEnabled({ juice = "false" }) == true, "a junk flag heals to on")
		assert(JuicePlan.juiceEnabled("false") == true, "a junk settings table heals to on")
	end)
end
