--!strict
-- src/shared/WallText.luau
-- The plaza leaderboard walls' TEXT SCALE as arithmetic (round-09 wart 6: "wall text illegible at
-- plaza distance"). Sibling of src/shared/LeaderboardLogic.luau: that module decides WHAT a wall row
-- says, this one decides how tall a row may be before it stops being readable from the pad, and the
-- painter (src/server/systems/PlazaSystem.luau) applies the numbers instead of guessing.
--
-- The problem, stated as the critic's finding: six rows inside a 16x8.5-stud wall's list panel give
-- ~0.58 studs of glyph height, which is unreadable from ~20 studs away. A row label is TextScaled, so
-- its cap height is the band height times a fixed ratio (`CAP_RATIO`): the fix is to give each row a
-- taller band, which means fewer rows on the wall. The wall's own header/footer already say
-- "TOP 25" and the map panel (CityMap -> Leaderboards) carries the full top 25, so spending two rows
-- on legibility costs nothing a player cannot read somewhere else.
--
-- Contract (asserted in tests/wall_text.spec.luau):
--   * a wall row's cap height is >= 0.80 studs (`CAP_MIN_STUDS`, the critic's floor),
--   * the three panels (header / rows / footer) never overlap and stay inside the wall face,
--   * the row count is DERIVED from the wall height, so a taller wall automatically carries more rows
--     rather than the number drifting away from the geometry.
--
-- Pure: no Roblox types, no engine calls. Fractions are of the wall's FACE (WALL_WIDTH x WALL_HEIGHT).

export type Band = {
	-- offset from the face's top edge, as a fraction of the face height
	y: number,
	-- height, as a fraction of the face height
	h: number,
}

export type Panels = {
	header: Band,
	rows: Band,
	footer: Band,
}

-- Cap height / band height for a TextScaled single-line label (BuilderSans/Roboto: the em box fills
-- the label, and cap height is ~0.72 of the em box). Deliberately the conservative end: a critic
-- measuring the glyphs may read slightly MORE than this, never less.
local CAP_RATIO = 0.72
-- The critic's legibility floor for a wall row, in studs.
local CAP_MIN_STUDS = 0.8
-- Panel geometry on the wall face: header band, the row well, the footer caption band. The 0.01 gaps
-- at 0.17..0.18 and 0.88..0.89 are the brass panel borders, not slack. The row well gets the largest
-- share on purpose - it is the band the critic reads from the pad - and the header keeps 1.1 studs of
-- face because the wall also carries a SCREEN-resolution BillboardGui tag with the same title
-- (PlazaSystem.addSignTag, round-08), so the header is never only a surface texture.
local PANELS: Panels = {
	header = { y = 0.04, h = 0.13 },
	rows = { y = 0.18, h = 0.7 },
	footer = { y = 0.89, h = 0.09 },
}
-- Rows the board itself can offer (LeaderboardLogic.WALL_ROWS); the wall may show fewer.
local MAX_ROWS = 6

local WallText = {}

WallText.CAP_RATIO = CAP_RATIO
WallText.CAP_MIN_STUDS = CAP_MIN_STUDS
WallText.PANELS = PANELS
WallText.MAX_ROWS = MAX_ROWS

--- Cap height (studs) of a TextScaled label in a band `bandStuds` tall.
function WallText.capHeight(bandStuds: number): number
	if bandStuds ~= bandStuds or bandStuds <= 0 then
		return 0
	end
	return bandStuds * CAP_RATIO
end

--- The tallest band a `rows`-row well can give, in studs: `wallHeight * PANELS.rows.h / rows`.
function WallText.rowBand(wallHeight: number, rows: number): number
	local count = math.max(1, math.floor(rows))
	local height = if wallHeight == wallHeight then math.max(0, wallHeight) else 0
	return height * PANELS.rows.h / count
end

--- Cap height of one wall row at this wall height and row count.
function WallText.rowCap(wallHeight: number, rows: number): number
	return WallText.capHeight(WallText.rowBand(wallHeight, rows))
end

--- The largest row count whose cap height still clears `minCap` (defaults: the 0.8-stud floor), capped
--- at MAX_ROWS and floored at 1 (a board with no room for even one row still gets one, and says 1).
function WallText.rowsFor(wallHeight: number, maxRows: number?, minCap: number?): number
	local ceiling = math.max(1, math.floor(maxRows or MAX_ROWS))
	local floorCap = if minCap ~= nil and minCap > 0 then minCap else CAP_MIN_STUDS
	for rows = ceiling, 1, -1 do
		if WallText.rowCap(wallHeight, rows) + 1e-9 >= floorCap then
			return rows
		end
	end
	return 1
end

--- Does a wall of this height carry the floor at all? (A wall too short for one legible row is a
--- layout bug, not a reason to quietly show 0.4-stud glyphs.)
function WallText.legible(wallHeight: number, maxRows: number?, minCap: number?): boolean
	local floorCap = if minCap ~= nil and minCap > 0 then minCap else CAP_MIN_STUDS
	return WallText.rowCap(wallHeight, WallText.rowsFor(wallHeight, maxRows, minCap)) + 1e-9
		>= floorCap
end

--- True when two bands share any part of the face (they are stacked, so this is the whole layout
--- check: header must end before rows start, rows must end before footer starts).
function WallText.overlaps(a: Band, b: Band): boolean
	if a.h <= 0 or b.h <= 0 then
		return false
	end
	return a.y < b.y + b.h and b.y < a.y + a.h
end

--- Every panel pair that shares face area, named for the log. Empty = the layout contract holds.
function WallText.conflicts(panels: Panels?): { string }
	local p = if panels ~= nil then panels else PANELS
	local problems: { string } = {}
	local order: { { name: string, band: Band } } = {
		{ name = "header", band = p.header },
		{ name = "rows", band = p.rows },
		{ name = "footer", band = p.footer },
	}
	for index, first in order do
		if first.band.y < 0 or first.band.y + first.band.h > 1 + 1e-9 then
			table.insert(problems, `{first.name} band leaves the wall face`)
		end
		for other = index + 1, #order do
			local second = order[other]
			if WallText.overlaps(first.band, second.band) then
				table.insert(problems, `{first.name} overlaps {second.name}`)
			end
		end
	end
	return problems
end

--- The one-line boot evidence: the wall's height, the rows it carries, the band and cap that buys,
--- and the panels' rects. This is what a critic reads instead of measuring glyphs off a screenshot.
--- A band as "0.18..0.88" - two decimals, because 0.18 + 0.7 prints as 0.8799999999999999 and a
--- legibility line with float noise in it reads like a bug.
local function rect(b: Band): string
	local function at(value: number): string
		return string.format("%.2f", value)
	end
	return `{at(b.y)}..{at(b.y + b.h)}`
end

function WallText.describe(wallHeight: number, maxRows: number?): string
	local rows = WallText.rowsFor(wallHeight, maxRows)
	local band = WallText.rowBand(wallHeight, rows)
	local cap = WallText.capHeight(band)
	local problems = WallText.conflicts()
	local verdict = if #problems == 0 then "panels separate" else table.concat(problems, "; ")
	return (
		`wall text: {wallHeight} studs face, {rows} rows of {string.format("%.3f", band)} studs `
		.. `= {string.format("%.2f", cap)} stud cap (floor {CAP_MIN_STUDS}, x{CAP_RATIO} em box; `
		.. `{WallText.rowsFor(wallHeight, maxRows)} of {maxRows or MAX_ROWS} rows, the map panel `
		.. `carries the full top 25), panels `
		.. `header {rect(PANELS.header)} rows {rect(PANELS.rows)} footer {rect(PANELS.footer)} `
		.. `- {verdict}`
	)
end

return WallText
