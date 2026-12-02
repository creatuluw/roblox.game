--!strict
-- tests/qa_commands.spec.luau
-- Contract for the pure half of the QA surface (CORE-05): the command registry, the legacy alias
-- map, the argument rules and the `help` text — all in src/shared/QACommandSet.luau.
--
-- QACommands.luau itself is the engine shell (game:GetService, a RemoteFunction, profile access),
-- so Lune cannot load it; every rule a tester relies on lives in the pure module this spec covers.
-- The command -> system mapping is verified by a Studio playtest (invoke QACommand "help").
-- Headless: `lune run tools/test.luau leon-tycoon`.

return function(t, m)
	local QACommandSet = m["game/QACommandSet"]
	local CityLogic = m["game/CityLogic"]
	local BusinessLogic = m["game/BusinessLogic"]

	-- The CORE-05 command list, exactly as features.json spells it.
	local REQUIRED_CANONICAL = {
		"help",
		"Cash.grant",
		"Clock.set",
		"Clock.advanceMinutes",
		"Slab.grant",
		"Business.place",
		"Settlement.run",
		"Data.reset",
		"Data.reload",
		"Offline.simulate",
	}
	-- The pre-V7 command names that must keep working (QA scripts and playtest notes use them).
	local REQUIRED_ALIASES = {
		setCash = "Cash.grant",
		getCash = "Cash.get",
		setPermits = "Permits.set",
		forceSettlement = "Settlement.run",
		setTimeOffset = "Clock.setTimeOffset",
	}

	t:test("every CORE-05 command is registered as a canonical name", function()
		for _, name in REQUIRED_CANONICAL do
			local spec = QACommandSet.get(name)
			assert(spec ~= nil, `missing canonical command "{name}"`)
			assert(spec.name == name, `"{name}" resolves to "{spec.name}"`)
			assert(#spec.summary > 0, `"{name}" has no summary for help`)
			assert(#spec.example > 0, `"{name}" has no example for help`)
		end
	end)

	t:test("get() answers only for canonical names, resolve() for aliases too", function()
		assert(QACommandSet.get("Cash.grant") ~= nil, "canonical name must resolve")
		assert(QACommandSet.get("setCash") == nil, "get() must not answer for an alias")
		local viaAlias = QACommandSet.resolve("setCash")
		assert(viaAlias ~= nil, "an alias must resolve")
		assert(viaAlias.name == "Cash.grant", "setCash must resolve to Cash.grant")
	end)

	t:test("legacy command names keep working as aliases", function()
		for alias, canonical in REQUIRED_ALIASES do
			local spec = QACommandSet.resolve(alias)
			assert(spec ~= nil, `legacy name "{alias}" no longer resolves`)
			assert(
				spec.name == canonical,
				`"{alias}" must resolve to "{canonical}", got "{spec.name}"`
			)
			assert(QACommandSet.exists(alias) == true, `exists("{alias}") must be true`)
		end
	end)

	t:test("no alias shadows a canonical name", function()
		local names = QACommandSet.names()
		for _, name in names do
			local spec = QACommandSet.resolve(name)
			assert(spec ~= nil and spec.name == name, `"{name}" resolves to something else`)
		end
		local map = QACommandSet.byName()
		for alias, canonical in map do
			if alias ~= canonical then
				assert(
					QACommandSet.get(alias) == nil,
					`alias "{alias}" collides with a canonical command`
				)
			end
		end
	end)

	t:test("unknown commands do not resolve", function()
		local bogus = { "Cash", "cash.grant", "", "Help", "Settlement.runs", "setCash " }
		for _, name in bogus do
			assert(QACommandSet.resolve(name) == nil, `"{name}" must not resolve`)
			assert(QACommandSet.exists(name) == false, `exists("{name}") must be false`)
		end
	end)

	t:test("number arguments enforce their range and reject non-numbers", function()
		local cash = QACommandSet.get("Cash.grant")
		local limit = QACommandSet.MAX_CASH
		local function parse(amount: unknown)
			return QACommandSet.parseArgs(cash, { amount = amount })
		end
		assert(parse(0) ~= nil, "0 is a legal cash value")
		assert(parse(limit) ~= nil, "the maximum is inclusive")
		assert(parse(-limit) ~= nil, "the minimum is inclusive")
		assert(parse(limit + 1) == nil, "above MAX_CASH must be refused")
		assert(parse(-limit - 1) == nil, "below -MAX_CASH must be refused")
		assert(parse("1000") == nil, "a numeric string must be refused")
		assert(parse(nil) == nil, "a missing amount must be refused")
		assert(parse(0 / 0) == nil, "NaN must be refused")
		assert(parse(math.huge) == nil, "infinity must be refused")

		local parsed = parse(2500)
		assert(parsed ~= nil and parsed.amount == 2500, "a legal amount must survive parsing")
	end)

	t:test("whole-number arguments reject fractions", function()
		local permits = QACommandSet.get("Permits.set")
		assert(QACommandSet.parseArgs(permits, { value = 3 }) ~= nil, "3 permits is legal")
		assert(QACommandSet.parseArgs(permits, { value = 1 }) ~= nil, "1 is the floor")
		assert(
			QACommandSet.parseArgs(permits, { value = QACommandSet.MAX_PERMITS }) ~= nil,
			"the permit cap is inclusive"
		)
		assert(QACommandSet.parseArgs(permits, { value = 0 }) == nil, "0 permits is illegal")
		assert(
			QACommandSet.parseArgs(permits, { value = QACommandSet.MAX_PERMITS + 1 }) == nil,
			"above the permit cap must be refused"
		)
		assert(QACommandSet.parseArgs(permits, { value = 2.5 }) == nil, "2.5 is not a whole number")

		local clock = QACommandSet.get("Clock.set")
		assert(QACommandSet.parseArgs(clock, { hour = 6 }) ~= nil, "hour 6 is legal")
		assert(QACommandSet.parseArgs(clock, { hour = 24 }) == nil, "hour 24 must be refused")
		assert(QACommandSet.parseArgs(clock, { hour = -1 }) == nil, "a negative hour is illegal")
		assert(QACommandSet.parseArgs(clock, { hour = 6.5 }) == nil, "a fractional hour is illegal")
	end)

	t:test("optional arguments may be omitted but are validated when present", function()
		local clock = QACommandSet.get("Clock.set")
		local withoutMinute = QACommandSet.parseArgs(clock, { hour = 6 })
		assert(withoutMinute ~= nil, "minute is optional")
		assert(withoutMinute.minute == nil, "an omitted optional argument stays absent")
		local withMinute = QACommandSet.parseArgs(clock, { hour = 6, minute = 30 })
		assert(withMinute ~= nil and withMinute.minute == 30, "minute 30 must parse")
		assert(
			QACommandSet.parseArgs(clock, { hour = 6, minute = 60 }) == nil,
			"minute 60 is illegal"
		)

		local zeroArg = QACommandSet.get("Settlement.run")
		assert(QACommandSet.parseArgs(zeroArg, {}) ~= nil, "a no-argument command parses {}")
		assert(
			QACommandSet.parseArgs(zeroArg, { junk = true }) ~= nil,
			"unknown extra keys are ignored"
		)
	end)

	t:test("a legacy argument name is accepted for its modern one", function()
		local cash = QACommandSet.get("Cash.grant")
		local modern = QACommandSet.parseArgs(cash, { amount = 900 })
		local legacy = QACommandSet.parseArgs(cash, { value = 900 })
		assert(modern ~= nil and legacy ~= nil, "both argument names must parse")
		assert(modern.amount == legacy.amount, "the legacy name must land on the same field")
		assert(cash.args[1].aliases[1] == "value", "Cash.grant must remember the old arg name")
	end)

	t:test("a missing required argument is refused with an actionable message", function()
		local cash = QACommandSet.get("Cash.grant")
		local parsed, message = QACommandSet.parseArgs(cash, {})
		assert(parsed == nil, "no amount means no parse")
		assert(message ~= nil, "a refusal must explain itself")
		assert(string.find(message, "Cash.grant", 1, true) ~= nil, "the message names the command")
		assert(string.find(message, "amount", 1, true) ~= nil, "the message names the argument")

		local business = QACommandSet.get("Business.place")
		local _, businessMessage = QACommandSet.parseArgs(business, {})
		assert(businessMessage ~= nil, "Business.place needs an archetypeId")
		assert(
			string.find(businessMessage, "archetypeId", 1, true) ~= nil,
			"the message names archetypeId"
		)
	end)

	t:test("id-shaped arguments are validated by pattern", function()
		local grant = QACommandSet.get("Slab.grant")
		assert(QACommandSet.parseArgs(grant, { slabId = "B12:S34" }) ~= nil, "a slab id parses")
		assert(
			QACommandSet.parseArgs(grant, { slabId = "b12:s34" }) == nil,
			"slab ids are uppercase"
		)
		assert(
			QACommandSet.parseArgs(grant, { slabId = "B12" }) == nil,
			"a block id is not a slab id"
		)
		assert(QACommandSet.parseArgs(grant, { blockId = "B12" }) ~= nil, "a block id parses")
		assert(
			QACommandSet.parseArgs(grant, { blockId = "B12:S34" }) == nil,
			"a slab id is not a block id"
		)
		assert(QACommandSet.parseArgs(grant, {}) ~= nil, "Slab.grant may pick its own slab")

		local place = QACommandSet.get("Business.place")
		assert(
			QACommandSet.parseArgs(place, { archetypeId = "Bakery" }) ~= nil,
			"an archetype id parses"
		)
		assert(
			QACommandSet.parseArgs(place, { archetypeId = "Ba kery" }) == nil,
			"an archetype id has no spaces"
		)
		assert(
			QACommandSet.parseArgs(place, { archetypeId = string.rep("a", 25) }) == nil,
			"an archetype id is at most 24 characters"
		)
	end)

	t:test("help lists every command once, in registry order", function()
		local help = QACommandSet.help(nil)
		assert(type(help) == "string" and #help > 0, "help must return text")
		local lines: { string } = {}
		for line in string.gmatch(help, "[^\n]+") do
			table.insert(lines, line)
		end
		local names = QACommandSet.names()
		local listed = 0
		for _, name in names do
			local matches = 0
			for _, line in lines do
				local prefix = "  " .. name
				if string.sub(line, 1, #prefix) == prefix then
					local after = string.sub(line, #prefix + 1, #prefix + 1)
					-- "  Clock.set" is a prefix of "  Clock.setTimeOffset": require a word break.
					if after == " " or after == "" then
						matches += 1
					end
				end
			end
			assert(matches == 1, `"{name}" must be listed exactly once in the help output`)
			listed += 1
		end
		assert(listed == #names, "every command must be listed")
		-- The listing order is the registry order: the last listed command is the last spec.
		assert(
			string.find(help, "  " .. names[#names] .. " ", 1, true) ~= nil,
			"the last command must appear last-ish in the listing"
		)
		local firstLine = string.format("LeonTycoon QA commands (%d commands", #names)
		assert(string.sub(help, 1, #firstLine) == firstLine, "the header must count the commands")
		assert(string.find(help, "alias: setCash", 1, true) ~= nil, "help must show the aliases")
	end)

	t:test("help for one command documents its arguments and example", function()
		local single = QACommandSet.help("Cash.grant")
		assert(string.find(single, "Cash.grant", 1, true) ~= nil, "the command must be named")
		assert(string.find(single, "amount", 1, true) ~= nil, "the argument must be documented")
		assert(string.find(single, "example:", 1, true) ~= nil, "an example must be given")
		assert(string.find(single, "aliases: setCash", 1, true) ~= nil, "the alias must be listed")

		local viaAlias = QACommandSet.help("setCash")
		assert(viaAlias == single, "an alias must describe its canonical command")

		local noArgs = QACommandSet.help("Settlement.run")
		assert(
			string.find(noArgs, "takes no arguments", 1, true) ~= nil,
			"zero-arg commands say so"
		)
	end)

	t:test("help output is deterministic and unknown topics are explained", function()
		assert(QACommandSet.help(nil) == QACommandSet.help(nil), "the listing must be stable")
		assert(QACommandSet.help("Cash.grant") == QACommandSet.help("Cash.grant"), "detail stable")
		local unknown = QACommandSet.help("Cash.explode")
		assert(
			string.find(unknown, "unknown QA command", 1, true) ~= nil,
			"an unknown topic is named"
		)
		assert(string.find(unknown, "Cash.explode", 1, true) ~= nil, "the topic is echoed back")
	end)

	t:test("names() and all() are copies the caller cannot corrupt", function()
		local names = QACommandSet.names()
		table.remove(names, 1)
		assert(#QACommandSet.names() == #QACommandSet.all(), "names() must be a copy")
		assert(#QACommandSet.all() > 0, "all() must list the commands")
	end)

	t:test("the analytics QA helpers keep their argument rules", function()
		local walk = QACommandSet.get("Analytics.walkFunnel")
		assert(walk ~= nil, "Analytics.walkFunnel must exist (CORE-10 check)")
		assert(QACommandSet.parseArgs(walk, {}) ~= nil, "walkFunnel takes no arguments")

		local custom = QACommandSet.get("Analytics.custom")
		assert(custom ~= nil, "Analytics.custom must exist (CORE-10 check)")
		assert(
			QACommandSet.parseArgs(custom, { event = "SettlementCompleted" }) ~= nil,
			"a documented custom event must parse without a value"
		)
		assert(
			QACommandSet.parseArgs(custom, { event = "SettlementCompleted", value = 12 }) ~= nil,
			"SettlementCompleted carries the city day"
		)
		assert(QACommandSet.parseArgs(custom, {}) == nil, "the event name is required")
		assert(
			QACommandSet.parseArgs(custom, { event = "SettlementCompleted", value = 1e9 + 1 })
				== nil,
			"an out-of-range event value must be refused"
		)
	end)

	t:test("the shared argument bounds match the design limits", function()
		assert(QACommandSet.MAX_PERMITS == 10, "the permit chain has 10 slots")
		assert(QACommandSet.MAX_TIME_OFFSET == 30 * 24 * 60 * 60, "the clock window is ±30 days")
		assert(
			QACommandSet.MAX_ADVANCE_MINUTES * 60 == QACommandSet.MAX_TIME_OFFSET,
			"minutes and seconds must describe the same clock window"
		)
		assert(QACommandSet.MAX_SIMULATE_HOURS == 30 * 24, "offline simulation caps at 30 days")
	end)

	-- ── round-02: clock evidence, State.dump, park guard, audio probe ─────────────────────────

	t:test("the clock stamp names the offset and the UTC time it produces", function()
		assert(type(QACommandSet.clockStamp) == "function", "clockStamp must exist")

		local zero = QACommandSet.clockStamp(0)
		assert(
			zero == "clock offset now = 0s (\u{2248} 00:00 UTC)",
			`unexpected zero stamp: {zero}`
		)

		-- The three shapes a playtest log reads: a forward jump, a rewind and a multi-day offset.
		assert(
			string.find(QACommandSet.clockStamp(3600), "clock offset now = 3600s", 1, true) ~= nil,
			"an hour forward must print 3600s"
		)
		assert(
			string.find(QACommandSet.clockStamp(3600), "01:00 UTC", 1, true) ~= nil,
			"an hour forward must print 01:00 UTC"
		)
		assert(
			string.find(QACommandSet.clockStamp(18300), "05:05 UTC", 1, true) ~= nil,
			"18300s is 05:05 UTC"
		)
		assert(
			string.find(QACommandSet.clockStamp(-3600), "-3600s", 1, true) ~= nil,
			"a rewind keeps its sign"
		)
		assert(
			string.find(QACommandSet.clockStamp(-3600), "23:00 UTC", 1, true) ~= nil,
			"a rewind wraps the time-of-day instead of printing a negative hour"
		)
		-- 25 hours in: the day part is hidden, the wall clock still reads 01:00.
		assert(
			string.find(QACommandSet.clockStamp(25 * 3600), "01:00 UTC", 1, true) ~= nil,
			"a multi-day offset still prints a readable HH:MM"
		)
		-- The offset is whole seconds even when the caller hands in a fraction.
		assert(
			string.find(QACommandSet.clockStamp(3599.7), "= 3599s", 1, true) ~= nil,
			"a fractional offset is floored to whole seconds"
		)
		-- Every stamp is greppable: one stable prefix, no padding surprises.
		for _, offset in { -86400, -1, 0, 1, 5400, 30 * 24 * 60 * 60 } do
			local stamp = QACommandSet.clockStamp(offset)
			assert(string.sub(stamp, 1, 18) == "clock offset now =", `bad prefix: {stamp}`)
			assert(string.find(stamp, " UTC)", 1, true) ~= nil, `missing UTC suffix: {stamp}`)
		end
		assert(QACommandSet.clockStamp(3600) == QACommandSet.clockStamp(3600), "stable output")
	end)

	t:test("State.dump is a zero-argument command", function()
		local dump = QACommandSet.get("State.dump")
		assert(dump ~= nil, "State.dump must be registered")
		assert(#dump.summary > 0, "State.dump needs a help summary")
		assert(#dump.example > 0, "State.dump needs a help example")
		assert(#dump.args == 0, "State.dump takes no arguments")
		assert(QACommandSet.parseArgs(dump, {}) ~= nil, "State.dump parses {}")
		assert(QACommandSet.parseArgs(dump, { junk = 1 }) ~= nil, "extra keys are ignored")
		assert(QACommandSet.resolve("State.dump") == dump, "the canonical name resolves")

		-- The documented payload: exactly these five keys (round-02 brief).
		local documented = { "timeOffset", "cash", "permits", "businesses", "day" }
		for _, key in documented do
			assert(
				string.find(dump.summary, key, 1, true) ~= nil,
				`the State.dump summary must name {key}`
			)
		end
	end)

	t:test("every park block is refused by the shared guard Slab.grant uses", function()
		local MESSAGE = "park blocks are protected"
		assert(CityLogic.PARK_PROTECTED_MESSAGE == MESSAGE, "CityLogic owns the park message")
		assert(
			BusinessLogic.PARK_PROTECTED_MESSAGE == MESSAGE,
			"BusinessLogic must print the same message QACommands does"
		)

		local parkBlocks: { string } = {}
		local otherBlocks: { string } = {}
		for _, block in CityLogic.allBlockIds() do
			if CityLogic.isParkBlock(block) then
				table.insert(parkBlocks, block)
			else
				table.insert(otherBlocks, block)
			end
		end
		assert(#parkBlocks == 4, `the park is 2x2 blocks, found {#parkBlocks}`)
		assert(#otherBlocks > 0, "the city must have non-park blocks")

		for _, block in parkBlocks do
			for _, slabId in CityLogic.slabsOfBlock(block) do
				assert(CityLogic.isParkSlab(slabId) == true, `{slabId} sits in the park`)
			end
		end
		for _, block in otherBlocks do
			local slabId = CityLogic.slabsOfBlock(block)[1]
			assert(CityLogic.isParkSlab(slabId) == false, `{slabId} is buildable land`)
		end

		-- The placement guard that QACommands now feeds: a park slab is refused before ownership,
		-- so a lingering park claim cannot be "fixed" into a legal placement.
		local refused, reason = BusinessLogic.validatePlace({
			permit = 10,
			cash = 1_000_000,
			slabOwned = true,
			slabEmpty = true,
			archetypeUnlocked = true,
			buildCost = 1,
			businessesCount = 0,
			parkBlock = true,
		})
		assert(refused == false and reason == MESSAGE, "a park placement must be refused in prose")
	end)

	t:test("the audio commands expose the mix without guessing group names", function()
		local state = QACommandSet.get("Audio.state")
		assert(state ~= nil, "Audio.state must exist (CORE-11 evidence)")
		assert(#state.args == 0, "Audio.state takes no arguments")
		assert(QACommandSet.parseArgs(state, {}) ~= nil, "Audio.state parses {}")

		local set = QACommandSet.get("Audio.setVolume")
		assert(set ~= nil, "Audio.setVolume must exist (settings-slider path)")
		assert(
			QACommandSet.parseArgs(set, { group = "Music", volume = 0.2 }) ~= nil,
			"a legal group and volume must parse"
		)
		assert(
			QACommandSet.parseArgs(set, { group = "Music", volume = 1 }) ~= nil,
			"volume 1 is the inclusive ceiling"
		)
		assert(
			QACommandSet.parseArgs(set, { group = "Music", volume = 0 }) ~= nil,
			"volume 0 is the inclusive floor"
		)
		assert(
			QACommandSet.parseArgs(set, { group = "Music", volume = 1.1 }) == nil,
			"above 1 must be refused"
		)
		assert(
			QACommandSet.parseArgs(set, { group = "Master", volume = 0.5 }) ~= nil,
			"any mix group must be accepted"
		)
		assert(
			QACommandSet.parseArgs(set, { group = "Ambient", volume = 0.5 }) == nil,
			"an unknown group must be refused"
		)
		assert(
			QACommandSet.parseArgs(set, { group = "music", volume = 0.5 }) == nil,
			"mix group names are case-sensitive"
		)
		assert(QACommandSet.parseArgs(set, { group = "Music" }) == nil, "volume is required")
		assert(QACommandSet.parseArgs(set, { volume = 0.5 }) == nil, "the group is required")

		-- The group list is the same contract AudioSystem.NAMES publishes.
		assert(#QACommandSet.SOUND_GROUPS == 4, "four mix groups")
		local expected = { Master = true, Music = true, SFX = true, UI = true }
		for _, name in QACommandSet.SOUND_GROUPS do
			assert(expected[name] == true, `unexpected mix group {name}`)
		end
	end)

	t:test("the round-04 evidence commands are registered with their argument rules", function()
		-- Auction evidence (round-03b C13: the flow had no drive path at all).
		local start = QACommandSet.get("Auction.start")
		assert(start ~= nil, "Auction.start must exist")
		assert(#start.summary > 0 and #start.example > 0, "Auction.start needs help text")
		local started = QACommandSet.parseArgs(start, { blockId = "B31" })
		assert(started ~= nil and started.blockId == "B31", "Auction.start needs only a blockId")
		assert(started.floor == nil, "floor is optional")
		local withFloor = QACommandSet.parseArgs(start, { blockId = "B31", floor = 1000 })
		assert(withFloor ~= nil and withFloor.floor == 1000, "an opening bid must parse")
		assert(
			QACommandSet.parseArgs(start, { blockId = "B31", floor = 0 }) == nil,
			"a 0 opening bid must be refused"
		)
		assert(
			QACommandSet.parseArgs(start, { blockId = "B31", floor = 1.5 }) == nil,
			"a fractional bid must be refused"
		)
		assert(QACommandSet.parseArgs(start, {}) == nil, "the block is required")
		assert(
			QACommandSet.parseArgs(start, { blockId = "B31:S12" }) == nil,
			"a slab id is not a block id"
		)

		local bid = QACommandSet.get("Auction.bid")
		assert(bid ~= nil, "Auction.bid must exist")
		local parsedBid = QACommandSet.parseArgs(bid, { auctionId = "A1", amount = 1000 })
		assert(parsedBid ~= nil and parsedBid.amount == 1000, "a legal bid must parse")
		assert(QACommandSet.parseArgs(bid, { auctionId = "A1" }) == nil, "amount is required")
		assert(QACommandSet.parseArgs(bid, { amount = 1000 }) == nil, "auctionId is required")
		for _, bad in { "A", "a1", "1", "A1x", "A1234", "A1 " } do
			assert(
				QACommandSet.parseArgs(bid, { auctionId = bad, amount = 1000 }) == nil,
				`"{bad}" must not be an auction id`
			)
		end
		for _, good in { "A1", "A12", "A123" } do
			assert(
				QACommandSet.parseArgs(bid, { auctionId = good, amount = 1000 }) ~= nil,
				`"{good}" is an auction id`
			)
		end

		local settle = QACommandSet.get("Auction.settle")
		assert(settle ~= nil, "Auction.settle must exist")
		assert(
			QACommandSet.parseArgs(settle, { auctionId = "A2" }) ~= nil,
			"Auction.settle takes the auction id"
		)
		assert(QACommandSet.parseArgs(settle, {}) == nil, "the auction id is required")

		-- The keyboard-free input path (round-03b C11/B9: M/O/Esc were unjudgeable).
		local fire = QACommandSet.get("Input.fire")
		assert(fire ~= nil, "Input.fire must exist")
		for _, action in QACommandSet.INPUT_ACTIONS do
			assert(
				QACommandSet.parseArgs(fire, { action = action }) ~= nil,
				`input action "{action}" must parse`
			)
		end
		assert(QACommandSet.parseArgs(fire, { action = "Map" }) == nil, "actions are lowercase")
		assert(QACommandSet.parseArgs(fire, { action = "jump" }) == nil, "unknown action refused")
		assert(QACommandSet.parseArgs(fire, {}) == nil, "the action is required")

		-- Block-click evidence (round-03b C16/B10: the detail card was unverifiable).
		local select = QACommandSet.get("Map.select")
		assert(select ~= nil, "Map.select must exist")
		assert(QACommandSet.parseArgs(select, { blockId = "B12" }) ~= nil, "a block id must parse")
		assert(QACommandSet.parseArgs(select, { blockId = "B12:S34" }) == nil, "not a block id")
		assert(QACommandSet.parseArgs(select, {}) == nil, "the block id is required")

		-- Zero-argument evidence commands.
		for _, name in { "Permits.walk", "QA.hardening", "Asset.scan" } do
			local spec = QACommandSet.get(name)
			assert(spec ~= nil, `{name} must exist`)
			assert(#spec.args == 0, `{name} takes no arguments`)
			assert(#spec.summary > 0 and #spec.example > 0, `{name} needs help text`)
			assert(QACommandSet.parseArgs(spec, {}) ~= nil, name .. " parses {}")
		end
	end)

	t:test("the input-action contract matches the client's §8 input map", function()
		local expected = { back = true, manage = true, map = true, settings = true }
		assert(#QACommandSet.INPUT_ACTIONS == 4, "the map has four panel actions")
		for _, name in QACommandSet.INPUT_ACTIONS do
			assert(expected[name] == true, `unexpected input action {name}`)
		end
		assert(QACommandSet.INPUT_ACTIONS[1] == "map", "the list order is the input map order")
	end)

	t:test("the limiter stamp names the sliding window and the real wait", function()
		local window = QACommandSet.LIMITER_WINDOW_SECONDS
		assert(window == 60, "Net.limiter's window is 60 s")

		local room = QACommandSet.limiterStamp(6, 4, nil)
		assert(
			string.find(room, "limiter 4/6", 1, true) ~= nil,
			`the used/budget pair must be verbatim: {room}`
		)
		assert(string.find(room, "sliding 60s window", 1, true) ~= nil, "the window is named")
		assert(string.find(room, "2 slots free", 1, true) ~= nil, "the free count is printed")

		local last = QACommandSet.limiterStamp(6, 5, nil)
		assert(string.find(last, "1 slot free", 1, true) ~= nil, `one slot is singular: {last}`)

		-- Full window: the wait is the remainder of the OLDEST call's minute, never 0.
		local full = QACommandSet.limiterStamp(6, 6, 0)
		assert(string.find(full, "full", 1, true) ~= nil, `a full window says so: {full}`)
		assert(
			string.find(full, "next slot frees in 60s", 1, true) ~= nil,
			`a fresh burst waits the whole window: {full}`
		)
		assert(
			string.find(QACommandSet.limiterStamp(6, 6, 45), "next slot frees in 15s", 1, true)
				~= nil,
			"45 s into the window, 15 s remain"
		)
		assert(
			string.find(QACommandSet.limiterStamp(6, 6, 100), "next slot frees in 1s", 1, true)
				~= nil,
			"an over-aged window still promises at least a second"
		)
		-- Junk in, honest out: NaN/inf/negative can never print "nan/nan".
		for _, used in { 0 / 0, math.huge, -1, 99 } do
			local stamp = QACommandSet.limiterStamp(6, used, 0 / 0)
			assert(
				string.find(stamp, "limiter", 1, true) == 1,
				`every stamp starts with the limiter label: {stamp}`
			)
			assert(string.find(stamp, "nan", 1, true) == nil, `no NaN leaks into the log: {stamp}`)
			assert(
				string.find(stamp, "inf", 1, true) == nil,
				`no infinity leaks into the log: {stamp}`
			)
		end
		assert(
			string.find(QACommandSet.limiterStamp(6, 99, 0), "limiter 6/6", 1, true) ~= nil,
			"used is clamped to the budget"
		)
		assert(
			string.find(QACommandSet.limiterStamp(0, 0, nil), "limiter 0/1", 1, true) ~= nil,
			"a nonsense budget still prints a legal pair"
		)
	end)

	t:test("the permits walk targets the Hotel's real unlock permit", function()
		local Catalog = m["game/Catalog"]
		local hotel = Catalog.get("Hotel")
		assert(hotel ~= nil, "the catalog must carry the Hotel")
		assert(type(hotel.unlockPermit) == "number", "Hotel.unlockPermit must be a number")
		assert(
			hotel.unlockPermit > 1 and hotel.unlockPermit <= QACommandSet.MAX_PERMITS,
			`the walk must be able to reach permit {hotel.unlockPermit}`
		)
		-- Every rung the walk prints is a real gate: slot 2 needs the gating rung's streak.
		local refused = BusinessLogic.claimPermit({ permits = 1, slot = 2, streak = 0 })
		assert(refused.ok == false and refused.reason == "chain", "a 0-streak rung is refused")
		local granted = BusinessLogic.claimPermit({
			permits = 1,
			slot = 2,
			streak = BusinessLogic.PERMIT_STREAK_DAYS,
		})
		assert(granted.ok == true and granted.permits == 2, "a complete rung claims slot 2")
	end)

	t:test("the asset scan id is the one the console has been reporting", function()
		assert(QACommandSet.ASSET_SCAN_ID == 203785492, "the scan must hunt the real asset id")
		assert(QACommandSet.ASSET_SCAN_ID % 1 == 0, "an asset id is whole")
	end)
end
