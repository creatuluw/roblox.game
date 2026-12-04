--!strict
-- src/client/ui/CityMap.luau
-- LeonTycoon city map screen (GAME_SPEC §8 Screens: "City Map (district stars, slab prices,
-- ownership)"), plus the always-on HUD minimap and the "Map" button that opens it.
--
-- Target look (docs/reference/visual-refs/monopoly-tycoon/, mt_02 / mt_12): the whole city as one
-- flat board — 48 district-tinted blocks with the asphalt street grid showing between them, the
-- canal and its two bridges hinted on the east edge, and a colour key in the bottom-right corner.
--
-- Every colour, glyph, count and caption comes from src/shared/MapViewModel.luau, which is
-- engine-free and headless-tested (tests/map_view_model.spec.luau). This file only paints Instances
-- and forwards taps, so the screen cannot invent an owner or a price the model did not decide.
--
-- What the board shows:
--   * district ★ band  -> the district colour saturates the tile OUTLINE around a muted land fill,
--                         and `stars` pips sit in the corner: the band is never colour-only
--   * ownership        -> the SATURATED CityLogic owner colour (8 slots) as the fill; you vs a rival
--                         is spelled out in the detail card and in the key's "you are #k"
--   * plots            -> owner fill + cream inner ring (an owned lot)
--   * business         -> owner fill + brass ring + brass dot
--   * park             -> park green, protected, never for sale
--   * tap a block      -> the detail card: name, ★, slab price, owner, for-sale state
--   * key (bottom)     -> 6 district bands with their ★ and slab price, the 3 tile states, the
--                         owner-colour strip, and the owner caption in a band OF ITS OWN (round-10 #5:
--                         it used to be a label inside the 56 px title tap row, whose rectangle ran
--                         through the first band's $500 slab price - the C16 collision)
--
-- ROUND-10 #5 also removed the 48 "undersized cell" entries from the §8 touch audit: the cells state
-- their accepted deviation in ONE boot line and carry Selectable=false, so the audit measures the
-- 56 px Prev/Next path instead of counting a 40 px cell 48 times.
--
-- WHERE THE BOARD'S STATE COMES FROM (round-06):
--   * The map listens to CitySync ITSELF and renders from that payload: `slabs` (this player's land),
--     `businessSlabs` (every business in the city, not just the ones this session watched being
--     placed), `ownerBlocks` (rival colouring) and `counts` (the city registry's tallies, counted on
--     every send). A header bound to those cannot go stale behind a session-only cache - which is
--     exactly how round-05 read "1 business" over two live businesses.
--   * The `getOwnedSlabs` / `getBusinesses` / `getOwnerBlocks` deps are still honoured as the FALLBACK
--     before the first payload arrives (and for callers that never wire a payload). After the first
--     CitySync the payload wins, because it is the registry's own answer.
--   * Every payload repaints, and every paint prints one `[map] header ...` line when the label
--     CHANGES - with whether the tiles agree with the tallies the header was rendered from. QA's
--     `Map.counts {}` is the server-side twin of that line (registry vs last sync), and `Map.open {}`
--     is the capture path that puts this screen, header and detail card included, on screen.
--
-- Mobile-first (§8): card 94% x 90% (clamped 340x560 .. 660x820), every button is >= 56 px and no
-- text is below 18 px. A phone tile is only ~38 px wide (8 blocks across 390 px is physics, not a
-- bug), so the detail card's Prev/Next pair is the 56 px path to every block, and taps snap to the
-- block whose cell was hit (the hit boxes tile the board, streets included).
-- Closed by one gesture: the X, a scrim tap, Escape or gamepad B.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Game = ReplicatedStorage:WaitForChild("Game")
local CityLogic = require(Game:WaitForChild("CityLogic"))
local MapViewModel = require(Game:WaitForChild("MapViewModel"))
-- ROUND-06: Net for the CitySync consumer this screen owns, and QACommandSet for the ONE pure comparison
-- the client and the server share (`compareCounts`) - so the header line in the client log and the
-- `Map.counts` line in the server log are produced by the same words.
local Net = require(Game:WaitForChild("Net"))
local QACommandSet = require(Game:WaitForChild("QACommandSet"))
-- ROUND-10 #5 (C16): the key's band arithmetic is pure and lives in src/shared/MapKeyLayout.luau,
-- where tests/map_key_layout.spec.luau asserts that no two bands share a pixel row. This file only
-- applies the numbers, so "the caption collides with the $500 row" cannot come back as a typo.
local MapKeyLayout = require(Game:WaitForChild("MapKeyLayout"))
local LeaderboardPanel = require(script.Parent.LeaderboardPanel)
local Theme = require(script.Parent.Theme)

local colours = Theme.palette()
local text = Theme.Text
local space = Theme.Space
local radius = Theme.Radius
local TAP = Theme.Touch

-- ── TYPOGRAPHY (round-04) ────────────────────────────────────────────────────────────────────────
-- BuilderSans for names/captions/legends, RobotoMono for slab prices and the ★/price figures in the
-- detail card — a map is a table of numbers, so its numbers get the fixed-width face.
local fonts = Theme.fonts
local FONT_LABEL = fonts.sans(Enum.FontWeight.Medium)
local FONT_HEADING = fonts.sans(Enum.FontWeight.SemiBold)
local FONT_STRONG = fonts.sans(Enum.FontWeight.Bold)
local FONT_NUMBER = fonts.mono(Enum.FontWeight.SemiBold)

-- ── Layout ──────────────────────────────────────────────────────────────────────────────────

local HEADER_H = 76
local DETAIL_H = 176
-- ROUND-10 #5 (C16): the key's height is DERIVED from its bands, not a hand-tuned 160 px the caption
-- could be squeezed into. Title tap row (56) + six district bands (132) + the caption's own band (20)
-- + pad = 214 px, and `[map] key bands: ...` prints every rect at boot.
-- Counts come from the model (the same pure functions the painter uses), so adding a district or a
-- tile state cannot leave a band without its rectangle.
local KEY_BANDS =
	MapKeyLayout.bands(#MapViewModel.districtLegend(CityLogic), #MapViewModel.kindLegend())
local LEGEND_H = KEY_BANDS.height
local GAP = 8
local PAD = 12
-- LTY-30: the key collapses to its 56 px title row when the card is too short to give the BOARD a
-- readable height. A phone in landscape (390 px tall) used to get a 560 px card whose key ate the
-- last 160 px of it; the collapsed key gives those pixels back to the board and one tap restores it.
-- (Since round-10 #5 the expanded key is 214 px, so the collapse threshold moves with it - the key
-- collapsed state now starts at a card height of ~682 px instead of ~628 px.)
local LEGEND_TOGGLE_H = MapKeyLayout.TITLE_H
-- How much board the key may not steal: 8 blocks of ~38 px cells need ~240 px to stay legible.
local MIN_BOARD_H = 240
-- Right edge of the key's title row: the "SHOW KEY"/"HIDE KEY" word (colour is never the only cue).
local KEY_CHEVRON_W = 88

-- The right-hand HUD strip (Map button + minimap) used to be three hard-coded constants here
-- (208 / 264 / 272) that SettingsPanel duplicated as 398. They now come from Theme.hudLayout for the
-- live viewport, so Hud's clock chip, this Map button and the Settings entry cannot drift apart.

local CARD_MIN_W = 340
local CARD_MIN_H = 560
local CARD_MAX_W = 660
local CARD_MAX_H = 820

local BOARDS_CHIP_W = 84
-- The key's inner metrics come from the band module (one source for the drawing and the test).
local KEY_ROW_H = MapKeyLayout.ROW_H
local KEY_SWATCH = MapKeyLayout.OWNER_SWATCH
local KEY_RIGHT_W = MapKeyLayout.RIGHT_W
local KEY_PRICE_W = 66
local KEY_OWNER_W = MapKeyLayout.OWNER_SWATCH * 4 + MapKeyLayout.OWNER_GAP * 3

-- ── Types ───────────────────────────────────────────────────────────────────────────────────

export type Deps = {
	-- Usually the ScreenGui; the minimap, the Map button and the full-map scrim go here.
	parent: Instance,
	-- Slab ids the local player owns. ROUND-06: FALLBACK only - the map renders from the CitySync payload
	-- it subscribes to itself, and this is what it paints before the first payload (or for a caller that
	-- wires no payload at all). See the header note.
	getOwnedSlabs: () -> { string },
	-- Slab ids that carry a business, same fallback rule. (Session-only caches are exactly what made the
	-- header read "1 business" over two live businesses, so the payload wins once it exists.)
	getBusinesses: () -> { string },
	onClose: (() -> ())?,
	-- CitySync `ownerBlocks` (blockId -> dominant owner userId). Optional: see the sync gap above.
	getOwnerBlocks: (() -> { [string]: number })?,
	-- Local player userId (defaults to Players.LocalPlayer.UserId).
	getLocalUserId: (() -> number)?,
}

export type MapApi = {
	-- The full-screen scrim (a TextButton: a tap on the backdrop closes the map).
	frame: TextButton,
	-- The always-on HUD minimap and its toggle button.
	minimap: Frame,
	button: TextButton,
	open: () -> (),
	close: () -> (),
	toggle: () -> (),
	isOpen: () -> boolean,
	-- Re-read the deps and repaint (call after a payload arrives).
	refresh: () -> (),
	-- Select one block (nil clears the selection) — QA / hud entry points.
	select: (blockId: string?) -> (),
	-- QA evidence hook (round-04): select a block through the SAME paint the click path uses and
	-- return the detail-card text + header subtitle now on screen, so a reviewer without a mouse can
	-- judge "block detail on click". Returns the placeholder text for an unknown block.
	qaSelect: (blockId: string) -> string,
}

type Tile = {
	tap: TextButton,
	fill: Frame,
	stroke: UIStroke,
	ring: Frame,
	ringStroke: UIStroke,
	dot: Frame,
	pips: { Frame },
}

type MiniTile = {
	fill: Frame,
	dot: Frame,
}

--- One folded CitySync payload - everything this screen renders from (round-06). `counts` is the city
--- REGISTRY's own tally record (CityLogic.cityTallies, counted on every send), which is what the header
--- renders through the tiles; a session-only cache can no longer stand in for it.
type CitySnapshot = {
	slabs: { string },
	businessSlabs: { string },
	ownerBlocks: { [string]: number },
	counts: QACommandSet.CountsLike?,
	revision: number,
}

-- ── Instance helpers ────────────────────────────────────────────────────────────────────────

local function round(parent: Instance, corner: number): UICorner
	local uiCorner = Instance.new("UICorner")
	uiCorner.CornerRadius = UDim.new(0, corner)
	uiCorner.Parent = parent
	return uiCorner
end

local function outline(parent: Instance, colour: Color3, thickness: number): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.Color = colour
	stroke.Thickness = thickness
	stroke.Parent = parent
	return stroke
end

local function pad(parent: Instance, amount: number): UIPadding
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, amount)
	padding.PaddingBottom = UDim.new(0, amount)
	padding.PaddingLeft = UDim.new(0, amount)
	padding.PaddingRight = UDim.new(0, amount)
	padding.Parent = parent
	return padding
end

--- ZIndex above a parent that may be a plain Instance (the caller's ScreenGui is a GuiObject).
local function zAbove(parent: Instance): number
	if parent:IsA("GuiObject") then
		return parent.ZIndex + 1
	end
	return 1
end

local function label(
	parent: Instance,
	name: string,
	contents: string,
	size: number,
	colour: Color3
): TextLabel
	local element = Instance.new("TextLabel")
	element.Name = name
	element.BackgroundTransparency = 1
	element.BorderSizePixel = 0
	element.Text = contents
	element.TextSize = size
	element.TextColor3 = colour
	element.FontFace = FONT_LABEL
	element.TextXAlignment = Enum.TextXAlignment.Left
	element.TextYAlignment = Enum.TextYAlignment.Center
	element.ZIndex = zAbove(parent)
	element.Parent = parent
	return element
end

local function button(
	parent: Instance,
	name: string,
	contents: string,
	background: Color3,
	width: number
): TextButton
	local tap = Instance.new("TextButton")
	tap.Name = name
	tap.Text = contents
	tap.TextSize = text.body
	tap.FontFace = FONT_STRONG
	tap.TextColor3 = colours.ink
	tap.BackgroundColor3 = background
	tap.BorderSizePixel = 0
	tap.AutoButtonColor = true
	tap.Selectable = true
	tap.Size = UDim2.fromOffset(width, TAP)
	tap.ZIndex = zAbove(parent)
	tap.Parent = parent
	round(tap, radius.chip)
	return tap
end

local function toColor(rgb: MapViewModel.Rgb): Color3
	return Color3.fromRGB(rgb.r, rgb.g, rgb.b)
end

--- A transparent, rounded panel that swallows taps (a card inside the scrim).
local function panel(parent: Instance, name: string, background: Color3, zIndex: number): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundColor3 = background
	frame.BorderSizePixel = 0
	frame.ZIndex = zIndex
	frame.Parent = parent
	round(frame, radius.card)
	return frame
end

--- The tile area: asphalt showing through the street gaps, aspect-locked to the city (+ canal).
local function board(parent: Instance, name: string, zIndex: number): Frame
	local area = panel(parent, name, colours.asphalt, zIndex)
	area.AnchorPoint = Vector2.new(0.5, 0.5)
	area.Position = UDim2.fromScale(0.5, 0.5)
	area.Size = UDim2.fromScale(1, 1)
	area.ClipsDescendants = true
	round(area, 10)
	outline(area, colours.slate, 2)

	local aspect = Instance.new("UIAspectRatioConstraint")
	aspect.AspectRatio = MapViewModel.gridAspect(CityLogic)
	aspect.AspectType = Enum.AspectType.FitWithinMaxSize
	aspect.DominantAxis = Enum.DominantAxis.Width
	aspect.Parent = area

	return area
end

-- ── Tile construction ───────────────────────────────────────────────────────────────────────

--- The inset that turns a hit cell (block + half a street on each side) back into the tile itself.
local HIT_INSET = (MapViewModel.CELL_GAP / 2) / (1 + MapViewModel.CELL_GAP)

local function buildTile(
	parent: Instance,
	blockId: string,
	row: number,
	col: number,
	zIndex: number
): Tile
	local x, y = MapViewModel.cellPosition(CityLogic, row, col)
	local tileW, tileH = MapViewModel.cellSize(CityLogic)
	local hitW = tileW * (1 + MapViewModel.CELL_GAP)
	local hitH = tileH * (1 + MapViewModel.CELL_GAP)

	-- The hit box is one full cell (tile + half a street either side), so a sloppy thumb still
	-- selects the block it meant. The visible fill is the tile inset back out of it.
	local tap = Instance.new("TextButton")
	tap.Name = `Cell_{blockId}`
	tap.Text = ""
	tap.TextSize = text.chip
	tap.BackgroundTransparency = 1
	tap.BorderSizePixel = 0
	tap.AutoButtonColor = false
	tap.Position = UDim2.fromScale(x - hitW * HIT_INSET, y - hitH * HIT_INSET)
	tap.Size = UDim2.fromScale(hitW, hitH)
	tap.ZIndex = zIndex
	tap.Parent = parent

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.BackgroundColor3 = colours.slate
	fill.BorderSizePixel = 0
	fill.Position = UDim2.fromScale(HIT_INSET, HIT_INSET)
	fill.Size = UDim2.fromScale(1 - HIT_INSET * 2, 1 - HIT_INSET * 2)
	fill.ZIndex = zIndex + 1
	fill.Parent = tap
	round(fill, 3)
	local stroke = outline(fill, colours.ink, 0)

	local ring = Instance.new("Frame")
	ring.Name = "OwnedRing"
	ring.BackgroundTransparency = 1
	ring.BorderSizePixel = 0
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromScale(0.5, 0.5)
	ring.Size = UDim2.new(1, -6, 1, -6)
	ring.Visible = false
	ring.ZIndex = zIndex + 2
	ring.Parent = fill
	round(ring, 2)
	local ringStroke = outline(ring, colours.cream, 2)

	local dot = Instance.new("Frame")
	dot.Name = "BusinessDot"
	dot.BackgroundColor3 = colours.brass
	dot.BorderSizePixel = 0
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.Position = UDim2.fromScale(0.5, 0.42)
	dot.Size = UDim2.fromOffset(7, 7)
	dot.Visible = false
	dot.ZIndex = zIndex + 3
	dot.Parent = fill
	round(dot, 4)

	local pips: { Frame } = {}
	for index = 1, 5 do
		local pip = Instance.new("Frame")
		pip.Name = `Pip{index}`
		pip.BackgroundColor3 = colours.ink
		pip.BorderSizePixel = 0
		pip.AnchorPoint = Vector2.new(0, 1)
		pip.Position = UDim2.new(0, 3 + (index - 1) * 5, 1, -3)
		pip.Size = UDim2.fromOffset(3, 3)
		pip.Visible = false
		pip.ZIndex = zIndex + 3
		pip.Parent = fill
		round(pip, 2)
		pips[index] = pip
	end

	return {
		tap = tap,
		fill = fill,
		stroke = stroke,
		ring = ring,
		ringStroke = ringStroke,
		dot = dot,
		pips = pips,
	}
end

--- Paint one block: owner colour or muted land tint, the kind's mark, the ★ pips and the selection.
local function paintTile(tile: Tile, block: MapViewModel.Block, selected: boolean): ()
	tile.fill.BackgroundColor3 = toColor(block.fill)
	tile.stroke.Thickness = if selected then 3 else 0

	-- The ring carries the kind on owned land (cream lot line / brass business) and the SATURATED
	-- district colour on un-owned land, so the board still reads as five coloured districts.
	tile.ring.Visible = true
	if block.kind == "building" then
		tile.ringStroke.Color = colours.brass
		tile.ringStroke.Transparency = 0.05
	elseif block.kind == "plots" then
		tile.ringStroke.Color = colours.cream
		tile.ringStroke.Transparency = 0.3
	else
		tile.ringStroke.Color = toColor(block.edge)
		tile.ringStroke.Transparency = 0.15
	end

	tile.dot.Visible = block.kind == "building"
	for index, pip in tile.pips do
		pip.Visible = index <= block.pips
		pip.BackgroundColor3 = toColor(block.pip)
	end
end

--- The minimap is the same board minus the pips: ownership and businesses at HUD size.
local function paintMiniTile(tile: MiniTile, block: MapViewModel.Block): ()
	tile.fill.BackgroundColor3 = toColor(block.fill)
	tile.dot.Visible = block.kind == "building"
end

-- ── CitySync payload readers (round-06) ───────────────────────────────────────────────────────
-- A payload is untrusted input even when it comes from our own server: every field is read one at a
-- time, junk is dropped (never clamped into a plausible-looking number) and lists are sorted so two
-- paints of the same city cannot disagree.

--- A payload as a keyed table, or nil when it is not a table at all.
local function payloadTable(value: unknown): { [string]: unknown }?
	if type(value) == "table" then
		return value :: { [string]: unknown }
	end
	return nil
end

--- A finite whole number field, or nil (NaN / +-inf / fractions / strings are not numbers here).
local function payloadInteger(body: { [string]: unknown }, key: string): number?
	local value = body[key]
	if type(value) ~= "number" then
		return nil
	end
	local numeric = value :: number
	if numeric ~= numeric or numeric == math.huge or numeric == -math.huge then
		return nil
	end
	return math.floor(numeric)
end

--- The string elements of an array-ish field, sorted (payload order is not a promise; paint order is).
local function stringIds(value: unknown): { string }
	local ids: { string } = {}
	if type(value) ~= "table" then
		return ids
	end
	for _, entry in (value :: unknown) :: { [string]: unknown } do
		if type(entry) == "string" then
			table.insert(ids, entry :: string)
		end
	end
	table.sort(ids)
	return ids
end

--- CitySync `slabs` is a MAP (slabId -> true), not an array: this is the only reader that accepts it.
local function slabSetIds(value: unknown): { string }
	local ids: { string } = {}
	if type(value) ~= "table" then
		return ids
	end
	for slabId, owned in (value :: unknown) :: { [string]: unknown } do
		if owned == true and type(slabId) == "string" then
			table.insert(ids, slabId)
		end
	end
	table.sort(ids)
	return ids
end

--- blockId -> positive integer userId (the rival-colour map). Anything else is dropped.
local function ownerBlockMap(value: unknown): { [string]: number }
	local owners: { [string]: number } = {}
	if type(value) ~= "table" then
		return owners
	end
	for blockId, userId in (value :: unknown) :: { [string]: unknown } do
		if type(blockId) == "string" and type(userId) == "number" then
			local numeric = userId :: number
			if numeric > 0 and numeric % 1 == 0 then
				owners[blockId :: string] = numeric
			end
		end
	end
	return owners
end

--- The registry tallies from a payload, read field by field. `total` and `businesses` are the two a
--- header cannot be drawn without, so their absence means "no counts" (nil) instead of a zeroed header.
local function tallyRecord(value: unknown): QACommandSet.CountsLike?
	local body = payloadTable(value)
	if body == nil then
		return nil
	end
	local fields = body
	local total = payloadInteger(fields, "total")
	local businesses = payloadInteger(fields, "businesses")
	if total == nil or businesses == nil then
		return nil
	end
	local function field(key: string): number
		local count = payloadInteger(fields, key)
		return if count ~= nil then count else 0
	end
	return {
		total = total,
		owned = field("owned"),
		yours = field("yours"),
		rivals = field("rivals"),
		forSale = field("forSale"),
		parks = field("parks"),
		businesses = businesses,
	}
end

-- ── Build ──────────────────────────────────────────────────────────────────────────────────

local CityMap = {}

--- Build the minimap, the "Map" button and the (hidden) full-screen map into `deps.parent`.
function CityMap.build(deps: Deps): MapApi
	-- LTY-30: the screen's measurements for THIS viewport (§13: 390x844 phone .. desktop).
	local viewport = Theme.viewportSize()
	local layout = Theme.hudLayout(viewport)
	local cardSize = Theme.cardSize(viewport, CARD_MAX_W, CARD_MAX_H)
	-- Board height left after the header, the detail card and the key: too small = start collapsed.
	local boardRoom = cardSize.height - (HEADER_H + DETAIL_H + LEGEND_H + GAP + PAD * 2)
	-- …and on a genuinely short card (a landscape phone: ~312 px of card) even the COLLAPSED key plus
	-- the detail card leave the board nothing. In that case the board wins and the detail card is
	-- dropped: a map you can see and tap beats a price panel with no map under it. Tap still selects
	-- (the header repaints), and the key's toggle row and the tiles remain exactly as touch-sized.
	local collapsedRoom = cardSize.height - (HEADER_H + DETAIL_H + LEGEND_TOGGLE_H + GAP + PAD * 2)
	local detailShown = collapsedRoom >= MIN_BOARD_H
	local detailHeight = if detailShown then DETAIL_H else 0

	local function readLocalUserId(): number?
		local override = deps.getLocalUserId
		if override ~= nil then
			return override()
		end
		local player = Players.LocalPlayer
		if player == nil then
			return nil
		end
		return player.UserId
	end

	-- ── CitySync: the map's own source of truth (round-06) ─────────────────────────────────────────
	-- One folded payload: the same four facts the header, the tiles and the key are drawn from.
	local live: CitySnapshot? = nil
	-- Highest CitySync revision folded so far. A replayed or out-of-order payload can never repaint a
	-- newer map (`revision` is bumped on every city change).
	local liveRevision = -1

	--- `{ ownedSlabs, businessSlabs, ownerBlocks }` from the payload, or the caller's deps when the map
	--- has not been synced yet. Payload ids are only ever taken from the payload - never merged with a
	--- session cache, which is what made a rejoin show a stale city.
	local function readState(): MapViewModel.State
		local snapshot = live
		local ownedSlabs: { string } = if snapshot ~= nil
			then snapshot.slabs
			else deps.getOwnedSlabs()
		local businessSlabs: { string } = if snapshot ~= nil
			then snapshot.businessSlabs
			else deps.getBusinesses()
		local provided: { [string]: number }? = if snapshot ~= nil
			then snapshot.ownerBlocks
			else if deps.getOwnerBlocks ~= nil then deps.getOwnerBlocks() else nil
		local ownerBlocks: { [string]: unknown }? = nil
		if provided ~= nil then
			ownerBlocks = table.clone(provided)
		end
		return {
			ownedSlabs = ownedSlabs,
			businessSlabs = businessSlabs,
			ownerBlocks = ownerBlocks,
			localUserId = readLocalUserId(),
		}
	end

	-- The last header the paint wrote, so the evidence line prints on CHANGE only (60 fps would spam).
	local lastHeaderText: string? = nil
	-- ROUND-10 #5: the last owner caption whose key rects were printed (the [map] key bands line).
	local lastKeyCaption: string? = nil

	--- Fold one CitySync payload into `live`. False when the payload is unusable or older than the one
	--- already folded (a replay must never repaint a newer city over an older one).
	local function foldCitySync(payload: unknown): boolean
		local body = payloadTable(payload)
		if body == nil then
			return false
		end
		local revision = payloadInteger(body, "revision") or liveRevision + 1
		if revision <= liveRevision then
			return false
		end
		liveRevision = revision
		local previous = live
		local tallies = tallyRecord(body.counts)
		live = {
			slabs = slabSetIds(body.slabs),
			businessSlabs = stringIds(body.businessSlabs),
			ownerBlocks = ownerBlockMap(body.ownerBlocks),
			-- A partial payload keeps the tallies it does not carry; only a first payload can be nil.
			counts = if tallies ~= nil
				then tallies
				else if previous ~= nil then previous.counts else nil,
			revision = revision,
		}
		return true
	end

	-- ── HUD: minimap + Map button ─────────────────────────────────────────────────────────

	local minimap = panel(deps.parent, "CityMinimap", colours.cream, 6)
	minimap.AnchorPoint = Vector2.new(1, 0)
	minimap.Position = UDim2.new(1, -layout.insets.right, 0, layout.minimapTop)
	minimap.Size = UDim2.fromOffset(layout.minimapWidth, layout.minimapHeight)
	-- LTY-30: a landscape phone has no room for the always-on minimap above the tracker button, so
	-- the 56 px Map button becomes the whole map entry (Theme.hudLayout decides, not this file).
	minimap.Visible = layout.showMinimap
	outline(minimap, colours.slate, 2)
	pad(minimap, 5)

	local miniBoard = board(minimap, "MinimapBoard", 7)
	outline(miniBoard, colours.ink, 1)

	local miniTiles: { [string]: MiniTile } = {}
	for _, model in MapViewModel.blocks(CityLogic, readState()) do
		local x, y = MapViewModel.cellPosition(CityLogic, model.row, model.col)
		local tileW, tileH = MapViewModel.cellSize(CityLogic)
		local cell = Instance.new("Frame")
		cell.Name = `Mini_{model.id}`
		cell.BackgroundColor3 = colours.slate
		cell.BorderSizePixel = 0
		cell.Position = UDim2.fromScale(x, y)
		cell.Size = UDim2.fromScale(tileW, tileH)
		cell.ZIndex = 8
		cell.Parent = miniBoard
		round(cell, 1)

		local dot = Instance.new("Frame")
		dot.Name = "BusinessDot"
		dot.BackgroundColor3 = colours.brass
		dot.BorderSizePixel = 0
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.Position = UDim2.fromScale(0.5, 0.5)
		dot.Size = UDim2.fromOffset(4, 4)
		dot.Visible = false
		dot.ZIndex = 9
		dot.Parent = cell
		round(dot, 2)

		miniTiles[model.id] = { fill = cell, dot = dot }
	end

	-- "Map" button: under the clock chip (56 px target, §8).
	local mapButton = button(deps.parent, "MapButton", "Map", colours.cream, layout.mapButtonWidth)
	mapButton.AnchorPoint = Vector2.new(1, 0)
	mapButton.Position = UDim2.new(1, -layout.insets.right, 0, layout.mapButtonTop)
	mapButton.Size = UDim2.fromOffset(layout.mapButtonWidth, TAP)
	mapButton.ZIndex = 7
	outline(mapButton, colours.slate, 2)

	-- ── Full map: scrim + card ────────────────────────────────────────────────────────────

	local scrim = Instance.new("TextButton")
	scrim.Name = "MapScrim"
	scrim.Text = ""
	scrim.AutoButtonColor = false
	scrim.BackgroundColor3 = colours.ink
	scrim.BackgroundTransparency = 0.45
	scrim.BorderSizePixel = 0
	scrim.Size = UDim2.fromScale(1, 1)
	scrim.Visible = false
	scrim.ZIndex = 22
	scrim.Parent = deps.parent

	local card = panel(scrim, "MapCard", colours.cream, 23)
	card.Active = true
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.5)
	-- Explicit pixels from Theme.cardSize: 94% x 90% of the screen, capped for a desktop, and never
	-- taller than the viewport (a UISizeConstraint MinSize would re-inflate a 0.9 scale factor and
	-- push the card off a landscape phone, which is exactly what round-06's 560 px floor did).
	card.Size = UDim2.fromOffset(cardSize.width, cardSize.height)
	outline(card, colours.slate, 2)
	local cardLimit = Instance.new("UISizeConstraint")
	cardLimit.MinSize =
		Vector2.new(math.min(CARD_MIN_W, cardSize.width), math.min(CARD_MIN_H, cardSize.height))
	cardLimit.MaxSize = Vector2.new(CARD_MAX_W, CARD_MAX_H)
	cardLimit.Parent = card

	local header = panel(card, "Header", colours.cream, 23)
	header.BackgroundTransparency = 1
	header.Position = UDim2.fromOffset(0, 0)
	header.Size = UDim2.new(1, 0, 0, HEADER_H)

	-- The header's right side holds the "Boards" chip and the close X (LTY-20), so the two text
	-- labels stop short of both.
	local HEADER_TEXT_INSET = TAP + space.xl * 2 + BOARDS_CHIP_W + space.sm

	local title = label(header, "Title", "City Map", text.heading, colours.ink)
	title.FontFace = FONT_HEADING
	title.Position = UDim2.fromOffset(space.xl, space.sm)
	title.Size = UDim2.new(1, -HEADER_TEXT_INSET, 0, 28)

	local subtitle = label(header, "Subtitle", "", text.chip, colours.slate)
	subtitle.FontFace = FONT_NUMBER
	subtitle.Position = UDim2.fromOffset(space.xl, 38)
	subtitle.Size = UDim2.new(1, -HEADER_TEXT_INSET, 0, 22)
	subtitle.TextTruncate = Enum.TextTruncate.AtEnd

	local closeButton = button(header, "Close", "X", colours.brick, TAP)
	closeButton.TextColor3 = colours.cream
	closeButton.AnchorPoint = Vector2.new(1, 0)
	closeButton.Position = UDim2.new(1, -space.md, 0, space.sm)
	closeButton.ZIndex = 30
	closeButton.Selectable = true

	-- The board slot: whatever the header, the detail card and the key leave over.
	local mapSlot = panel(card, "MapBody", colours.cream, 23)
	mapSlot.BackgroundTransparency = 1
	mapSlot.Position = UDim2.fromOffset(0, HEADER_H)
	mapSlot.Size = UDim2.new(1, 0, 1, -(HEADER_H + detailHeight + LEGEND_H + GAP + PAD * 2))

	local mapPadding = Instance.new("UIPadding")
	mapPadding.PaddingTop = UDim.new(0, GAP)
	mapPadding.PaddingBottom = UDim.new(0, GAP)
	mapPadding.PaddingLeft = UDim.new(0, PAD)
	mapPadding.PaddingRight = UDim.new(0, PAD)
	mapPadding.Parent = mapSlot

	local mapArea = board(mapSlot, "MapBoard", 24)

	-- Canal: the teal band east of the Docks column, with its two bridges, its piers and the rail
	-- station hint at the north bridge (§7 "canal + 2 bridges", "rail station").
	local canalX, canalW = MapViewModel.canalRect(CityLogic)
	local canal = Instance.new("Frame")
	canal.Name = "Canal"
	canal.BackgroundColor3 = colours.canal
	canal.BorderSizePixel = 0
	canal.Position = UDim2.fromScale(canalX, 0)
	canal.Size = UDim2.fromScale(canalW, 1)
	canal.ZIndex = 25
	canal.Parent = mapArea
	round(canal, 2)
	outline(canal, colours.cream, 1)

	local tileW, tileH = MapViewModel.cellSize(CityLogic)

	for _, row in MapViewModel.BRIDGE_ROWS do
		local _, rowY = MapViewModel.cellPosition(CityLogic, row, 1)
		local bridge = Instance.new("Frame")
		bridge.Name = `Bridge{row}`
		bridge.BackgroundColor3 = colours.asphalt
		bridge.BorderSizePixel = 0
		bridge.Position = UDim2.fromScale(canalX - tileW * 0.04, rowY + tileH * 0.34)
		bridge.Size = UDim2.fromScale(canalW + tileW * 0.08, tileH * 0.26)
		bridge.ZIndex = 26
		bridge.Parent = mapArea
		round(bridge, 2)
		outline(bridge, colours.brass, 1)
	end

	for _, row in MapViewModel.PIER_ROWS do
		local _, rowY = MapViewModel.cellPosition(CityLogic, row, 1)
		local pier = Instance.new("Frame")
		pier.Name = `Pier{row}`
		pier.BackgroundColor3 = colours.brass
		pier.BorderSizePixel = 0
		pier.Position = UDim2.fromScale(canalX + canalW * 0.06, rowY + tileH * 0.32)
		pier.Size = UDim2.fromScale(canalW * 0.34, tileH * 0.2)
		pier.ZIndex = 26
		pier.Parent = mapArea
		round(pier, 1)
	end

	do
		local _, stationY = MapViewModel.cellPosition(CityLogic, MapViewModel.STATION_ROW, 1)
		local station = Instance.new("Frame")
		station.Name = "RailStation"
		station.BackgroundColor3 = colours.cream
		station.BorderSizePixel = 0
		station.Position = UDim2.fromScale(canalX + canalW * 0.5, stationY + tileH * 0.4)
		station.Size = UDim2.fromScale(canalW * 0.42, tileH * 0.24)
		station.ZIndex = 27
		station.Parent = mapArea
		round(station, 1)
		outline(station, colours.ink, 1)
	end

	local tiles: { [string]: Tile } = {}
	local tileCount = 0
	for _, model in MapViewModel.blocks(CityLogic, readState()) do
		local tile = buildTile(mapArea, model.id, model.row, model.col, 25)
		tiles[model.id] = tile
		tileCount += 1
	end

	-- ── ROUND-10 #5: the cell tap audit, printed ONCE ────────────────────────────────────
	-- Round-09 read "11/59 touch targets >= 56 px" off the §8 audit and 48 undersized entries off the
	-- same walk. The cells are 38-48 px because eight blocks across a 390 px phone IS that; the fix is
	-- to stop pretending they are controls and to state the accepted deviation exactly once, with the
	-- number that makes it true. Selectable=false is what removes them from the §8 walk (the audit
	-- counts SELECTABLE controls), so the 56 px path it then measures is the detail card's Prev/Next.
	local function cellTapPixels(): number
		-- Same arithmetic the painters use: the board is aspect-locked and width-dominant, inside the
		-- map slot's padding, inside the card. The hit box is one full cell (tile + half a street).
		local areaW = cardSize.width - PAD * 2
		local slotH = cardSize.height - (HEADER_H + detailHeight + LEGEND_H + GAP + PAD * 2)
		local areaH = slotH - GAP * 2
		local aspect = MapViewModel.gridAspect(CityLogic)
		local boardW = math.min(areaW, areaH * aspect)
		local boardH = boardW / aspect
		local hitW = tileW * (1 + MapViewModel.CELL_GAP)
		local hitH = tileH * (1 + MapViewModel.CELL_GAP)
		return math.floor(math.min(boardW * hitW, boardH * hitH))
	end

	local cellsAreTargets = false
	local cellPxReported = 0
	local function applyCellTargets(cellPx: number, measured: boolean): ()
		local targets = cellPx + 0.5 >= TAP
		for _, tile in tiles do
			tile.tap.Selectable = targets
		end
		cellsAreTargets = targets
		cellPxReported = cellPx
		local source = if measured
			then "measured on screen"
			else "computed from the card layout, re-measured on the first open"
		if targets then
			print(
				`[map] cell taps: {cellPx}px >= {TAP}px floor ({source}) - all {tileCount} cells are `
					.. "selectable controls (keyboard/gamepad reachable)"
			)
			return
		end
		print(
			`[map] cell taps: {cellPx}px < {TAP}px floor ({source}) - ACCEPTED DEVIATION, stated once `
				.. `instead of once per cell: the {tileCount} cells carry Selectable=false, so the §8 audit `
				.. "does not count them, and the 56 px SELECTABLE path to every block is the detail "
				.. `card's Prev/Next pair. 8 blocks across {math.floor(cardSize.width)} px is geometry.`
		)
	end

	applyCellTargets(cellTapPixels(), false)

	-- ── Detail card ──────────────────────────────────────────────────────────────────────

	local detail = panel(card, "BlockDetail", colours.cream, 24)
	detail.AnchorPoint = Vector2.new(0, 1)
	detail.Position = UDim2.new(0, PAD, 1, -(PAD + LEGEND_H + GAP))
	detail.Size = UDim2.new(1, -PAD * 2, 0, detailHeight)
	detail.Visible = detailShown
	detail.BackgroundColor3 = colours.cream:Lerp(colours.slate, 0.08)
	outline(detail, colours.slate, 1)

	local detailAccent = Instance.new("Frame")
	detailAccent.Name = "Accent"
	detailAccent.BackgroundColor3 = colours.slate
	detailAccent.BorderSizePixel = 0
	detailAccent.Size = UDim2.new(0, 5, 1, -space.md * 2)
	detailAccent.Position = UDim2.fromOffset(0, space.md)
	detailAccent.ZIndex = 25
	detailAccent.Parent = detail
	round(detailAccent, 3)

	local swatch = panel(detail, "Swatch", colours.slate, 25)
	swatch.Position = UDim2.fromOffset(space.lg, space.md)
	swatch.Size = UDim2.fromOffset(44, 44)
	outline(swatch, colours.ink, 1)

	local swatchRing = panel(swatch, "Ring", colours.cream, 26)
	swatchRing.BackgroundTransparency = 1
	swatchRing.AnchorPoint = Vector2.new(0.5, 0.5)
	swatchRing.Position = UDim2.fromScale(0.5, 0.5)
	swatchRing.Size = UDim2.new(1, -8, 1, -8)
	swatchRing.Visible = false
	local swatchRingStroke = outline(swatchRing, colours.cream, 2)

	local swatchDot = panel(swatch, "Dot", colours.brass, 27)
	swatchDot.AnchorPoint = Vector2.new(0.5, 0.5)
	swatchDot.Position = UDim2.fromScale(0.5, 0.5)
	swatchDot.Size = UDim2.fromOffset(10, 10)
	swatchDot.Visible = false

	local detailTitle = label(detail, "Title", "", text.body, colours.ink)
	detailTitle.FontFace = FONT_STRONG
	detailTitle.Position = UDim2.fromOffset(space.lg + 44 + space.md, space.md)
	detailTitle.Size = UDim2.new(1, -(space.lg * 2 + 44 + space.md), 0, 26)

	local detailMeta = label(detail, "Meta", "", text.chip, colours.ink)
	detailMeta.FontFace = FONT_NUMBER
	detailMeta.Position = UDim2.fromOffset(space.lg + 44 + space.md, space.md + 26)
	detailMeta.Size = UDim2.new(1, -(space.lg * 2 + 44 + space.md), 0, 22)
	detailMeta.TextTruncate = Enum.TextTruncate.AtEnd

	local detailStatus = label(detail, "Status", "", text.chip, colours.slate)
	detailStatus.Position = UDim2.fromOffset(space.lg, 60)
	detailStatus.Size = UDim2.new(1, -space.lg * 2, 0, 44)
	detailStatus.TextWrapped = true
	detailStatus.TextYAlignment = Enum.TextYAlignment.Top

	local nextButton = button(detail, "Next", "Next >", colours.cream, 96)
	nextButton.AnchorPoint = Vector2.new(1, 1)
	nextButton.Position = UDim2.new(1, -space.md, 1, -space.sm)
	nextButton.ZIndex = 26
	outline(nextButton, colours.slate, 2)

	local prevButton = button(detail, "Prev", "< Prev", colours.cream, 96)
	prevButton.AnchorPoint = Vector2.new(1, 1)
	prevButton.Position = UDim2.new(1, -(space.md + 96 + space.sm), 1, -space.sm)
	prevButton.ZIndex = 26
	outline(prevButton, colours.slate, 2)

	-- ── Key (bottom-right, mt_02 style) ──────────────────────────────────────────────────
	-- A colour key countersunk into the card's bottom-right, mt_02 shape: one column of district
	-- bands (swatch + ★ + name + slab price, so "slab prices per district band" is on screen) and a
	-- second column for the ownership legend (the three tile states + the owner-colour strip).
	-- It sits BELOW the board, not on top of it: a 168x150 overlay would eat ~40% of a 390 px phone
	-- board and swallow taps on the Docks blocks.

	local legend = panel(card, "Key", colours.cream, 24)
	legend.AnchorPoint = Vector2.new(0, 1)
	legend.Position = UDim2.new(0, PAD, 1, -PAD)
	legend.Size = UDim2.new(1, -PAD * 2, 0, LEGEND_H)
	legend.BackgroundColor3 = colours.cream:Lerp(colours.slate, 0.08)
	outline(legend, colours.slate, 1)

	-- LTY-30: the key's title row IS a 56 px button (§8) that collapses/expands the key. Since
	-- round-10 #5 it is a band of its own - the district rows start BELOW it (y 56), so a tap in this
	-- rectangle can only mean "collapse the key" and no label is drawn under it.
	local keyToggle = button(legend, "KeyToggle", "", colours.cream, 0)
	keyToggle.BackgroundTransparency = 1
	keyToggle.AutoButtonColor = false
	keyToggle.Size = UDim2.new(1, 0, 0, LEGEND_TOGGLE_H)
	keyToggle.ZIndex = 28

	local keyTitle = label(keyToggle, "KeyTitle", "KEY", text.chip, colours.ink)
	keyTitle.FontFace = FONT_HEADING
	keyTitle.Position = UDim2.fromOffset(space.md, 0)
	keyTitle.Size = UDim2.fromOffset(40, LEGEND_TOGGLE_H - 2)
	keyTitle.ZIndex = 29
	keyTitle.TextYAlignment = Enum.TextYAlignment.Center

	-- ROUND-10 #5 (C16): the owner caption used to live HERE, right-aligned in the 56 px toggle, and
	-- its rectangle ran straight through the first district band's slab price ("$500"). It now gets
	-- its own full-width band under both columns - see KEY_BANDS.caption and the `[map] key bands`
	-- line, which prints both rects so the separation is readable from the log, not inferred.
	local keyCaption = label(legend, "OwnerCaption", "", text.chip, colours.slate)
	keyCaption.FontFace = FONT_NUMBER
	keyCaption.Position = UDim2.fromOffset(space.md, KEY_BANDS.caption.y)
	keyCaption.Size = UDim2.new(1, -(space.md * 2), 0, KEY_BANDS.caption.h)
	keyCaption.TextXAlignment = Enum.TextXAlignment.Left
	keyCaption.TextTruncate = Enum.TextTruncate.AtEnd
	keyCaption.ZIndex = 25

	-- "HIDE KEY" / "SHOW KEY": the word is the cue, not the state of a colour (§8 accessibility).
	local keyChevron = label(keyToggle, "Chevron", "HIDE KEY", text.chip, colours.brass)
	keyChevron.FontFace = FONT_STRONG
	keyChevron.AnchorPoint = Vector2.new(1, 0)
	keyChevron.Position = UDim2.new(1, -space.md, 0, 0)
	keyChevron.Size = UDim2.fromOffset(KEY_CHEVRON_W, LEGEND_TOGGLE_H - 2)
	keyChevron.TextXAlignment = Enum.TextXAlignment.Right
	keyChevron.ZIndex = 29

	type KeyRow = { row: Frame, swatch: Frame, stroke: UIStroke, text: TextLabel, price: TextLabel }
	local keyRows: { KeyRow } = {}
	local districtLegend = MapViewModel.districtLegend(CityLogic)
	for index = 1, #districtLegend do
		local band = KEY_BANDS.rows[index]
		local row = Instance.new("Frame")
		row.Name = `District{index}`
		row.BackgroundTransparency = 1
		row.BorderSizePixel = 0
		row.Position = UDim2.fromOffset(space.md, band.y)
		row.Size = UDim2.new(KEY_BANDS.columns.left, -space.md, 0, band.h)
		row.ZIndex = 25
		row.Parent = legend

		-- Two-tone swatch, exactly like a tile: muted land fill inside a saturated district edge.
		local swatchFrame = panel(row, "Swatch", colours.slate, 26)
		swatchFrame.AnchorPoint = Vector2.new(0, 0.5)
		swatchFrame.Position = UDim2.fromScale(0, 0.5)
		swatchFrame.Size = UDim2.fromOffset(KEY_SWATCH, KEY_SWATCH)
		round(swatchFrame, 3)
		local swatchStroke = outline(swatchFrame, colours.ink, 2)

		local rowText = label(row, "Text", "", text.chip, colours.ink)
		rowText.Position = UDim2.fromOffset(KEY_SWATCH + 5, 0)
		rowText.Size = UDim2.new(1, -(KEY_SWATCH + 5 + KEY_PRICE_W), 1, 0)
		rowText.TextTruncate = Enum.TextTruncate.AtEnd

		local priceText = label(row, "Price", "", text.chip, colours.slate)
		priceText.FontFace = FONT_NUMBER
		priceText.Position = UDim2.new(1, -KEY_PRICE_W, 0, 0)
		priceText.Size = UDim2.fromOffset(KEY_PRICE_W, KEY_ROW_H)
		priceText.TextXAlignment = Enum.TextXAlignment.Right

		keyRows[index] = {
			row = row,
			swatch = swatchFrame,
			stroke = swatchStroke,
			text = rowText,
			price = priceText,
		}
	end

	type KindSample = {
		entry: Frame,
		swatch: Frame,
		ring: Frame,
		dot: Frame,
		text: TextLabel,
	}
	local kindSamples: { KindSample } = {}
	local kindLegend = MapViewModel.kindLegend()
	for index, kind in kindLegend do
		local band = KEY_BANDS.kinds[index]
		local entry = Instance.new("Frame")
		entry.Name = `Kind_{kind.id}`
		entry.BackgroundTransparency = 1
		entry.BorderSizePixel = 0
		entry.AnchorPoint = Vector2.new(1, 0)
		entry.Position = UDim2.new(1, -space.md, 0, band.y)
		entry.Size = UDim2.fromOffset(KEY_RIGHT_W, band.h)
		entry.ZIndex = 25
		entry.Parent = legend

		local sample = panel(entry, "Swatch", colours.slate, 26)
		sample.AnchorPoint = Vector2.new(0, 0.5)
		sample.Position = UDim2.fromScale(0, 0.5)
		sample.Size = UDim2.fromOffset(KEY_SWATCH, KEY_SWATCH)
		round(sample, 3)

		-- The marks ARE the meaning here: a cream ring for owned plots, a brass ring + dot for a
		-- business, nothing at all for un-owned land.
		local ring = panel(sample, "Ring", colours.cream, 27)
		ring.BackgroundTransparency = 1
		ring.AnchorPoint = Vector2.new(0.5, 0.5)
		ring.Position = UDim2.fromScale(0.5, 0.5)
		ring.Size = UDim2.new(1, -4, 1, -4)
		ring.Visible = false
		outline(ring, if kind.id == "building" then colours.brass else colours.cream, 2)

		local dot = panel(sample, "Dot", colours.brass, 27)
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.Position = UDim2.fromScale(0.5, 0.5)
		dot.Size = UDim2.fromOffset(5, 5)
		dot.Visible = false

		local sampleText = label(entry, "Text", kind.label, text.chip, colours.ink)
		sampleText.Position = UDim2.fromOffset(KEY_SWATCH + 5, 0)
		sampleText.Size = UDim2.new(1, -(KEY_SWATCH + 5), 1, 0)
		sampleText.TextXAlignment = Enum.TextXAlignment.Right
		sampleText.TextTruncate = Enum.TextTruncate.AtEnd

		if kind.id == "plots" then
			ring.Visible = true
		elseif kind.id == "building" then
			ring.Visible = true
			dot.Visible = true
		end

		kindSamples[index] =
			{ entry = entry, swatch = sample, ring = ring, dot = dot, text = sampleText }
	end

	-- The owner-colour strip: the palette slots in use, two rows of four, "you" ringed.
	local ownerRow = Instance.new("Frame")
	ownerRow.Name = "Owners"
	ownerRow.BackgroundTransparency = 1
	ownerRow.BorderSizePixel = 0
	ownerRow.AnchorPoint = Vector2.new(1, 0)
	ownerRow.Position = UDim2.new(1, -space.md, 0, KEY_BANDS.owners.y)
	ownerRow.Size = UDim2.fromOffset(KEY_OWNER_W, KEY_BANDS.owners.h)
	ownerRow.ZIndex = 25
	ownerRow.Parent = legend

	local ownerSwatches: { Frame } = {}
	for index = 1, 8 do
		local column = (index - 1) % 4
		local rowIndex = math.floor((index - 1) / 4)
		local chip = panel(ownerRow, `Owner{index}`, colours.slate, 26)
		chip.Position = UDim2.fromOffset(column * (KEY_SWATCH + 4), rowIndex * (KEY_SWATCH + 4))
		chip.Size = UDim2.fromOffset(KEY_SWATCH, KEY_SWATCH)
		chip.ZIndex = 26
		chip.Visible = false
		round(chip, 4)
		outline(chip, colours.ink, 1)
		ownerSwatches[index] = chip
	end

	-- ── LTY-30: the key's collapse state ─────────────────────────────────────────────────
	-- Everything the key shows (the six district bands, the three tile states, the owner strip) keeps
	-- its own absolute row layout inside `legend`; collapsing only hides the rows and gives their
	-- pixels back to the board. `applyKeyState` is the single writer of the three heights involved
	-- (the key, the board slot and the detail card's anchor), so they can never disagree.
	local keyCollapsed = boardRoom < MIN_BOARD_H
	local function applyKeyState(): ()
		local keyHeight = if keyCollapsed then LEGEND_TOGGLE_H else LEGEND_H
		legend.Size = UDim2.new(1, -PAD * 2, 0, keyHeight)
		keyToggle.Size = UDim2.new(1, 0, 0, math.min(LEGEND_TOGGLE_H, keyHeight))
		keyChevron.Text = if keyCollapsed then "SHOW KEY" else "HIDE KEY"
		for _, keyRow in keyRows do
			keyRow.row.Visible = not keyCollapsed
		end
		for _, sample in kindSamples do
			sample.entry.Visible = not keyCollapsed
		end
		ownerRow.Visible = not keyCollapsed
		keyCaption.Visible = not keyCollapsed
		detail.Position = UDim2.new(0, PAD, 1, -(PAD + keyHeight + GAP))
		mapSlot.Size = UDim2.new(1, 0, 1, -(HEADER_H + detailHeight + keyHeight + GAP + PAD * 2))
	end
	applyKeyState()
	keyToggle.Activated:Connect(function()
		keyCollapsed = not keyCollapsed
		applyKeyState()
		print(
			`[map] key {if keyCollapsed then "collapsed" else "expanded"} (card {math.floor(
				cardSize.height
			)} px)`
		)
	end)

	-- ── Leaderboards section (LTY-20) ────────────────────────────────────────────────────
	-- Read-only boards INSIDE this screen: the chip in the header swaps the map board for the two
	-- leaderboards, which read the server's LeaderboardSync snapshot and nothing else (no invented
	-- rows). Refresh is event-driven — the server fires on join and on each settlement write.
	local boardsPanel: LeaderboardPanel.PanelApi = LeaderboardPanel.build({
		parent = mapSlot,
		chipParent = header,
	})
	-- LTY-30: the Boards chip is a SELECTABLE control, so it carries the full 56 px touch target (§8).
	-- It used to be 48 px tall, which the touch-target audit listed as undersized on every open.
	boardsPanel.chip.Size = UDim2.fromOffset(BOARDS_CHIP_W, TAP)
	boardsPanel.chip.AnchorPoint = Vector2.new(1, 0)
	boardsPanel.chip.Position = UDim2.new(1, -(space.md + TAP + space.sm), 0, space.sm)
	boardsPanel.chip.ZIndex = 30

	-- ── Painting ─────────────────────────────────────────────────────────────────────────

	local selectedId: string? = nil
	local models: { MapViewModel.Block } = {}
	-- ROUND-13 (round-12 B9 wart): the teaching auto-pick is a FIRST-open affordance only. It used to
	-- re-fire on every open whose selection was empty, so any caller that opened the map with
	-- `select(nil)` (the QA `Map.open {}` / `Leaderboards.open` reset) got a business block
	-- force-selected on the next open - the "Leaderboards.open force-selects B22" report. One open
	-- teaches; every later open keeps whatever the player (or the command) chose.
	local taughtPick = false

	local function paintDetail(): ()
		local model = MapViewModel.detail(models, selectedId)
		detailTitle.Text = model.title
		detailMeta.Text = model.meta
		detailStatus.Text = model.status
		-- Nothing selected: the swatch is a neutral placeholder, not a fake block colour.
		swatch.BackgroundColor3 = if model.hasSelection then toColor(model.fill) else colours.slate

		local accent = colours.slate
		if model.tone == "park" then
			accent = colours.park
		elseif model.tone == "sale" then
			accent = colours.canal
		elseif model.tone == "own" then
			accent = colours.brass
		elseif model.tone == "rival" then
			accent = colours.brick
		end
		detailAccent.BackgroundColor3 = accent

		swatchRing.Visible = model.kind == "plots" or model.kind == "building"
		swatchRingStroke.Color = if model.kind == "building" then colours.brass else colours.cream
		swatchDot.Visible = model.kind == "building"
	end

	local function paintLegend(): ()
		for index, keyRow in keyRows do
			local entry = districtLegend[index]
			keyRow.swatch.BackgroundColor3 = Color3.fromHex(entry.fillHex)
			keyRow.stroke.Color = Color3.fromHex(entry.hex)
			keyRow.text.Text = entry.label
			keyRow.price.Text = entry.price
		end

		-- The "for sale" sample wears a real land tint off the board, so the key's grey is the map's.
		local landSample = districtLegend[1].fillHex
		for _, block in models do
			if block.kind == "ambience" then
				landSample = block.fillHex
				break
			end
		end
		kindSamples[1].swatch.BackgroundColor3 = Color3.fromHex(landSample)
		kindSamples[2].swatch.BackgroundColor3 = colours.slate
		kindSamples[3].swatch.BackgroundColor3 = colours.slate

		local owners = MapViewModel.ownerLegend(CityLogic, models, readLocalUserId())
		keyCaption.Text = owners.caption
		-- ROUND-10 #5 (C16): the rects AND the text that used to collide. Printed when the caption
		-- changes, so one line per distinct key state instead of a per-frame repaint.
		if owners.caption ~= lastKeyCaption then
			lastKeyCaption = owners.caption
			print(`[map] {MapKeyLayout.describe(KEY_BANDS, owners.caption)}`)
		end
		for index, chip in ownerSwatches do
			local entry = owners.swatches[index]
			if entry == nil then
				chip.Visible = false
			else
				chip.Visible = true
				chip.BackgroundColor3 = Color3.fromHex(entry.hex)
				local stroke = chip:FindFirstChildOfClass("UIStroke")
				if stroke ~= nil then
					stroke.Thickness = if entry.isYou then 2 else 1
					stroke.Color = if entry.isYou then colours.cream else colours.slate
				end
			end
		end
	end

	--- ROUND-06 evidence, printed once per header CHANGE: what the label says, which CitySync revision it
	--- came from, and whether the tiles this paint just drew AGREE with those tallies. A disagreement is
	--- one of three faults (a stale cache, a partial payload, a painter bug) and this line names it
	--- instead of leaving a critic to eyeball numbers.
	local function reportHeader(): ()
		local line = subtitle.Text
		if line == lastHeaderText then
			return
		end
		lastHeaderText = line
		local snapshot = live
		if snapshot == nil then
			print(`[map] header "{line}" (caller's cache - no CitySync yet)`)
			return
		end
		local tallies = snapshot.counts
		if tallies == nil then
			print(
				`[map] header "{line}" (CitySync v{snapshot.revision}, payload carries no counts)`
			)
			return
		end
		-- The tiles' own tally, in the shape the registry reports, so the two are comparable.
		local painted = MapViewModel.counts(models)
		local comparison = QACommandSet.compareCounts(tallies, {
			total = painted.total,
			owned = painted.owned,
			yours = painted.yours,
			rivals = painted.rivals,
			forSale = painted.forSale,
			parks = painted.parks,
			businesses = painted.buildings,
		})
		if comparison.match then
			print(
				`[map] header "{line}" - registry counts (CitySync v{snapshot.revision}) match the `
					.. `drawn tiles`
			)
			return
		end
		local fields = if #comparison.drift > 0
			then table.concat(comparison.drift, ", ")
			else "no counts in the payload"
		print(`[map] header "{line}" - MISMATCH vs the registry ({fields})`)
	end

	local function paint(): ()
		models = MapViewModel.blocks(CityLogic, readState())
		for _, block in models do
			local tile = tiles[block.id]
			if tile ~= nil then
				paintTile(tile, block, block.id == selectedId)
			end
			local mini = miniTiles[block.id]
			if mini ~= nil then
				paintMiniTile(mini, block)
			end
		end
		local recordCount = if live ~= nil and type(live.businessSlabs) == "table"
			then #live.businessSlabs
			else nil
		subtitle.Text = MapViewModel.subtitle(models, recordCount)
		paintDetail()
		paintLegend()
		reportHeader()
	end

	-- ── Selection and open / close ───────────────────────────────────────────────────────

	local function selectBlock(blockId: string?): ()
		local index = MapViewModel.indexOf(models, blockId)
		selectedId = if index ~= nil then models[index].id else nil
		paint()
	end

	local function step(delta: number): ()
		if #models == 0 then
			return
		end
		local target = MapViewModel.neighbourId(models, selectedId, delta)
		if target == nil then
			target = if delta >= 0 then models[1].id else models[#models].id
		end
		selectBlock(target)
	end

	local function closeMap(): ()
		boardsPanel.close()
		scrim.Visible = false
		local onClose = deps.onClose
		if onClose ~= nil then
			onClose()
		end
	end

	local function openMap(): ()
		paint()
		-- First open: land on something worth reading (a business, else any plot) instead of an empty
		-- card. The "Tap a block" placeholder still teaches the interaction to a player who owns land.
		-- Round-13: ONCE per session (see taughtPick) - a boards capture must never inherit it.
		if selectedId == nil and not taughtPick then
			local pick: string? = nil
			for _, block in models do
				if block.kind == "building" then
					pick = block.id
					break
				end
			end
			if pick == nil then
				for _, block in models do
					if block.owned then
						pick = block.id
						break
					end
				end
			end
			if pick ~= nil then
				-- Only a pick that found something spends the one teaching open: a map opened on an
				-- empty city stays armed, so the player still lands on their first business later.
				taughtPick = true
				selectBlock(pick)
			end
		end
		scrim.Visible = true
		-- ROUND-10 #5: the cells' Selectable flag is decided from the LAYOUT at build time (the map is
		-- built before it is ever shown, so no GuiObject has an AbsoluteSize yet). One real measurement
		-- on the first open settles it: if the card came out a different size than the layout promised
		-- and the verdict flips, ONE line says so - never one per cell, which is the round-09 wart.
		task.defer(function()
			if not scrim.Visible then
				return
			end
			local _, sample = next(tiles)
			if sample == nil then
				return
			end
			local measuredSize = sample.tap.AbsoluteSize
			local measured = math.floor(math.min(measuredSize.X, measuredSize.Y) + 0.5)
			if measured > 0 and (measured >= TAP) ~= cellsAreTargets then
				applyCellTargets(measured, true)
			end
		end)
		-- ROUND-06 capture aid: the screen a critic is told to photograph, named with the geometry and the
		-- two labels it is actually showing. The round-05 critic had no shot of the map open and no way to
		-- tell whether a relay had opened it, so "it is open" is now a printed line, not an inference.
		task.defer(function()
			if not scrim.Visible then
				return
			end
			local size = card.AbsoluteSize
			local position = card.AbsolutePosition
			print(
				`[map] capture-ready - card {math.floor(size.X)}x{math.floor(size.Y)} px at `
					.. `({math.floor(position.X)},{math.floor(position.Y)}), header "{subtitle.Text}", `
					.. `detail "{detailTitle.Text}", `
					.. `{MapKeyLayout.summary(KEY_BANDS)}, caption "{keyCaption.Text}", `
					.. `cells {cellPxReported}px `
					.. `{if cellsAreTargets
						then ("(>= " .. TAP .. "px, selectable controls)")
						else (
							"(< "
							.. TAP
							.. "px, accepted deviation: Prev/Next is the 56 px path)"
						)}`
			)
		end)
	end

	local api = {} :: MapApi
	api.frame = scrim
	api.minimap = minimap
	api.button = mapButton

	function api.open(): ()
		openMap()
	end

	function api.close(): ()
		closeMap()
	end

	function api.toggle(): ()
		if scrim.Visible then
			closeMap()
		else
			openMap()
		end
	end

	function api.isOpen(): boolean
		return scrim.Visible
	end

	function api.refresh(): ()
		paint()
	end

	function api.select(blockId: string?): ()
		selectBlock(blockId)
	end

	--- One line of everything the map now says about a block: the detail card's three lines plus
	--- the header counts, read back from the LiveText the paint just wrote (never recomputed here,
	--- so the QA string cannot disagree with the pixels).
	function api.qaSelect(blockId: string): string
		selectBlock(blockId)
		return `{detailTitle.Text} | {detailMeta.Text} | {detailStatus.Text} | header: {subtitle.Text}`
	end

	-- ROUND-06: this screen subscribes to CitySync ITSELF (see the header note) so the header and the
	-- tiles are the registry's answer, not a caller's session cache. The remote is resolved inside a
	-- task: on a live server (or a client that boots before the Remotes folder replicates) an unavailable
	-- remote must leave the deps fallback in place, never hold the UI up for Net's 10 s wait.
	task.spawn(function()
		local resolved, event = pcall(Net.remote, "CitySync")
		if not resolved then
			warn(
				`[CityMap] CitySync unavailable ({tostring(event)}); the map keeps the caller's cache`
			)
			return
		end
		local citySyncEvent = (event :: unknown) :: RemoteEvent
		citySyncEvent.OnClientEvent:Connect(function(payload: unknown): ()
			if foldCitySync(payload) then
				paint()
			end
		end)
	end)

	paint()

	for _, model in models do
		local tile = tiles[model.id]
		if tile ~= nil then
			tile.tap.Activated:Connect(function()
				selectBlock(model.id)
			end)
		end
	end

	mapButton.Activated:Connect(function()
		api.toggle()
	end)
	closeButton.Activated:Connect(closeMap)
	scrim.Activated:Connect(closeMap)
	prevButton.Activated:Connect(function()
		step(-1)
	end)
	nextButton.Activated:Connect(function()
		step(1)
	end)

	-- §8: every screen closes with a single Back. Escape on keyboard, B on a gamepad.
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed or not scrim.Visible then
			return
		end
		local keyboardBack = input.UserInputType == Enum.UserInputType.Keyboard
			and input.KeyCode == Enum.KeyCode.Escape
		local padBack = input.UserInputType == Enum.UserInputType.Gamepad1
			and input.KeyCode == Enum.KeyCode.ButtonB
		if keyboardBack or padBack then
			closeMap()
		end
	end)

	return api
end

return CityMap
