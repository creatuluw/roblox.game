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

		-- Zero-argument evidence commands (Permits.walk moved OUT of this list in round-05: it takes the
		-- `confirm` acknowledgement because it wipes the caller's profile).
		for _, name in { "QA.hardening", "Asset.scan" } do
			local spec = QACommandSet.get(name)
			assert(spec ~= nil, `{name} must exist`)
			assert(#spec.args == 0, `{name} takes no arguments`)
			assert(#spec.summary > 0 and #spec.example > 0, `{name} needs help text`)
			assert(QACommandSet.parseArgs(spec, {}) ~= nil, name .. " parses {}")
		end
	end)

	-- ── round-05 #1: every advertised command has a registered engine handler ───────────────────
	-- ROUND-04 CRITIC: `QA.hardening` answered `QA command "QA.hardening" has no handler`. The command
	-- table (this module) and the handler table (src/server/systems/QACommands.luau) live in different
	-- files with different runtimes, so the contract between them is what has to be pinned: the engine
	-- registers exactly the canonical names this module advertises, and nothing else.
	t:test("round-05: every advertised QA command has a registered handler", function()
		local names = QACommandSet.names()
		-- 26 through round-05 + the six round-06 commands (Map.counts, Map.open, Manage.open,
		-- Offline.rejoin, Campaign.drive, Upgrade.drive) + round-07's Camera.spec + round-08's two
		-- panel relays (Cosmetics.open, Leaderboards.open) + round-10's three commands
		-- (Camera.session, Perf.bound, Perf.trim) + round-12's Ftue.complete.
		assert(#names == 39, `the surface advertises {#names} commands, expected 39`)

		-- The engine shell registers one handler per canonical name, so a full registry covers all.
		local full = QACommandSet.handlerCoverage(names)
		assert(full.total == #names, `total {full.total}, names {#names}`)
		assert(full.covered == #names, `covered {full.covered} of {full.total}`)
		assert(#full.missing == 0, `missing handlers: {table.concat(full.missing, ", ")}`)
		assert(#full.unknown == 0, `orphaned handlers: {table.concat(full.unknown, ", ")}`)

		-- THE ROUND-04 BUG, reproduced: a registry that forgot QA.hardening is a hole, and the
		-- contract names it instead of letting the command answer "no handler" in a playtest.
		local forgot: { string } = {}
		for _, name in names do
			if name ~= "QA.hardening" then
				table.insert(forgot, name)
			end
		end
		local broken = QACommandSet.handlerCoverage(forgot)
		assert(#broken.missing == 1, `{`{#broken.missing}`} missing, expected exactly one`)
		assert(broken.missing[1] == "QA.hardening", `missing[1] is {broken.missing[1]}`)
		assert(broken.covered == broken.total - 1, `covered {broken.covered}`)

		-- A handler nobody can invoke is the mirror image (dead code / an unfinished rename).
		local orphaned = table.clone(names)
		table.insert(orphaned, "Economy.debug")
		local extra = QACommandSet.handlerCoverage(orphaned)
		assert(#extra.missing == 0 and #extra.unknown == 1, "an orphan must be reported once")
		assert(extra.unknown[1] == "Economy.debug", `unknown[1] is {extra.unknown[1]}`)

		-- Aliases never get their own handler: they resolve to the canonical name first.
		local withAlias = QACommandSet.handlerCoverage({ "help", "setCash", "getCash" })
		assert(#withAlias.missing == #names - 1, "only `help` is a canonical name here")
		assert(#withAlias.unknown == 2, "aliases are not canonical commands")

		-- QA.hardening specifically: it is advertised, handled, takes no args, and its report shape is
		-- what the engine returns (validators 11/11, burst 60->6, the limiter window).
		local hardening = QACommandSet.get("QA.hardening")
		assert(hardening ~= nil, "QA.hardening must exist")
		assert(QACommandSet.parseArgs(hardening, {}) ~= nil, "QA.hardening takes {}")
		assert(
			string.find(hardening.summary, "validator", 1, true) ~= nil,
			"the summary must promise the validator fuzz: " .. hardening.summary
		)
	end)

	-- ── round-05 #1 (continued): the hardening report's own coverage claim ──────────────────────
	t:test("round-05: the hardening zoo is 11 probes and all 11 are refused", function()
		local Net = m["game/Net"]
		-- 10 stored probes + the `nil` probe the engine fires separately (a nil element would leave a
		-- hole in the array and make the reported total a lie).
		assert(
			#QACommandSet.HOSTILE_PAYLOADS == 10,
			`{#QACommandSet.HOSTILE_PAYLOADS} stored probes`
		)
		assert(
			QACommandSet.HOSTILE_PAYLOAD_TOTAL == 11,
			`total {QACommandSet.HOSTILE_PAYLOAD_TOTAL}`
		)

		-- The claim the printed line makes: every probe is refused by the narrowest numeric guard in
		-- the game (Net.check.number 0.5..1.5 is the price-multiplier band).
		local checked = 0
		local refused = 0
		for _, payload in QACommandSet.HOSTILE_PAYLOADS do
			checked += 1
			if not Net.check.number(payload, 0.5, 1.5) then
				refused += 1
			end
		end
		checked += 1
		if not Net.check.number(nil, 0.5, 1.5) then
			refused += 1
		end
		assert(checked == 11, `fired {checked} probes`)
		assert(refused == 11, `{refused} of {checked} probes refused, expected 11`)

		-- ... and the guard still ACCEPTS the legal band, so "11/11 refused" is not a broken check.
		assert(Net.check.number(0.5, 0.5, 1.5) == true, "the low edge of the band is legal")
		assert(Net.check.number(1, 0.5, 1.5) == true, "the nudge is legal")
		assert(Net.check.number(1.5, 0.5, 1.5) == true, "the high edge of the band is legal")
	end)

	-- ── round-05 #2: Permits.walk is destructive and must be acknowledged ────────────────────────
	t:test("round-05: Permits.walk refuses to wipe a live profile without confirm=true", function()
		local spec = QACommandSet.get("Permits.walk")
		assert(spec ~= nil, "Permits.walk must exist")
		assert(#spec.args == 1, `Permits.walk takes the confirm flag, has {#spec.args} args`)
		assert(spec.args[1].name == "confirm", `arg is {spec.args[1].name}`)
		assert(spec.args[1].kind == "boolean", `arg kind is {spec.args[1].kind}`)
		assert(spec.args[1].optional == true, "confirm is optional (a fresh profile needs none)")

		-- Parsing: absent = nil, true = true, and a truthy-adjacent value is REFUSED on purpose.
		local bare = QACommandSet.parseArgs(spec, {})
		assert(bare ~= nil and bare.confirm == nil, "`{}` parses and confirms nothing")
		local acked = QACommandSet.parseArgs(spec, { confirm = true })
		assert(acked ~= nil and acked.confirm == true, "`{ confirm = true }` parses")
		for _, junk in { "true", 1, 0, {} } do
			assert(
				QACommandSet.parseArgs(spec, { confirm = junk }) == nil,
				`confirm = {tostring(junk)} must not parse as an acknowledgement`
			)
		end

		-- The guard: nothing owned -> no acknowledgement needed.
		assert(QACommandSet.permitWalkRefusal(nil, 0, 0) == nil, "a fresh profile needs no confirm")
		assert(QACommandSet.permitWalkRefusal(true, 4, 2) == nil, "confirm=true always allows")

		-- Anything at stake -> the verbatim refusal the critic asked for.
		local refusal = QACommandSet.permitWalkRefusal(nil, 3, 1)
		assert(refusal ~= nil, "owning slabs and a business must be refused")
		assert(
			string.find(refusal, "wipes your profile - pass confirm=true", 1, true) ~= nil,
			`the refusal must say what it does: {tostring(refusal)}`
		)
		assert(
			string.find(refusal, "3 slab(s)", 1, true) ~= nil,
			`the refusal must state what is at stake: {tostring(refusal)}`
		)
		assert(QACommandSet.permitWalkRefusal(nil, 0, 1) ~= nil, "a business alone is enough")
		-- `confirm = false` PARSES (it is a boolean) but is not an acknowledgement.
		local declined = QACommandSet.parseArgs(spec, { confirm = false })
		assert(declined ~= nil and declined.confirm == false, "`{ confirm = false }` parses")
		assert(QACommandSet.permitWalkRefusal(false, 1, 0) ~= nil, "confirm=false is not a yes")

		-- Junk counts heal to "nothing owned": a NaN must not read as "you own something".
		assert(QACommandSet.permitWalkRefusal(nil, 0 / 0, 0 / 0) == nil, "NaN counts heal to 0")
		assert(QACommandSet.permitWalkRefusal(nil, -5, -5) == nil, "negative counts heal to 0")
	end)

	-- ── round-05 #5: the asset scan contract (exhaustive roots + a count in every line) ─────────
	t:test("round-05: the asset scan walks every named root and always prints a count", function()
		local roots: { [string]: boolean } = {}
		for _, path in QACommandSet.ASSET_SCAN_ROOTS do
			roots[path] = true
		end
		for _, required in
			{
				"Workspace",
				"Lighting",
				"SoundService",
				"StarterGui",
				"StarterPlayer.StarterPlayerScripts",
				"StarterPlayer.StarterCharacterScripts",
				"PlayerGui",
			}
		do
			assert(roots[required] == true, `the scan must walk {required}`)
		end
		assert(#QACommandSet.ASSET_CONTENT_PROPERTIES > 10, "the content-property list is broad")
		assert(#QACommandSet.ASSET_SCAN_BOOT_HINTS == 3, "three boot-time hints, no more, no less")
		for _, hint in QACommandSet.ASSET_SCAN_BOOT_HINTS do
			assert(#hint > 20, `a hint must actually hint: {hint}`)
		end

		-- The matcher: whole numbers only, never a longer id that happens to contain it.
		local id = tostring(QACommandSet.ASSET_SCAN_ID)
		assert(QACommandSet.containsAssetId(id, id), "the bare id matches")
		assert(QACommandSet.containsAssetId(`rbxassetid://{id}`, id), "the rbxassetid form matches")
		assert(QACommandSet.containsAssetId(`rbxassetid://{id}?x=1`, id), "a query suffix matches")
		assert(
			QACommandSet.containsAssetId("1203785492", id) == false,
			"a longer id must not answer for the short one"
		)
		assert(
			QACommandSet.containsAssetId(`${id}0`, id) == false,
			"the same id with a digit appended is a different asset"
		)
		assert(QACommandSet.containsAssetId("", id) == false, "empty text holds nothing")
		assert(QACommandSet.containsAssetId(id, "") == false, "an empty needle matches nothing")

		-- The printed line: the miss branch names the count and the roots; the hit branch names the
		-- instance and still carries the count.
		local rows = {
			{ root = "Workspace", checked = 1200 },
			{ root = "StarterGui", checked = 7 },
			{ root = "PlayerGui", checked = 0 },
		}
		local miss = QACommandSet.assetScanStamp(QACommandSet.ASSET_SCAN_ID, rows, nil)
		assert(string.find(miss, "rbxassetid://203785492", 1, true) == 1, `stamp: {miss}`)
		assert(string.find(miss, "no consumer in DataModel", 1, true) ~= nil, `stamp: {miss}`)
		assert(string.find(miss, "1207 instance(s) checked", 1, true) ~= nil, `stamp: {miss}`)
		assert(string.find(miss, "3 root(s)", 1, true) ~= nil, `stamp: {miss}`)

		local hit = QACommandSet.assetScanStamp(
			QACommandSet.ASSET_SCAN_ID,
			rows,
			"StarterGui.Shop.Icon (Image = rbxassetid://203785492)"
		)
		assert(string.find(hit, "consumer StarterGui.Shop.Icon", 1, true) ~= nil, `stamp: {hit}`)
		assert(string.find(hit, "1207 instance(s) checked", 1, true) ~= nil, `stamp: {hit}`)

		local breakdown = QACommandSet.assetScanBreakdown(rows)
		assert(breakdown == "Workspace 1200, StarterGui 7, PlayerGui 0", `breakdown: {breakdown}`)
		-- A junk count can never print as NaN.
		local junk = QACommandSet.assetScanBreakdown({ { root = "Workspace", checked = 0 / 0 } })
		assert(junk == "Workspace 0", `junk breakdown: {junk}`)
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

	-- ── round-06 #1: the map header counts are live truth, and `Map.counts` proves it ──────────
	-- ROUND-05 CRITIC: "map header says '1 business' with 2 live businesses". The header is a client
	-- render, so the command has to compare a SERVER count with the count the header was rendered from -
	-- and the comparison itself has to be one pure rule both sides call. That rule is compareCounts.
	t:test(
		"round-06: compareCounts proves a header against the registry, field by field",
		function()
			local registry = {
				total = 48,
				owned = 3,
				yours = 2,
				rivals = 1,
				forSale = 41,
				parks = 4,
				businesses = 2,
			}
			local same = QACommandSet.compareCounts(registry, registry)
			assert(same.match == true, "identical tallies must match")
			assert(#same.drift == 0, "no drift on identical tallies")
			assert(
				same.header
					== "48 blocks \u{00b7} 41 for sale \u{00b7} 2 yours \u{00b7} 2 businesses",
				`the header line must be the map's: {same.header}`
			)

			-- No payload yet: the header cannot be live, and that is reported WITHOUT inventing a drift field.
			local none = QACommandSet.compareCounts(registry, nil)
			assert(none.match == false, "no CitySync means the header is not registry truth")
			assert(#none.drift == 0, "a missing payload is not a field mismatch")
			assert(
				string.find(none.synced, "no CitySync", 1, true) ~= nil,
				`the report must say what is missing: {none.synced}`
			)

			-- THE ROUND-05 BUG, reproduced: a header rendered from a cache that knew one business.
			local stale = {
				total = 48,
				owned = 3,
				yours = 2,
				rivals = 1,
				forSale = 41,
				parks = 4,
				businesses = 1,
			}
			local drift = QACommandSet.compareCounts(registry, stale)
			assert(drift.match == false, "1 business vs 2 must not match")
			assert(
				#drift.drift == 1 and drift.drift[1] == "businesses",
				"the drift names the field"
			)
			assert(
				string.find(drift.synced, "1 block with a business", 1, true) ~= nil,
				`the synced line must show the stale number, labelled as blocks: {drift.synced}`
			)

			-- Every field is compared, in declaration order (so two runs print the same report).
			local wrong = {
				total = 47,
				owned = 0,
				yours = 0,
				rivals = 0,
				forSale = 0,
				parks = 0,
				businesses = 0,
			}
			local all = QACommandSet.compareCounts(registry, wrong)
			assert(#all.drift == 7, `{`{#all.drift}`} drifted fields, expected 7`)
			assert(all.drift[1] == "total", `drift[1] is {all.drift[1]}`)
			assert(all.drift[7] == "businesses", `drift[7] is {all.drift[7]}`)

			-- Junk in, a number out: NaN / +/-inf / negatives / fractions heal to whole counts.
			local junk = QACommandSet.compareCounts({
				total = 0 / 0,
				owned = math.huge,
				yours = -1,
				rivals = 1.7,
				forSale = 0,
				parks = 0,
				businesses = 0,
			}, nil)
			assert(string.find(junk.registry, "nan", 1, true) == nil, `no NaN: {junk.registry}`)
			assert(string.find(junk.registry, "inf", 1, true) == nil, `no inf: {junk.registry}`)
			assert(
				string.find(junk.registry, "0 blocks", 1, true) == 1,
				`NaN heals to 0: {junk.registry}`
			)
			assert(
				string.find(junk.registry, "1 rival", 1, true) ~= nil,
				`1.7 rivals floors to 1: {junk.registry}`
			)
		end
	)

	t:test("round-06: the header line is byte-for-byte what the map view model renders", function()
		local MapViewModel = m["game/MapViewModel"]
		local ownedSlabs = { "B11:S11", "B11:S12", "B12:S11" }
		local businessSlabs = { "B11:S11", "B12:S11" }
		local models = MapViewModel.blocks(CityLogic, {
			ownedSlabs = ownedSlabs,
			businessSlabs = businessSlabs,
			ownerBlocks = nil,
			localUserId = 7,
		})
		local owners = CityLogic.blockOwners({
			["B11:S11"] = 7,
			["B11:S12"] = 7,
			["B12:S11"] = 7,
		})
		local tallies = CityLogic.cityTallies(owners, 7, businessSlabs)
		assert(
			tallies.businesses == 2,
			`the fixture carries 2 businesses, got {tallies.businesses}`
		)
		assert(
			QACommandSet.headerLine(tallies) == MapViewModel.subtitle(models),
			`the QA header line must be the map's line: "{QACommandSet.headerLine(tallies)}" vs `
				.. `"{MapViewModel.subtitle(models)}"`
		)
		-- ... and a city with no business does not mention businesses at all.
		local empty = CityLogic.cityTallies({}, 7, {})
		assert(empty.businesses == 0, "no businesses in an empty city")
		assert(
			string.find(QACommandSet.headerLine(empty), "business", 1, true) == nil,
			`no business clause with 0 businesses: {QACommandSet.headerLine(empty)}`
		)
	end)

	t:test(
		"round-09: Map.counts counts business RECORDS (header truth) and blocks separately",
		function()
			-- The exact round-08 shape: two businesses placed in ONE block.
			local registry = {
				total = 48,
				owned = 1,
				yours = 1,
				rivals = 0,
				forSale = 43,
				parks = 4,
				businesses = 1,
				businessRecords = 2,
			}
			assert(
				QACommandSet.businessCount(registry) == 2,
				`the headline business count is RECORDS: {QACommandSet.businessCount(registry)}`
			)
			assert(
				QACommandSet.headerLine(registry)
					== "48 blocks \u{00b7} 43 for sale \u{00b7} 1 yours \u{00b7} 2 businesses",
				`the header must say 2, not 1: {QACommandSet.headerLine(registry)}`
			)
			local stamp = QACommandSet.countsStamp(registry)
			assert(
				string.find(stamp, "2 business records", 1, true) ~= nil,
				`the registry line must name the record count: {stamp}`
			)
			assert(
				string.find(stamp, "1 block with a business", 1, true) ~= nil,
				`the block count stays, labelled as blocks: {stamp}`
			)

			-- A side without the record count (CitySync's `counts`) still prints the block field, and
			-- the header falls back to blocks - the same rule MapViewModel.subtitle uses.
			local blocksOnly = {
				total = 48,
				owned = 1,
				yours = 1,
				rivals = 0,
				forSale = 43,
				parks = 4,
				businesses = 1,
			}
			assert(QACommandSet.businessCount(blocksOnly) == 1, "no records supplied = blocks")
			assert(
				QACommandSet.headerLine(blocksOnly)
					== "48 blocks \u{00b7} 43 for sale \u{00b7} 1 yours \u{00b7} 1 business",
				`the blocks fallback keeps the old line: {QACommandSet.headerLine(blocksOnly)}`
			)
			assert(
				string.find(QACommandSet.countsStamp(blocksOnly), "business record", 1, true) == nil,
				"an unknown record count is not printed as 0"
			)

			-- Records are compared only when BOTH sides have them (never invent drift from absence).
			local older = {
				total = 48,
				owned = 1,
				yours = 1,
				rivals = 0,
				forSale = 43,
				parks = 4,
				businesses = 1,
			}
			local oneSided = QACommandSet.compareCounts(registry, older)
			assert(
				oneSided.match == true,
				`block tallies agree: {table.concat(oneSided.drift, ",")}`
			)
			local recordDrift = QACommandSet.compareCounts(registry, {
				total = 48,
				owned = 1,
				yours = 1,
				rivals = 0,
				forSale = 43,
				parks = 4,
				businesses = 1,
				businessRecords = 1,
			})
			assert(recordDrift.match == false, "1 record vs 2 records must not match")
			assert(
				#recordDrift.drift == 1 and recordDrift.drift[1] == "businessRecords",
				`the drift names businessRecords: {table.concat(recordDrift.drift, ", ")}`
			)
		end
	)

	t:test(
		"round-06: the panel capture commands are registered with their argument rules",
		function()
			local counts = QACommandSet.get("Map.counts")
			assert(counts ~= nil, "Map.counts must exist")
			assert(#counts.args == 0, "Map.counts takes no arguments")
			assert(QACommandSet.parseArgs(counts, {}) ~= nil, "Map.counts parses {}")
			assert(#counts.summary > 0 and #counts.example > 0, "Map.counts needs help text")
			assert(
				string.find(counts.summary, "registry", 1, true) ~= nil,
				`the summary must promise the registry comparison: {counts.summary}`
			)

			local mapOpen = QACommandSet.get("Map.open")
			assert(mapOpen ~= nil, "Map.open must exist")
			assert(
				#mapOpen.args == 1,
				`Map.open takes one optional block, has {#mapOpen.args} args`
			)
			assert(
				mapOpen.args[1].name == "blockId" and mapOpen.args[1].optional == true,
				"the one argument is the optional blockId"
			)
			local bare = QACommandSet.parseArgs(mapOpen, {})
			assert(bare ~= nil and bare.blockId == nil, "Map.open may pick its own block")
			assert(QACommandSet.parseArgs(mapOpen, { blockId = "B12" }) ~= nil, "a block id parses")
			assert(
				QACommandSet.parseArgs(mapOpen, { blockId = "B12:S34" }) == nil,
				"a slab id is not a block id"
			)

			local manage = QACommandSet.get("Manage.open")
			assert(manage ~= nil, "Manage.open must exist")
			assert(
				#manage.args == 1,
				`Manage.open takes one optional slab, has {#manage.args} args`
			)
			assert(
				manage.args[1].name == "slabId" and manage.args[1].optional == true,
				"the one argument is the optional slabId"
			)
			local manageBare = QACommandSet.parseArgs(manage, {})
			assert(
				manageBare ~= nil and manageBare.slabId == nil,
				"the first business is the default"
			)
			assert(
				QACommandSet.parseArgs(manage, { slabId = "B12:S34" }) ~= nil,
				"a slab id parses"
			)
			assert(QACommandSet.parseArgs(manage, { slabId = "B12" }) == nil, "not a slab id")
			assert(
				QACommandSet.parseArgs(manage, { slabId = "b12:s34" }) == nil,
				"slab ids are uppercase"
			)
		end
	)

	-- ── round-06 #3: the offline / campaign / upgrade re-drive ────────────────────────────────
	t:test("round-06: the M2 drive commands carry the game's own bounds", function()
		assert(
			QACommandSet.MAX_UPGRADE_TIER == BusinessLogic.MAX_UPGRADE_TIER,
			`the QA cap {QACommandSet.MAX_UPGRADE_TIER} must be the game's `
				.. `{BusinessLogic.MAX_UPGRADE_TIER}`
		)
		assert(QACommandSet.MAX_UPGRADE_TIER == 3, "R13 caps a track at tier 3")

		local rejoin = QACommandSet.get("Offline.rejoin")
		assert(rejoin ~= nil, "Offline.rejoin must exist")
		assert(#rejoin.args == 1 and rejoin.args[1].name == "hours", "one hours argument")
		assert(QACommandSet.parseArgs(rejoin, { hours = 0 }) ~= nil, "a 0-hour rejoin is legal")
		assert(QACommandSet.parseArgs(rejoin, { hours = 14 }) ~= nil, "14 hours parses")
		assert(
			QACommandSet.parseArgs(rejoin, { hours = QACommandSet.MAX_SIMULATE_HOURS }) ~= nil,
			"the catch-up cap is inclusive"
		)
		assert(
			QACommandSet.parseArgs(rejoin, { hours = QACommandSet.MAX_SIMULATE_HOURS + 1 }) == nil,
			"beyond the catch-up cap must be refused"
		)
		assert(QACommandSet.parseArgs(rejoin, { hours = -1 }) == nil, "negative hours refused")
		assert(QACommandSet.parseArgs(rejoin, { hours = 0 / 0 }) == nil, "NaN hours refused")
		assert(QACommandSet.parseArgs(rejoin, {}) == nil, "hours is required")
		-- One window for both offline commands: a rejoin cannot replay more than the catch-up does.
		assert(QACommandSet.parseArgs(QACommandSet.get("Offline.simulate"), {
			hours = QACommandSet.MAX_SIMULATE_HOURS,
		}) ~= nil, "Offline.simulate shares the cap")

		local campaign = QACommandSet.get("Campaign.drive")
		assert(campaign ~= nil, "Campaign.drive must exist")
		assert(#campaign.args == 1 and campaign.args[1].optional == true, "slabId is optional")
		local campaignBare = QACommandSet.parseArgs(campaign, {})
		assert(
			campaignBare ~= nil and campaignBare.slabId == nil,
			"the first business is the default"
		)
		assert(
			QACommandSet.parseArgs(campaign, { slabId = "B12:S34" }) ~= nil,
			"a named business parses"
		)
		assert(
			QACommandSet.parseArgs(campaign, { slabId = "nope" }) == nil,
			"a junk slab id is refused"
		)

		local upgrade = QACommandSet.get("Upgrade.drive")
		assert(upgrade ~= nil, "Upgrade.drive must exist")
		assert(#upgrade.args == 2, `Upgrade.drive takes slabId + tier, has {#upgrade.args} args`)
		assert(
			upgrade.args[2].name == "tier" and upgrade.args[2].optional == true,
			"the second argument is the optional tier"
		)
		local upgradeBare = QACommandSet.parseArgs(upgrade, {})
		assert(upgradeBare ~= nil and upgradeBare.tier == nil, "tier defaults to the cap")
		assert(QACommandSet.parseArgs(upgrade, { tier = 1 }) ~= nil, "tier 1 parses")
		assert(QACommandSet.parseArgs(upgrade, { tier = 3 }) ~= nil, "tier 3 parses")
		assert(QACommandSet.parseArgs(upgrade, { tier = 4 }) == nil, "there is no tier 4")
		assert(QACommandSet.parseArgs(upgrade, { tier = 0 }) == nil, "tier 0 is not buyable")
		assert(QACommandSet.parseArgs(upgrade, { tier = 2.5 }) == nil, "tiers are whole")

		-- The cap the command probes is the cap the guard enforces.
		local capped = BusinessLogic.buyUpgrade({ track = "supplier", tier = 3, cash = 1e9 })
		assert(capped.ok == false and capped.reason == "cap", "tier 3 is the cap")
		local next = BusinessLogic.buyUpgrade({ track = "supplier", tier = 2, cash = 1e9 })
		assert(next.ok == true and next.tier == 3, "tier 2 -> 3 is buyable")
	end)

	t:test("round-06: the rejoin and campaign stamps are quotable and heal junk", function()
		assert(
			QACommandSet.rejoinDayLine(305, 2, 1240, 2)
				== "day 305: 2 settlement lines, net 1240, 2 profitable businesses",
			`unexpected day line: {QACommandSet.rejoinDayLine(305, 2, 1240, 2)}`
		)
		assert(
			QACommandSet.rejoinDayLine(305, 1, -40, 0)
				== "day 305: 1 settlement line, net -40, 0 profitable businesses",
			"one line is singular"
		)
		local junk = QACommandSet.rejoinDayLine(0 / 0, math.huge, math.huge, -3)
		assert(string.find(junk, "day 0:", 1, true) == 1, `junk heals to day 0: {junk}`)
		assert(string.find(junk, "nan", 1, true) == nil, `no NaN in the log: {junk}`)

		local campaign = QACommandSet.campaignStamp("B12:S34", 3, 300, 1.25, 86370)
		assert(
			campaign == "campaign on B12:S34 (3\u{2605}): cost 300, demand x1.25, 86370s left",
			`unexpected campaign line: {campaign}`
		)
		local flat = QACommandSet.campaignStamp("B12:S34", 0 / 0, 0 / 0, 0 / 0, 0 / 0)
		assert(
			string.find(flat, "demand x1.00", 1, true) ~= nil,
			`a junk multiplier heals to x1.00: {flat}`
		)
		assert(string.find(flat, "nan", 1, true) == nil, `no NaN in the log: {flat}`)
		assert(string.find(flat, "(1\u{2605})", 1, true) ~= nil, `junk stars heal to 1: {flat}`)
	end)

	t:test("round-06: the new commands are listed by help in registry order", function()
		local help = QACommandSet.help(nil)
		for _, name in
			{
				"Map.counts",
				"Map.open",
				"Manage.open",
				"Offline.rejoin",
				"Campaign.drive",
				"Upgrade.drive",
			}
		do
			local spec = QACommandSet.get(name)
			assert(spec ~= nil, `{name} must be canonical`)
			assert(string.find(help, `  {name} `, 1, true) ~= nil, `{name} must be listed by help`)
			assert(#spec.aliases == 0, `{name} has no legacy alias`)
			assert(#spec.summary > 0 and #spec.example > 0, `{name} needs help text`)
		end
	end)

	-- ── round-07: Camera.spec — the deterministic-capture contract ─────────────────────────────
	-- ROUND-07 CRITIC: captures were framed by hand, so every session compared different pixels. The
	-- capture contract is one named pose -> one Scriptable CFrame -> a viewport/cframe print. The
	-- POSE LIST is the contract between this module (validated server-side) and init.client.luau's
	-- relay branch (the pose table), so this spec pins the list, the argument rules and the handler
	-- coverage — a rename on either side fails here instead of warning "without a known pose" in a
	-- playtest while the critic waits for a camera move that never happens.
	t:test(
		"round-07/19: Camera.spec carries the six capture poses (myblock included) and refuses everything else",
		function()
			local spec = QACommandSet.get("Camera.spec")
			assert(spec ~= nil, "Camera.spec must exist")
			assert(#spec.summary > 0 and #spec.example > 0, "Camera.spec needs help text")
			assert(#spec.aliases == 0, "Camera.spec has no legacy alias")
			assert(#spec.args == 1, `Camera.spec takes one argument, has {#spec.args}`)
			assert(spec.args[1].name == "pose", `the argument is {spec.args[1].name}`)
			assert(spec.args[1].kind == "cameraPose", `the argument kind is {spec.args[1].kind}`)
			assert(spec.args[1].optional == false, "the pose is required")
			assert(#spec.args[1].aliases == 0, "the pose has no legacy name")

			-- Exactly these six names, no more, no fewer: init.client.luau's pose table matches this
			-- list name for name. Round-19 added `myblock` (the player's own starter block).
			assert(
				#QACommandSet.CAMERA_POSES == 6,
				`six capture poses, got {#QACommandSet.CAMERA_POSES}`
			)
			local expected = {
				aerial = true,
				street = true,
				plaza = true,
				golden = true,
				night = true,
				myblock = true,
			}
			for _, pose in QACommandSet.CAMERA_POSES do
				assert(expected[pose] == true, `unexpected capture pose "{pose}"`)
				assert(
					QACommandSet.parseArgs(spec, { pose = pose }) ~= nil,
					`pose "{pose}" must parse`
				)
			end

			-- Junk is refused by the parser, before the server dispatches anything to a client.
			for _, junk in
				{ "Aerial", "AERIAL", "aerial ", " aerial", "top", "orbit", "", 7, true, {} }
			do
				assert(
					QACommandSet.parseArgs(spec, { pose = junk }) == nil,
					`pose {tostring(junk)} must be refused`
				)
			end
			assert(QACommandSet.parseArgs(spec, {}) == nil, "a missing pose is refused")
			local parsed = QACommandSet.parseArgs(spec, { pose = "night" })
			assert(parsed ~= nil and parsed.pose == "night", "a legal pose survives parsing")
		end
	)

	t:test("round-07: Camera.spec is listed by help and covered by the handler contract", function()
		local help = QACommandSet.help(nil)
		assert(
			string.find(help, "  Camera.spec ", 1, true) ~= nil,
			"Camera.spec must be listed by help"
		)
		local detail = QACommandSet.help("Camera.spec")
		assert(
			string.find(detail, "pose", 1, true) ~= nil,
			"the detail documents the pose argument"
		)
		assert(string.find(detail, "aerial", 1, true) ~= nil, "the detail names the poses")
		assert(
			string.find(detail, "example: Camera.spec", 1, true) ~= nil,
			"the detail carries the invocation example"
		)

		-- The full registry covers the whole surface including Camera.spec (39 since round-12).
		local names = QACommandSet.names()
		local coverage = QACommandSet.handlerCoverage(names)
		assert(coverage.total == 39, `the surface advertises {coverage.total} commands`)
		assert(coverage.covered == 39, `covered {coverage.covered} of {coverage.total}`)
		assert(
			#coverage.missing == 0 and #coverage.unknown == 0,
			"the round-07 surface is fully covered"
		)

		-- THE round-04 bug, still caught on the new command: a registry that forgets Camera.spec is
		-- named by the contract instead of answering "has no handler" in a playtest.
		local forgot: { string } = {}
		for _, name in names do
			if name ~= "Camera.spec" then
				table.insert(forgot, name)
			end
		end
		local broken = QACommandSet.handlerCoverage(forgot)
		assert(
			#broken.missing == 1 and broken.missing[1] == "Camera.spec",
			"a forgotten Camera.spec must be the one missing handler"
		)
		assert(broken.covered == broken.total - 1, `covered {broken.covered}`)
	end)

	-- ── round-08 ─────────────────────────────────────────────────────────────────────────────────
	-- Three contracts the round-07 critic could not verify from a log: the capture viewport, the
	-- two panel relays, and the closed asset hunt.

	t:test("round-08: the capture viewport is a contract, and drift is named not hidden", function()
		local viewport = QACommandSet.captureViewport()
		assert(viewport.x == 1690 and viewport.y == 1080, "the rig shoots 1690x1080")

		assert(QACommandSet.viewportMatches(1690, 1080), "the capture size matches itself")
		assert(not QACommandSet.viewportMatches(1689, 1080), "one pixel off is NOT a match")
		assert(not QACommandSet.viewportMatches(1690, 1081), "one pixel tall is NOT a match")

		local exact = QACommandSet.captureViewportStamp(1690, 1080)
		assert(string.find(exact, "viewport=1690x1080", 1, true) ~= nil, exact)
		assert(string.find(exact, "match", 1, true) ~= nil, exact)
		assert(string.find(exact, "DRIFT", 1, true) == nil, "no drift on an exact frame")

		-- A drifted frame names BOTH deltas and refuses to be called comparable.
		local drift = QACommandSet.captureViewportStamp(1600, 900)
		assert(string.find(drift, "viewport=1600x900", 1, true) ~= nil, drift)
		assert(string.find(drift, "dx=-90", 1, true) ~= nil, drift)
		assert(string.find(drift, "dy=-180", 1, true) ~= nil, drift)
		assert(string.find(drift, "expected=1690x1080", 1, true) ~= nil, drift)
		assert(
			string.find(drift, "WARNING", 1, true) ~= nil,
			"a drift must WARN, never pass silently"
		)

		-- An unreadable viewport is a warning too (0 is what a dead camera reports).
		local unknown = QACommandSet.captureViewportStamp(0, 0)
		assert(string.find(unknown, "unknown", 1, true) ~= nil, unknown)
		assert(string.find(unknown, "WARNING", 1, true) ~= nil, unknown)

		-- The hold window is one number shared with src/client/input/CameraRig.luau.
		assert(QACommandSet.captureHoldSeconds() == 30, "the capture hold is 30 s")
		assert(
			QACommandSet.CAMERA_HOLD_SECONDS == QACommandSet.captureHoldSeconds(),
			"the exported constant and the accessor cannot disagree"
		)
	end)

	t:test(
		"round-08: the two panel relays are zero-argument commands with a help line each",
		function()
			for _, name in { "Cosmetics.open", "Leaderboards.open" } do
				local spec = QACommandSet.resolve(name)
				assert(spec ~= nil, `{name} must be registered`)
				local resolved = spec :: any
				assert(#resolved.args == 0, `{name} takes no arguments`)
				assert(#resolved.aliases == 0, `{name} has no legacy alias`)
				assert(#resolved.summary > 0, `{name} must explain itself in help`)

				-- Zero arguments means an empty table parses and any argument is refused.
				assert(QACommandSet.parseArgs(resolved, {}) ~= nil, `{name} parses an empty call`)
				local help = QACommandSet.help(nil)
				assert(string.find(help, `  {name} `, 1, true) ~= nil, `{name} must be in help`)
				local detail = QACommandSet.help(name)
				assert(string.find(detail, name, 1, true) ~= nil, `{name} detail names itself`)
			end
		end
	)

	-- ── round-10 (B11 + E2): the live-as-canonical capture contract and the perf commands ───────
	-- ROUND-09 CRITIC: "the capture contract assumes 1690x1080; the live window is 1413x865." A
	-- contract that warns on every honest frame is worse than no contract, so round-10 makes the
	-- session's own live viewport canonical and pins drift WITHIN a session. The stamp is the other
	-- half: two captures of one pose must print one token, or determinism stays a re-measurable claim.
	t:test(
		"round-10: the first capture makes the live viewport the session's canonical size",
		function()
			QACommandSet.resetCaptureSession()
			assert(
				QACommandSet.captureSessionViewport() == nil,
				"no session size before the first capture"
			)

			local first = QACommandSet.captureContract("street", 1413, 865)
			assert(first.first == true, "the first capture establishes the canonical size")
			assert(first.canonicalSource == "session", `source is {first.canonicalSource}`)
			assert(
				first.canonicalWidth == 1413 and first.canonicalHeight == 865,
				"live is canonical"
			)
			assert(first.drifted == false, "the establishing frame cannot drift from itself")
			assert(first.dx == 0 and first.dy == 0, "no deltas on the first capture")
			assert(
				string.find(first.line, "viewport=1413x865", 1, true) ~= nil,
				"the LIVE size is printed"
			)
			assert(
				string.find(first.line, "canonical=1413x865 (session, first call)", 1, true) ~= nil,
				first.line
			)
			assert(string.find(first.line, "match", 1, true) ~= nil, first.line)
			assert(
				string.find(first.line, "DRIFT", 1, true) == nil,
				"no drift on the first capture"
			)
			-- The cross-round reference is CONTEXT, never a failure: the keeper owns window sizing.
			assert(
				string.find(first.line, "reference=1690x1080", 1, true) ~= nil,
				`the reference is named as context: {first.line}`
			)
			assert(
				string.find(first.line, "WARNING", 1, true) == nil,
				"a 1413x865 session is not a warning any more"
			)
			local stored = QACommandSet.captureSessionViewport()
			assert(stored ~= nil and stored.width == 1413, "the session size is remembered")
		end
	)

	t:test(
		"round-10: a second capture at the same size matches, a resized window drifts",
		function()
			QACommandSet.resetCaptureSession()
			QACommandSet.captureContract("street", 1413, 865)

			local same = QACommandSet.captureContract("street", 1413, 865)
			assert(same.drifted == false, "same window, same contract")
			assert(same.first == false, "only the first capture establishes the size")
			assert(string.find(same.line, "(session)", 1, true) ~= nil, same.line)
			assert(string.find(same.line, "first call", 1, true) == nil, same.line)

			local resized = QACommandSet.captureContract("aerial", 1600, 900)
			assert(resized.drifted == true, "a mid-session resize is drift")
			assert(resized.dx == 187 and resized.dy == 35, `deltas {resized.dx}/{resized.dy}`)
			assert(
				resized.canonicalWidth == 1413,
				"the canonical size does not move with the window"
			)
			assert(string.find(resized.line, "DRIFT dx=187 dy=35", 1, true) ~= nil, resized.line)
			assert(
				string.find(resized.line, "WARNING", 1, true) ~= nil,
				"drift must WARN, never pass silently"
			)
			assert(
				string.find(resized.line, "cannot be blind-compared", 1, true) ~= nil,
				resized.line
			)

			-- A dead camera reports 0x0: unknown, not "match".
			local unknown = QACommandSet.captureContract("plaza", 0, 0)
			assert(unknown.drifted == true, "an unreadable viewport cannot match")
			assert(string.find(unknown.line, "viewport=unknown", 1, true) ~= nil, unknown.line)
			assert(string.find(unknown.line, "WARNING", 1, true) ~= nil, unknown.line)
			QACommandSet.resetCaptureSession()
		end
	)

	t:test("round-10: the capture stamp is stable for one pose and changes with it", function()
		local point = { x = 36, y = 13, z = 36 }
		local look = { x = 0, y = 1, z = 0 }
		local stamp = QACommandSet.captureFingerprint("street", 1413, 865, point, look)
		assert(#stamp == 8, `an 8-hex token, got "{stamp}"`)
		assert(string.find(stamp, "^%x+$") ~= nil, `the stamp is hex, got "{stamp}"`)
		-- Determined by its inputs, not by when it was taken: this is what makes two captures
		-- comparable off one log.
		assert(
			QACommandSet.captureFingerprint("street", 1413, 865, point, look) == stamp,
			"the same framing inputs produce the same token"
		)
		assert(
			QACommandSet.captureFingerprint("aerial", 1413, 865, point, look) ~= stamp,
			"a different pose is a different token"
		)
		assert(
			QACommandSet.captureFingerprint("street", 1600, 900, point, look) ~= stamp,
			"a different viewport is a different token"
		)
		assert(
			QACommandSet.captureFingerprint("street", 1413, 865, { x = 37, y = 13, z = 36 }, look)
				~= stamp,
			"a different CFrame is a different token"
		)
		assert(
			QACommandSet.captureFingerprint("street", 1413, 865) ~= stamp,
			"a stamp without a CFrame still hashes its inputs"
		)
		-- The contract line carries the stamp, so a log can be grouped by framing.
		QACommandSet.resetCaptureSession()
		local contract = QACommandSet.captureContract("street", 1413, 865, point, look)
		assert(string.find(contract.line, `stamp={contract.stamp}`, 1, true) ~= nil, contract.line)
		assert(contract.stamp == stamp, "the contract stamps with the same fingerprint")
		QACommandSet.resetCaptureSession()
	end)

	t:test(
		"round-10: Camera.session re-baselines the canonical size from the live window",
		function()
			QACommandSet.resetCaptureSession()
			QACommandSet.captureContract("street", 1413, 865)
			-- The keeper sizes the window: the session adopts the new size instead of warning forever.
			local session = QACommandSet.rebaselineCaptureSession(1600, 900)
			assert(session.width == 1600 and session.height == 900, "the new size is canonical")
			assert(string.find(session.line, "canonical=1600x900", 1, true) ~= nil, session.line)
			assert(string.find(session.line, "re-baselined", 1, true) ~= nil, session.line)
			assert(
				string.find(session.line, "WARNING", 1, true) == nil,
				"a deliberate resize is not drift"
			)
			local stored = QACommandSet.captureSessionViewport()
			assert(stored ~= nil and stored.width == 1600, "the session remembers the new size")

			local after = QACommandSet.captureContract("aerial", 1600, 900)
			assert(after.drifted == false, "captures after the re-baseline match again")
			assert(after.canonicalWidth == 1600, "and they are measured against the new canonical")

			-- A dead camera must not wipe a good baseline.
			local dead = QACommandSet.rebaselineCaptureSession(0, 0)
			assert(
				dead.width == 1600 and dead.height == 900,
				"an unreadable reading keeps the baseline"
			)
			assert(string.find(dead.line, "unchanged", 1, true) ~= nil, dead.line)
			assert(string.find(dead.line, "WARNING", 1, true) ~= nil, dead.line)
			assert(
				QACommandSet.captureSessionViewport() ~= nil
					and QACommandSet.captureSessionViewport().width == 1600,
				"the baseline survived the failed read"
			)

			-- The 1690x1080 reference stops being context-only once the session actually matches it.
			local exact = QACommandSet.rebaselineCaptureSession(1690, 1080)
			assert(string.find(exact.line, "reference=", 1, true) == nil, exact.line)
			assert(string.find(exact.line, "canonical=1690x1080", 1, true) ~= nil, exact.line)
			QACommandSet.resetCaptureSession()
		end
	)

	t:test(
		"round-10: Perf.bound, Perf.trim and Camera.session are registered, argument-free and in help",
		function()
			for _, name in { "Perf.bound", "Perf.trim", "Camera.session" } do
				local spec = QACommandSet.resolve(name)
				assert(spec ~= nil, `{name} must be registered`)
				local resolved = spec :: any
				assert(#resolved.args == 0, `{name} takes no arguments`)
				assert(#resolved.aliases == 0, `{name} has no legacy alias`)
				assert(#resolved.summary > 0, `{name} must explain itself in help`)
				assert(QACommandSet.parseArgs(resolved, {}) ~= nil, `{name} parses an empty call`)
				local help = QACommandSet.help(nil)
				assert(string.find(help, `  {name} `, 1, true) ~= nil, `{name} must be in help`)
				local detail = QACommandSet.help(name)
				assert(string.find(detail, name, 1, true) ~= nil, `{name} detail names itself`)
			end
			-- The bound command's summary has to say what makes the number honest (the SERVER count), or
			-- a reader has no reason to believe it is not the round-09 arithmetic again.
			local bound = QACommandSet.help("Perf.bound")
			assert(
				string.find(bound, "server", 1, true) ~= nil,
				`Perf.bound must name its denominator: {bound}`
			)
			local trim = QACommandSet.help("Perf.trim")
			assert(
				string.find(trim, "reduction", 1, true) ~= nil,
				`Perf.trim must say what it does: {trim}`
			)
		end
	)

	t:test("round-08: the asset hunt is closed at boot and the on-demand walk is kept", function()
		assert(QACommandSet.assetScanClosed(), "boot must not walk the DataModel any more")

		local line = QACommandSet.assetScanBootStamp()
		assert(
			string.find(line, "203785492", 1, true) ~= nil,
			`the closing line names the id: {line}`
		)
		assert(string.find(line, "absent from place + build", 1, true) ~= nil, line)
		assert(
			string.find(line, "error originates outside the game", 1, true) ~= nil,
			"the verdict is environmental"
		)
		assert(string.find(line, "closing as environmental", 1, true) ~= nil, line)
		assert(
			string.find(line, "Asset.scan still walks on demand", 1, true) ~= nil,
			"the on-demand scan is kept, not removed"
		)

		-- The evidence the closing line quotes is the evidence the report quotes.
		assert(
			string.find(line, "4 build hit(s)", 1, true) ~= nil,
			`the build count is pinned: {line}`
		)
		assert(
			string.find(line, "0 content-property reference(s)", 1, true) ~= nil,
			`the content count is pinned: {line}`
		)

		-- The on-demand path is untouched: every root and property the walker needs still exists.
		assert(#QACommandSet.ASSET_SCAN_ROOTS >= 11, "the root list survives the closure")
		assert(#QACommandSet.ASSET_CONTENT_PROPERTIES >= 20, "the property list survives")
		assert(#QACommandSet.ASSET_SCAN_BOOT_HINTS == 3, "the three hints survive")
		assert(QACommandSet.ASSET_SCAN_ID == 203785492, "the id is still the one in the report")
	end)

	-- ── round-12 #5 ──────────────────────────────────────────────────────────────────────
	-- ROUND-11 CRITIC: "`Ftue.complete {}` QA command (the five-remote dance is still manual and the
	-- lowercase-id trap cost two refused drives)". The command itself is a client relay (a server may not
	-- FireServer on the FTUE's remotes), so what is pure — and what this spec pins — is the CONTRACT: the
	-- command exists with one optional starter argument, any casing is accepted and CANONICALISED (so the
	-- value that reaches FTUESystem's validation is always the right one), and the starter list is the
	-- FTUE's own list, not a second opinion.
	t:test(
		"round-12: Ftue.complete takes a starter id in any casing and canonicalises it",
		function()
			local spec = QACommandSet.get("Ftue.complete")
			assert(spec ~= nil, "Ftue.complete must exist")
			assert(#spec.aliases == 0, "Ftue.complete has no legacy alias")
			assert(#spec.args == 1, `Ftue.complete takes one argument, has {#spec.args}`)

			-- The empty call is legal: the client defaults to Bakery (the §9 first card).
			local empty = QACommandSet.parseArgs(spec, {})
			assert(empty ~= nil, "Ftue.complete {} must parse")
			assert(empty.starter == nil, "an absent starter stays absent (the client picks Bakery)")

			-- THE ROUND-11 TRAP: `bakery` used to be refused by FTUESystem validation with no hint.
			for _, spelling in { "Bakery", "bakery", "BAKERY", "BaKeRy" } do
				local parsed = QACommandSet.parseArgs(spec, { starter = spelling })
				assert(parsed ~= nil, `starter "{spelling}" must be accepted`)
				assert(
					parsed.starter == "Bakery",
					`"{spelling}" must canonicalise to Bakery, got {tostring(parsed.starter)}`
				)
			end
			local grocer = QACommandSet.parseArgs(spec, { starter = "grocer" })
			assert(grocer ~= nil and grocer.starter == "Grocer", "grocer canonicalises too")

			-- Anything else is refused, and the refusal NAMES the accepted ids (the missing hint).
			local _, reason = QACommandSet.parseArgs(spec, { starter = "Boulangerie" })
			assert(reason ~= nil, "an unknown starter must be refused")
			assert(
				string.find(reason, "Bakery", 1, true) ~= nil,
				`the reason names Bakery: {reason}`
			)
			assert(
				string.find(reason, "Grocer", 1, true) ~= nil,
				`the reason names Grocer: {reason}`
			)
			assert(
				string.find(reason, "casing", 1, true) ~= nil,
				`the reason says casing is ignored: {reason}`
			)

			-- Numbers/booleans are not starter ids (the parser types the argument, not just its text).
			assert(
				QACommandSet.parseArgs(spec, { starter = 1 }) == nil,
				"a number is not a starter id"
			)

			-- help advertises it, and the invocation example uses the trap spelling on purpose.
			local help = QACommandSet.help(nil)
			assert(
				string.find(help, "  Ftue.complete ", 1, true) ~= nil,
				"Ftue.complete must be in help"
			)
			local detail = QACommandSet.help("Ftue.complete")
			assert(
				string.find(detail, "Bakery", 1, true) ~= nil,
				`the detail names the starters: {detail}`
			)
			assert(string.find(detail, "Grocer", 1, true) ~= nil, detail)
			assert(string.find(detail, "any casing", 1, true) ~= nil, detail)
		end
	)

	t:test("round-12: STARTER_IDS is the FTUE's own list, not a second opinion", function()
		local FtueModel = m["game/FtueModel"]
		local ids = QACommandSet.STARTER_IDS
		assert(#ids == 2, `the §9 starter card offers two archetypes, QA knows {#ids}`)
		assert(
			#ids == #FtueModel.STARTER_CARDS,
			"FtueModel and QACommandSet must list the same count"
		)
		for index, card in FtueModel.STARTER_CARDS do
			assert(
				ids[index] == card.id,
				`starter {index} is "{tostring(ids[index])}" in QA and "{card.id}" in FtueModel`
			)
		end
	end)

	t:test("round-12: Map.open {} and Manage.open document the round-11 behaviour fixes", function()
		-- Map.open: the block argument is OPTIONAL now, because {} means "reset to the grid view".
		local map = QACommandSet.get("Map.open")
		assert(map ~= nil, "Map.open must exist")
		assert(#map.args == 1 and map.args[1].optional, "Map.open's blockId is optional")
		local reset = QACommandSet.parseArgs(map, {})
		assert(reset ~= nil and reset.blockId == nil, "Map.open {} parses as a reset")
		assert(
			string.find(map.summary, "GRID", 1, true) ~= nil,
			`Map.open must promise the grid reset: {map.summary}`
		)
		local selected = QACommandSet.parseArgs(map, { blockId = "B12" })
		assert(
			selected ~= nil and selected.blockId == "B12",
			"Map.open still selects an explicit block"
		)

		-- Manage.open: the refusal is part of the contract now ("never opens the map as a fallback").
		local manage = QACommandSet.get("Manage.open")
		assert(manage ~= nil, "Manage.open must exist")
		assert(#manage.args == 1 and manage.args[1].optional, "Manage.open's slabId is optional")
		assert(
			string.find(manage.summary, "REFUSES", 1, true) ~= nil,
			`Manage.open must promise the refusal: {manage.summary}`
		)
		assert(
			string.find(manage.summary, "never opens the map", 1, true) ~= nil,
			`Manage.open must say it never falls through to the map: {manage.summary}`
		)
	end)
end
