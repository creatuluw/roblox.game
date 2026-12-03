--!strict
-- tests/ftue_model.spec.luau
-- LTY-27: the FTUE's pure half (GAME_SPEC §9, ADR-012) — headless contract.
--
-- What this pins down, so a playtest only has to confirm what the machine already promises:
--   * the seven §9 beats as ONE order (greet → walk → place → levers → ledger → done) with the
--     §9 pacing floors as constants (0/5/20/40/70 s),
--   * the transitions: a step is only entered after its floor, only in order, and only when its
--     FACTS hold — plus the resume rule (an own shop resumes at "levers", tutorialDone skips the
--     whole thing so a returning player lands on the M2 settlement digest),
--   * the starter entitlement: the nearest FREE ★1–★2 slab, deterministically chosen, never a park
--     or occupied plot,
--   * the starter cards are exactly Bakery/Grocer and are both placeable at permit 1 (ADR-012),
--   * the budget sentence is byte-identical to AdvisorLogic.budgetLine, and the §9 numbers survive
--     the arithmetic (500 → 700 signing bonus; a two-hire Bakery day costs 170),
--   * the wire contract heals a hostile/garbled payload instead of breaking the HUD,
--   * `tutorialDone` persistence shape (§5 flags).
-- Headless: `lune run tools/test.luau leon-tycoon`.

return function(t, m)
	local FtueModel = m["game/FtueModel"]
	local AdvisorLogic = m["game/AdvisorLogic"]
	local Catalog = m["game/Catalog"]
	local ManageViewModel = m["game/ManageViewModel"]

	--- assert with a message selene can see: a failed expectation names itself instead of
	--- printing a bare stack trace.
	local function check(condition: boolean, message: string?): ()
		assert(condition, message or "expectation failed")
	end

	local BAKERY = Catalog.get("Bakery")
	local GROCER = Catalog.get("Grocer")
	check(BAKERY ~= nil, "the catalog must carry the Bakery archetype")
	check(GROCER ~= nil, "the catalog must carry the Grocer archetype")

	--- A candidate plot as the server builds it.
	local function candidate(slabId: string, x: number, z: number, stars: number, extra: any?): any
		local row: any = { slabId = slabId, x = x, z = z, stars = stars }
		if extra ~= nil then
			for key, value in extra do
				row[key] = value
			end
		end
		return row
	end

	--- The §5 starter record the FTUE writes (staff 0: the player is the first shopkeeper).
	local function starterRecord(staff: number?, priceMult: number?, stockAuto: boolean?): any
		return {
			slabId = "B11:S11",
			archetype = "Bakery",
			priceMult = if priceMult == nil then 1 else priceMult,
			stockAuto = if stockAuto == nil then true else stockAuto,
			quality = 1,
			staff = if staff == nil then 0 else staff,
			manager = false,
		}
	end

	-- ── the timeline (§9) ────────────────────────────────────────────────────────────────────

	t:test("§9 timeline: six beats in the spec's order, no more and no less", function()
		check(#FtueModel.STEP_ORDER == 6, "six §9 beats")
		check(FtueModel.STEP_ORDER[1] == "greet")
		check(FtueModel.STEP_ORDER[2] == "walk")
		check(FtueModel.STEP_ORDER[3] == "place")
		check(FtueModel.STEP_ORDER[4] == "levers")
		check(FtueModel.STEP_ORDER[5] == "ledger")
		check(FtueModel.STEP_ORDER[6] == "done")
	end)

	t:test("§9 pacing floors are the spec's seconds (0/5/20/40/70)", function()
		check(FtueModel.minElapsed("greet") == 0, "greet starts at 0")
		check(FtueModel.minElapsed("walk") == 5, "the walk opens at 5 s")
		check(FtueModel.minElapsed("place") == 20, "the starter card opens at 20 s")
		check(FtueModel.minElapsed("levers") == 40, "the levers open at 40 s")
		check(FtueModel.minElapsed("ledger") == 70, "the ledger card opens at 70 s (< 2 min)")
	end)

	t:test("nextStep walks the chain and stops at done", function()
		check(FtueModel.nextStep("greet") == "walk")
		check(FtueModel.nextStep("walk") == "place")
		check(FtueModel.nextStep("place") == "levers")
		check(FtueModel.nextStep("levers") == "ledger")
		check(FtueModel.nextStep("ledger") == "done")
		check(FtueModel.nextStep("done") == nil, "done is terminal")
		check(FtueModel.finished("done") == true)
		check(FtueModel.finished("ledger") == false)
	end)

	t:test("isStep / stepIndex reject and locate names", function()
		check(FtueModel.isStep("walk") == true)
		check(FtueModel.isStep("Walk") == false, "step names are lowercase")
		check(FtueModel.isStep(nil) == false)
		check(FtueModel.isStep(3) == false)
		check(FtueModel.stepIndex("greet") == 1)
		check(FtueModel.stepIndex("done") == 6)
		check(FtueModel.stepIndex("bogus") == 0)
	end)

	-- ── the machine ─────────────────────────────────────────────────────────────────────────

	t:test("canAdvance refuses a skip (order) before it refuses anything else", function()
		local state = FtueModel.newState("greet", 0, true)
		local ok, reason = FtueModel.canAdvance(state, "place", 100)
		check(ok == false)
		check(reason == "order", `expected order, got {tostring(reason)}`)
	end)

	t:test("canAdvance enforces the §9 floor on a timed session", function()
		local state = FtueModel.newState("walk", 10, true)
		local early, earlyReason = FtueModel.canAdvance(state, "place", 25)
		check(early == false)
		check(earlyReason == "too-fast", `expected too-fast, got {tostring(earlyReason)}`)
		local onTime = FtueModel.canAdvance(state, "place", 30)
		check(onTime == true, "20 s from the spawn is the floor")
	end)

	t:test("canAdvance ignores the floor on a resumed (untimed) session", function()
		local state = FtueModel.newState("walk", 0, false)
		local ok = FtueModel.canAdvance(state, "place", 0.1)
		check(ok == true, "a rejoining player already paid the §9 time")
	end)

	t:test("canAdvance refuses to move past done", function()
		local ok, reason = FtueModel.canAdvance(FtueModel.newState("done", 0, false), "done", 10)
		check(ok == false)
		check(reason == "done")
	end)

	t:test("advance: greeting holds until the 5 s floor, then hands off to the walk", function()
		local state = FtueModel.newState("greet", 100, true)
		local held = FtueModel.advance(state, 102, { hasStarterSlab = true })
		check(held.step == "greet", "the greeting gets its 5 seconds")
		local moved, entered = FtueModel.advance(state, 106, { hasStarterSlab = true })
		check(moved.step == "walk", `expected walk, got {moved.step}`)
		check(entered == "walk", "the entered step is reported for the sync")
		check(moved.startedAt == 100, "the session clock never restarts")
	end)

	t:test("advance moves ONE step: owning a shop cannot skip the greeting", function()
		local state = FtueModel.newState("greet", 0, false)
		local moved = FtueModel.advance(state, 10, {
			hasStarterSlab = true,
			hasBusiness = true,
			levers = { price = true, staff = true, stock = true },
		})
		check(moved.step == "walk", `one step per transition, got {moved.step}`)
	end)

	t:test("advance is a no-op when the facts do not imply the next step", function()
		local state = FtueModel.newState("walk", 0, false)
		local same, entered = FtueModel.advance(state, 10, { hasStarterSlab = false })
		check(same == state, "no facts, no move")
		check(entered == nil)
	end)

	-- ── resume / returning players (§9 steps 5-7) ───────────────────────────────────────────

	t:test("stepForFacts: a fresh profile starts at the greeting", function()
		check(FtueModel.stepForFacts({}) == "greet")
		check(FtueModel.stepForFacts({ hasStarterSlab = false, hasBusiness = false }) == "greet")
	end)

	t:test("stepForFacts: a reserved slab resumes at the starter card, not the greeting", function()
		check(FtueModel.stepForFacts({ hasStarterSlab = true }) == "place")
	end)

	t:test("stepForFacts: an untaught business resumes at the levers", function()
		local partial = FtueModel.stepForFacts({
			hasStarterSlab = true,
			hasBusiness = true,
			levers = { price = true, staff = false, stock = true },
		})
		check(partial == "levers", `expected levers, got {partial}`)
		local all = FtueModel.stepForFacts({
			hasStarterSlab = true,
			hasBusiness = true,
			levers = { price = true, staff = true, stock = true },
		})
		check(all == "ledger", `expected ledger, got {all}`)
	end)

	t:test(
		"§9 step 6: tutorialDone sends a returning player straight past the tutorial",
		function()
			local step = FtueModel.stepForFacts({
				tutorialDone = true,
				hasStarterSlab = true,
				hasBusiness = true,
				levers = { price = false, staff = false, stock = false },
			})
			check(step == "done", "the settlement digest (M2) owns the return prompt, not the FTUE")
		end
	)

	t:test("§5 flags: the persistence shape the server writes", function()
		local flags = FtueModel.doneFlags()
		check(flags.tutorialDone == true)
		check(flags.advisorDone == true)
		check(FtueModel.tutorialDone(flags) == true)
		check(FtueModel.tutorialDone({ tutorialDone = false }) == false)
		check(FtueModel.tutorialDone(nil) == false, "a missing flags table is 'not done'")
		check(FtueModel.tutorialDone("nope") == false)
		-- The returned table is a copy: mutating it cannot poison the next player's flags.
		flags.tutorialDone = false
		check(FtueModel.doneFlags().tutorialDone == true)
	end)

	-- ── starter cards + ADR-012 economics (§9 step 3) ───────────────────────────────────────

	t:test("§9 offers exactly two starter cards: Bakery and Grocer", function()
		check(#FtueModel.STARTER_CARDS == 2)
		check(FtueModel.STARTER_CARDS[1].id == "Bakery")
		check(FtueModel.STARTER_CARDS[2].id == "Grocer")
		check(FtueModel.isStarterCard("Bakery") == true)
		check(FtueModel.isStarterCard("Grocer") == true)
		check(
			FtueModel.isStarterCard("Hotel") == false,
			"every other archetype is a permit purchase"
		)
		check(FtueModel.isStarterCard(nil) == false)
		check(FtueModel.starterCard("Bakery") ~= nil)
		check(FtueModel.starterCard("Hotel") == nil)
		for _, card in FtueModel.STARTER_CARDS do
			check(card.blurb ~= "" and #card.blurb > 8, "each card needs a pitch line")
			local archetype = Catalog.get(card.id)
			check(archetype ~= nil, `{card.id} must exist in the catalog`)
			check(
				archetype.unlockPermit == 1,
				`{card.id} must be placeable at permit 1 or the free starter build is refused`
			)
		end
	end)

	t:test("ADR-012: the signing bonus turns 500 into 700 and heals a junk balance", function()
		check(FtueModel.SIGNING_BONUS == 200)
		check(FtueModel.STARTER_CASH == 500)
		check(FtueModel.cashAfterStarter(500) == 700, "the §9 acceptance number")
		check(FtueModel.cashAfterStarter(nil) == 200, "an unknown balance still pays the bonus")
		check(FtueModel.cashAfterStarter(0 / 0) == 200, "NaN cannot poison the wallet")
	end)

	t:test("ADR-012: the starter shop opens unstaffed, and the hire lever wants two", function()
		check(FtueModel.starterStaff(BAKERY.staffSlots) == 0, "the player is the first shopkeeper")
		check(FtueModel.staffTarget(BAKERY.staffSlots) == 2, "a Bakery's counter wants two")
		check(FtueModel.staffTarget(1) == 1, "capped by the archetype's slots")
		check(FtueModel.staffTarget(0) == 0)
		check(FtueModel.staffTarget(nil) == 0)
	end)

	-- ── the three levers (§9 step 4) ────────────────────────────────────────────────────────

	t:test("leversSatisfied reads the record: price 1, two hires, auto-stock on", function()
		local fresh = FtueModel.leversSatisfied({
			priceMult = 1,
			staff = 0,
			stockAuto = true,
			staffSlots = 2,
		})
		check(fresh.price == true, "the suggested price is already accepted")
		check(fresh.staff == false, "zero hires is not the lever")
		check(fresh.stock == true)
		check(FtueModel.leversDone(fresh) == false)

		local done = FtueModel.leversSatisfied({
			priceMult = 1,
			staff = 2,
			stockAuto = true,
			staffSlots = 2,
		})
		check(FtueModel.leversDone(done) == true)
	end)

	t:test("leversSatisfied flags a price off the suggestion and auto-stock off", function()
		local moved = FtueModel.leversSatisfied({
			priceMult = 1.2,
			staff = 2,
			stockAuto = false,
			staffSlots = 2,
		})
		check(moved.price == false, "mult 1.2 is not the suggestion")
		check(moved.stock == false)
		check(FtueModel.leversDone(moved) == false)
		-- Healing: junk fields read as the record defaults (mult 1, auto-stock OFF because a
		-- non-true boolean is not a promise), never as a satisfied lever.
		local junk = FtueModel.leversSatisfied({
			priceMult = 0 / 0,
			staff = 0 / 0,
			stockAuto = nil,
			staffSlots = 2,
		})
		check(junk.price == true, "NaN heals to the suggested price")
		check(junk.staff == false)
		check(junk.stock == false, "only an explicit true satisfies auto-stock")
		check(FtueModel.leversDone(nil) == false)
	end)

	t:test("the lever card lists §9's three levers in order", function()
		local lines = FtueModel.leverLines({ price = true, staff = false, stock = true }, 2)
		check(#lines == 3)
		check(lines[1].id == "price")
		check(lines[2].id == "staff")
		check(lines[3].id == "stock")
		check(lines[1].done == true)
		check(lines[2].done == false)
		check(lines[2].text == "Hire 2 staff", `unexpected hire line: {lines[2].text}`)
		check(lines[3].text == "Turn auto stock-order ON")
	end)

	t:test("§9 budget sentence is byte-identical to the advisor's", function()
		check(
			FtueModel.budgetLine(170, 700) == AdvisorLogic.budgetLine(170, 700),
			"the FTUE card and the advisor card must quote the same words"
		)
		check(
			FtueModel.budgetLine(170, 700) == "your day costs \u{2248} 170; you hold 700",
			"the §9 / LTY-21-AC1 string"
		)
		check(
			FtueModel.budgetLine(0, 500) == AdvisorLogic.budgetLine(0, 500),
			"the empty-cost form must match too"
		)
		check(FtueModel.budgetLine(0, 500) == "you hold 500")
		check(FtueModel.budgetLine(nil, nil) == AdvisorLogic.budgetLine(nil, nil))
	end)

	t:test("money grouping matches AdvisorLogic on a fuzz grid", function()
		local values =
			{ 0, 1, 12, 999, 1000, 1250, 9999, 10000, 1234567, -1, -25, -1250, 169.6, 170.4 }
		for _, value in values do
			check(
				FtueModel.money(value) == AdvisorLogic.money(value),
				`money({value}): {FtueModel.money(value)} vs {AdvisorLogic.money(value)}`
			)
		end
		check(FtueModel.money(1250) == "1,250")
		check(FtueModel.money(-25) == "-25")
		check(FtueModel.money(0 / 0) == "0", "NaN renders as 0, never as 'nan'")
		check(FtueModel.money(math.huge) == "0", "inf renders as 0")
	end)

	t:test("§9 cost check: a Bakery with the two hires in costs 170 a day", function()
		-- The SAME estimate the manage panel and the advisor use (stock + wages + utilities), so the
		-- FTUE's staging (staff 0 → hire 2) cannot quietly quote a different day cost.
		local record = starterRecord(2)
		local estimate = ManageViewModel.estimateDay(BAKERY, record)
		check(estimate ~= nil, "the estimate must resolve for a real archetype")
		local dayCost = estimate.stock + estimate.wages + estimate.utilities
		check(dayCost == 170, `expected the §9 day cost 170, got {dayCost}`)
		check(FtueModel.budgetLine(dayCost, 700) == "your day costs \u{2248} 170; you hold 700")

		-- And before the hires the bill is smaller, which is why the lever step has something to teach.
		local before = ManageViewModel.estimateDay(BAKERY, starterRecord(0))
		check(before ~= nil)
		local beforeCost = before.stock + before.wages + before.utilities
		check(beforeCost < dayCost, "hiring must visibly raise the daily bill")
	end)

	-- ── the starter slab (§9 step 2) ───────────────────────────────────────────────────────

	t:test("chooseStarterSlab picks the nearest free ★1–★2 plot", function()
		local candidates = {
			candidate("B11:S11", 300, 300, 1),
			candidate("B11:S12", 240, 210, 1),
			candidate("B12:S11", 260, 200, 2),
		}
		local slabId, studs, stars = FtueModel.chooseStarterSlab(candidates, { x = 280, z = 208 })
		check(slabId == "B12:S11", `expected the nearest plot, got {tostring(slabId)}`)
		check(stars == 2)
		check(studs ~= nil and math.abs(studs - 21.5) < 1, `distance {tostring(studs)}`)
	end)

	t:test("chooseStarterSlab skips owned, occupied, park and ★3+ plots", function()
		local candidates = {
			candidate("B11:S11", 281, 208, 1, { owned = true }),
			candidate("B11:S12", 282, 208, 1, { business = true }),
			candidate("B11:S13", 283, 208, 1, { park = true }),
			candidate("B11:S14", 284, 208, 3),
			candidate("B11:S15", 285, 208, 0),
			candidate("B11:S16", 320, 208, 1),
		}
		local slabId, studs = FtueModel.chooseStarterSlab(candidates, { x = 280, z = 208 })
		check(slabId == "B11:S16", `expected the one free ★1 plot, got {tostring(slabId)}`)
		check(studs == 40)
	end)

	t:test("chooseStarterSlab is deterministic on an exact tie (slab id breaks it)", function()
		local candidates = {
			candidate("B12:S22", 260, 208, 1),
			candidate("B12:S21", 260, 208, 1),
			candidate("B12:S23", 260, 208, 1),
		}
		local first = FtueModel.chooseStarterSlab(candidates, { x = 280, z = 208 })
		check(first == "B12:S21", `lexicographic tie-break, got {tostring(first)}`)
		-- Re-ordering the candidate list cannot change the answer.
		local reversed = { candidates[3], candidates[2], candidates[1] }
		check(FtueModel.chooseStarterSlab(reversed, { x = 280, z = 208 }) == "B12:S21")
	end)

	t:test("chooseStarterSlab answers nil when the entitlement cannot be met", function()
		local slabId, studs, stars = FtueModel.chooseStarterSlab({}, { x = 0, z = 0 })
		check(slabId == nil and studs == nil and stars == nil)
		local expensive = { candidate("B11:S11", 10, 10, 4) }
		check(FtueModel.chooseStarterSlab(expensive, { x = 0, z = 0 }) == nil)
	end)

	t:test("distance is the ground-plane walk, and heals junk", function()
		check(FtueModel.distance(0, 0, 3, 4) == 5)
		check(FtueModel.distance(10, 10, 10, 10) == 0)
		local junk = FtueModel.distance(0 / 0, 0, 3, 4)
		check(junk == junk, "a NaN input must not produce a NaN distance")
	end)

	t:test("isStarterStars is the ★1–★2 entitlement", function()
		check(FtueModel.isStarterStars(1) == true)
		check(FtueModel.isStarterStars(2) == true)
		check(FtueModel.isStarterStars(3) == false)
		check(FtueModel.isStarterStars(0) == false)
		check(FtueModel.isStarterStars(nil) == false)
		check(FtueModel.STARTER_STARS_MAX == 2)
	end)

	t:test("the beacon is a teal §7 column: 1x20x1, transparent, non-colliding", function()
		local beacon = FtueModel.BEACON
		check(beacon.colour == "#2E8B8B", "§7 canal teal, verbatim")
		check(beacon.width == 1 and beacon.height == 20, "a 1x20x1 light column")
		check(beacon.transparency > 0 and beacon.transparency < 1, "transparent but visible")
		check(beacon.canCollide == false, "a beacon must never block the walk")
		check(beacon.name == "FtueBeacon")
	end)

	t:test("the walk line names the beacon and the distance", function()
		local line = FtueModel.walkLine(118.4)
		check(string.find(line, "teal beacon", 1, true) ~= nil, line)
		check(string.find(line, "118 studs", 1, true) ~= nil, line)
		check(string.find(FtueModel.walkLine(0), "right here", 1, true) ~= nil)
	end)

	-- ── the ledger explainer (§9 step 5) ────────────────────────────────────────────────────

	t:test("the ledger card states 06:00, the permit rule and the return prompt", function()
		local card = FtueModel.ledgerCard(6, 3)
		check(string.find(card.title, "06:00", 1, true) ~= nil, card.title)
		check(string.find(card.title, "tomorrow", 1, true) ~= nil)
		check(string.find(card.line1, "real time", 1, true) ~= nil, "the real-clock lesson")
		check(string.find(card.line2, "3 profitable days", 1, true) ~= nil, card.line2)
		check(string.find(card.line2, "permit", 1, true) ~= nil)
		check(card.cta == "Got it")
		-- The copy follows its inputs, so the clock and the permit rule stay the only sources.
		check(string.find(FtueModel.ledgerCard(7, 5).title, "07:00", 1, true) ~= nil)
		check(string.find(FtueModel.ledgerCard(6, 5).line2, "5 profitable days", 1, true) ~= nil)
		check(FtueModel.SETTLEMENT_HOUR == 6)
		check(FtueModel.PERMIT_DAYS == 3)
	end)

	-- ── the HUD-edge arrow ─────────────────────────────────────────────────────────────────

	t:test("edgeArrow turns the chevron toward the target (0 = up, clockwise)", function()
		local up = FtueModel.edgeArrow(0, -100, 200, 400)
		check(math.abs(up.angle - 0) < 1e-6, `expected 0, got {up.angle}`)
		check(
			math.abs(up.y + 400) < 1e-6,
			"a target straight ahead parks the arrow on the top edge"
		)

		local right = FtueModel.edgeArrow(100, 0, 200, 400)
		check(math.abs(right.angle - 90) < 1e-6, `expected 90, got {right.angle}`)
		check(math.abs(right.x - 200) < 1e-6, "and on the right edge")

		local left = FtueModel.edgeArrow(-100, 0, 200, 400)
		check(math.abs(left.angle + 90) < 1e-6, `expected -90, got {left.angle}`)

		local behind = FtueModel.edgeArrow(0, 100, 200, 400)
		check(math.abs(behind.angle - 180) < 1e-6 or math.abs(behind.angle + 180) < 1e-6)
		check(
			math.abs(behind.y - 400) < 1e-6,
			"a target behind the camera parks it on the bottom edge"
		)
	end)

	t:test("edgeArrow stays inside the inset edge and survives junk", function()
		local arrow = FtueModel.edgeArrow(1000, 1000, 200, 400, 24)
		check(math.abs(arrow.x) <= 200 - 24 + 1e-6, "never outside the inset edge in x")
		check(math.abs(arrow.y) <= 400 - 24 + 1e-6, "never outside the inset edge in y")
		local degenerate = FtueModel.edgeArrow(0 / 0, nil, 200, 400)
		check(degenerate.angle == 0, "no usable direction points up")
		check(degenerate.y == -400, "and sits on the top edge, not at the screen centre")
	end)

	-- ── the wire contract ──────────────────────────────────────────────────────────────────

	t:test("syncPayload carries everything the client renders, with §9 defaults", function()
		local payload = FtueModel.syncPayload({
			step = "walk",
			reason = "greet",
			slabId = "B12:S11",
			x = 260,
			z = 200,
			cash = 500,
			walkStuds = 21.6,
			staffTarget = 2,
		})
		check(payload.step == "walk")
		check(payload.reason == "greet")
		check(payload.slabId == "B12:S11")
		check(payload.cash == 500)
		check(payload.walkStuds == 22, "studs render whole")
		check(payload.bonus == 200)
		check(payload.settlementHour == 6)
		check(payload.permitDays == 3)
		check(payload.tutorialDone == false)
		check(payload.levers.price == false and payload.levers.staff == false)
		local bare = FtueModel.syncPayload({ step = "greet" })
		check(bare.reason == "", "the reason is never nil")
		check(bare.staffTarget == 2, "the hire target falls back to §9's two")
	end)

	t:test("decodeSync round-trips a good payload and heals a hostile one", function()
		local sent = FtueModel.syncPayload({
			step = "levers",
			reason = "resume",
			slabId = "B12:S11",
			archetype = "BakerY",
			x = 10,
			z = 20,
			cash = 700,
			walkStuds = 40,
			tutorialDone = false,
			levers = { price = true, staff = false, stock = true },
		})
		local healed = FtueModel.decodeSync(sent)
		check(healed.step == "levers")
		check(healed.reason == "resume")
		check(healed.cash == 700)
		check(healed.levers.price == true and healed.levers.stock == true)

		-- Not a table at all: nothing to show, never an error.
		check(FtueModel.decodeSync(nil).step == "done")
		check(FtueModel.decodeSync("street").step == "done")
		local badStep = FtueModel.decodeSync({ step = "party" })
		check(badStep.step == "done", "an unknown step degrades to 'nothing to show'")
		local badNumbers = FtueModel.decodeSync({
			step = "walk",
			cash = 0 / 0,
			x = "far",
			walkStuds = math.huge,
			levers = "yes",
			tutorialDone = "yes",
		})
		check(badNumbers.cash == 0, "NaN cash heals to 0")
		check(badNumbers.x == nil, "a string coordinate is dropped")
		check(badNumbers.walkStuds == 0, "infinite studs heal to 0")
		check(badNumbers.levers.price == false)
		check(badNumbers.tutorialDone == false, "only boolean true counts")
	end)

	t:test("requests: only the two implemented kinds are accepted", function()
		check(FtueModel.validRequest("place") == "place")
		check(FtueModel.validRequest("step") == "step")
		check(FtueModel.validRequest("grant") == nil)
		check(FtueModel.validRequest(nil) == nil)
		check(FtueModel.validRequest(7) == nil)
		check(FtueModel.REQUEST.place == "place")
		check(FtueModel.REQUEST.step == "step")
	end)

	t:test("the greeting is §9's one line, with no popup markup", function()
		check(
			FtueModel.GREETING == "Welcome to LeonTycoon \u{2014} your first shop is waiting",
			FtueModel.GREETING
		)
		check(
			string.find(FtueModel.GREETING, "\u{2014}", 1, true) ~= nil,
			"an em dash, not a hyphen"
		)
	end)
end
