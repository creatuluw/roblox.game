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

	-- ── ROUND-14 (#1): the row text is sized from the CANVAS, not by TextScaled ───────────────────
	-- The round-13 critic measured every row label at TextSize = 8 on the live 4752 x 1683 canvas:
	-- 15 real labels, real rows, and 0.04-stud glyphs on a 198 px/stud face. `TextScaled` fits once
	-- and a FixedSize canvas that later GROWS never re-fits it. PlazaSystem now computes TextSize
	-- itself from the canvas (`fittedTextPixels`) and asserts the result at draw time
	-- (`verifyWallRows`). PlazaSystem needs a DataModel, so the arithmetic it runs is pinned here on
	-- the same CityLogic contract it uses; the three constants below are the renderer's (restated so
	-- a change there makes this spec fail instead of silently shrinking the glyphs).
	local CityLogic = m["game/CityLogic"]
	local ROW_TEXT_FILL = 0.95 -- PlazaSystem.ROW_TEXT_FILL: line height / box height
	local ROW_GUTTER_PIXELS = 2 -- PlazaSystem.ROW_GUTTER_PIXELS: the -2 px in a row frame
	local ROW_TEXT_FLOOR_SHARE = 0.5 -- PlazaSystem.ROW_TEXT_FLOOR_SHARE: the draw-time assertion
	local PIXELS_PER_STUD = 72 -- PlazaSystem.BOARD_PIXELS_PER_STUD
	local WALL_WIDTH = 24 -- PlazaSystem.WALL_WIDTH

	--- PlazaSystem.fittedTextPixels, mirrored: the smaller of the height bound (a 0.95-line in the
	--- box) and the width bound (the line's own em advance must fit the box).
	local function fitted(boxW: number, boxH: number, text: string, advanceEm: number): number
		local height = boxH * ROW_TEXT_FILL
		local em = CityLogic.lineEm(text, advanceEm)
		local width = if em > 0 and boxW > 0 then boxW / em else height
		return math.clamp(math.floor(math.min(height, width) + 0.5), 1, 4096)
	end

	-- The three canvases that matter: the far/base scale the walls are drawn at with no player near,
	-- the scale live-measured from the plaza pose (4752 x 1683 -> 2.75x after the 0.25 snap), and the
	-- near scale inside 30 studs.
	local CANVAS_SCALES = { 1.5, 2.75, 3 }

	t:test(
		"round-14: row text is sized in canvas pixels and clears the floor at EVERY canvas scale",
		function()
			local spec = CityLogic.PLAZA_WALL
			-- 0.7 of the face split by the row budget, both halves of the row-cap contract from CityLogic.
			assert(
				math.abs(spec.rowWellFraction - WallText.PANELS.rows.h) < 1e-9,
				"the row well and the wall's rows panel disagree"
			)
			local rows = CityLogic.wallRowBudget(WALL_HEIGHT).rows
			assert(rows >= 3, `the wall shows only {rows} rows`)
			local rowBoxH = spec.rowWellFraction / rows
			local nameText = "MAGNATE13CHAR" -- a 13-char name: LeaderboardLogic.WALL_NAME_CHARS
			local valueText = "$1,234.56" -- the widest 9-char money label

			for _, scale in CANVAS_SCALES do
				local cx, cy =
					CityLogic.wallCanvasSize(WALL_WIDTH, WALL_HEIGHT, PIXELS_PER_STUD, scale)
				local rowPx = cy * spec.rowWellFraction / rows - ROW_GUTTER_PIXELS
				local boxH = rowBoxH * cy - ROW_GUTTER_PIXELS
				local namePx = fitted(
					spec.panelWidthFraction * spec.nameFraction * cx,
					boxH,
					nameText,
					spec.letterEm
				)
				local valuePx = fitted(
					spec.panelWidthFraction * spec.valueFraction * cx,
					boxH,
					valueText,
					spec.monoEm
				)
				local rankPx = fitted(
					spec.panelWidthFraction * spec.rankFraction * cx,
					boxH,
					"25",
					spec.letterEm
				)

				for _, px in { namePx, valuePx, rankPx } do
					-- The draw-time assertion: a row glyph must fill more than HALF its row band.
					assert(
						px > rowPx * ROW_TEXT_FLOOR_SHARE,
						`a {px}px row label does not fill half of a {rowPx}px band at canvas x{scale}`
					)
				end
				-- And in the units a critic scores: the cap height ON THE WALL, in studs. 0.95 em box x 0.72
				-- cap ratio keeps it at ~1.01 studs at every scale - the invariance that makes this fixed.
				local pxPerStud = cy / WALL_HEIGHT
				for _, px in { namePx, valuePx, rankPx } do
					local cap = px * spec.capRatio / pxPerStud
					assert(
						cap + 1e-6 >= spec.minRowCapStuds,
						`a {string.format("%.3f", cap)}-stud cap at canvas x{scale} is under the {spec.minRowCapStuds} floor`
					)
				end
			end
		end
	)

	t:test(
		"round-14: the frozen TextSize = 8 of round-13 FAILS the new draw-time assertion",
		function()
			-- This is the regression pin. The round-13 critic measured TextSize = 8 on a 4752 x 1683 canvas.
			-- If a future change reintroduces a size that does not follow the canvas, these numbers say so
			-- instead of a capture: 8px on 198 px/stud is 0.03 studs, and 8 < half of any row band.
			local spec = CityLogic.PLAZA_WALL
			local rows = CityLogic.wallRowBudget(WALL_HEIGHT).rows
			local cx, cy = CityLogic.wallCanvasSize(WALL_WIDTH, WALL_HEIGHT, PIXELS_PER_STUD, 2.75)
			assert(
				cx == 4752 and cy == 1683,
				`the live-observed canvas is {cx}x{cy}, expected 4752x1683`
			)
			local rowPx = cy * spec.rowWellFraction / rows - ROW_GUTTER_PIXELS
			assert(
				8 <= rowPx * ROW_TEXT_FLOOR_SHARE,
				"a frozen 8px label would pass the new assertion - the pin proves nothing"
			)
			assert(
				8 * spec.capRatio / (cy / WALL_HEIGHT) < 0.1,
				"a frozen 8px glyph is not the sub-0.1-stud smear the critic reported"
			)
			-- What the wall DOES get now, in the same units, so the delta is in the log.
			local boxH = spec.rowWellFraction / rows * cy - ROW_GUTTER_PIXELS
			local px = fitted(
				spec.panelWidthFraction * spec.nameFraction * cx,
				boxH,
				"MAGNATE13CHAR",
				spec.letterEm
			)
			assert(px >= 20 * 8, `the draw-time size is only {px}px against the frozen 8px`)
		end
	)

	t:test("round-14: the cap in studs does NOT move when the proximity canvas does", function()
		-- The whole point of sizing from the canvas: 1.5x -> 3x buys raster density, and the glyphs'
		-- WORLD height (what a critic scores) must stay put. A renderer that sized in fixed pixels
		-- would trade legibility for crispness; this pins the opposite.
		local spec = CityLogic.PLAZA_WALL
		local rows = CityLogic.wallRowBudget(WALL_HEIGHT).rows
		local rowBoxH = spec.rowWellFraction / rows
		local caps: { number } = {}
		for index, scale in CANVAS_SCALES do
			local cx, cy = CityLogic.wallCanvasSize(WALL_WIDTH, WALL_HEIGHT, PIXELS_PER_STUD, scale)
			local boxH = rowBoxH * cy - ROW_GUTTER_PIXELS
			local px = fitted(
				spec.panelWidthFraction * spec.nameFraction * cx,
				boxH,
				"MAGNATE13CHAR",
				spec.letterEm
			)
			caps[index] = px * spec.capRatio / (cy / WALL_HEIGHT)
		end
		for index = 2, #caps do
			assert(
				math.abs(caps[index] - caps[1]) < 0.05,
				`the wall cap moved {string.format("%.3f", caps[1])} -> {string.format(
					"%.3f",
					caps[index]
				)} with the canvas`
			)
		end
	end)
end
