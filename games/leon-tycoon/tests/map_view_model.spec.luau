--!strict
-- tests/map_view_model.spec.luau
-- Headless contract for the City Map screen's PURE half (GAME_SPEC §8 Screens: "City Map (district
-- stars, slab prices, ownership)").
--
-- The screen itself (src/client/ui/CityMap.luau) draws Instances and is therefore Studio-only; every
-- block tint, key entry, count and detail line it renders comes from src/shared/MapViewModel.luau,
-- which is engine-free and loads here through the runner's module map (`m["game/..."]`).
--
-- What the specs pin down:
--   * 48 blocks in CityLogic order, with the §3 district/★/price rows (no second copy to drift),
--   * the colour contract: un-owned land <= 0.35 saturation, owner colours >= 0.55 and equal to
--     CityLogic.ownerColor, the park still green, marks contrast by luminance on every fill,
--   * kinds: for sale / plots / business, and the park never for sale,
--   * junk tolerance: a half-synced or hostile payload never raises (bad block ids, NaN user ids),
--   * the detail card, the bottom-right key and the prev/next walk (the 56 px path on a phone),
--   * money formatting identical to the manage panel's for whole amounts.
--
-- Run: `lune run tools/test.luau leon-tycoon`.

return function(t, m)
	local VM = m["game/MapViewModel"]
	local CityLogic = m["game/CityLogic"]
	local ManageViewModel = m["game/ManageViewModel"]

	local function has(text: string, needle: string): boolean
		return string.find(text, needle, 1, true) ~= nil
	end

	local function countKeys(map: { [any]: any }): number
		local n = 0
		for _ in map do
			n += 1
		end
		return n
	end

	local function checkRgb(rgb: { r: number, g: number, b: number }, label: string): ()
		local values = { rgb.r, rgb.g, rgb.b }
		local names = { "r", "g", "b" }
		for index = 1, 3 do
			local value = values[index]
			assert(
				type(value) == "number",
				`{label} {names[index]} is {type(value)}, expected a number`
			)
			assert(value >= 0 and value <= 255, `{label} {names[index]} is {value}, outside 0..255`)
			assert(value == math.floor(value), `{label} {names[index]} is {value}, not an integer`)
		end
	end

	local function sameRgb(
		a: { r: number, g: number, b: number },
		b: { r: number, g: number, b: number }
	): boolean
		return a.r == b.r and a.g == b.g and a.b == b.b
	end

	--- The client's known state, defaulting to "a fresh player who owns nothing".
	local function state(overrides: { [string]: unknown }?): { [string]: unknown }
		local base: { [string]: unknown } = {
			ownedSlabs = {},
			businessSlabs = {},
			ownerBlocks = nil,
			localUserId = 4242,
		}
		if overrides ~= nil then
			for key, value in overrides do
				base[key] = value
			end
		end
		return base
	end

	local function find(models: { any }, blockId: string): any
		for _, model in models do
			if model.id == blockId then
				return model
			end
		end
		return nil
	end

	-- ── Hints and geometry ───────────────────────────────────────────────────────────────────

	t:test("canal / bridge / pier hints agree with the city grid", function()
		assert(
			VM.CANAL_COLUMN == CityLogic.BLOCKS_W,
			`CANAL_COLUMN is {VM.CANAL_COLUMN}, CityLogic.BLOCKS_W is {CityLogic.BLOCKS_W}`
		)
		assert(VM.CANAL_COLUMN == 8, `CANAL_COLUMN is {VM.CANAL_COLUMN}, expected 8`)
		assert(#VM.BRIDGE_ROWS == 2, `expected 2 bridges, got {#VM.BRIDGE_ROWS}`)
		assert(VM.BRIDGE_ROWS[1] == 1 and VM.BRIDGE_ROWS[2] == 4, "bridges moved off rows 1 and 4")
		assert(VM.STATION_ROW == 1, `STATION_ROW is {VM.STATION_ROW}, expected 1 (north bridge)`)
		for _, row in VM.PIER_ROWS do
			assert(row >= 1 and row <= CityLogic.BLOCKS_H, `pier row {row} is outside the grid`)
		end
		for _, row in VM.BRIDGE_ROWS do
			assert(row >= 1 and row <= CityLogic.BLOCKS_H, `bridge row {row} is outside the grid`)
		end
	end)

	t:test("cell geometry fills the tile area exactly and never overlaps the canal", function()
		local aspect = VM.gridAspect(CityLogic)
		local expected = (8 + 7 * 0.16 + 0.08 + 0.62) / (6 + 5 * 0.16)
		assert(
			math.abs(aspect - expected) < 1e-9,
			`gridAspect is {aspect}, expected {expected} (8x6 blocks + a canal band)`
		)

		local tileW, tileH = VM.cellSize(CityLogic)
		local canalX, canalW = VM.canalRect(CityLogic)
		assert(math.abs(canalX + canalW - 1) < 1e-9, "the canal band does not reach the east edge")

		local lastX = 0
		for col = 1, 8 do
			local x = VM.cellPosition(CityLogic, 1, col)
			assert(x > lastX or col == 1, `column {col} did not move right`)
			assert(x >= 0 and x + tileW <= 1, `column {col} leaves the tile area`)
			assert(x + tileW <= canalX + 1e-9, `column {col} overlaps the canal band`)
			lastX = x
		end
		for row = 1, 6 do
			local _, y = VM.cellPosition(CityLogic, row, 1)
			assert(y >= 0 and y + tileH <= 1 + 1e-9, `row {row} leaves the tile area`)
		end
		-- One block plus its street must fit before the next block starts.
		local x1 = VM.cellPosition(CityLogic, 1, 1)
		local x2 = VM.cellPosition(CityLogic, 1, 2)
		assert(x2 - x1 > tileW, "there is no street gap between two blocks")
	end)

	-- ── Block models ────────────────────────────────────────────────────────────────────────

	t:test("the map models all 48 blocks in CityLogic order", function()
		local models = VM.blocks(CityLogic, state())
		assert(#models == 48, `expected 48 blocks, got {#models}`)
		local authoritative = CityLogic.allBlockIds()
		for index, model in models do
			assert(
				model.id == authoritative[index],
				`block {index} is {model.id}, expected {authoritative[index]}`
			)
		end
		assert(models[1].id == "B11", `first block is {models[1].id}`)
		assert(models[#models].id == "B68", `last block is {models[#models].id}`)
	end)

	t:test("every block carries the §3 district row (stars and slab price)", function()
		local models = VM.blocks(CityLogic, state())
		for _, model in models do
			local district = CityLogic.districtForBlock(model.row, model.col)
			local info = CityLogic.districtData(district)
			assert(
				model.district == district,
				`{model.id} district is {model.district}, expected {district}`
			)
			assert(
				model.stars == info.stars,
				`{model.id} stars is {model.stars}, expected {info.stars}`
			)
			assert(
				model.slabPrice == info.slabPrice,
				`{model.id} price is {model.slabPrice}, expected {info.slabPrice}`
			)
			assert(
				model.priceText == VM.priceText(info.slabPrice),
				`{model.id} priceText is {model.priceText}`
			)
			assert(
				model.pips == model.stars,
				`{model.id} draws {model.pips} pips for {model.stars} stars`
			)
			assert(model.pips >= 1 and model.pips <= 5, `{model.id} pips are {model.pips}`)
		end
	end)

	t:test("un-owned land is muted (<= 0.35 saturation) and the park stays green", function()
		local models = VM.blocks(CityLogic, state())
		for _, model in models do
			checkRgb(model.fill, `{model.id} fill`)
			if not model.owned then
				local saturation = VM.saturation(model.fill)
				if model.isPark then
					assert(saturation > 0.25, `park block {model.id} lost its green ({saturation})`)
					assert(
						model.fill.g > model.fill.r and model.fill.g > model.fill.b,
						`park block {model.id} is not green`
					)
				else
					assert(
						saturation <= 0.35,
						`un-owned {model.id} is {saturation} saturated, round-02 caps it at 0.35`
					)
					assert(saturation > 0.02, `un-owned {model.id} lost all colour ({saturation})`)
				end
			end
		end
	end)

	t:test("every tile keeps a saturated district outline around the muted fill", function()
		local models =
			VM.blocks(CityLogic, state({ ownedSlabs = { "B12:S11" }, ownerBlocks = { B13 = 777 } }))
		for _, model in models do
			checkRgb(model.edge, `${model.id} edge`)
			assert(
				model.edgeHex == VM.toHex(model.edge),
				`${model.id} edgeHex does not match its edge colour`
			)
			local outline = CityLogic.blockOutlineColor(model.row, model.col)
			assert(
				model.edge.r == outline.r
					and model.edge.g == outline.g
					and model.edge.b == outline.b,
				`${model.id} edge left the CityLogic district colour`
			)
			assert(
				VM.saturation(model.edge) >= 0.35,
				`${model.id} district outline is only ${VM.saturation(model.edge)} saturated`
			)
			if model.isPark then
				assert(model.edge.g > model.edge.r, `park ${model.id} outline is not green`)
			end
		end
	end)

	t:test("owner colours are the saturated CityLogic palette, exactly", function()
		local ownedSlabs = { "B12:S11", "B12:S12", "B33:S21" }
		local models = VM.blocks(CityLogic, state({ ownedSlabs = ownedSlabs, localUserId = 4242 }))
		local localId = CityLogic.ownerColor(4242)
		for _, model in models do
			if model.owned then
				assert(sameRgb(model.fill, localId), `{model.id} did not paint the owner colour`)
				assert(
					model.fillHex == CityLogic.ownerColorHex(4242),
					`{model.id} hex is {model.fillHex}`
				)
				assert(
					VM.saturation(model.fill) >= 0.55,
					`owned {model.id} is only {VM.saturation(model.fill)} saturated`
				)
				assert(model.ownerId == 4242, `{model.id} owner is {tostring(model.ownerId)}`)
			end
		end
		assert(find(models, "B12").isYours, "B12 should be the local player's")
		assert(find(models, "B33").isYours, "B33 should be the local player's")
	end)

	t:test("kinds: for sale / plots / business", function()
		local plots = VM.blocks(CityLogic, state({ ownedSlabs = { "B12:S11", "B12:S12" } }))
		local plotsBlock = find(plots, "B12")
		assert(plotsBlock.kind == "plots", `B12 kind is {plotsBlock.kind}, expected plots`)
		assert(plotsBlock.owned, "B12 should be owned")
		assert(plotsBlock.plots == 2, `B12 plots is {plotsBlock.plots}, expected 2`)
		assert(plotsBlock.businesses == 0, `B12 businesses is {plotsBlock.businesses}`)
		assert(not plotsBlock.forSale, "an owned block is not for sale")

		local built = VM.blocks(
			CityLogic,
			state({ ownedSlabs = { "B12:S11" }, businessSlabs = { "B12:S11" } })
		)
		local builtBlock = find(built, "B12")
		assert(builtBlock.kind == "building", `B12 kind is {builtBlock.kind}, expected building`)
		assert(builtBlock.businesses == 1, `B12 businesses is {builtBlock.businesses}`)

		local ambience = find(VM.blocks(CityLogic, state()), "B12")
		assert(ambience.kind == "ambience", `fresh B12 kind is {ambience.kind}`)
		assert(ambience.forSale, "a fresh block is for sale")
		assert(not ambience.isYours, "a fresh block is nobody's")
	end)

	t:test("the park blocks are protected and never for sale", function()
		local models = VM.blocks(CityLogic, state())
		local parks: { string } = {}
		for _, model in models do
			assert(model.isCanalHint == nil, "blocks must not carry a stray isCanalHint field")
			if model.isPark then
				table.insert(parks, model.id)
			end
			assert(not (model.isPark and model.forSale), `park block {model.id} is for sale`)
		end
		table.sort(parks)
		assert(#parks == 4, `expected 4 park blocks, got {#parks}`)
		assert(
			table.concat(parks, ",") == "B34,B35,B44,B45",
			`park blocks are {table.concat(parks, ",")}, expected B34,B35,B44,B45`
		)
	end)

	t:test("the canal column is flagged, and only the canal column", function()
		local models = VM.blocks(CityLogic, state())
		local canalBlocks = 0
		for _, model in models do
			if model.onCanal then
				canalBlocks += 1
				assert(
					model.col == 8,
					`{model.id} is flagged onCanal but sits in column {model.col}`
				)
				assert(model.district == "Docks", `canal block {model.id} is {model.district}`)
			else
				assert(model.col ~= 8, `{model.id} faces the canal but is not flagged`)
			end
		end
		-- 6 rows of Docks sit against the water (the grid is 8 wide, 6 tall).
		assert(
			canalBlocks == CityLogic.BLOCKS_H,
			`expected {CityLogic.BLOCKS_H} canal-facing blocks, got {canalBlocks}`
		)
	end)

	-- ── Junk tolerance ──────────────────────────────────────────────────────────────────────

	t:test("the CitySync ownerBlocks map wins, junk entries are ignored", function()
		local models = VM.blocks(
			CityLogic,
			state({
				ownerBlocks = {
					B13 = 777,
					B99 = 1,
					nope = 1,
					B14 = "not a user id",
					B15 = 0 / 0,
					B16 = -4,
				},
				ownedSlabs = { "B13:S11" },
				localUserId = 4242,
			})
		)
		local rival = find(models, "B13")
		assert(rival.ownerId == 777, `B13 owner is {tostring(rival.ownerId)}, payload said 777`)
		assert(not rival.isYours, "B13 belongs to another player")
		assert(rival.kind == "plots", `B13 kind is {rival.kind}`)
		for _, blockId in { "B14", "B15", "B16" } do
			local model = find(models, blockId)
			assert(not model.owned, `{blockId} took a junk owner id`)
			assert(model.forSale, `{blockId} should still be for sale`)
		end
		assert(#models == 48, `junk owner ids changed the block count to {#models}`)
	end)

	t:test("empty and hostile states never raise", function()
		local cases = {
			state(),
			state({ ownedSlabs = { "", "nonsense", "B99:S99" }, localUserId = nil }),
			state({ ownerBlocks = {}, localUserId = 0 / 0 }),
			state({ ownedSlabs = {}, businessSlabs = {}, localUserId = -1 }),
		}
		for index, case in cases do
			local models = VM.blocks(CityLogic, case)
			assert(#models == 48, `case {index}: {#models} blocks`)
		end
		local empty = VM.blocks(CityLogic, state())
		local counts = VM.counts(empty)
		assert(counts.owned == 0, `fresh city has {counts.owned} owned blocks`)
		assert(counts.forSale == 44, `fresh city has {counts.forSale} blocks for sale, expected 44`)
		assert(counts.parks == 4, `fresh city has {counts.parks} park blocks`)
	end)

	t:test("blockAt returns nil for junk ids instead of raising", function()
		local case = state({ ownedSlabs = { "B12:S11" } })
		assert(VM.blockAt(CityLogic, case, nil) == nil, "nil id should be nil")
		for _, junk in { "", "B99", "nope", "B1", "B11:S11" } do
			assert(VM.blockAt(CityLogic, case, junk) == nil, `junk id "{junk}" produced a block`)
		end
		local park = VM.blockAt(CityLogic, case, "B34")
		assert(park ~= nil and park.isPark, "B34 should be the park block")
		local b12 = VM.blockAt(CityLogic, case, "B12")
		assert(b12 ~= nil and b12.kind == "plots", "B12 should be the player's plot block")
	end)

	-- ── Text and colour maths ───────────────────────────────────────────────────────────────

	t:test("starsGlyphs draws 1..5 ★ and clamps junk", function()
		for stars = 1, 5 do
			local glyphs = VM.starsGlyphs(stars)
			assert(utf8.len(glyphs) == stars, `{stars} stars rendered as {utf8.len(glyphs)} glyphs`)
			assert(has(glyphs, "\u{2605}"), "the star glyph is missing")
		end
		assert(utf8.len(VM.starsGlyphs(0)) == 1, "0 stars should clamp to 1")
		assert(utf8.len(VM.starsGlyphs(-3)) == 1, "-3 stars should clamp to 1")
		assert(utf8.len(VM.starsGlyphs(9)) == 5, "9 stars should clamp to 5")
		assert(utf8.len(VM.starsGlyphs(0 / 0)) == 1, "NaN stars should clamp to 1")
		assert(utf8.len(VM.starsGlyphs(nil)) == 1, "nil stars should clamp to 1")
	end)

	t:test("prices are grouped and match the manage panel's formatter", function()
		assert(VM.priceText(500) == "$500", `500 is {VM.priceText(500)}`)
		assert(VM.priceText(1500) == "$1,500", `1500 is {VM.priceText(1500)}`)
		assert(VM.priceText(25000) == "$25,000", `25000 is {VM.priceText(25000)}`)
		assert(VM.priceText(0) == "$0", `0 is {VM.priceText(0)}`)
		for _, amount in { 0, 5, 500, 1500, 4000, 10000, 25000, 1234567 } do
			assert(
				VM.priceText(amount) == ManageViewModel.moneyText(amount),
				`{amount} is {VM.priceText(amount)} on the map, {ManageViewModel.moneyText(amount)} in the panel`
			)
		end
		assert(has(VM.priceText(0 / 0), VM.GLYPH_NONE), "NaN should render the no-value glyph")
		assert(has(VM.priceText(math.huge), VM.GLYPH_NONE), "inf should render the no-value glyph")
	end)

	t:test("colour maths clamps instead of overflowing", function()
		local black = { r = 0, g = 0, b = 0 }
		local white = { r = 255, g = 255, b = 255 }
		assert(sameRgb(VM.mix(black, white, 0), black), "mix(t=0) is not the start colour")
		assert(sameRgb(VM.mix(black, white, 1), white), "mix(t=1) is not the end colour")
		assert(sameRgb(VM.mix(black, white, -2), black), "mix(t<0) is not clamped")
		assert(sameRgb(VM.mix(black, white, 2), white), "mix(t>1) is not clamped")
		assert(sameRgb(VM.mix(black, white, 0 / 0), black), "mix(NaN) is not clamped")
		assert(VM.luminance(black) == 0, "black luminance is not 0")
		assert(math.abs(VM.luminance(white) - 255) < 1e-9, "white luminance is not 255")
		assert(VM.saturation(black) == 0, "black has saturation")
		assert(VM.saturation({ r = 120, g = 120, b = 120 }) == 0, "grey has saturation")
		assert(VM.saturation({ r = 255, g = 0, b = 0 }) == 1, "pure red is not fully saturated")

		checkRgb(VM.rgb(300, -20, 0 / 0), "rgb clamp")
		assert(VM.toHex({ r = 0, g = 10, b = 255 }) == "#000AFF", "toHex does not zero pad")
		assert(
			VM.toHex(CityLogic.ownerColor(4242)) == CityLogic.ownerColorHex(4242),
			"toHex disagrees with CityLogic"
		)

		local muted = VM.desaturate({ r = 181, g = 72, b = 47 }, 1)
		assert(VM.saturation(muted) <= 0.02, "desaturate(1) is not grey")
		assert(
			sameRgb(VM.desaturate({ r = 181, g = 72, b = 47 }, 0), { r = 181, g = 72, b = 47 }),
			"desaturate(0) changed the colour"
		)
	end)

	t:test("marks stay readable on every fill (contrast by luminance, not hue)", function()
		local models = VM.blocks(
			CityLogic,
			state({
				ownedSlabs = { "B12:S11" },
				ownerBlocks = { B13 = 777, B14 = 778, B15 = 779 },
			})
		)
		local checked = 0
		for _, model in models do
			local gap = math.abs(VM.luminance(model.fill) - VM.luminance(model.pip))
			assert(gap >= 80, `{model.id} marks sit {gap} luminance from the fill`)
			checked += 1
		end
		assert(checked == 48, `checked {checked} fills`)
	end)

	-- ── Detail card ─────────────────────────────────────────────────────────────────────────

	t:test("the detail card explains an un-owned block", function()
		local models = VM.blocks(CityLogic, state())
		local detail = VM.detail(models, "B11")
		assert(detail.hasSelection, "B11 should be selected")
		assert(detail.tone == "sale", `B11 tone is {detail.tone}, expected sale`)
		assert(has(detail.title, "B11"), `title is {detail.title}`)
		assert(has(detail.title, "OldTown"), `title is {detail.title}`)
		assert(has(detail.meta, "★"), `meta lost the star glyph: {detail.meta}`)
		assert(has(detail.meta, "$1,500"), `meta lost the price: {detail.meta}`)
		assert(has(detail.status, "For sale"), `status is {detail.status}`)
		assert(detail.indexText == "1/48", `index text is {detail.indexText}`)
		assert(detail.pips == 2, `B11 pips are {detail.pips}, expected 2 (OldTown)`)
	end)

	t:test("the detail card names the owner of a built block", function()
		local models = VM.blocks(
			CityLogic,
			state({ ownedSlabs = { "B12:S11" }, businessSlabs = { "B12:S11" } })
		)
		local detail = VM.detail(models, "B12")
		assert(detail.tone == "own", `B12 tone is {detail.tone}`)
		assert(has(detail.status, "Owned by you"), `status is {detail.status}`)
		assert(has(detail.status, "1 business"), `status is {detail.status}`)
		assert(has(detail.status, "1/49 plots"), `status is {detail.status}`)
		assert(detail.kind == "building", `B12 kind is {tostring(detail.kind)}`)

		local rival = VM.detail(VM.blocks(CityLogic, state({ ownerBlocks = { B13 = 777 } })), "B13")
		assert(rival.tone == "rival", `B13 tone is {rival.tone}`)
		assert(has(rival.status, "rival"), `status is {rival.status}`)
		assert(
			has(rival.status, "not synced"),
			`a rival's plot count must not be faked: {rival.status}`
		)
	end)

	t:test("the detail card protects the park and handles no selection", function()
		local models = VM.blocks(CityLogic, state())
		local park = VM.detail(models, "B34")
		assert(park.tone == "park", `B34 tone is {park.tone}, expected park`)
		assert(has(park.status, "protected"), `status is {park.status}`)
		assert(has(park.status, "not be bought"), `status is {park.status}`)
		assert(park.pips == 5, `park pips are {park.pips}, expected 5 (Parkside)`)

		for _, missing in { nil, "", "B99", "nope" } do
			local empty = VM.detail(models, missing)
			assert(not empty.hasSelection, `"{tostring(missing)}" produced a selection`)
			assert(empty.tone == "empty", `"{tostring(missing)}" tone is {empty.tone}`)
			assert(has(empty.title, "Tap a block"), `title is {empty.title}`)
			assert(has(empty.meta, "48 blocks"), `meta is {empty.meta}`)
			assert(has(empty.meta, "5 districts"), `meta is {empty.meta}`)
			assert(empty.indexText == VM.GLYPH_NONE, `index text is {empty.indexText}`)
		end
	end)

	t:test("prev / next walk the city row-major and wrap", function()
		local models = VM.blocks(CityLogic, state())
		assert(VM.indexOf(models, "B11") == 1, "B11 is not first")
		assert(VM.indexOf(models, "B68") == 48, "B68 is not last")
		assert(VM.indexOf(models, "nope") == nil, "a junk id has an index")
		assert(VM.neighbourId(models, "B11", 1) == "B12", "next of B11 is not B12")
		assert(VM.neighbourId(models, "B11", -1) == "B68", "prev of B11 does not wrap to B68")
		assert(VM.neighbourId(models, "B68", 1) == "B11", "next of B68 does not wrap to B11")
		assert(VM.neighbourId(models, "B18", 1) == "B21", "next of B18 is not B21")
		assert(VM.neighbourId(models, "B21", -1) == "B18", "prev of B21 is not B18")
		assert(VM.neighbourId(models, "B11", 0 / 0) == "B11", "a NaN step should stay put")
		assert(VM.neighbourId(models, "nope", 1) == nil, "a junk id has a neighbour")
	end)

	-- ── Key ─────────────────────────────────────────────────────────────────────────────────

	t:test("the district key lists the 5 ★ bands in prestige order plus the park", function()
		local entries = VM.districtLegend(CityLogic)
		assert(#entries == 6, `expected 6 key entries, got {#entries}`)
		local order = CityLogic.districtOrder()
		assert(#order == 5, `districtOrder has {#order} entries`)

		local models = VM.blocks(CityLogic, state())
		for index, district in order do
			local entry = entries[index]
			local info = CityLogic.districtData(district)
			assert(entry.key == district, `entry {index} is {entry.key}, expected {district}`)
			assert(has(entry.label, district), `entry label {entry.label} lost the district name`)
			assert(utf8.len(entry.label) >= info.stars, `entry {district} lost its stars`)
			assert(has(entry.label, "\u{2605}"), `entry {district} has no star glyph`)
			assert(
				entry.price == VM.priceText(info.slabPrice),
				`{district} key price is {entry.price}, expected {VM.priceText(info.slabPrice)}`
			)
			-- The swatch must be the EXACT tint the map paints for that band.
			local match = nil
			for _, model in models do
				if model.district == district and not model.isPark and not model.owned then
					match = model
					break
				end
			end
			assert(match ~= nil, `no free {district} block to compare the key against`)
			assert(
				entry.fillHex == match.fillHex,
				`{district} key fill {entry.fillHex} != tile {match.fillHex}`
			)
			assert(
				entry.hex == match.edgeHex,
				`{district} key edge {entry.hex} != tile outline {match.edgeHex}`
			)
		end

		local park = entries[6]
		assert(park.key == "park", `last key entry is {park.key}`)
		assert(park.swatch == "park", `park swatch kind is {park.swatch}`)
		assert(has(park.label, "protected"), `park key label is {park.label}`)
		assert(park.price == "", `park key price is {park.price}, expected an empty price`)
		local parkBlock = find(models, "B34")
		assert(
			park.fillHex == parkBlock.fillHex,
			`park key fill ${park.fillHex} != tile ${parkBlock.fillHex}`
		)
		assert(
			park.hex == parkBlock.edgeHex,
			`park key edge ${park.hex} != tile outline ${parkBlock.edgeHex}`
		)
	end)

	t:test("the kind key names three states with distinct, ASCII labels", function()
		local entries = VM.kindLegend()
		assert(#entries == 3, `expected 3 kind entries, got {#entries}`)
		local seen: { [string]: boolean } = {}
		for index, entry in entries do
			assert(
				entry.id == ({ "ambience", "plots", "building" })[index],
				`kind {index} is {entry.id}`
			)
			assert(not seen[entry.label], `duplicate kind label {entry.label}`)
			seen[entry.label] = true
			assert(#entry.label > 3, `kind label {entry.label} is too short to read`)
			assert(
				string.find(entry.label, "[%z\1-\127]") ~= nil,
				`kind label ${entry.label} is not ASCII`
			)
		end
	end)

	t:test("the owner key lists only owners on the map, you first", function()
		-- Two rivals on two DIFFERENT palette slots (the palette is 8 slots: a userId pair can share).
		local used: { [number]: boolean } = { [CityLogic.ownerColorIndex(4242)] = true }
		local rivals: { number } = {}
		for candidate = 1000, 2000 do
			local slot = CityLogic.ownerColorIndex(candidate)
			if not used[slot] then
				used[slot] = true
				table.insert(rivals, candidate)
			end
			if #rivals == 2 then
				break
			end
		end
		assert(#rivals == 2, "could not find two rivals on distinct palette slots")

		local models = VM.blocks(
			CityLogic,
			state({
				ownedSlabs = { "B12:S11" },
				ownerBlocks = { B13 = rivals[1], B21 = rivals[1], B22 = rivals[2] },
				localUserId = 4242,
			})
		)
		local legend = VM.ownerLegend(CityLogic, models, 4242)
		assert(#legend.swatches == 3, `expected 3 owner swatches, got {#legend.swatches}`)
		assert(legend.swatches[1].isYou, "the player's own colour is not first")
		assert(
			legend.swatches[1].blocks == 1,
			`you own ${legend.swatches[1].blocks} blocks, expected 1`
		)
		assert(legend.swatches[2].blocks == 2, "the busiest rival is not second")
		assert(
			legend.youIndex == CityLogic.ownerColorIndex(4242),
			"youIndex disagrees with CityLogic"
		)
		assert(legend.youHex == CityLogic.ownerColorHex(4242), "youHex disagrees with CityLogic")
		assert(has(legend.caption, "#"), `caption lost the palette slot: ${legend.caption}`)
		assert(has(legend.caption, "8"), `caption lost the palette size: ${legend.caption}`)
		local slots: { [number]: boolean } = {}
		for _, swatch in legend.swatches do
			assert(
				swatch.index >= 1 and swatch.index <= 8,
				`swatch index ${swatch.index} is outside 1..8`
			)
			assert(not slots[swatch.index], `two swatches claim palette slot ${swatch.index}`)
			slots[swatch.index] = true
			-- The hex must be a real palette colour (two userIds CAN hash to one slot: that is the
			-- documented 8-slot mapping, not a duplicate legend entry).
			local matched = false
			for candidate = 1, 64 do
				if CityLogic.ownerColorHex(candidate) == swatch.hex then
					matched = true
					break
				end
			end
			assert(matched, `owner swatch ${swatch.hex} is not in the CityLogic palette`)
		end

		local empty = VM.ownerLegend(CityLogic, VM.blocks(CityLogic, state()), 4242)
		assert(#empty.swatches == 0, `an empty city listed ${#empty.swatches} owners`)
		assert(has(empty.caption, "8"), `caption lost the palette size: ${empty.caption}`)
		assert(empty.youIndex ~= nil, "youIndex should still be known")

		local anonymous = VM.ownerLegend(CityLogic, models, nil)
		assert(anonymous.youIndex == nil, "an anonymous player has a palette slot")
		assert(not anonymous.swatches[1].isYou, "an anonymous player was marked as an owner")
	end)

	t:test("two tycoons who share a palette slot share one swatch", function()
		local first = 9001
		local index = CityLogic.ownerColorIndex(first)
		local second: number? = nil
		for candidate = 9002, 9400 do
			if CityLogic.ownerColorIndex(candidate) == index then
				second = candidate
				break
			end
		end
		assert(second ~= nil, "the 8-slot palette gave 400 consecutive ids 400 slots")

		local models = VM.blocks(
			CityLogic,
			state({ ownerBlocks = { B13 = first, B14 = second, B15 = 7777 }, localUserId = 1 })
		)
		local legend = VM.ownerLegend(CityLogic, models, 1)
		assert(#legend.swatches <= 8, `the key listed ${#legend.swatches} swatches for 8 slots`)
		local shared = nil
		for _, swatch in legend.swatches do
			if swatch.index == index then
				assert(shared == nil, `palette slot ${index} is listed twice`)
				shared = swatch
			end
		end
		assert(shared ~= nil, `palette slot ${index} is missing from the key`)
		assert(shared.blocks >= 2, `the shared swatch counts ${shared.blocks} blocks, expected 2`)
	end)

	t:test("counts and subtitle describe the city in one line", function()
		local models = VM.blocks(
			CityLogic,
			state({ ownedSlabs = { "B12:S11", "B33:S11" }, businessSlabs = { "B12:S11" } })
		)
		local counts = VM.counts(models)
		assert(counts.total == 48, `total is ${counts.total}`)
		assert(counts.yours == 2, `yours is ${counts.yours}, expected 2`)
		assert(counts.buildings == 1, `buildings is ${counts.buildings}`)
		assert(counts.forSale == 42, `for sale is ${counts.forSale}, expected 42`)
		assert(counts.owned + counts.forSale + counts.parks == 48, "the tallies do not add up")

		local subtitle = VM.subtitle(models)
		assert(has(subtitle, "48 blocks"), `subtitle is ${subtitle}`)
		assert(has(subtitle, "42 for sale"), `subtitle is ${subtitle}`)
		assert(has(subtitle, "2 yours"), `subtitle is ${subtitle}`)
		assert(has(subtitle, "1 business"), `subtitle is ${subtitle}`)
		assert(not has(subtitle, "2 businesses"), `subtitle pluralises wrongly: ${subtitle}`)
	end)

	t:test("the model is deterministic for the same state", function()
		local case = state({ ownedSlabs = { "B12:S11" }, ownerBlocks = { B13 = 777 } })
		local first = VM.blocks(CityLogic, case)
		local second = VM.blocks(CityLogic, case)
		assert(#first == #second, "block count changed between two calls")
		for index, model in first do
			local other = second[index]
			assert(model.id == other.id, `block ${index} changed id`)
			assert(model.fillHex == other.fillHex, `${model.id} changed tint between two calls`)
			assert(model.kind == other.kind, `${model.id} changed kind between two calls`)
		end
		assert(countKeys(CityLogic.blockOwners({})) == 0, "blockOwners of nothing is not empty")
	end)
end
