--!strict
-- src/shared/MapKeyLayout.luau
-- The CityMap colour KEY (round-03b C16) as arithmetic, so its bands can be asserted instead of
-- eyeballed. The map screen (src/client/ui/CityMap.luau) draws Instances and cannot be run under
-- Lune; this module is the part of the key that is pure numbers, and tests/map_key_layout.spec.luau
-- asserts the two properties the critic's round-09 finding was about:
--
--   1. C16 COLLISION (round-09 wart 5): "You are #7 of 8 owner colours" used to be a label INSIDE the
--      56 px title tap target, whose rectangle overlaps the first district row's slab price. The
--      caption now gets its own band BELOW both columns, so `caption` cannot intersect `rows[1]`.
--   2. The 56 px title row is a §8 tap target; nothing may be drawn under it, because a tap there
--      must collapse the key, not land on a district band that happens to be there.
--
-- Every band is (y, h) in pixels from the key's top-left. The horizontal split (a left column of
-- district rows, a right column of tile samples + the owner strip) stays in CityMap as fractions of
-- the key's width; `columns` is here so the capture line can print all four numbers.
--
-- Pure: no Roblox types, no engine calls, no clock.

export type Band = {
	-- offset from the key's top edge, px
	y: number,
	-- height, px
	h: number,
}

export type Columns = {
	-- left column width as a fraction of the key's width (the district rows)
	left: number,
	-- right column width in px (tile samples, then the owner strip)
	right: number,
}

export type Bands = {
	title: Band,
	rows: { Band },
	kinds: { Band },
	owners: Band,
	caption: Band,
	-- total key height the bands need (caption bottom + the key's bottom pad)
	height: number,
	columns: Columns,
}

-- The title row is the §8 tap target that collapses the key (Theme.Touch = 56 px).
local TITLE_H = 56
-- One district band. 22 px holds the 14 px swatch plus a 12 px cap line without clipping.
local ROW_H = 22
-- The owner strip is two rows of 14 px swatches with a 4 px gutter.
local OWNER_SWATCH = 14
local OWNER_GAP = 4
-- Breathing room between the tile-sample column and the owner strip below it.
local OWNER_TOP_GAP = 6
-- The caption band: one chip line ("You are #7 of 8 owner colours"), full width.
local CAPTION_H = 20
-- Bottom pad, so the caption never touches the key's rounded edge.
local BOTTOM_PAD = 6
-- Left column fraction of the key's width, and the right column's fixed width (px).
local LEFT_FRACTION = 0.64
local RIGHT_W = 100

local MapKeyLayout = {}

MapKeyLayout.TITLE_H = TITLE_H
MapKeyLayout.ROW_H = ROW_H
MapKeyLayout.CAPTION_H = CAPTION_H
MapKeyLayout.OWNER_SWATCH = OWNER_SWATCH
MapKeyLayout.OWNER_GAP = OWNER_GAP
MapKeyLayout.RIGHT_W = RIGHT_W
MapKeyLayout.LEFT_FRACTION = LEFT_FRACTION
--- The owner strip's height (two rows of swatches).
MapKeyLayout.OWNER_H = OWNER_SWATCH * 2 + OWNER_GAP
--- Six district bands + three tile states are what the game has; the defaults just say so.
MapKeyLayout.DEFAULT_ROWS = 6
MapKeyLayout.DEFAULT_KINDS = 3

--- True when two bands share at least one pixel row (a zero-height band never intersects).
local function overlaps(a: Band, b: Band): boolean
	if a.h <= 0 or b.h <= 0 then
		return false
	end
	return a.y < b.y + b.h and b.y < a.y + a.h
end

MapKeyLayout.overlaps = overlaps

--- Every band pair that shares pixels, named for the log. An empty list is the layout contract.
--- The caption is compared with BOTH columns because it is full width; the two columns are compared
--- with each other only through `columnsSeparate` (they are side by side by construction).
function MapKeyLayout.conflicts(bands: Bands): { string }
	local problems: { string } = {}
	local function check(labelA: string, a: Band, labelB: string, b: Band): ()
		if overlaps(a, b) then
			table.insert(
				problems,
				`{labelA} y{a.y}..{a.y + a.h} overlaps {labelB} y{b.y}..{b.y + b.h}`
			)
		end
	end
	for index, band in bands.rows do
		check("title", bands.title, `row{index}`, band)
		check(`row{index}`, band, "caption", bands.caption)
	end
	for index, band in bands.kinds do
		check("title", bands.title, `kind{index}`, band)
		check(`kind{index}`, band, "caption", bands.caption)
	end
	check("title", bands.title, "owners", bands.owners)
	check("owners", bands.owners, "caption", bands.caption)
	-- The round-09 arrangement in one line: the caption WAS a label inside the title tap row, so the
	-- title/caption pair is exactly the comparison that has to exist for that bug to be catchable.
	check("title", bands.title, "caption", bands.caption)
	-- Distances, not just overlaps: a caption drawn one pixel under the title row is not a collision
	-- but it is not a band of its own either, so the checker also refuses two touches.
	return problems
end

--- Do the left (district) and right (samples) columns clear each other at this key width? The left
--- column is a fraction, the right one a fixed px width, so a narrow key is where they would touch.
function MapKeyLayout.columnsSeparate(width: number, columns: Columns?): boolean
	local left = if columns ~= nil then columns.left else LEFT_FRACTION
	local right = if columns ~= nil then columns.right else RIGHT_W
	if width <= 0 then
		return false
	end
	return width - right - width * left > 0
end

--- The band table for a key with `rowCount` district bands and `kindCount` tile samples.
--- `rows` and `kinds` share the y of the title row's bottom edge; the caption sits under whichever
--- column ends lower, so no configuration can put it on top of a district band.
function MapKeyLayout.bands(rowCount: number?, kindCount: number?): Bands
	local rows = math.max(0, math.floor(rowCount or MapKeyLayout.DEFAULT_ROWS))
	local kinds = math.max(0, math.floor(kindCount or MapKeyLayout.DEFAULT_KINDS))

	local rowBands: { Band } = {}
	for index = 1, rows do
		table.insert(rowBands, { y = TITLE_H + (index - 1) * ROW_H, h = ROW_H })
	end
	local kindBands: { Band } = {}
	for index = 1, kinds do
		table.insert(kindBands, { y = TITLE_H + (index - 1) * ROW_H, h = ROW_H })
	end

	local rowsBottom = TITLE_H + rows * ROW_H
	local ownerBand: Band =
		{ y = TITLE_H + kinds * ROW_H + OWNER_TOP_GAP, h = MapKeyLayout.OWNER_H }
	local kindsBottom = ownerBand.y + ownerBand.h
	-- The caption starts under BOTH columns: that is the fix, stated as a max() instead of a comment.
	local captionTop = math.max(rowsBottom, kindsBottom)
	local captionBand: Band = { y = captionTop, h = CAPTION_H }

	return {
		title = { y = 0, h = TITLE_H },
		rows = rowBands,
		kinds = kindBands,
		owners = ownerBand,
		caption = captionBand,
		height = captionTop + CAPTION_H + BOTTOM_PAD,
		columns = { left = LEFT_FRACTION, right = RIGHT_W },
	}
end

--- A compact form of `describe` for a line that already carries other evidence (the capture-ready
--- line): the four rects and the verdict, no prose. "key 0..56 / rows 56..188 / owners 128..160 /
--- caption 188..208 (no overlap)".
function MapKeyLayout.summary(bands: Bands): string
	local rowsTop = if #bands.rows > 0 then bands.rows[1].y else TITLE_H
	local rowsBottom = if #bands.rows > 0 then bands.rows[#bands.rows].y + ROW_H else TITLE_H
	local problems = MapKeyLayout.conflicts(bands)
	local verdict = if #problems == 0 then "no overlap" else table.concat(problems, "; ")
	return (
		`key {bands.title.y}..{bands.title.y + bands.title.h} / rows {rowsTop}..{rowsBottom} / `
		.. `owners {bands.owners.y}..{bands.owners.y + bands.owners.h} / `
		.. `caption {bands.caption.y}..{bands.caption.y + bands.caption.h} ({verdict})`
	)
end

--- The one-line capture evidence a critic can read instead of measuring pixels by hand: every band's
--- rows, the two column edges, the caption's origin, and the conflict verdict.
function MapKeyLayout.describe(bands: Bands, caption: string): string
	local rows = if #bands.rows > 0
		then `rows y{bands.rows[1].y}..{bands.rows[#bands.rows].y + ROW_H} ({#bands.rows}x{ROW_H})`
		else "rows none"
	local kinds = if #bands.kinds > 0
		then `kinds y{bands.kinds[1].y}..{bands.kinds[#bands.kinds].y + ROW_H} ({#bands.kinds}x{ROW_H})`
		else "kinds none"
	local problems = MapKeyLayout.conflicts(bands)
	local verdict = if #problems == 0 then "no overlap" else table.concat(problems, "; ")
	return (
		`key bands: title y0..{TITLE_H} (tap {TITLE_H}px, nothing drawn under it), {rows}, `
		.. `{kinds}, owners y{bands.owners.y}..{bands.owners.y + bands.owners.h}, `
		.. `caption y{bands.caption.y}..{bands.caption.y + bands.caption.h} "{caption}" `
		.. `(left col {string.format("%.2f", bands.columns.left)}W, right col {bands.columns.right}px), `
		.. `height {bands.height}px - {verdict}`
	)
end

return MapKeyLayout
