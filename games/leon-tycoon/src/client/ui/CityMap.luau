--!strict
-- src/client/ui/CityMap.luau
-- LeonTycoon 2D city map (zoomed-out fidelity): a top-down view of the shared city that mirrors
-- the 3D world's block colours, plus a permanent HUD minimap and a "Map" button that opens it.
--
-- Target look (docs/reference/visual-refs/monopoly-tycoon/, MT's zoomed-out city): colour-coded
-- blocks with the street grid between them, dense enough to read the whole city in one glance.
-- The tile colour is the district's star rating — ★1 teal, ★2 yellow, ★3 green, ★4 purple, ★5 red —
-- which is also the tint WorldGenPlan gives the 3D block outlines, so the map and the world agree.
--
-- Pure view, like Hud / ManagePanel: nothing here talks to the server. Slab ownership and the
-- business list are read through the injected getters, which init.client.luau fills from the
-- payloads it already receives (CitySync / CityBuySlabReply / BusinessPlaceReply).
--
-- Geometry: 8 columns x 6 rows of 56-stud blocks with a 16-stud street between them, straight out
-- of CityLogic — the same source CityLogic feeds WorldGenPlan, so the map cannot drift from the
-- city. Each block is a 7x7 slab grid: owned slabs get a white dot, businesses a larger gold one,
-- at their real position inside the block.
--
-- Built from Instance code only (no prefabs, no Studio-authored GUI), mobile-first: the card is
-- 92% x 86% of the screen, tap targets are >= 56 px and no text is below 18 px (§8).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = ReplicatedStorage:WaitForChild("Game")
local CityLogic = require(Game:WaitForChild("CityLogic"))

local CREAM = Color3.fromHex("#F2E8D5")
local SLATE = Color3.fromHex("#4A5568")
local CANAL = Color3.fromHex("#2E8B8B")
local BRASS = Color3.fromHex("#D9A441")
local BRICK = Color3.fromHex("#B5482F")
local INK = Color3.fromHex("#2B2118")
local ASPHALT = Color3.fromHex("#3A3F46")
local WHITE = Color3.fromHex("#FFFFFF")

-- District star rating -> block colour. Mirrors WorldGenPlan's STAR_COLORS on purpose: the map
-- is the 2D read of the same information the 3D outlines carry.
local STAR_COLORS: { [number]: Color3 } = {
	[1] = CANAL, -- #2E8B8B
	[2] = BRASS, -- #D9A441
	[3] = Color3.fromHex("#5A8F4C"),
	[4] = Color3.fromHex("#8B4B8B"),
	[5] = BRICK, -- #B5482F
}

-- Grid: 8 blocks wide, 6 tall (CityLogic.BLOCKS_W / BLOCKS_H), with a road gap between blocks.
local GRID_COLS = 8
local GRID_ROWS = 6
local GAP_RATIO = 0.16
local TILE_W = 1 / (GRID_COLS + (GRID_COLS - 1) * GAP_RATIO)
local TILE_H = 1 / (GRID_ROWS + (GRID_ROWS - 1) * GAP_RATIO)
local GAP_W = TILE_W * GAP_RATIO
local GAP_H = TILE_H * GAP_RATIO
-- Container aspect that makes the tiles square (8x6 blocks, so the city is wider than tall).
local MAP_ASPECT = (GRID_COLS + (GRID_COLS - 1) * GAP_RATIO)
	/ (GRID_ROWS + (GRID_ROWS - 1) * GAP_RATIO)
-- Every block is a 7x7 grid of slabs; dots sit at their slab's real place inside the block.
local SLAB_CELLS = 7

-- HUD minimap: 148 px wide, tucked under the clock chip (the HUD owns y 100..168 top right).
local MINIMAP_TOP = 240
local MINIMAP_WIDTH = 148
local MINIMAP_HEIGHT = 116
local MINIMAP_DOT = 3
local MAP_DOT = 5

local TITLE_TEXT = 24
local BODY_TEXT = 18
local TAP_SIZE = 56
local CARD_HEADER_HEIGHT = 68
local CARD_LEGEND_HEIGHT = 56

export type Deps = {
	-- Usually the ScreenGui; the minimap, the Map button and the full-map scrim go here.
	parent: Instance,
	-- Slab ids the local player owns (client-tracked from CitySync / CityBuySlabReply).
	getOwnedSlabs: () -> { string },
	-- Slab ids that carry a business (client-tracked from BusinessPlaceReply).
	getBusinesses: () -> { string },
	onClose: (() -> ())?,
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
	-- Re-read the deps and redraw the owned / business dots (call after a payload arrives).
	refresh: () -> (),
}

local function round(parent: Instance, radius: number): ()
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = parent
end

local function outline(parent: Instance, colour: Color3, thickness: number): ()
	local stroke = Instance.new("UIStroke")
	stroke.Color = colour
	stroke.Thickness = thickness
	stroke.Parent = parent
end

local function pad(parent: Instance, amount: number): ()
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, amount)
	padding.PaddingBottom = UDim.new(0, amount)
	padding.PaddingLeft = UDim.new(0, amount)
	padding.PaddingRight = UDim.new(0, amount)
	padding.Parent = parent
end

local function label(
	parent: Instance,
	name: string,
	text: string,
	textSize: number,
	colour: Color3
): TextLabel
	local textLabel = Instance.new("TextLabel")
	textLabel.Name = name
	textLabel.BackgroundTransparency = 1
	textLabel.Text = text
	textLabel.TextSize = textSize
	textLabel.TextColor3 = colour
	textLabel.Font = Enum.Font.GothamMedium
	textLabel.TextXAlignment = Enum.TextXAlignment.Left
	textLabel.TextYAlignment = Enum.TextYAlignment.Center
	textLabel.Parent = parent
	return textLabel
end

local function button(
	parent: Instance,
	name: string,
	text: string,
	colour: Color3,
	width: number
): TextButton
	local tap = Instance.new("TextButton")
	tap.Name = name
	tap.Text = text
	tap.TextSize = 20
	tap.Font = Enum.Font.GothamBold
	tap.TextColor3 = INK
	tap.BackgroundColor3 = colour
	tap.BorderSizePixel = 0
	tap.AutoButtonColor = true
	tap.Selectable = true
	tap.Size = UDim2.fromOffset(width, TAP_SIZE)
	tap.Parent = parent
	round(tap, 12)
	return tap
end

--- Top-left corner of the tile for a block row/col (1-based), as a fraction of the tile area.
local function cellPosition(row: number, col: number): UDim2
	return UDim2.fromScale((col - 1) * (TILE_W + GAP_W), (row - 1) * (TILE_H + GAP_H))
end

--- One square tile per block, coloured by the block's district stars. Returns blockId -> tile so
--- the marks layer can find a tile without re-deriving the grid.
local function buildTiles(parent: Instance, baseZ: number): { [string]: Frame? }
	local tiles: { [string]: Frame? } = {}
	for row = 1, GRID_ROWS do
		for col = 1, GRID_COLS do
			local blockId = CityLogic.blockId(row, col)
			local district = CityLogic.districtForBlock(row, col)
			local data = CityLogic.districtData(district)
			local stars = if data ~= nil then data.stars else 1
			local tile = Instance.new("Frame")
			tile.Name = `Tile_{blockId}`
			tile.BackgroundColor3 = STAR_COLORS[stars] or SLATE
			tile.BorderSizePixel = 0
			tile.Position = cellPosition(row, col)
			tile.Size = UDim2.fromScale(TILE_W, TILE_H)
			tile.ZIndex = baseZ
			tile.Parent = parent
			round(tile, 2)
			tiles[blockId] = tile
		end
	end
	return tiles
end

--- Drop every previously drawn mark (the mark layer is all Frame children of the tiles).
local function clearMarks(tiles: { [string]: Frame? }): ()
	for _, tile in tiles do
		if tile ~= nil then
			for _, child in tile:GetChildren() do
				if child:IsA("Frame") then
					child:Destroy()
				end
			end
		end
	end
end

--- One dot on the tile whose block holds `slabId`, at the slab's position inside the 7x7 grid.
local function addDot(
	tiles: { [string]: Frame? },
	slabId: string,
	colour: Color3,
	dotSize: number,
	zIndex: number
): ()
	local row, col, x, y = CityLogic.parseSlabId(slabId)
	if row == nil or col == nil or x == nil or y == nil then
		return
	end
	local tile = tiles[CityLogic.blockId(row, col)]
	if tile == nil then
		return
	end

	local dot = Instance.new("Frame")
	dot.Name = `Mark_{slabId}`
	dot.BackgroundColor3 = colour
	dot.BorderSizePixel = 0
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.Position = UDim2.fromScale((x - 0.5) / SLAB_CELLS, (y - 0.5) / SLAB_CELLS)
	dot.Size = UDim2.fromOffset(dotSize, dotSize)
	dot.ZIndex = zIndex
	dot.Parent = tile
	round(dot, dotSize / 2)
end

--- Redraw the mark layer: white dots for owned slabs, a larger gold dot for every business (a
--- business slab is owned too, so it only draws the gold one).
local function drawMarks(
	tiles: { [string]: Frame? },
	owned: { string },
	withBusiness: { [string]: boolean },
	dotSize: number,
	baseZ: number
): ()
	clearMarks(tiles)
	for _, slabId in owned do
		if withBusiness[slabId] ~= true then
			addDot(tiles, slabId, WHITE, dotSize, baseZ + 1)
		end
	end
	for slabId in withBusiness do
		addDot(tiles, slabId, BRASS, dotSize + 2, baseZ + 2)
	end
end

--- A tile container: dark asphalt showing through the gaps as the street grid.
local function tilesArea(parent: Instance, name: string, baseZ: number): Frame
	local area = Instance.new("Frame")
	area.Name = name
	area.BackgroundColor3 = ASPHALT
	area.BorderSizePixel = 0
	area.Size = UDim2.fromScale(1, 1)
	area.ZIndex = baseZ
	area.Parent = parent
	round(area, 8)

	local aspect = Instance.new("UIAspectRatioConstraint")
	aspect.AspectRatio = MAP_ASPECT
	aspect.AspectType = Enum.AspectType.FitWithinMaxSize
	aspect.DominantAxis = Enum.DominantAxis.Width
	aspect.Parent = area

	return area
end

local CityMap = {}

--- Build the minimap, the "Map" HUD button and the (hidden) full-screen map into `deps.parent`.
function CityMap.build(deps: Deps): MapApi
	-- HUD minimap: always visible, bottom of the top-right stack (clock chip, Map button, map).
	local minimap = Instance.new("Frame")
	minimap.Name = "CityMinimap"
	minimap.BackgroundColor3 = CREAM
	minimap.BorderSizePixel = 0
	minimap.AnchorPoint = Vector2.new(1, 0)
	minimap.Position = UDim2.new(1, -12, 0, MINIMAP_TOP)
	minimap.Size = UDim2.fromOffset(MINIMAP_WIDTH, MINIMAP_HEIGHT)
	minimap.ZIndex = 6
	minimap.Parent = deps.parent
	round(minimap, 12)
	outline(minimap, SLATE, 1)
	pad(minimap, 4)

	local minimapArea = tilesArea(minimap, "MinimapTiles", 7)
	local minimapTiles = buildTiles(minimapArea, 8)

	-- "Map" button: top right, directly under the clock chip (56 px target, §8).
	local mapButton = button(deps.parent, "MapButton", "Map", CREAM, 76)
	mapButton.AnchorPoint = Vector2.new(1, 0)
	mapButton.Position = UDim2.new(1, -12, 0, 176)
	mapButton.Size = UDim2.fromOffset(76, TAP_SIZE)
	mapButton.ZIndex = 7
	outline(mapButton, SLATE, 2)

	-- Full-screen map: same scrim/card pattern as ManagePanel.
	local scrim = Instance.new("TextButton")
	scrim.Name = "MapScrim"
	scrim.Text = ""
	scrim.AutoButtonColor = false
	scrim.BackgroundColor3 = INK
	scrim.BackgroundTransparency = 0.45
	scrim.BorderSizePixel = 0
	scrim.Size = UDim2.fromScale(1, 1)
	scrim.Visible = false
	scrim.ZIndex = 22
	scrim.Parent = deps.parent

	local card = Instance.new("Frame")
	card.Name = "MapCard"
	card.BackgroundColor3 = CREAM
	card.BorderSizePixel = 0
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.5)
	card.Size = UDim2.fromScale(0.92, 0.86)
	-- Opaque card that swallows taps, so only the backdrop (or the X) closes the map.
	card.Active = true
	card.ZIndex = 23
	card.Parent = scrim
	round(card, 18)
	outline(card, SLATE, 2)

	local header = Instance.new("Frame")
	header.Name = "Header"
	header.BackgroundTransparency = 1
	header.BorderSizePixel = 0
	header.Position = UDim2.fromOffset(0, 0)
	header.Size = UDim2.new(1, 0, 0, CARD_HEADER_HEIGHT)
	header.ZIndex = 23
	header.Parent = card

	local title = label(header, "Title", "City Map", TITLE_TEXT, INK)
	title.Position = UDim2.fromOffset(16, 6)
	title.Size = UDim2.new(1, -96, 0, 34)
	title.Font = Enum.Font.GothamBold

	local subtitle =
		label(header, "Subtitle", "8 x 6 blocks - colour = district stars", BODY_TEXT, SLATE)
	subtitle.Position = UDim2.fromOffset(16, 36)
	subtitle.Size = UDim2.new(1, -96, 0, 24)
	subtitle.TextTruncate = Enum.TextTruncate.AtEnd

	local closeButton = button(header, "Close", "X", BRICK, TAP_SIZE)
	closeButton.TextColor3 = CREAM
	closeButton.AnchorPoint = Vector2.new(1, 0)
	closeButton.Position = UDim2.new(1, -8, 0, 6)
	closeButton.ZIndex = 24

	-- Tile area: padded, aspect-locked, vertically centred between header and legend.
	local areaHolder = Instance.new("Frame")
	areaHolder.Name = "MapBody"
	areaHolder.BackgroundTransparency = 1
	areaHolder.BorderSizePixel = 0
	areaHolder.Position = UDim2.fromOffset(0, CARD_HEADER_HEIGHT)
	areaHolder.Size = UDim2.new(1, 0, 1, -(CARD_HEADER_HEIGHT + CARD_LEGEND_HEIGHT))
	areaHolder.ZIndex = 23
	areaHolder.Parent = card

	local areaPadding = Instance.new("UIPadding")
	areaPadding.PaddingTop = UDim.new(0, 8)
	areaPadding.PaddingBottom = UDim.new(0, 8)
	areaPadding.PaddingLeft = UDim.new(0, 16)
	areaPadding.PaddingRight = UDim.new(0, 16)
	areaPadding.Parent = areaHolder

	local mapArea = tilesArea(areaHolder, "MapTiles", 24)
	local mapTiles = buildTiles(mapArea, 25)

	-- Legend: the five star colours, so the tile tint is never a guess (and never colour-only for
	-- players who cannot separate them — the ★N label carries the same information).
	local legend = Instance.new("Frame")
	legend.Name = "Legend"
	legend.BackgroundTransparency = 1
	legend.BorderSizePixel = 0
	legend.AnchorPoint = Vector2.new(0, 1)
	legend.Position = UDim2.new(0, 16, 1, -8)
	legend.Size = UDim2.new(1, -32, 0, CARD_LEGEND_HEIGHT - 12)
	legend.ZIndex = 23
	legend.Parent = card

	local legendLayout = Instance.new("UIListLayout")
	legendLayout.Name = "Entries"
	legendLayout.FillDirection = Enum.FillDirection.Horizontal
	legendLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
	legendLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	legendLayout.SortOrder = Enum.SortOrder.LayoutOrder
	legendLayout.Padding = UDim.new(0, 10)
	legendLayout.Parent = legend

	for stars = 1, 5 do
		local entry = Instance.new("Frame")
		entry.Name = `Legend{stars}`
		entry.BackgroundTransparency = 1
		entry.BorderSizePixel = 0
		entry.Size = UDim2.fromOffset(58, 28)
		entry.AutomaticSize = Enum.AutomaticSize.X
		entry.LayoutOrder = stars
		entry.ZIndex = 24
		entry.Parent = legend

		local swatch = Instance.new("Frame")
		swatch.Name = "Swatch"
		swatch.BackgroundColor3 = STAR_COLORS[stars] or SLATE
		swatch.BorderSizePixel = 0
		swatch.AnchorPoint = Vector2.new(0, 0.5)
		swatch.Position = UDim2.fromScale(0, 0.5)
		swatch.Size = UDim2.fromOffset(18, 18)
		swatch.ZIndex = 24
		swatch.Parent = entry
		round(swatch, 4)

		local entryLabel = label(entry, "Text", `\u{2605}{stars}`, BODY_TEXT, SLATE)
		entryLabel.Position = UDim2.fromOffset(24, 0)
		entryLabel.Size = UDim2.fromOffset(34, 28)
		entryLabel.TextXAlignment = Enum.TextXAlignment.Left
		entryLabel.ZIndex = 24
	end

	local api = {} :: MapApi
	api.frame = scrim
	api.minimap = minimap
	api.button = mapButton

	local function refresh(): ()
		local owned = deps.getOwnedSlabs()
		local businesses = deps.getBusinesses()
		local withBusiness: { [string]: boolean } = {}
		for _, slabId in businesses do
			withBusiness[slabId] = true
		end
		drawMarks(minimapTiles, owned, withBusiness, MINIMAP_DOT, 8)
		drawMarks(mapTiles, owned, withBusiness, MAP_DOT, 25)
	end

	local function closeMap(): ()
		scrim.Visible = false
		local onClose = deps.onClose
		if onClose ~= nil then
			onClose()
		end
	end

	function api.open(): ()
		refresh()
		scrim.Visible = true
	end

	function api.close(): ()
		closeMap()
	end

	function api.toggle(): ()
		if scrim.Visible then
			closeMap()
		else
			api.open()
		end
	end

	function api.isOpen(): boolean
		return scrim.Visible
	end

	function api.refresh(): ()
		refresh()
	end

	mapButton.Activated:Connect(function()
		api.toggle()
	end)
	closeButton.Activated:Connect(closeMap)
	scrim.Activated:Connect(closeMap)

	refresh()

	return api
end

return CityMap
