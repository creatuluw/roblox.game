--!strict
-- tests/wall_text.spec.luau
-- The plaza leaderboard walls' text scale (round-10 #5 / round-09 wart 6). The walls are drawn by
-- src/server/systems/PlazaSystem.luau, which needs Instance.new and a DataModel, so the assertion
-- that matters is made on the pure contract in src/shared/WallText.luau: a wall row's cap height must
-- clear 0.80 studs, and the three panels must never share face area.

return function(t, m)
	local WallText = m["game/WallText"]
	local LeaderboardLogic = m["game/LeaderboardLogic"]

	if not t then
		return
	end

	-- The real wall face (PlazaSystem.WALL_HEIGHT); written here so a change there breaks this test
	-- instead of silently shrinking the glyphs.
	local WALL_HEIGHT = 8.5

	t:test("the plaza wall clears the 0.80-stud cap floor with the rows it shows", function()
		local rows = WallText.rowsFor(WALL_HEIGHT, LeaderboardLogic.WALL_ROWS)
		local band = WallText.rowBand(WALL_HEIGHT, rows)
		local cap = WallText.rowCap(WALL_HEIGHT, rows)
		assert(
			cap + 1e-9 >= WallText.CAP_MIN_STUDS,
			`{rows} rows give a {string.format("%.3f", cap)}-stud cap, under the {WallText.CAP_MIN_STUDS} floor`
		)
		assert(rows >= 1, "the wall shows no rows at all")
		assert(
			rows <= LeaderboardLogic.WALL_ROWS,
			`the wall shows {rows} rows but the board only offers {LeaderboardLogic.WALL_ROWS}`
		)
		-- The derivation the boot line prints: 8.5 * 0.72 / rows, and the number a critic can re-do.
		assert(
			math.abs(band * rows - WALL_HEIGHT * WallText.PANELS.rows.h) < 1e-9,
			"the row bands do not fill the well exactly"
		)
	end)

	t:test("round-09's six rows are correctly REJECTED by the floor", function()
		local cap = WallText.rowCap(WALL_HEIGHT, LeaderboardLogic.WALL_ROWS)
		assert(
			cap < WallText.CAP_MIN_STUDS,
			`6 rows would give a {cap}-stud cap - the floor no longer rejects the round-09 layout`
		)
		-- ~0.61 studs is the old number the comment quoted as 0.58; either way it is under the floor.
		assert(cap > 0.5, `the measured cap {cap} is not plausible for 6 rows`)
	end)

	t:test("the row count is derived, monotonically: taller walls carry more rows", function()
		local previous = 0
		for height = 4, 24 do
			local rows = WallText.rowsFor(height, LeaderboardLogic.WALL_ROWS)
			assert(rows >= 1, `a {height}-stud wall reported {rows} rows`)
			assert(
				rows >= previous,
				`a {height}-stud wall carries {rows} rows, fewer than the {previous} a shorter wall carries`
			)
			if rows > 1 then
				assert(
					WallText.rowCap(height, rows) + 1e-9 >= WallText.CAP_MIN_STUDS,
					`a {height}-stud wall chose {rows} rows below the cap floor`
				)
			end
			previous = rows
		end
		assert(
			previous == LeaderboardLogic.WALL_ROWS,
			"a 24-stud wall still does not use all 6 rows"
		)
	end)

	t:test("the row count is capped by what the board offers", function()
		assert(WallText.rowsFor(40, 3) == 3, "a 3-row cap was exceeded on a tall wall")
		assert(WallText.rowsFor(40, 0) == 1, "a zero cap did not floor at one row")
		assert(
			WallText.rowsFor(WALL_HEIGHT, nil) <= WallText.MAX_ROWS,
			"the default cap was ignored"
		)
	end)

	t:test("the three panels never overlap and stay inside the face", function()
		assert(#WallText.conflicts() == 0, table.concat(WallText.conflicts(), "; "))
		local header = WallText.PANELS.header
		local rows = WallText.PANELS.rows
		local footer = WallText.PANELS.footer
		assert(header.y + header.h <= rows.y, "the header band runs into the row well")
		assert(rows.y + rows.h <= footer.y, "the row well runs into the footer band")
		assert(footer.y + footer.h <= 1, "the footer band leaves the wall face")
		assert(header.y >= 0 and rows.y >= 0, "a panel starts above the wall face")
	end)

	t:test(
		"the conflict checker FAILS on a stacked-band mistake (it is not a decorator)",
		function()
			local broken = {
				header = { y = 0.04, h = 0.3 },
				rows = { y = 0.17, h = 0.72 },
				footer = { y = 0.9, h = 0.08 },
			}
			local problems = WallText.conflicts(broken)
			assert(#problems > 0, "an overlapping header/rows pair was reported as fine")
			local text = table.concat(problems, "; ")
			assert(
				string.find(text, "header") ~= nil and string.find(text, "rows") ~= nil,
				`the conflict text does not name both panels: {text}`
			)
			local escaping = {
				header = { y = 0.04, h = 0.11 },
				rows = { y = 0.17, h = 0.72 },
				footer = { y = 0.95, h = 0.2 },
			}
			assert(
				#WallText.conflicts(escaping) > 0,
				"a footer hanging off the face was reported as fine"
			)
		end
	)

	t:test("capHeight refuses nonsense instead of returning a fake number", function()
		assert(WallText.capHeight(0) == 0, "a zero band returned a positive cap")
		assert(WallText.capHeight(-2) == 0, "a negative band returned a positive cap")
		assert(WallText.capHeight(0 / 0) == 0, "a NaN band returned a non-zero cap")
		assert(WallText.rowBand(0 / 0, 3) == 0, "a NaN wall height produced a band")
		assert(WallText.rowBand(WALL_HEIGHT, 0) > 0, "0 rows did not fall back to one band")
	end)

	t:test("the boot line prints the derivation a critic can re-do", function()
		local rows = WallText.rowsFor(WALL_HEIGHT, LeaderboardLogic.WALL_ROWS)
		local band = WallText.rowBand(WALL_HEIGHT, rows)
		local cap = WallText.capHeight(band)
		local line = WallText.describe(WALL_HEIGHT, LeaderboardLogic.WALL_ROWS)
		assert(string.find(line, `{rows} rows`) ~= nil, `the row count is missing: {line}`)
		assert(
			string.find(line, string.format("%.3f", band)) ~= nil,
			`the band height is missing: {line}`
		)
		assert(
			string.find(line, string.format("%.2f", cap)) ~= nil,
			`the cap height is missing: {line}`
		)
		assert(string.find(line, "floor 0.8") ~= nil, `the floor is missing: {line}`)
		assert(string.find(line, "panels separate") ~= nil, `the verdict is missing: {line}`)
		assert(string.find(line, "top 25") ~= nil, `the map-panel note is missing: {line}`)
	end)

	t:test("the wall's row budget never exceeds the board's own reason for existing", function()
		-- LeaderboardLogic stays the source of what a wall row says; WallText only spends rows on size.
		assert(LeaderboardLogic.WALL_ROWS == WallText.MAX_ROWS, "the two row caps drifted apart")
		assert(
			WallText.rowsFor(WALL_HEIGHT, LeaderboardLogic.WALL_ROWS) < LeaderboardLogic.WALL_ROWS,
			"the wall shows more rows than the floor allows - the round-09 bug is back"
		)
	end)
end
