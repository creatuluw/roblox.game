--!strict
-- tests/leaderboard_logic.spec.luau
-- Headless contract for the PURE half of the leaderboards (ADR-015, GAME_SPEC §5 / §11, LTY-19 +
-- LTY-20).
--
-- src/shared/LeaderboardLogic.luau decides every number the two boards show or write; the engine
-- shells (src/server/systems/LeaderboardSystem.luau moves profiles + OrderedDataStore, the plaza
-- walls and the client panel paint) are Studio-only and verified in a playtest. Because the
-- OrderedDataStore payload IS this module's `writeValue` output, the write path and the render path
-- cannot drift — which is what makes these tests the LTY-19 acceptance evidence.
--
-- What the specs pin down:
--   * LTY-19-AC1 verbatim: 3 businesses and a trailing-7 net sum of +540 -> count 3, avg 18000,
--   * the ADR-015 min-2 floor (a one-business player is absent from the average board only),
--   * the trailing window (an older settled day never leaks into today's average),
--   * x100 integer scaling with floor (not round), negatives legal and ranked,
--   * the top-25 cut, deterministic tie-breaks, and the local row surviving a cut above him,
--   * the 6 s/key write throttle (§4),
--   * the plaza wall view (rows, exact headers, the viewer's line when he is off the wall),
--   * the Studio sample board, flagged so it can never pass as player data.
--
-- Run: `lune run tools/test.luau leon-tycoon`.

return function(t, m)
	local LB = m["game/LeaderboardLogic"]

	local function portfolio(
		userId: number,
		name: string,
		businesses: number,
		nets: { number },
		firstDay: number?
	)
		local lines: { { day: number, net: number } } = {}
		local start = if firstDay ~= nil then firstDay else 1
		for index, net in nets do
			table.insert(lines, { day = start + index - 1, net = net })
		end
		return { userId = userId, name = name, businesses = businesses, lines = lines }
	end

	--- A ledger line per day for `days` days, all carrying the same net.
	local function flatNets(net: number, days: number): { number }
		local nets: { number } = {}
		for day = 1, days do
			nets[day] = net
		end
		return nets
	end

	--- The trailing days of a player who settled `days` days, newest last.
	local function windowOf(days: number): { number }
		local window: { number } = {}
		for day = 1, days do
			window[day] = day
		end
		return window
	end

	local function findRow(rows: { any }, userId: number)
		for _, row in rows do
			if row.userId == userId then
				return row
			end
		end
		return nil
	end

	-- ── LTY-19-AC1 ─────────────────────────────────────────────────────────────────────────────

	t:test("AC1: 3 businesses, trailing-7 net sum 540 -> count 3 and avg 18000", function()
		-- One business per row is not the shape: the AC sums the portfolio's whole window.
		local entries = LB.measure({ portfolio(1, "Leon", 3, { 180, 180, 180 }) }, windowOf(3))
		assert(#entries == 1, "one portfolio -> one entry")
		local entry = entries[1]
		assert(entry.businesses == 3, `businesses {entry.businesses}`)
		assert(entry.windowNet == 540, `window net {entry.windowNet}`)
		assert(LB.countValue(entry.businesses) == 3, "count board == 3")
		local avg = LB.avgValue(entry.windowNet, entry.businesses)
		assert(avg == 18000, `avg {tostring(avg)} != floor(540 / 3 x 100) = 18000`)

		-- And the same numbers through the full snapshot the server actually publishes.
		local snapshot = LB.snapshot(
			{ portfolio(1, "Leon", 3, { 180, 180, 180 }) },
			windowOf(3),
			{ day = 9, revision = 4 }
		)
		assert(snapshot.count.rows[1].value == 3, "count row value")
		assert(snapshot.count.rows[1].label == "3", snapshot.count.rows[1].label)
		assert(snapshot.avg.rows[1].value == 18000, "avg row value")
		assert(snapshot.avg.rows[1].label == "$180", snapshot.avg.rows[1].label)
		assert(snapshot.day == 9 and snapshot.revision == 4, "day/revision passthrough")
	end)

	t:test(
		"ADR-015 floor: a one-business player ranks on count and is absent from the average",
		function()
			local portfolios = {
				portfolio(1, "Solo", 1, { 500 }),
				portfolio(2, "Pair", 2, { 100, 100 }),
			}
			local snapshot = LB.snapshot(portfolios, windowOf(1), {})
			assert(snapshot.count.total == 2, "both players own a business")
			assert(snapshot.avg.total == 1, `avg board total {snapshot.avg.total}`)
			assert(findRow(snapshot.avg.rows, 1) == nil, "the one-business player is absent")
			assert(findRow(snapshot.avg.rows, 2) ~= nil, "the two-business player ranks")
			-- Two businesses netting 100 inside the one-day window -> 50 each -> 5000 scaled.
			assert(snapshot.avg.rows[1].value == 5000, tostring(snapshot.avg.rows[1].value))
			assert(snapshot.avg.rows[1].label == "$50", snapshot.avg.rows[1].label)
			-- Direct guard too, so the filter is tested where it lives.
			assert(LB.avgValue(200, 1) == nil, "min-2 filter in avgValue")
			assert(LB.avgValue(200, 2) == 10000, "avgValue scales x100")
		end
	)

	t:test("trailing window: an older settled day never leaks into today's average", function()
		-- Days 1..8 exist, days 2..8 are the trailing seven: the day-1 loss must be ignored.
		local lines = {
			{ day = 1, net = -9999 },
			{ day = 2, net = 100 },
			{ day = 3, net = 100 },
			{ day = 4, net = 100 },
			{ day = 5, net = 100 },
			{ day = 6, net = 100 },
			{ day = 7, net = 100 },
			{ day = 8, net = 100 },
		}
		local window: { number } = {}
		for day = 2, 8 do
			window[#window + 1] = day
		end
		assert(#window == LB.WINDOW_DAYS, "seven days")
		assert(LB.trailingNetSum(lines, window) == 700, "the day-1 line is outside the window")
		-- A line whose day is in the window still counts, so this is not "ignore everything".
		assert(LB.trailingNetSum(lines, { 1, 2 }) == -9899, "inside-window lines both count")
	end)

	t:test("recentDays: newest N distinct settled days, ascending, tolerant of junk", function()
		local lines = {
			{ day = 3, net = 1 },
			{ day = 1, net = 1 },
			{ day = 2, net = 1 },
			{ day = 9, net = 1 },
			{ day = 2, net = 5 },
			{ day = 0 / 0, net = 1 },
			{ day = 4, net = 1 },
			{ day = 5, net = 1 },
			{ day = 6, net = 1 },
			{ day = 7, net = 1 },
			{ day = 8, net = 1 },
		}
		local days = LB.recentDays(lines, 7)
		assert(#days == 7, `kept {#days} days`)
		assert(days[1] == 3 and days[7] == 9, "the newest seven: days 3..9")
		assert(LB.recentDays({}, 7)[1] == nil, "an empty ledger has no window")
	end)

	t:test("NaN and infinite nets are ignored instead of poisoning a board", function()
		local lines = {
			{ day = 1, net = 100 },
			{ day = 1, net = 0 / 0 },
			{ day = 1, net = math.huge },
			{ day = 1, net = -math.huge },
		}
		assert(LB.trailingNetSum(lines, { 1 }) == 100, "only the finite line counts")
		-- A corrupt value is HEALED to zero rather than hidden: the player keeps his row (a silent
		-- disappearance from the boards would look like a deleted business), and no NaN ever reaches
		-- an OrderedDataStore key.
		assert(LB.avgValue(0 / 0, 3) == 0, "a NaN window value heals to $0")
		assert(LB.avgValue(math.huge, 3) == 0, "an infinite window value heals to $0")
		assert(LB.countValue(0 / 0) == nil, "a NaN business count does not rank")
		assert(LB.countValue(0) == nil, "no businesses, no row")
		assert(LB.avgValue(300, 0 / 0) == nil, "a NaN business count cannot pass the floor")
	end)

	t:test("x100 scaling floors (never rounds up) and keeps negatives legal", function()
		assert(LB.avgValue(100, 3) == 3333, "floor(100 / 3 x 100) == 3333")
		assert(LB.avgValue(200, 3) == 6666, "floor(200 / 3 x 100) == 6666")
		assert(LB.avgValue(-100, 2) == -5000, "a losing portfolio is negative, not hidden")
		local snapshot = LB.snapshot({
			portfolio(1, "Winner", 2, { 500 }),
			portfolio(2, "Loser", 2, { -500 }),
		}, windowOf(1), {})
		assert(snapshot.avg.rows[1].userId == 1, "positive ranks above negative")
		assert(snapshot.avg.rows[2].userId == 2, "the losing portfolio is still ranked")
		assert(snapshot.avg.rows[2].value == -25000, tostring(snapshot.avg.rows[2].value))
		assert(snapshot.avg.rows[2].label == "-$250", snapshot.avg.rows[2].label)
	end)

	-- ── Ranking, cut, highlight ────────────────────────────────────────────────────────────────

	t:test("top-25 desc: the cut keeps the 25 best and the ranks are 1..25", function()
		local portfolios = {}
		for index = 1, 30 do
			-- userId 1 owns 30 businesses, userId 30 owns 1: already descending by construction.
			table.insert(portfolios, portfolio(index, `P{index}`, 31 - index, { 10 }))
		end
		local snapshot = LB.snapshot(portfolios, windowOf(1), {})
		assert(#snapshot.count.rows == LB.TOP_N, `rows {#snapshot.count.rows}`)
		assert(snapshot.count.total == 30, "the total still reports all 30")
		for index, row in snapshot.count.rows do
			assert(row.rank == index, `rank {row.rank} at {index}`)
			if index > 1 then
				local previous = snapshot.count.rows[index - 1]
				assert(previous.value >= row.value, "descending order")
			end
		end
		assert(snapshot.count.rows[1].userId == 1, "the biggest owner leads")
		assert(snapshot.count.rows[LB.TOP_N].userId == 25, "rank 25 is userId 25")
		assert(findRow(snapshot.count.rows, 26) == nil, "the 26th player is cut")
	end)

	t:test("ties break deterministically on userId, so two runs agree", function()
		local portfolios = {
			portfolio(7, "Seven", 2, { 50 }),
			portfolio(3, "Three", 2, { 50 }),
			portfolio(9, "Nine", 2, { 50 }),
		}
		local first = LB.snapshot(portfolios, windowOf(1), {})
		local reversed = LB.snapshot(
			{ portfolios[3], portfolios[2], portfolios[1] },
			windowOf(1),
			{}
		)
		assert(first.count.rows[1].userId == 3, "lowest userId wins the tie")
		assert(first.count.rows[2].userId == 7, "userId 7 second")
		assert(first.count.rows[3].userId == 9, "userId 9 third")
		for index = 1, 3 do
			assert(
				first.count.rows[index].userId == reversed.count.rows[index].userId,
				"input order"
			)
			assert(
				first.avg.rows[index].userId == reversed.avg.rows[index].userId,
				"input order (avg)"
			)
		end
	end)

	t:test("local highlight: flagged row, rank beyond the cut still reported", function()
		local portfolios = {}
		for index = 1, 30 do
			table.insert(portfolios, portfolio(index, `P{index}`, 31 - index, { 10 }))
		end
		-- userId 28 is rank 28: outside the top 25.
		local snapshot = LB.snapshot(portfolios, windowOf(1), { localUserId = 28 })
		assert(snapshot.count.localRank == 28, `local rank {tostring(snapshot.count.localRank)}`)
		assert(snapshot.count.localValue == 3, `local value {tostring(snapshot.count.localValue)}`)
		local highlighted = 0
		for _, row in snapshot.count.rows do
			if row.isLocal then
				highlighted += 1
			end
		end
		assert(highlighted == 0, "no highlighted row when the viewer is off the cut")

		-- userId 2 is rank 2 on the count board: inside the cut, exactly one row is flagged.
		local inside = LB.snapshot(portfolios, windowOf(1), { localUserId = 2 })
		assert(inside.count.localRank == 2, "rank 2 on the count board")
		assert(inside.count.rows[2].isLocal == true, "the local row is flagged")
		local avgRow = findRow(inside.avg.rows, 2)
		assert(inside.avg.localRank ~= nil, "the average board knows his rank")

		-- On a board he leads a slice of, both rows are flagged at the rank he actually holds.
		local small = LB.snapshot({
			portfolio(1, "A", 9, { 10 }),
			portfolio(2, "Me", 8, { 10 }),
			portfolio(3, "C", 7, { 10 }),
		}, windowOf(1), { localUserId = 2 })
		assert(small.avg.localRank == 2, `avg rank {tostring(small.avg.localRank)}`)
		assert(small.avg.rows[2].isLocal == true, "the average board flags him too")
		assert(avgRow == nil or avgRow.isLocal == true, "a visible local row is always flagged")
		local count = 0
		for _, row in small.avg.rows do
			if row.isLocal then
				count += 1
			end
		end
		assert(count == 1, "exactly one local row")
	end)

	t:test(
		"measureOwn: each player is measured on his own settled days, never zeroed by the city's",
		function()
			-- Player 1 settled days 1..7, player 2 only 8..14: a single shared window would zero one of
			-- them. `measureOwn` gives each his own newest seven days, which is what the server writes.
			local settled = portfolio(1, "Regular", 2, flatNets(100, 7), 1)
			local returning = portfolio(2, "Returning", 2, flatNets(100, 7), 8)
			local entries = LB.measureOwn({ settled, returning }, LB.WINDOW_DAYS)
			assert(#entries == 2, "both players measured")
			for _, entry in entries do
				assert(entry.windowNet == 700, `{entry.name} window net {entry.windowNet}`)
			end

			-- The shared-window form is still there (and shows the trap it avoids).
			local sharedWindow: { number } = { 8, 9, 10, 11, 12, 13, 14 }
			local shared = LB.measure({ settled, returning }, sharedWindow)
			assert(
				shared[1].windowNet == 0,
				"the shared window zeroes the player who stopped settling"
			)
			assert(shared[2].windowNet == 700, "and measures the one inside it")

			local snapshot = LB.snapshotFrom(entries, { day = 14 })
			assert(snapshot.avg.total == 2, "both rank on the average board")
			assert(snapshot.avg.rows[1].value == 35000, tostring(snapshot.avg.rows[1].value))
		end
	)

	t:test("an empty city renders two empty boards, not an error", function()
		local snapshot = LB.snapshot({}, {}, { day = 3 })
		assert(#snapshot.count.rows == 0 and snapshot.count.total == 0, "count board empty")
		assert(#snapshot.avg.rows == 0 and snapshot.avg.total == 0, "avg board empty")
		assert(snapshot.studioPreview == false, "an empty board is not a studio preview")
		local view = LB.wallView(snapshot.count, {})
		assert(#view.rows == 0, "no wall rows")
		assert(string.find(view.footer, "NO ENTRIES", 1, true) ~= nil, view.footer)
	end)

	-- ── Store contract ────────────────────────────────────────────────────────────────────────

	t:test("store names and headers match GAME_SPEC §5 / §11", function()
		assert(LB.storeName("count") == "LTY_BusinessCount_v1", LB.storeName("count"))
		assert(LB.storeName("avg") == "LTY_AvgNet_v1", LB.storeName("avg"))
		assert(LB.header("count") == "BUSINESS COUNT", LB.header("count"))
		assert(LB.header("avg") == "PORTFOLIO AVG (7d)", LB.header("avg"))
		assert(LB.TOP_N == 25, "top 25")
		assert(LB.AVG_SCALE == 100, "x100 integer scaling (ADR-015)")
		assert(LB.MIN_BUSINESSES == 2, "min 2 businesses (ADR-015)")
		assert(LB.WINDOW_DAYS == 7, "trailing 7 settlements")
		assert(LB.WRITE_THROTTLE_SECONDS == 6, "6 s/key write throttle (§4)")
	end)

	t:test("the written integer and the ranked integer are the same number", function()
		local entry = {
			userId = 5,
			name = "Five",
			businesses = 4,
			windowNet = 1000,
		}
		assert(LB.writeValue("count", entry) == 4, "count write == 4")
		assert(LB.writeValue("avg", entry) == 25000, "avg write == floor(1000 / 4 x 100)")
		local below = { userId = 6, name = "Six", businesses = 1, windowNet = 1000 }
		assert(LB.writeValue("avg", below) == nil, "a one-business player writes no avg key")
		assert(LB.writeValue("count", below) == 1, "but still writes a count key")
	end)

	t:test("6 s/key throttle: one write per key per rolling 6 s", function()
		assert(LB.shouldWrite(nil, 100) == true, "first write always allowed")
		assert(LB.shouldWrite(100, 101) == false, "inside the window")
		assert(LB.shouldWrite(100, 105.9) == false, "still inside")
		assert(LB.shouldWrite(100, 106) == true, "exactly 6 s later is allowed")
		assert(LB.shouldWrite(100, 200, 50) == true, "an explicit throttle is honoured")
		assert(LB.shouldWrite(100, 120, 50) == false, "an explicit throttle is honoured")
		assert(LB.throttleKey("avg", 42) == "LTY_AvgNet_v1:42", LB.throttleKey("avg", 42))
		assert(
			LB.throttleKey("count", 42) == "LTY_BusinessCount_v1:42",
			LB.throttleKey("count", 42)
		)
	end)

	-- ── Plaza wall + panel text ───────────────────────────────────────────────────────────────

	t:test(
		"wall view: 8 legible rows, exact header, footer counts the qualified players",
		function()
			local portfolios = {}
			for index = 1, 40 do
				table.insert(portfolios, portfolio(index, `Player{index}`, 41 - index, { 10 }))
			end
			local snapshot = LB.snapshot(portfolios, windowOf(1), {})
			assert(LB.WALL_ROWS == 6, "the wall row budget")

			local view = LB.wallView(snapshot.count, {})
			assert(view.header == "BUSINESS COUNT", view.header)
			assert(#view.rows == LB.WALL_ROWS, `wall rows {#view.rows}`)
			assert(view.rows[1].rank == 1 and view.rows[1].rankText == "1", "rank text")
			assert(view.rows[1].name == "PLAYER1", "names are upper-cased for the wall")
			assert(view.rows[1].value == "40", view.rows[1].value)
			assert(view.rows[1].isLocal == false, "no viewer, no band")
			assert(view.localLine == nil, "no viewer, no YOU line")
			assert(string.find(view.footer, "TOP 25", 1, true) ~= nil, view.footer)
			assert(string.find(view.footer, "40 PLAYERS", 1, true) ~= nil, view.footer)
			-- Descending, like the board it paints.
			for index = 2, #view.rows do
				assert(
					view.rows[index - 1].rank < view.rows[index].rank,
					"ascending rank on the wall"
				)
			end
		end
	)

	t:test(
		"wall view: the viewer's own row is banded, and reported when he is off the wall",
		function()
			local portfolios = {
				portfolio(1, "Big", 9, { 10 }),
				portfolio(2, "Me", 5, { 10 }),
				portfolio(3, "Small", 1, { 10 }),
			}
			local snapshot = LB.snapshot(portfolios, windowOf(1), { localUserId = 2 })
			local onWall = LB.wallView(snapshot.count, { localUserId = 2 })
			assert(onWall.rows[2].isLocal == true, "rank 2 is the viewer")
			assert(onWall.localLine == nil, "no extra line when the viewer is on the wall")
			assert(onWall.rows[1].isLocal == false, "only one row is banded")

			-- Now a viewer who ranks below the wall budget.
			local many = {}
			for index = 1, 12 do
				table.insert(many, portfolio(index, `P{index}`, 20 - index, { 10 }))
			end
			local crowd = LB.snapshot(many, windowOf(1), { localUserId = 12 })
			local offWall = LB.wallView(crowd.count, { localUserId = 12 })
			assert(#offWall.rows == LB.WALL_ROWS, "the wall is full")
			for _, row in offWall.rows do
				assert(row.isLocal == false, "nobody on the wall is the viewer")
			end
			assert(offWall.localLine ~= nil, "the viewer still gets a line")
			assert(
				string.find(offWall.localLine :: string, "YOU #12", 1, true) ~= nil,
				offWall.localLine
			)
		end
	)

	t:test("wall names are truncated with an ellipsis so a row cannot overflow", function()
		local long = "Bartholomew Fitzgerald-Smythe"
		local short = LB.wallName(long)
		-- utf8.len, not #: the ellipsis is three bytes but one glyph.
		assert(utf8.len(short) == LB.WALL_NAME_CHARS, `{tostring(utf8.len(short))} glyphs`)
		assert(string.sub(short, -3) == "\u{2026}", "ends with an ellipsis")
		assert(LB.wallName("leon") == "LEON", "short names are just upper-cased")
		assert(utf8.len(LB.wallName(long, 6)) == 6, "an explicit width is honoured")
	end)

	t:test("studio preview: the sample boards are flagged and never look like players", function()
		local live = LB.snapshot({ portfolio(1, "Real", 2, { 100 }) }, windowOf(1), {})
		assert(live.studioPreview == false, "real data is never a preview")
		assert(live.count.sample == false, "and carries no sample flag")

		local preview = LB.snapshot({}, {}, { studioPreview = true })
		assert(preview.studioPreview == true, "empty boards in Studio are sample boards")
		assert(preview.count.sample == true and preview.avg.sample == true, "both boards sampled")
		assert(#preview.count.rows >= LB.WALL_ROWS, "the walls have rows to draw")
		assert(#preview.avg.rows >= LB.WALL_ROWS, "the walls have rows to draw (avg)")

		-- A board with real rows is never replaced by samples.
		local mixed = LB.snapshot({ portfolio(1, "Real", 2, { 100 }) }, windowOf(1), {
			studioPreview = true,
		})
		assert(mixed.count.sample == false, "a populated count board stays real")
		assert(mixed.avg.sample == false, "a populated average board stays real")
		assert(mixed.studioPreview == false, "and the snapshot is not a preview")

		local view = LB.wallView(preview.count, {})
		assert(view.studioPreview == true, "the wall tags the sample board")
		assert(string.find(view.footer, "STUDIO PREVIEW", 1, true) ~= nil, view.footer)
		-- Sample ids are negative so they can never collide with a real Roblox UserId.
		for _, row in preview.count.rows do
			assert(row.userId < 0, "sample rows use negative ids")
		end
	end)

	-- ── Labels ────────────────────────────────────────────────────────────────────────────────

	t:test("labels: counts are integers, portfolio values are money", function()
		assert(LB.label("count", 3) == "3", LB.label("count", 3))
		assert(LB.label("count", 12) == "12", LB.label("count", 12))
		assert(LB.label("avg", 18000) == "$180", LB.label("avg", 18000))
		assert(LB.label("avg", 0) == "$0", LB.label("avg", 0))
		assert(LB.label("avg", -2500) == "-$25", LB.label("avg", -2500))
		assert(LB.label("avg", 125045) == "$1,250.45", LB.label("avg", 125045))
		assert(LB.money(0 / 0) == "$0", "NaN money never renders")
		assert(LB.money(100) == "$100", LB.money(100))
		assert(LB.money(1234.5) == "$1,234.50", LB.money(1234.5))
	end)
end
