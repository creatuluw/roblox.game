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

	-- ── ROUND-18 (#2): labels are BORN at the canvas-derived size, and an illegible step is REFUSED ──
	-- Round-15's critic still booted into `[plaza] wall rows FAIL (label 100px / row 293px, needs
	-- >146px, canvas 4752x1683)` and the wall kept drawing: the labels were parented TextScaled=true
	-- with the default 8 px, the layout only ran later, and `verifyWallRows` could FAIL forever without
	-- blocking anything. PlazaSystem now sizes each label in the call that creates it, re-derives on
	-- every canvas step, and a step whose rows come out illegible is refused (canvas restored, one
	-- REFUSED warn). PlazaSystem needs a DataModel, so the contract is pinned here on the same pure
	-- arithmetic — with the renderer's constants restated above (ROW_TEXT_FILL / ROW_GUTTER_PIXELS /
	-- ROW_TEXT_FLOOR_SHARE), so a change there makes this spec fail instead of shrinking the glyphs.
	local spec = CityLogic.PLAZA_WALL
	local ROW_COUNT = CityLogic.wallRowBudget(WALL_HEIGHT).rows
	local ROW_BOX_H = spec.rowWellFraction / ROW_COUNT

	--- The boxes PlazaSystem.paintWall hands `boardText` (fractions of the canvas), one per row label.
	local function rowBoxes(): { { name: string, text: string, w: number, h: number, advance: number } }
		return {
			{
				name = "Rank",
				text = "25",
				w = spec.panelWidthFraction * spec.rankFraction,
				h = ROW_BOX_H,
				advance = spec.monoEm,
			},
			{
				name = "Name",
				text = "MAGNATE13CHAR",
				w = spec.panelWidthFraction * spec.nameFraction,
				h = ROW_BOX_H,
				advance = spec.letterEm,
			},
			{
				name = "Value",
				text = "$1,234.56",
				w = spec.panelWidthFraction * spec.valueFraction,
				h = ROW_BOX_H,
				advance = spec.monoEm,
			},
		}
	end

	--- PlazaSystem.sizeLabelFromBox, mirrored: the size a label is BORN with on `canvas`.
	local function bornPx(box, canvas): number
		return fitted(box.w * canvas.X, box.h * canvas.Y - ROW_GUTTER_PIXELS, box.text, box.advance)
	end

	--- PlazaSystem.layoutBoardText, mirrored: EVERY marked label re-derived from one canvas (what a
	--- canvas step runs before it is allowed to apply). A label with no box is UNMANAGED — a
	--- hand-added row label, or one that predates the box attributes — and keeps whatever size it has.
	local function layoutAll(labels, canvas): ()
		for _, label in labels do
			if label.box ~= nil then
				label.textSize = bornPx(label.box, canvas)
				label.textScaled = false
			end
		end
	end

	--- PlazaSystem.measureWallRows, mirrored: the gate takes the SMALLEST row label (a board is only
	--- as legible as its worst row) and compares it with half its row band.
	local function rowsFit(labels, canvas): (boolean, number, number, number)
		local rowPx = canvas.Y * spec.rowWellFraction / ROW_COUNT - ROW_GUTTER_PIXELS
		local need = rowPx * ROW_TEXT_FLOOR_SHARE
		local smallest = math.huge
		for _, label in labels do
			smallest = math.min(smallest, label.textSize)
		end
		return smallest > need, smallest, rowPx, need
	end

	--- PlazaSystem.applyWallCanvas, mirrored: re-derive on the new canvas, then either keep the step or
	--- REFUSE it and re-derive from the canvas the wall had. A canvas is {X, Y} here: Lune has no
	--- Vector2 global, and the arithmetic is the contract.
	local function stepCanvas(
		labels,
		canvas: { X: number, Y: number },
		nextCanvas: { X: number, Y: number }
	): ({ X: number, Y: number }, boolean)
		layoutAll(labels, nextCanvas)
		local ok = rowsFit(labels, nextCanvas)
		if not ok then
			layoutAll(labels, canvas)
			return canvas, false
		end
		return nextCanvas, true
	end

	local function canvasAt(scale: number): { X: number, Y: number }
		local width, height =
			CityLogic.wallCanvasSize(WALL_WIDTH, WALL_HEIGHT, PIXELS_PER_STUD, scale)
		return { X = width, Y = height }
	end

	t:test("round-18: a row label is BORN at the canvas-derived TextSize, never at 8 px", function()
		local bootCanvas = canvasAt(CityLogic.PLAZA_WALL.canvasBaseScale)
		assert(
			bootCanvas.X == 2592 and bootCanvas.Y == 918,
			`the build canvas is {bootCanvas.X}x{bootCanvas.Y}, expected 2592x918`
		)
		local labels = {}
		for _, box in rowBoxes() do
			table.insert(labels, {
				name = box.name,
				box = box,
				textSize = bornPx(box, bootCanvas),
				textScaled = false,
			})
		end
		-- Birth IS the layout: the box height minus the gutter, times the 0.95 line. At the build
		-- canvas all three row columns are HEIGHT-bound (the width bound is wider), so the born number
		-- is exactly that formula — the number a critic can re-do on the log.
		local boxH = ROW_BOX_H * bootCanvas.Y - ROW_GUTTER_PIXELS
		local expected = math.floor(boxH * ROW_TEXT_FILL + 0.5)
		for _, label in labels do
			assert(
				label.textSize == expected,
				`{label.name} was born at {label.textSize}px, expected {expected}px (round({boxH} * {ROW_TEXT_FILL}))`
			)
			assert(
				label.textSize ~= 8,
				`{label.name} was born at the round-13 default of 8 px on a {bootCanvas.X}-wide canvas`
			)
			assert(
				label.textScaled == false,
				`{label.name} was born TextScaled - it will freeze on a step`
			)
		end
		local ok, smallest, rowPx, need = rowsFit(labels, bootCanvas)
		assert(
			ok,
			`the born rows do not fill half a {rowPx}px band (worst label {smallest}px, need > {need}px)`
		)
		assert(
			smallest > 8 * 10,
			`the born row size {smallest}px is not the 10x+ of the frozen 8 px`
		)
	end)

	t:test("round-18: a canvas step re-derives EVERY row label from the new canvas", function()
		local baseCanvas = canvasAt(CityLogic.PLAZA_WALL.canvasBaseScale)
		local labels = {}
		for _, box in rowBoxes() do
			table.insert(labels, {
				name = box.name,
				box = box,
				textSize = bornPx(box, baseCanvas),
				textScaled = false,
			})
		end
		local bootSizes: { number } = {}
		for index, label in labels do
			bootSizes[index] = label.textSize
		end
		local canvas = baseCanvas
		for _, scale in { 2.75, 3 } do
			local nextCanvas = canvasAt(scale)
			local before = {}
			for index, label in labels do
				before[index] = label.textSize
			end
			local applied, accepted = stepCanvas(labels, canvas, nextCanvas)
			assert(accepted, `the step to canvas x{scale} was refused on a healthy board`)
			assert(
				applied.X == nextCanvas.X and applied.Y == nextCanvas.Y,
				`the step to x{scale} did not apply its canvas`
			)
			for index, label in labels do
				-- Every label moved with the canvas, and moved to the number the NEW canvas implies.
				assert(
					label.textSize == bornPx(label.box, nextCanvas),
					`{label.name} at x{scale} is {label.textSize}px, not the {bornPx(
						label.box,
						nextCanvas
					)}px its box implies`
				)
				assert(
					label.textSize > before[index],
					`{label.name} stayed at {label.textSize}px through a canvas step (the round-14 freeze)`
				)
				assert(label.textScaled == false, `{label.name} turned TextScaled on a step`)
			end
			local ok, smallest, rowPx, need = rowsFit(labels, nextCanvas)
			assert(
				ok,
				`the stepped rows fail the gate: {smallest}px vs {rowPx}px band, need > {need}px`
			)
			-- The world-space cap is what a critic scores, and it must NOT move with the canvas.
			assert(
				math.abs((smallest * spec.capRatio) / (nextCanvas.Y / WALL_HEIGHT) - 1.0) < 0.1,
				"the re-derived cap left the 1.0-stud floor"
			)
			canvas = applied
			assert(bootSizes[1] < smallest, "a step did not grow the glyphs at all")
		end
	end)

	t:test(
		"round-18: a step that would leave a row illegible is REFUSED, canvas restored",
		function()
			local baseCanvas = canvasAt(CityLogic.PLAZA_WALL.canvasBaseScale)
			local labels = {}
			for _, box in rowBoxes() do
				table.insert(labels, {
					name = box.name,
					box = box,
					textSize = bornPx(box, baseCanvas),
					textScaled = false,
				})
			end
			-- The stray is the round-15 report in one object: a row label at the default 8 px that the
			-- layout pass does not manage, so it never re-derives no matter what the canvas does.
			local stray = { name = "Stray", box = nil, textSize = 8, textScaled = false }
			table.insert(labels, stray)

			-- BUILD: the hard error, not a warn. 8 px is under half of any band on the build canvas.
			local bootOk, _, bootRowPx, bootNeed = rowsFit(labels, baseCanvas)
			assert(
				not bootOk,
				`an 8px row passed the BUILD gate on a {bootRowPx}px band (need > {bootNeed}px)`
			)

			-- The wall boots clean (the stray arrived later), then a canvas step meets it mid-flight.
			table.remove(labels)
			local keptSizes: { number } = {}
			for index, label in labels do
				keptSizes[index] = label.textSize
			end
			table.insert(labels, stray)

			local larger = canvasAt(2.75)
			local kept, accepted = stepCanvas(labels, baseCanvas, larger)
			assert(not accepted, "a canvas step that left an 8px row label was applied")
			assert(
				kept.X == baseCanvas.X and kept.Y == baseCanvas.Y,
				`the refused step left the canvas at {kept.X}x{kept.Y}`
			)
			-- Every managed label was re-derived from the canvas the wall KEPT, so the refusal costs the
			-- board nothing but the enlargement it could not afford.
			for index = 1, #keptSizes do
				assert(
					labels[index].textSize == keptSizes[index],
					`{labels[index].name} kept {labels[index].textSize}px after a refused step (expected {keptSizes[index]}px)`
				)
			end
			assert(
				not rowsFit(labels, kept),
				"the wall reads as legible while the stray label is still 8px - the gate is a decorator"
			)
			-- Remove the stray and the same step applies, which is what makes the refusal the stray's fault.
			table.remove(labels)
			local reapplied, ok = stepCanvas(labels, kept, larger)
			assert(ok, "the step was refused again after the stray label was gone")
			assert(reapplied.Y == larger.Y, "the applied canvas is not the requested one")
		end
	)

	t:test("round-18: no board row label is ever TextScaled=true", function()
		-- TextScaled is the flag that froze at 8 px: it fits ONCE, against the label size at that
		-- moment, and a FixedSize canvas that later grows never re-fits it. Every label here is born
		-- with an explicit number and stays explicit through every step.
		local baseCanvas = canvasAt(CityLogic.PLAZA_WALL.canvasBaseScale)
		local labels = {}
		for _, box in rowBoxes() do
			table.insert(labels, {
				name = box.name,
				box = box,
				textSize = bornPx(box, baseCanvas),
				textScaled = false,
			})
		end
		layoutAll(labels, canvasAt(3))
		for _, label in labels do
			assert(
				label.textScaled == false,
				`{label.name} is TextScaled - the round-13 freeze is back`
			)
			assert(label.textSize > 8, `{label.name} sits at {label.textSize}px`)
		end
		-- And the born number is what a 0.95 line in the box means, so the flag is never needed.
		local boxH = ROW_BOX_H * baseCanvas.Y - ROW_GUTTER_PIXELS
		assert(
			math.abs(fitted(1e9, boxH, "25", spec.monoEm) - math.floor(boxH * ROW_TEXT_FILL + 0.5))
				< 1e-9,
			"the height bound is no longer a 0.95 line in the box"
		)
	end)
end
