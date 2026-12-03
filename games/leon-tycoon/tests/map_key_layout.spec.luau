--!strict
-- tests/map_key_layout.spec.luau
-- The CityMap colour KEY's band arithmetic (round-10 #5 / C16). The screen itself paints Instances
-- and is Studio-only, so the assertion that matters is made where it is pure: the caption must have
-- its own band, no band may share a pixel row with the 56 px title tap target, and the conflict
-- checker must actually FAIL on the round-09 arrangement (otherwise it is a decorator, not a test).

return function(t, m)
	local MapKeyLayout = m["game/MapKeyLayout"]

	if not t then
		return
	end

	local function bands(rowCount: number?, kindCount: number?)
		return MapKeyLayout.bands(rowCount, kindCount)
	end

	t:test(
		"the key's bands: title tap row, six district bands, three samples, owner strip, caption",
		function()
			local key = bands()
			assert(key.title.y == 0, `title band starts at {key.title.y}`)
			assert(key.title.h == 56, `title tap row is {key.title.h} px, not the 56 px §8 target`)
			assert(#key.rows == 6, `expected 6 district bands, got {#key.rows}`)
			assert(#key.kinds == 3, `expected 3 tile samples, got {#key.kinds}`)
			for index, band in key.rows do
				assert(band.h == 22, `district band {index} is {band.h} px, not 22`)
				assert(
					band.y >= key.title.y + key.title.h,
					`district band {index} starts at y{band.y}, inside the title tap row`
				)
			end
		end
	)

	t:test("C16: the owner caption gets its own band below both columns", function()
		local key = bands()
		local lastRow = key.rows[#key.rows]
		local rowsBottom = lastRow.y + lastRow.h
		assert(
			key.caption.y >= rowsBottom,
			`caption y{key.caption.y} is above the districts' bottom {rowsBottom} (the round-09 collision)`
		)
		assert(
			key.caption.y >= key.owners.y + key.owners.h,
			`caption y{key.caption.y} overlaps the owner strip (bottom {key.owners.y + key.owners.h})`
		)
		assert(
			key.caption.h >= 18,
			`caption band is {key.caption.h} px, below §13's 18 px text floor`
		)
		assert(
			key.height >= key.caption.y + key.caption.h,
			`key height {key.height} cuts the caption band off`
		)
		assert(
			key.height - (key.caption.y + key.caption.h) <= 8,
			`key is {key.height} px tall - more than a pad of dead space under the caption`
		)
	end)

	t:test("no two bands share a pixel row (the layout contract, all reasonable sizes)", function()
		for rowCount = 1, 8 do
			for kindCount = 0, 4 do
				local key = bands(rowCount, kindCount)
				local problems = MapKeyLayout.conflicts(key)
				assert(
					#problems == 0,
					`{rowCount} district bands x {kindCount} samples: {table.concat(problems, "; ")}`
				)
			end
		end
	end)

	t:test(
		"the conflict checker FAILS on the round-09 arrangement (caption inside the title row)",
		function()
			local key = bands()
			-- Round-09: the caption was a label inside the 56 px toggle, right-aligned over the first
			-- district band's slab price. Reproduce exactly that and require the checker to name it.
			local broken = {
				title = key.title,
				rows = key.rows,
				kinds = key.kinds,
				owners = key.owners,
				caption = { y = 0, h = key.title.h - 2 },
				height = key.height,
				columns = key.columns,
			}
			local problems = MapKeyLayout.conflicts(broken)
			assert(#problems > 0, "the checker accepted a caption drawn inside the title tap row")
			local text = table.concat(problems, "; ")
			assert(
				string.find(text, "caption") ~= nil,
				`the named conflicts do not mention the caption: {text}`
			)
			assert(
				string.find(text, "overlaps") ~= nil,
				`the conflict text is not readable: {text}`
			)
		end
	)

	t:test("the 56 px title row has nothing drawn under it at any size", function()
		for rowCount = 0, 8 do
			local key = bands(rowCount, 3)
			for index, band in key.rows do
				assert(
					not MapKeyLayout.overlaps(key.title, band),
					`row {index} at y{band.y} sits under the title tap row`
				)
			end
			for index, band in key.kinds do
				assert(
					not MapKeyLayout.overlaps(key.title, band),
					`sample {index} at y{band.y} sits under the title tap row`
				)
			end
		end
	end)

	t:test(
		"the two columns clear each other at the narrowest card (340 px) and not at 100 px",
		function()
			local key = bands()
			assert(
				MapKeyLayout.columnsSeparate(340, key.columns),
				"the columns touch on a 340 px card"
			)
			assert(
				MapKeyLayout.columnsSeparate(660, key.columns),
				"the columns touch on a 660 px card"
			)
			assert(
				not MapKeyLayout.columnsSeparate(100, key.columns),
				"100 px was reported as separated"
			)
			assert(
				not MapKeyLayout.columnsSeparate(0, key.columns),
				"a zero-width key was reported as fine"
			)
			-- 0.64 * 340 = 217.6 vs 340 - 100 = 240: a 22 px gutter, which is the number a critic can check.
			local gutter = 340 - MapKeyLayout.RIGHT_W - 340 * MapKeyLayout.LEFT_FRACTION
			assert(gutter > 8, `the gutter on the narrowest card is only {gutter} px`)
		end
	)

	t:test("the capture line prints every rect and the verdict", function()
		local key = bands()
		local line = MapKeyLayout.describe(key, "You are #7 of 8 owner colours")
		assert(string.find(line, "key bands:") == 1, `unexpected line head: {line}`)
		assert(string.find(line, "title") ~= nil, "the line does not name the title band")
		assert(
			string.find(line, "You are #7 of 8 owner colours") ~= nil,
			"the caption text is missing"
		)
		assert(
			string.find(line, "no overlap") ~= nil,
			`the line does not state the verdict: {line}`
		)
		assert(string.find(line, "height 214px") ~= nil, `the derived height is missing: {line}`)
		assert(string.find(line, "right col 100px") ~= nil, `the right column is missing: {line}`)
	end)

	t:test("the compact summary (the capture-ready line) names all four rects", function()
		local key = bands()
		local line = MapKeyLayout.summary(key)
		assert(string.find(line, "key 0..56") ~= nil, `the title rect is missing: {line}`)
		assert(string.find(line, "rows 56..188") ~= nil, `the rows rect is missing: {line}`)
		assert(
			string.find(line, "owners 128..160") ~= nil,
			`the owner strip rect is missing: {line}`
		)
		assert(string.find(line, "caption 188..208") ~= nil, `the caption rect is missing: {line}`)
		assert(string.find(line, "(no overlap)") ~= nil, `the verdict is missing: {line}`)
		local empty = MapKeyLayout.summary(bands(0, 0))
		assert(string.find(empty, "rows 56..56") ~= nil, `an empty key broke the row rect: {empty}`)
	end)

	t:test("zero bands still produce a usable key (collapse / empty-city safety)", function()
		local key = bands(0, 0)
		assert(#key.rows == 0 and #key.kinds == 0, "0 bands did not stay 0")
		assert(#MapKeyLayout.conflicts(key) == 0, "an empty key reported a conflict")
		assert(
			key.caption.y >= key.title.y + key.title.h,
			"an empty key put the caption inside the title row"
		)
	end)
end
