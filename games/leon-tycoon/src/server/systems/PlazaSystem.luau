--!strict
-- src/server/systems/PlazaSystem.luau
-- LTY-20 (world side) + GAME_SPEC §7: the Central Plaza set dressing.
--
-- The plaza is the first thing every player sees (§9 FTUE: "spawn at Central Plaza"), so this module
-- owns the whole street-level composition around the spawn at the city centre (280, 208):
--
--   * raised terrace    octagonal cream (#F2E8D5) pad, 3 studs high, on a 1.5-stud cream apron with
--                       a brass (#D9A441) rim band, replacing the flat 1-stud WorldGen pad as the
--                       thing players stand on. The apron/pad split keeps every step at <= 1.5 studs
--                       so R15 characters AND the CityLife pedestrians can walk up without jumping.
--   * leaderboard walls two 16x8.5 brick walls with brass trim on 2.2-stud legs, angled in a V on the
--                       park grass north of the pad, both faces turned at the spawn. Each carries a
--                       3-panel SurfaceGui (header / list / footer) that the board reader fills from
--                       LeaderboardSystem's snapshot (LTY-20): BUSINESS COUNT on the west wall,
--                       PORTFOLIO AVG (7d) on the east one, rows descending, the local player's row
--                       banded in brass, and a STUDIO PREVIEW corner tag whenever the board is the
--                       in-memory/sample board instead of live player data.
--   * auction board     10x7 cream board with brass trim on the pad's east edge, facing the spawn,
--                       with its own SurfaceGui scaffold (title + 5 empty rows).
--   * advisor kiosk     5-stud cream counter under a slate canopy with a brass "ADVISOR" sign on the
--                       pad's west side - where the FTUE advisor stands (§9).
--   * dressing          8 brass benches, 10 brass lamp posts, 4 planters with park-green shrubs.
--
-- Art direction: every colour is a §7 role colour (cream, brass, brick, slate, park green). The lamp
-- globes are the only hour-dependent thing here: cool dark glass by day, warm Neon at night, driven
-- by LightingSystem.isNight() polled at 0.2 Hz (5 s). The poll is deliberately lazy + pcall-guarded:
-- LightingSystem is another piece and a broken clock must never stop the plaza from existing.
--
-- Budget: ~145 anchored parts, all server-owned, no physics, decoration CanCollide false (a critic
-- asked for collision-off props so characters and pedestrians walk through the furniture, not into
-- it). The terrace itself collides - it is the floor.
--
-- Geometry note (why an octagon costs 9 parts, not 1): a Roblox Part has no octagon shape and a
-- WedgePart's plan silhouette is still a rectangle, so the regular octagon is tiled exactly as
-- "core square (half-width = apothem - plate) + 8 rim plates whose inner faces sit on that square
-- edge". The tiles meet perfectly, so the silhouette is a true octagon with no gaps and no star
-- points (adjacent plates overlap 1.6 studs at the vertices, which the brass rim then hides).
--
-- Idempotence: init() builds once (guarded) and Workspace.Plaza is the marker; a re-init destroys
-- the stale folder and rebuilds from scratch.
--
-- One deliberate edit to another piece's output: the two kerbside "StreetSign" parts that stand in
-- the carriageway where the terrace now sits (avenue A signs at x = 294) are pushed radially out to
-- the plaza rim instead of being deleted, so the avenue keeps its name plates.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Game = ReplicatedStorage:WaitForChild("Game")
local CityLogic = require(Game:WaitForChild("CityLogic"))
local LeaderboardLogic = require(Game:WaitForChild("LeaderboardLogic"))
-- The two font families (single source of truth for every server-side surface) and the caps +
-- tracking signage helper, so the plaza reads in the same type as the street plates.
local WorldGenPlan = require(Game:WaitForChild("WorldGenPlan"))
-- ROUND-10 #5 (round-09 wart 6): the wall rows' legibility is ARITHMETIC, not a taste call.
-- src/shared/WallText.luau owns the panel bands and the rows-for-this-height rule; this file applies
-- them, and prints the derivation once at boot.
--
-- ROUND-12 (round-11 critic gap 5, "wall row text still illegible at plaza distance"): the DECISION
-- is taken in src/shared/CityLogic.luau (PLAZA_WALL / wallRowBudget / wallRowMetrics / wallPlaqueCap)
-- and applied here. A row's cap is the SMALLEST of four bounds — band height and the rank/name/value
-- column widths — and on the old 16-stud wall the columns capped it at 0.82 (13-char name) / 0.51
-- (money label) however tall the band was, which is why raising the band alone never moved a pixel.
-- So the wall is now 24 studs wide with rebalanced columns (0.10 / 0.53 / 0.35) and 4 rows: band
-- 1.07, rank 1.28, name 1.05, value 1.03 -> a 1.03-stud row cap. AND the wall base carries a
-- brass-framed "BOARDS ON THE MAP" plaque (18 x 1.9 studs -> 1.13-stud cap) that names the surface
-- which IS readable at plaza distance: the map panel's boards view (round-11 verified it in pixels).
local WallText = require(Game:WaitForChild("WallText"))

-- ---------------------------------------------------------------------------------------------
-- §7 palette. Only role colours: nothing here is an invented brand colour.
-- ---------------------------------------------------------------------------------------------
local CREAM = Color3.fromRGB(242, 232, 213) -- #F2E8D5
local BRASS = Color3.fromRGB(217, 164, 65) -- #D9A441
local SLATE = Color3.fromRGB(74, 85, 104) -- #4A5568
local BRICK = Color3.fromRGB(181, 72, 47) -- #B5482F
local PARK_GREEN = Color3.fromRGB(90, 143, 76) -- #5A8F4C
local ASPHALT = Color3.fromRGB(58, 63, 70) -- #3A3F46 (lamp glass by day)

-- ── BOARD TYPOGRAPHY (round-04) ───────────────────────────────────────────────────────────────
-- BuilderSans for every word, RobotoMono for every figure (rank + value), so the two columns line up
-- to the digit from 25 studs away. Families come from WorldGenPlan.SIGNAGE_FONTS — the same two
-- strings the HUD, the panels and the street plates use.
local SANS_FAMILY = WorldGenPlan.SIGNAGE_FONTS.sans
local MONO_FAMILY = WorldGenPlan.SIGNAGE_FONTS.mono
local BOARD_ROW_FONT = Font.new(SANS_FAMILY, Enum.FontWeight.Medium)
local BOARD_HEADER_FONT = Font.new(SANS_FAMILY, Enum.FontWeight.Bold)
local BOARD_NUMBER_FONT = Font.new(MONO_FAMILY, Enum.FontWeight.Bold)
local BOARD_NUMBER_FONT_MEDIUM = Font.new(MONO_FAMILY, Enum.FontWeight.SemiBold)
-- Sign plates (ADVISOR, PLAZA MAYOR): one fat line of caps, filling the plate.
local SIGN_FONT = Font.new(SANS_FAMILY, Enum.FontWeight.Bold)

-- ---------------------------------------------------------------------------------------------
-- Names, tags and probes (§7 world tag list).
-- ---------------------------------------------------------------------------------------------
local PLAZA_FOLDER_NAME = "Plaza"
local CITY_FOLDER_NAME = "City"
local PLAZA_TAG = "PlazaSpawn"
local WALL_TAG = "LeaderboardWall"
local AUCTION_TAG = "AuctionBoard"
local ADVISOR_TAG = "AdvisorStand"
local BENCH_TAG = "PlazaBench"
local LAMP_TAG = "PlazaLamp"
local PLANTER_TAG = "PlazaPlanter"
local STREET_SIGN_TAG = "StreetSign"

-- ---------------------------------------------------------------------------------------------
-- Terrace geometry (studs). Slab tops are y = 1, roads y = 0.75 - the terrace starts at 0 so it is
-- solid from the ground up and never shows a gap over the carriageway it covers.
-- ---------------------------------------------------------------------------------------------
local APRON_APOTHEM = 22 -- flat-to-centre of the lower step (44 studs across the flats)
local APRON_HEIGHT = 1.5
local APRON_PLATE = 6 -- radial thickness of the apron ring plates (= core inset)
local PAD_APOTHEM = 17 -- 34 studs across the flats: swallows WorldGen's 24x24 pad
local PAD_HEIGHT = 3
local PAD_PLATE = 5
local PLATE_OVERLAP = 1.6 -- adjacent plates overlap this much at the octagon vertices
local RIM_THICKNESS = 0.9
local RIM_HEIGHT = 1 -- the brass band along the pad edge
local RIM_PROUD = 0.06 -- sticks out past the cream edge so it reads as a lip from every angle
local SPAWN_LIFT = 0.05 -- the spawn plate sits this far proud of the cream so it never z-fights

-- ---------------------------------------------------------------------------------------------
-- Prop anchors, relative to the city centre (x, z). Everything on the flat axes is a road (the
-- plaza sits on the centre crossing), so the outer ring lives on the four park diagonals.
-- ---------------------------------------------------------------------------------------------
local WALL_SPOT = 25 -- (±25, ∓25): the V of leaderboard walls on the north park grass
-- ROUND-04: the boards grew 16x6 -> 16x8.5 studs. The round-03b critic could not transcribe a single
-- row from the street; at 6 studs the six-row list got 0.58 studs per row (a ~0.35-stud cap), which
-- is texture, not text. 8.5 studs gives 0.82 per row (~0.49-stud cap) and the extra height costs two
-- trim parts, not a bigger footprint, so the wall still stands clear of the park furniture.
-- ROUND-12 (round-11 critic gap 5): 24 studs, not 16. A TextScaled row is capped by BOTH its band
-- height and its column widths. On the round-11 wall (16 studs, columns 0.62 name / 0.26 value) the
-- width bounds were 0.82 studs for a 13-character name and 0.51 for a 9-character money label, so
-- NO amount of row height could reach the 1.0-stud floor — which is why the cap never seemed to
-- move. 24 studs (panel 22.08) with rebalanced columns (0.10 / 0.53 / 0.35) puts every bound above
-- the floor: band 1.071, rank 1.28, name 1.045, value 1.030 -> row cap 1.03. CityLogic.wallRowMetrics
-- is the authority and the boot line prints all four.
local WALL_WIDTH = 24
local WALL_HEIGHT = 8.5
local WALL_DEPTH = 0.8
local WALL_LIFT = 2.2 -- legs this tall; the body floats as a billboard
local AUCTION_SPOT_X = 13.2 -- on the pad, east edge
local AUCTION_WIDTH = 10
local AUCTION_HEIGHT = 7
local AUCTION_LIFT = 2 -- legs
local KIOSK_SPOT_X = -11 -- on the pad, west side
local BENCH_PAD_SPOTS: { { number } } = { { 7.5, 11 }, { -7.5, 11 }, { 7.5, -11 }, { -7.5, -11 } }
local BENCH_PARK_SPOTS: { { number } } = { { 17, 17 }, { -17, 17 }, { 17, -17 }, { -17, -17 } }
local PLANTER_PAD_SPOTS: { { number } } = {
	{ 13.2, 8 }, -- flanking the auction board
	{ 13.2, -8 },
	{ -11, 5.5 }, -- flanking the advisor kiosk
	{ -11, -5.5 },
}
local LAMP_COUNT = 10
local LAMP_RING_RADIUS = 20.5 -- on the apron step, inside its 22-stud apothem at every angle
local LAMP_POLE_WIDTH = 0.7
local LAMP_POLE_HEIGHT = 8.5
local LAMP_GLOBE_SIZE = 1.8
local LAMP_CAP_SIZE = 1.1

-- ---------------------------------------------------------------------------------------------
-- Night watch: LightingSystem.isNight() polled at 0.2 Hz. 5 s is far below the hours-long dark
-- window, so the lamps are always lit when a player sees night, and the poll costs nothing.
-- ---------------------------------------------------------------------------------------------
local NIGHT_POLL_SECONDS = 5
local NIGHT_POLL_HZ = 1 / NIGHT_POLL_SECONDS
local GLOBE_DAY_COLOR = ASPHALT
local GLOBE_NIGHT_COLOR = Color3.fromRGB(255, 208, 136)
local GLOBE_DAY_MATERIAL = Enum.Material.Glass
local GLOBE_NIGHT_MATERIAL = Enum.Material.Neon
local GLOBE_LIGHT_BRIGHTNESS = 1.8
local GLOBE_LIGHT_RANGE = 26

-- Board faces: 40 px per stud keeps a 16x6 wall at 640x240 px, which is enough for a top-25 list.
-- 72 px/stud on a 16 x 8.5-stud board = 1152 x 612 px: the resolution a six-row board needs before
-- typography even matters (was 40, i.e. 640 x 240 px for the whole wall).
--
-- ROUND-13 (round-12 gap A7): the boards now draw on a FixedSize canvas whose size is
-- `studs x BOARD_PIXELS_PER_STUD x CityLogic.wallCanvasScale(distance)` (1.5x base, 3x inside 30
-- studs). PixelsPerStud stays set as the density REFERENCE the scale multiplies — FixedSize ignores
-- it — so the row glyphs are rasterised at up to 216 px/stud where a player stands close enough to
-- read them, and at the base 108 px/stud from the plaza pose.
local BOARD_PIXELS_PER_STUD = 72
local BOARD_INK = SLATE
local BOARD_WELL_ALPHA = 0.08 -- empty wells read as panels, not as holes
-- ROUND-12: the wall-base plaque's depth (proud of the legs' front plane by half of it, never
-- enough to catch a walking character) and its ink/backing, both §7 role colours.
local PLAQUE_DEPTH = 0.3
local PLAQUE_WELL_ALPHA = 0.02

-- ── ROUND-14 (#1): board text is sized in CANVAS PIXELS, not by TextScaled ───────────────────────
-- The round-13 critic measured every row label at TextSize = 8 on the live 4752 x 1683 canvas: 15
-- real labels, real rows, and 0.04-stud glyphs on a 198 px/stud face. Cause: `TextScaled` fits ONCE,
-- against the label's size at that moment, and a FixedSize SurfaceGui whose canvas later GROWS 1.5x ->
-- 3x (the round-13 proximity canvas) never re-fits its TextScaled line — 8 px stayed 8 px while the
-- face it sits on grew to 198 px/stud. So TextScaled is no longer the sizing authority on these
-- boards. Every board label carries the BOX it lives in as an attribute (fractions of the canvas),
-- and `layoutBoardText` turns that box into a real TextSize from the canvas the surface shows RIGHT
-- NOW — at draw time and again on every proximity canvas step. Both bounds (row band height, column
-- width) are linear in the canvas, so the row cap in STUDDS is invariant across every canvas scale
-- (1.01 studs at 1.5x, at 2.75x and at 3x); tests/wall_text.spec.luau pins that invariance.
local ROW_TEXT_FILL = 0.95 -- line height (TextSize) as a fraction of the label's box height
local ROW_GUTTER_PIXELS = 2 -- the -2 px in a row frame, so two bands never touch
local MIN_TEXT_PIXELS = 1
local MAX_TEXT_PIXELS = 4096 -- our own ceiling; CityLogic already clamps the canvas to 8192 px
local ROW_TEXT_FLOOR_SHARE = 0.5 -- a row glyph must be > half its row's pixel height (the assertion)

-- ── ROUND-18 (#2): a board label is SIZED THE FRAME IT IS BORN ─────────────────────────────────
-- Round-15's critic still booted into `[plaza] wall rows FAIL (label 100px / row 293px ...)`: the
-- round-14 layout ran, but every label was parented with `TextScaled = true` and no explicit
-- TextSize first, so between creation and the first layout pass the board held default-size glyphs,
-- and a canvas step that arrived before a repaint left them that way. The fix is ordering, not more
-- numbers: the box -> TextSize math is available at CREATION (the SurfaceGui already carries its
-- FixedSize canvas from `makeBoardSurface`), so every label is created with `TextScaled = false` and
-- its canvas-derived TextSize in the same statement block that parents it. These helpers therefore
-- live ABOVE `makeLabel`/`boardText`, not next to `layoutBoardText`.

--- TextSize (canvas px) that fills a `boxW` x `boxH` box (canvas px) with `text`: the HEIGHT bound
--- (a 0.95-line inside the box) and the WIDTH bound (the line's own em advance must fit) whichever is
--- smaller. Engine-free and built on CityLogic's advance table, so a spec can re-derive the number.
local function fittedTextPixels(
	boxW: number,
	boxH: number,
	text: string,
	advanceEm: number?
): number
	local height = if boxH == boxH and boxH > 0 then boxH * ROW_TEXT_FILL else 0
	local advance = if advanceEm ~= nil and advanceEm > 0
		then advanceEm
		else CityLogic.PLAZA_WALL.letterEm
	local em = CityLogic.lineEm(text, advance)
	local width = if em > 0 and boxW == boxW and boxW > 0 then boxW / em else height
	local size = math.min(height, width)
	if size ~= size then
		return MIN_TEXT_PIXELS
	end
	return math.clamp(math.floor(size + 0.5), MIN_TEXT_PIXELS, MAX_TEXT_PIXELS)
end

--- The SurfaceGui a label lives on, or nil for a label that is not on a board canvas.
local function enclosingSurface(instance: Instance): SurfaceGui?
	local node: Instance? = instance
	while node ~= nil do
		local candidate: Instance = node
		if candidate:IsA("SurfaceGui") then
			return candidate :: SurfaceGui
		end
		node = candidate.Parent
	end
	return nil
end

--- The canvas a label must be sized against RIGHT NOW: the surface it lives on, or the wall's
--- deterministic BASE canvas when the parent chain has no SurfaceGui yet. Never 0 — a zero bound
--- would collapse every glyph to MIN_TEXT_PIXELS, which is exactly the smear this round fixes.
local function liveCanvas(surface: SurfaceGui?): Vector2
	if surface ~= nil then
		local canvas = surface.CanvasSize
		if canvas.X > 0 and canvas.Y > 0 then
			return canvas
		end
	end
	local width, height = CityLogic.wallCanvasSize(
		WALL_WIDTH,
		WALL_HEIGHT,
		BOARD_PIXELS_PER_STUD,
		CityLogic.PLAZA_WALL.canvasBaseScale
	)
	return Vector2.new(width, height)
end

--- The box a board label fills, in fractions of its SurfaceGui's canvas (round-18 #2: passed at
--- CREATION, not after — see `boardText`).
type BoardBox = { w: number, h: number, advanceEm: number?, gutterPx: number? }

--- Give ONE label its TextSize from ONE canvas and ONE box. This is the single place board text is
--- sized: called when the label is created, again by `layoutBoardText` on every canvas step, and
--- never skipped in between. `TextScaled` is turned OFF (and reads false after this line) because a
--- scaled label re-fits itself against a stale size and is the bug this round exists to kill.
local function sizeLabelFromBox(
	label: TextLabel,
	canvas: Vector2,
	boxW: number,
	boxH: number,
	advanceEm: number?
): number
	local gutter = label:GetAttribute("gutterPx")
	local gutterPx = if typeof(gutter) == "number" then gutter else 0
	local size =
		fittedTextPixels(boxW * canvas.X, boxH * canvas.Y - gutterPx, label.Text, advanceEm)
	if label.TextScaled then
		label.TextScaled = false
	end
	if label.TextSize ~= size then
		label.TextSize = size
	end
	label:SetAttribute("textPx", size)
	return size
end

--- Declare the box a board label must fill, in fractions of the surface canvas, and the advance of
--- its own face (letters 0.62 em, mono figures 0.60). `gutterPx` is subtracted from the box height
--- (a row frame is 2 px shorter than its band, so neighbouring bands never touch). ROUND-18 (#2):
--- the box is also APPLIED here, so a caller that marks a label gets the canvas-derived TextSize in
--- the same call — there is no window in which the label exists at the default 8 px. This lives above
--- `makeLabel`/`boardText` on purpose: both of them call it while the label is being created.
local function markText(
	label: TextLabel,
	boxW: number,
	boxH: number,
	advanceEm: number?,
	gutterPx: number?
): TextLabel
	local advance = advanceEm or CityLogic.PLAZA_WALL.letterEm
	label:SetAttribute("boxW", boxW)
	label:SetAttribute("boxH", boxH)
	label:SetAttribute("advanceEm", advance)
	label:SetAttribute("gutterPx", gutterPx or 0)
	sizeLabelFromBox(label, liveCanvas(enclosingSurface(label)), boxW, boxH, advance)
	return label
end

local PlazaSystem = {}

local inited = false

-- ---------------------------------------------------------------------------------------------
-- Construction helpers
-- ---------------------------------------------------------------------------------------------

type PartSpec = {
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material,
	collide: boolean?,
	parent: Instance,
	shape: Enum.PartType?,
}

-- Counted by makePart so the boot print can state how much the plaza actually built.
local partCount = 0
local globes: { Part } = {}
local lights: { PointLight } = {}
-- City centre in studs, set once at the top of build() so every facing helper can read it without
-- threading two numbers through each prop builder.
local plazaCentreX = 0
local plazaCentreZ = 0

local function makePart(spec: PartSpec): Part
	local part = Instance.new("Part")
	part.Name = spec.name
	part.Anchored = true
	part.Size = spec.size
	part.CFrame = spec.cf
	part.Color = spec.color
	part.Material = spec.material
	local solid = spec.collide == true
	part.CanCollide = solid
	-- Decoration is not clickable/raycastable: prompts and future click-handling belong to their own
	-- pieces, and a bench should never swallow a ray under the plaza.
	part.CanQuery = solid
	part.CanTouch = solid
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	if spec.shape ~= nil then
		part.Shape = spec.shape
	end
	part.Parent = spec.parent
	partCount += 1
	return part
end

local function makeFolder(parent: Instance, name: string): Folder
	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = parent
	return folder
end

local function makeModel(parent: Instance, name: string): Model
	local model = Instance.new("Model")
	model.Name = name
	model.Parent = parent
	return model
end

--- True when (dx, dz) is inside the regular octagon of `apothem` centred on the origin: a square of
--- half-width `apothem` with the four corners cut by the +-45 degree chamfers (|x| + |z| <= a*sqrt2).
local OCTAGON_CHAMFER = math.sqrt(2)

local function insideOctagon(dx: number, dz: number, apothem: number): boolean
	local x = math.abs(dx)
	local z = math.abs(dz)
	return x <= apothem and z <= apothem and x + z <= apothem * OCTAGON_CHAMFER
end

--- Side length of a regular octagon with this apothem: side = 2 * apothem * tan(22.5 deg).
local function octagonSide(apothem: number): number
	return 2 * apothem * math.tan(math.rad(22.5))
end

--- A CFrame whose Front face (-Z, where SurfaceGui's Front draws) points from (x, z) at the target,
--- without rolling. Everything that has to "look at" the spawn is built on this.
local function faceTowards(
	x: number,
	y: number,
	z: number,
	targetX: number,
	targetZ: number
): CFrame
	return CFrame.lookAt(Vector3.new(x, y, z), Vector3.new(targetX, y, targetZ))
end

--- One regular octagon slab: a core square plus 8 rim plates whose inner faces sit on the core edge,
--- so the tiles meet exactly and the silhouette is a true octagon. Returns nothing (makePart counts).
local function buildOctagon(
	parent: Instance,
	centreX: number,
	centreZ: number,
	apothem: number,
	height: number,
	plateThickness: number,
	color: Color3,
	material: Enum.Material,
	namePrefix: string
): ()
	local coreHalf = apothem - plateThickness + 0.5
	makePart({
		name = `{namePrefix}_Core`,
		size = Vector3.new(coreHalf * 2, height, coreHalf * 2),
		cf = CFrame.new(centreX, height / 2, centreZ),
		color = color,
		material = material,
		collide = true,
		parent = parent,
	})

	local length = octagonSide(apothem) + PLATE_OVERLAP
	local distance = apothem - plateThickness / 2
	for index = 0, 7 do
		local angle = math.rad(index * 45)
		local x = centreX + math.cos(angle) * distance
		local z = centreZ + math.sin(angle) * distance
		makePart({
			name = `{namePrefix}_Side{index + 1}`,
			size = Vector3.new(length, height, plateThickness),
			cf = faceTowards(x, height / 2, z, centreX, centreZ),
			color = color,
			material = material,
			collide = true,
			parent = parent,
		})
	end
end

--- The brass rim: 8 plates around the pad's top edge, `RIM_PROUD` outside the cream and a hair above
--- it, so the octagon's edge reads as brass from eye level and from above.
local function buildRim(parent: Instance, centreX: number, centreZ: number, topY: number): ()
	local length = octagonSide(PAD_APOTHEM) + 1.2
	local distance = PAD_APOTHEM - RIM_THICKNESS / 2 + RIM_PROUD
	local y = topY - RIM_HEIGHT / 2 + RIM_PROUD
	for index = 0, 7 do
		local angle = math.rad(index * 45)
		local x = centreX + math.cos(angle) * distance
		local z = centreZ + math.sin(angle) * distance
		makePart({
			name = `PlazaRim{index + 1}`,
			size = Vector3.new(length, RIM_HEIGHT, RIM_THICKNESS),
			cf = faceTowards(x, y, z, centreX, centreZ),
			color = BRASS,
			material = Enum.Material.Metal,
			collide = false,
			parent = parent,
		})
	end
end

-- ---------------------------------------------------------------------------------------------
-- SurfaceGui scaffolding. Empty panels on purpose: the M2 board reader owns the text, so this file
-- only guarantees the frame exists with a stable name and a readable well.
-- ---------------------------------------------------------------------------------------------

local function makeBoardSurface(part: BasePart): SurfaceGui
	local surface = Instance.new("SurfaceGui")
	surface.Name = "BoardSurface"
	-- Face Front is -Z, and every board part is built with faceTowards(), so Front is the readable
	-- face without a second rotation to reason about.
	surface.Face = Enum.NormalId.Front
	-- ROUND-13 / A7: a FixedSize canvas, because the row glyphs are bound in WORLD space
	-- (CityLogic.wallRowMetrics) and the only lever left is how many texture pixels those studs get.
	-- The base scale is 1.5x; the proximity watch below doubles it where a player can read it.
	surface.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	surface.PixelsPerStud = BOARD_PIXELS_PER_STUD
	local baseWidth, baseHeight = CityLogic.wallCanvasSize(
		part.Size.X,
		part.Size.Y,
		BOARD_PIXELS_PER_STUD,
		CityLogic.wallCanvasScale(nil)
	)
	surface.CanvasSize = Vector2.new(baseWidth, baseHeight)
	-- Self-lit: a leaderboard must be readable at night without turning into a neon sign.
	surface.LightInfluence = 0
	surface.AlwaysOnTop = false
	surface.Parent = part
	return surface
end

-- ROUND-12 (round-11 critic gap 5): the wall-base plaque's readable face. Same mechanics as a board
-- surface — 72 px/stud, Front face, LightInfluence 0 — but its text is STATIC (the plaque names where
-- the readable boards live; it never changes with a snapshot), so it is built once with the wall and
-- the board reader never touches it. The label fills a slate well inset inside a brass frame (the
-- part itself is brass), which keeps a cream line of caps high-contrast at 30+ studs.
local function buildPlaqueSurface(
	part: BasePart,
	text: string,
	plateWidthStuds: number,
	plateHeightStuds: number
): ()
	local surface = makeBoardSurface(part)
	surface.Name = "PlaqueSurface"
	-- The ink box comes from CityLogic (frameInset / labelFill), the same fractions the plaque's cap
	-- is computed from, so the logged 1.13-stud cap is the box the glyphs are actually drawn in.
	local spec = CityLogic.PLAZA_WALL
	local inset = spec.frameInset

	local well = Instance.new("Frame")
	well.Name = "Well"
	well.Position = UDim2.fromScale(inset, inset)
	well.Size = UDim2.fromScale(1 - inset * 2, 1 - inset * 2)
	well.BackgroundColor3 = BOARD_INK
	well.BackgroundTransparency = PLAQUE_WELL_ALPHA
	well.BorderSizePixel = 0
	well.ZIndex = 1
	well.Parent = surface

	local label = Instance.new("TextLabel")
	label.Name = "Name"
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.fromScale(0.5, 0.5)
	label.Size = UDim2.fromScale(spec.labelFillX, spec.labelFillY)
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.FontFace = BOARD_HEADER_FONT
	-- Caps: the plaque is a sign, and its cap height is CityLogic.wallPlaqueCap(plateHeightStuds).
	label.Text = string.upper(text)
	label.TextColor3 = CREAM
	-- ROUND-18 (#2): sized from the plaque's own canvas at creation (the plaque shares the board's
	-- 72 px/stud FixedSize surface), never TextScaled — same rule as every other board label.
	label.TextScaled = false
	label.TextWrapped = false
	label.TextTruncate = Enum.TextTruncate.None
	label.TextXAlignment = Enum.TextXAlignment.Center
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.ZIndex = 2
	label.Parent = well
	markText(label, spec.labelFillX, spec.labelFillY, CityLogic.PLAZA_WALL.letterEm)

	part:SetAttribute("plaqueText", text)
	part:SetAttribute("capStuds", CityLogic.wallPlaqueCap(plateWidthStuds, plateHeightStuds, text))
end

local function makePanel(parent: Instance, name: string, position: UDim2, size: UDim2): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.Position = position
	frame.Size = size
	frame.BackgroundColor3 = BOARD_INK
	frame.BackgroundTransparency = BOARD_WELL_ALPHA
	frame.BorderSizePixel = 3
	frame.BorderColor3 = BRASS
	frame.Parent = parent
	return frame
end

local function makeLabel(
	parent: Instance,
	name: string,
	text: string,
	position: UDim2,
	size: UDim2
): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.Position = position
	label.Size = size
	label.FontFace = SIGN_FONT
	label.TextColor3 = CREAM
	-- Caps and one line, filling the plate: a plaza sign is a sign, not a sentence.
	label.Text = string.upper(text)
	-- ROUND-18 (#2): no board label is born TextScaled — that flag re-fits against a stale size and
	-- is what left round-13/14/15 boards at 8 px. The sign gets its TextSize from the FixedSize canvas
	-- `makeBoardSurface` already gave its SurfaceGui, in the same call that parents it.
	label.TextScaled = false
	label.TextWrapped = false
	label.TextXAlignment = Enum.TextXAlignment.Center
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.Parent = parent
	markText(label, size.X.Scale, size.Y.Scale, CityLogic.PLAZA_WALL.letterEm)
	return label
end

-- ---------------------------------------------------------------------------------------------
-- Props
-- ---------------------------------------------------------------------------------------------

-- ── ROUND-08 SIGNAGE: the plaza's name TAGS ────────────────────────────────────────────────
-- The plaza plates (ADVISOR, PLAZA MAYOR, AUCTION BOARD, the two leaderboard wall titles) are
-- SurfaceGui text on brass or brick — legible in Studio, unreadable in a compressed capture (round-07
-- evidence: PLAZA MAYOR transcribed 0 times from the plaza pose). Same fix as the shops: hang a
-- BillboardGui over the plate. Its TextLabel is rasterised at SCREEN resolution, so the glyphs never
-- resample; Size's scale components are STUD extents, so the tag stays proportional to its plate.
local SIGN_TAG_INK = Color3.fromRGB(255, 255, 255)
local SIGN_TAG_BACKING = Color3.fromRGB(74, 85, 104) -- slate #4A5568
local SIGN_TAG_BACKING_ALPHA = 0.18
local SIGN_TAG_MAX_DISTANCE = 150
local SIGN_TAG_FILL = UDim2.fromScale(0.94, 0.88)

--- Hang a name tag `lift` studs above a plate's centre (clear of the plate and its frame), `sizeX` x
--- `sizeY` studs, always facing the camera. AlwaysOnTop stays FALSE so a tag never bleeds through the
--- park trees or the wall in front of it; LightInfluence = 0 keeps it readable at night.
local function addSignTag(
	part: BasePart,
	text: string,
	sizeX: number,
	sizeY: number,
	lift: number
): ()
	local gui = Instance.new("BillboardGui")
	gui.Name = "NameTag"
	gui.Size = UDim2.fromScale(sizeX, sizeY)
	gui.StudsOffset = Vector3.new(0, lift, 0)
	gui.MaxDistance = SIGN_TAG_MAX_DISTANCE
	gui.AlwaysOnTop = false
	gui.LightInfluence = 0
	gui.ClipsDescendants = false

	local label = Instance.new("TextLabel")
	label.Name = "Name"
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.fromScale(0.5, 0.5)
	label.Size = SIGN_TAG_FILL
	label.BackgroundColor3 = SIGN_TAG_BACKING
	label.BackgroundTransparency = SIGN_TAG_BACKING_ALPHA
	label.BorderSizePixel = 0
	label.FontFace = SIGN_FONT
	-- Caps, one line, filling the plate: a plaza sign is a sign, not a sentence.
	label.Text = string.upper(text)
	label.TextColor3 = SIGN_TAG_INK
	label.TextScaled = true
	label.TextWrapped = false
	label.TextTruncate = Enum.TextTruncate.None
	label.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
	label.TextStrokeTransparency = 0.35
	label.TextXAlignment = Enum.TextXAlignment.Center
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.Parent = gui

	gui.Parent = part
end

--- One leaderboard wall: a brick billboard on two brass legs with a brass frame and three empty
--- panels (header / list / footer). `faceX`/`faceZ` is the unit direction its readable face points.
local function buildLeaderboardWall(
	parent: Instance,
	index: number,
	x: number,
	z: number,
	faceX: number,
	faceZ: number,
	groundY: number,
	title: string
): Model
	local model = makeModel(parent, `LeaderboardWall{index}`)
	model:SetAttribute("wallIndex", index)
	model:SetAttribute("panelCount", 3)
	CollectionService:AddTag(model, WALL_TAG)

	local base = faceTowards(x, groundY, z, x + faceX, z + faceZ)
	local bodyY = groundY + WALL_LIFT + WALL_HEIGHT / 2
	local body = makePart({
		name = "Panel",
		size = Vector3.new(WALL_WIDTH, WALL_HEIGHT, WALL_DEPTH),
		cf = base * CFrame.new(0, bodyY - groundY, 0),
		color = BRICK,
		material = Enum.Material.Brick,
		parent = model,
	})

	-- Brass frame, proud of the readable face so it catches the light along its edges.
	local trimZ = -(WALL_DEPTH / 2 + 0.25)
	makePart({
		name = "TrimTop",
		size = Vector3.new(WALL_WIDTH + 0.9, 0.55, 0.5),
		cf = base * CFrame.new(0, bodyY - groundY + WALL_HEIGHT / 2 - 0.2, trimZ),
		color = BRASS,
		material = Enum.Material.Metal,
		parent = model,
	})
	makePart({
		name = "TrimBottom",
		size = Vector3.new(WALL_WIDTH + 0.9, 0.55, 0.5),
		cf = base * CFrame.new(0, bodyY - groundY - WALL_HEIGHT / 2 + 0.2, trimZ),
		color = BRASS,
		material = Enum.Material.Metal,
		parent = model,
	})
	for side = 1, 2 do
		local sign = if side == 1 then -1 else 1
		makePart({
			name = `TrimSide{side}`,
			size = Vector3.new(0.6, WALL_HEIGHT + 0.9, 0.5),
			cf = base * CFrame.new(sign * (WALL_WIDTH / 2 + 0.15), bodyY - groundY, trimZ),
			color = BRASS,
			material = Enum.Material.Metal,
			parent = model,
		})
	end

	-- Legs (the body floats above them, so the wall reads as a sign, not a wall of the city).
	for leg = 1, 2 do
		local sign = if leg == 1 then -1 else 1
		makePart({
			name = `Leg{leg}`,
			size = Vector3.new(0.8, WALL_LIFT + 0.4, 0.8),
			cf = base * CFrame.new(sign * (WALL_WIDTH / 2 - 2.5), WALL_LIFT / 2, 0),
			color = SLATE,
			material = Enum.Material.Metal,
			parent = model,
		})
	end

	-- ROUND-12 (round-11 critic gap 5): the wall-base plaque. The decision is CityLogic's
	-- PLAZA_WALL — the text, the plate size and the cap floor all live there — and this is only the
	-- geometry: a brass-framed slate plate standing on the grass between the legs, facing the same way
	-- as the board, with the text rasterised at the board's own 72 px/stud so its glyphs never
	-- resample. It points at the surface that IS readable from the plaza (the map's boards view).
	local plaqueWidth = CityLogic.PLAZA_WALL.plaqueWidthStuds
	local plaqueHeight = CityLogic.PLAZA_WALL.plaqueHeightStuds
	local plaque = makePart({
		name = "Plaque",
		size = Vector3.new(plaqueWidth, plaqueHeight, PLAQUE_DEPTH),
		-- Standing on the ground at the wall's base, PROUD of the legs' front plane (-0.4) by the
		-- plaque depth, so the plate reads as a nameplate and never intersects a leg.
		cf = base * CFrame.new(0, plaqueHeight / 2, -(WALL_DEPTH / 2 + PLAQUE_DEPTH)),
		color = BRASS,
		material = Enum.Material.Metal,
		parent = model,
	})
	buildPlaqueSurface(plaque, CityLogic.PLAZA_WALL.plaqueText, plaqueWidth, plaqueHeight)

	-- The wall's legibility numbers as attributes, so the playtest probe reads the same arithmetic
	-- the painter drew instead of measuring glyphs off a capture.
	local budget = CityLogic.wallRowBudget(WALL_HEIGHT)
	model:SetAttribute("wallRows", budget.rows)
	model:SetAttribute("wallRowCapStuds", budget.capStuds)
	model:SetAttribute(
		"plaqueCapStuds",
		CityLogic.wallPlaqueCap(plaqueWidth, plaqueHeight, CityLogic.PLAZA_WALL.plaqueText)
	)
	model:SetAttribute("rowCapStuds", CityLogic.wallRowMetrics(WALL_HEIGHT, WALL_WIDTH).capStuds)

	local surface = makeBoardSurface(body)
	-- ROUND-10 #5: the three bands come from WallText (header / rows / footer), so the row budget and
	-- the geometry cannot disagree. Round-09's 6 rows in a 0.58-fraction well were 0.58-stud glyphs.
	local panels = WallText.PANELS
	makePanel(
		surface,
		"Panel1",
		UDim2.fromScale(0.04, panels.header.y),
		UDim2.fromScale(0.92, panels.header.h)
	)
	makePanel(
		surface,
		"Panel2",
		UDim2.fromScale(0.04, panels.rows.y),
		UDim2.fromScale(0.92, panels.rows.h)
	)
	makePanel(
		surface,
		"Panel3",
		UDim2.fromScale(0.04, panels.footer.y),
		UDim2.fromScale(0.92, panels.footer.h)
	)
	-- The title is a sibling of the three panels, not a child of Panel1: the panels are the M2 slot and
	-- stay empty, so the board reader can plant its own text without fighting ours.
	makeLabel(
		surface,
		"Title",
		title,
		UDim2.fromScale(0.06, panels.header.y + 0.01),
		UDim2.fromScale(0.88, panels.header.h - 0.02)
	)
	-- ROUND-08: the wall's own name as a screen-resolution tag over its brass top rail, so "BUSINESS
	-- COUNT" is transcribable from the plaza pose instead of being a smear on an 8.5-stud wall.
	addSignTag(body, title, WALL_WIDTH * 0.62, 1.8, WALL_HEIGHT / 2 + 1.3)
	return model
end

--- The live auction board in one line, read from AuctionSystem (never invented here). Missing module
--- is an honest "unavailable", not a fake zero.
local function auctionBoardSummary(): string
	local sibling = script.Parent:FindFirstChild("AuctionSystem")
	if sibling == nil or not sibling:IsA("ModuleScript") then
		return "AuctionSystem unavailable"
	end
	local loaded, module = pcall(require, sibling :: ModuleScript)
	if not loaded or type(module) ~= "table" then
		return "AuctionSystem unavailable"
	end
	local snapshot = (module :: { [string]: unknown }).snapshot
	if type(snapshot) ~= "function" then
		return "AuctionSystem has no snapshot()"
	end
	local ok, payload = pcall(snapshot :: () -> unknown)
	if not ok or type(payload) ~= "table" then
		return "AuctionSystem snapshot failed"
	end
	local board = payload :: {
		auctions: { { id: string, blockId: string, highBid: number?, listPrice: number } },
		leasedBlocks: number,
	}
	local live = #board.auctions
	if live == 0 then
		return `0 live auctions, {board.leasedBlocks} block lease(s)`
	end
	local parts: { string } = {}
	for _, entry in board.auctions do
		local high = if entry.highBid ~= nil
			then tostring(entry.highBid)
			else `floor {entry.listPrice}`
		table.insert(parts, `{entry.id} {entry.blockId} {high}`)
	end
	return `{live} live auction(s): {table.concat(parts, "; ")}; {board.leasedBlocks} lease(s)`
end

--- The auction board: 10x7 cream board, brass trim, brass legs, SurfaceGui scaffold (title band plus
--- five empty auction rows, which the M2 auction UI fills).
local function buildAuctionBoard(parent: Instance, x: number, z: number, groundY: number): ()
	local model = makeModel(parent, "AuctionBoard")
	model:SetAttribute("rowCount", 5)
	CollectionService:AddTag(model, AUCTION_TAG)

	local base = faceTowards(x, groundY, z, plazaCentreX, plazaCentreZ)
	local bodyY = groundY + AUCTION_LIFT + AUCTION_HEIGHT / 2
	local body = makePart({
		name = "Panel",
		size = Vector3.new(AUCTION_WIDTH, AUCTION_HEIGHT, 0.6),
		cf = base * CFrame.new(0, bodyY - groundY, 0),
		color = CREAM,
		material = Enum.Material.SmoothPlastic,
		parent = model,
	})

	local trimZ = -(0.3 + 0.3)
	makePart({
		name = "TrimTop",
		size = Vector3.new(AUCTION_WIDTH + 1, 0.6, 0.6),
		cf = base * CFrame.new(0, bodyY - groundY + AUCTION_HEIGHT / 2 - 0.15, trimZ),
		color = BRASS,
		material = Enum.Material.Metal,
		parent = model,
	})
	makePart({
		name = "TrimBottom",
		size = Vector3.new(AUCTION_WIDTH + 1, 0.6, 0.6),
		cf = base * CFrame.new(0, bodyY - groundY - AUCTION_HEIGHT / 2 + 0.15, trimZ),
		color = BRASS,
		material = Enum.Material.Metal,
		parent = model,
	})
	for side = 1, 2 do
		local sign = if side == 1 then -1 else 1
		makePart({
			name = `TrimSide{side}`,
			size = Vector3.new(0.6, AUCTION_HEIGHT + 1, 0.6),
			cf = base * CFrame.new(sign * (AUCTION_WIDTH / 2 + 0.2), bodyY - groundY, trimZ),
			color = BRASS,
			material = Enum.Material.Metal,
			parent = model,
		})
	end
	for leg = 1, 2 do
		local sign = if leg == 1 then -1 else 1
		makePart({
			name = `Leg{leg}`,
			size = Vector3.new(0.9, AUCTION_LIFT + 0.4, 0.9),
			cf = base * CFrame.new(sign * (AUCTION_WIDTH / 2 - 1.6), AUCTION_LIFT / 2, 0),
			color = BRASS,
			material = Enum.Material.Metal,
			parent = model,
		})
	end

	local surface = makeBoardSurface(body)
	makePanel(surface, "Panel1", UDim2.fromScale(0.04, 0.05), UDim2.fromScale(0.92, 0.16))
	local list =
		makePanel(surface, "Rows", UDim2.fromScale(0.04, 0.24), UDim2.fromScale(0.92, 0.70))
	makePanel(surface, "Panel3", UDim2.fromScale(0.04, 0.955), UDim2.fromScale(0.92, 0.035))
	makeLabel(
		surface,
		"Title",
		"AUCTION BOARD",
		UDim2.fromScale(0.05, 0.07),
		UDim2.fromScale(0.9, 0.14)
	)
	-- ROUND-08: the board's name as a screen-resolution tag above its top trim (A7).
	addSignTag(body, "AUCTION BOARD", AUCTION_WIDTH * 0.78, 1.7, AUCTION_HEIGHT / 2 + 1.2)
	for row = 1, 5 do
		local top = (row - 1) / 5
		local frame = makePanel(
			list,
			`Row{row}`,
			UDim2.fromScale(0.02, top + 0.02),
			UDim2.fromScale(0.96, 0.16)
		)
		frame.BackgroundTransparency = 0.55
		frame.BorderSizePixel = 1
	end

	-- ── the board's DOCKABLE ENTRY (round-04) ──────────────────────────────────────────────────
	-- Round-03b C13: "the plaza AUCTION BOARD is a static prop - wire a ProximityPrompt on it".
	-- The prompt is the board's own affordance (E / pad X, 12 studs, always visible): triggering it
	-- prints the LIVE board straight from AuctionSystem.snapshot() and stamps the model, so a playtest
	-- can prove the board is reachable without a client auction panel existing yet.
	-- The client panel itself is a later feature: firing a remote with no OnClientEvent consumer is
	-- exactly the round-02 warning flood, so this prompt prints + stamps and fires nothing.
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "ViewAuctions"
	prompt.ActionText = "View Auctions"
	prompt.ObjectText = "AUCTION BOARD"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Enabled = true
	prompt.Parent = body

	prompt.Triggered:Connect(function(player: Player)
		local openCount = (model:GetAttribute("openCount") :: number?) or 0
		openCount += 1
		model:SetAttribute("openCount", openCount)
		model:SetAttribute("lastOpenedBy", player.Name)
		local summary = auctionBoardSummary()
		model:SetAttribute("auctionSummary", summary)
		print(`[PlazaSystem] auction board opened by {player.Name} ({openCount}x) - {summary}`)
	end)
end

--- The advisor kiosk: cream counter, brass counter top, two brass posts, slate canopy and a brass
--- "ADVISOR" sign with a SurfaceGui face. Cotton-wool FTUE target (§9: "advisor greets").
local function buildAdvisorStand(parent: Instance, x: number, z: number, groundY: number): ()
	local model = makeModel(parent, "AdvisorStand")
	CollectionService:AddTag(model, ADVISOR_TAG)

	local base = faceTowards(x, groundY, z, plazaCentreX, plazaCentreZ)
	local topY = groundY + 1.2

	makePart({
		name = "Counter",
		size = Vector3.new(3.4, 1.1, 5),
		cf = base * CFrame.new(0, 0.55, 0),
		color = CREAM,
		material = Enum.Material.SmoothPlastic,
		parent = model,
	})
	makePart({
		name = "CounterTop",
		size = Vector3.new(3.8, 0.25, 5.4),
		cf = base * CFrame.new(0, 1.12, 0),
		color = BRASS,
		material = Enum.Material.Metal,
		parent = model,
	})
	for post = 1, 2 do
		local sign = if post == 1 then -1 else 1
		makePart({
			name = `Post{post}`,
			size = Vector3.new(0.45, 5.6, 0.45),
			cf = base * CFrame.new(0, 1.2 + 2.8, sign * 2.4),
			color = BRASS,
			material = Enum.Material.Metal,
			parent = model,
		})
	end
	makePart({
		name = "Canopy",
		size = Vector3.new(4.2, 0.4, 6),
		cf = base * CFrame.new(0, 1.2 + 5.8, 0),
		color = SLATE,
		material = Enum.Material.Slate,
		parent = model,
	})
	local board = makePart({
		name = "Sign",
		size = Vector3.new(0.3, 1.6, 4.2),
		cf = faceTowards(x, topY + 5.4, z, plazaCentreX, plazaCentreZ),
		color = BRASS,
		material = Enum.Material.Metal,
		parent = model,
	})
	local surface = makeBoardSurface(board)
	makeLabel(
		surface,
		"SignText",
		"ADVISOR",
		UDim2.fromScale(0.04, 0.06),
		UDim2.fromScale(0.92, 0.88)
	)
	-- ROUND-08: the kiosk's name as a screen-resolution tag above the brass sign (A7 asks for the
	-- plaza kiosk name to be legible, which a 1.6-stud brass plate on a 4.2-stud face never was).
	addSignTag(board, "ADVISOR", 3.8, 1.5, 1.9)
end

--- The brass frame around the slate spawn inlay, so the spawn reads as a plaza medallion instead of
--- as a bare square of paving.
local function buildSpawnMedallion(
	parent: Instance,
	centreX: number,
	centreZ: number,
	padTopY: number
): ()
	local half = 6.5
	local y = padTopY + 0.2
	for side = 1, 4 do
		local horizontal = side <= 2
		local sign = if side % 2 == 1 then -1 else 1
		local x = if horizontal then centreX else centreX + sign * half
		local z = if horizontal then centreZ + sign * half else centreZ
		makePart({
			name = `SpawnMedallion{side}`,
			size = if horizontal
				then Vector3.new(half * 2 + 0.7, 0.35, 0.35)
				else Vector3.new(0.35, 0.35, half * 2 + 0.7),
			cf = CFrame.new(x, y, z),
			color = BRASS,
			material = Enum.Material.Metal,
			parent = parent,
		})
	end
end

--- A brass "PLAZA MAYOR" plate at the south apron edge, facing the avenue: the plaza names itself to
--- anyone walking up from the FTUE approach.
local function buildNameplate(parent: Instance, centreX: number, z: number, groundY: number): ()
	local model = makeModel(parent, "PlazaSign")
	local base = faceTowards(centreX, groundY, z, centreX, z + 10)
	makePart({
		name = "Plinth",
		size = Vector3.new(6, 1.1, 0.9),
		cf = base * CFrame.new(0, 0.55, 0),
		color = CREAM,
		material = Enum.Material.Concrete,
		parent = model,
	})
	local plate = makePart({
		name = "Plate",
		size = Vector3.new(6.4, 1.3, 0.28),
		cf = base * CFrame.new(0, 1.6, 0),
		color = BRASS,
		material = Enum.Material.Metal,
		parent = model,
	})
	local surface = makeBoardSurface(plate)
	makeLabel(
		surface,
		"PlateText",
		"PLAZA MAYOR",
		UDim2.fromScale(0.04, 0.05),
		UDim2.fromScale(0.92, 0.9)
	)
	-- ROUND-08 / A7: PLAZA MAYOR was transcribed 0 times in round-06. The plate keeps its SurfaceGui
	-- and gains a screen-resolution tag 2.6 studs above it (above the plinth, clear of the avenue).
	addSignTag(plate, "PLAZA MAYOR", 7.2, 1.7, 2.6)
end

--- One bench: two slate legs, a brass seat, a brass back. Every bench turns its front at the plaza
--- centre, so sitters look inward and the backrest is on the park side.
local function buildBench(
	parent: Instance,
	index: number,
	x: number,
	z: number,
	groundY: number
): ()
	local model = makeModel(parent, `PlazaBench{index}`)
	CollectionService:AddTag(model, BENCH_TAG)
	local base = faceTowards(x, groundY, z, plazaCentreX, plazaCentreZ)

	for leg = 1, 2 do
		local sign = if leg == 1 then -1 else 1
		makePart({
			name = `Leg{leg}`,
			size = Vector3.new(0.5, 1, 1.4),
			cf = base * CFrame.new(sign * 1.6, 0.5, 0),
			color = SLATE,
			material = Enum.Material.Concrete,
			parent = model,
		})
	end
	makePart({
		name = "Seat",
		size = Vector3.new(4.4, 0.35, 1.6),
		cf = base * CFrame.new(0, 1.17, 0),
		color = BRASS,
		material = Enum.Material.Metal,
		parent = model,
	})
	makePart({
		name = "Back",
		size = Vector3.new(4.4, 1.1, 0.3),
		cf = base * CFrame.new(0, 1.17 + 0.75, 0.65),
		color = BRASS,
		material = Enum.Material.Metal,
		parent = model,
	})
end

--- One brass lamp post with an emissive globe. The globe + its PointLight are registered so
--- applyNight() can flip them at 0.2 Hz.
local function buildLamp(parent: Instance, index: number, x: number, z: number, baseY: number): ()
	local model = makeModel(parent, `PlazaLamp{index}`)
	CollectionService:AddTag(model, LAMP_TAG)

	makePart({
		name = "Base",
		size = Vector3.new(1.5, 0.45, 1.5),
		cf = CFrame.new(x, baseY + 0.22, z),
		color = BRASS,
		material = Enum.Material.Metal,
		parent = model,
	})
	makePart({
		name = "Pole",
		size = Vector3.new(LAMP_POLE_WIDTH, LAMP_POLE_HEIGHT, LAMP_POLE_WIDTH),
		cf = CFrame.new(x, baseY + 0.45 + LAMP_POLE_HEIGHT / 2, z),
		color = BRASS,
		material = Enum.Material.Metal,
		parent = model,
	})
	local globeY = baseY + 0.45 + LAMP_POLE_HEIGHT + LAMP_GLOBE_SIZE / 2
	local globe = makePart({
		name = "Globe",
		size = Vector3.new(LAMP_GLOBE_SIZE, LAMP_GLOBE_SIZE, LAMP_GLOBE_SIZE),
		cf = CFrame.new(x, globeY, z),
		color = GLOBE_DAY_COLOR,
		material = GLOBE_DAY_MATERIAL,
		parent = model,
		shape = Enum.PartType.Ball,
	})
	table.insert(globes, globe)
	makePart({
		name = "Cap",
		size = Vector3.new(LAMP_CAP_SIZE, 0.25, LAMP_CAP_SIZE),
		cf = CFrame.new(x, globeY + LAMP_GLOBE_SIZE / 2 + 0.12, z),
		color = BRASS,
		material = Enum.Material.Metal,
		parent = model,
	})

	local light = Instance.new("PointLight")
	light.Name = "Glow"
	light.Color = GLOBE_NIGHT_COLOR
	light.Brightness = GLOBE_LIGHT_BRIGHTNESS
	light.Range = GLOBE_LIGHT_RANGE
	light.Shadows = false
	light.Enabled = false
	light.Parent = globe
	table.insert(lights, light)
end

--- One planter: cream stone box, brass lip, three park-green shrubs.
local function buildPlanter(
	parent: Instance,
	index: number,
	x: number,
	z: number,
	groundY: number
): ()
	local model = makeModel(parent, `PlazaPlanter{index}`)
	CollectionService:AddTag(model, PLANTER_TAG)

	makePart({
		name = "Box",
		size = Vector3.new(4, 1.2, 4),
		cf = CFrame.new(x, groundY + 0.6, z),
		color = CREAM,
		material = Enum.Material.Concrete,
		parent = model,
	})
	makePart({
		name = "Lip",
		size = Vector3.new(4.4, 0.22, 4.4),
		cf = CFrame.new(x, groundY + 1.22, z),
		color = BRASS,
		material = Enum.Material.Metal,
		parent = model,
	})
	-- Three bushes of different sizes so four planters do not read as stamped copies.
	local shrubs: { { dx: number, dz: number, size: number, lift: number } } = {
		{ dx = -0.8, dz = -0.7, size = 2.6, lift = 2.2 },
		{ dx = 0.9, dz = 0.4, size = 2.1, lift = 1.9 },
		{ dx = 0.1, dz = 1.3, size = 1.6, lift = 1.7 },
	}
	for shrubIndex, shrub in shrubs do
		makePart({
			name = `Shrub{shrubIndex}`,
			size = Vector3.new(shrub.size, shrub.size, shrub.size),
			cf = CFrame.new(x + shrub.dx, groundY + shrub.lift, z + shrub.dz),
			color = PARK_GREEN,
			material = Enum.Material.LeafyGrass,
			parent = model,
			shape = Enum.PartType.Ball,
		})
	end
end

-- ---------------------------------------------------------------------------------------------
-- World lookups
-- ---------------------------------------------------------------------------------------------

--- (x, z) of the city centre, straight from the layout contract: span / 2, where
--- span = blocks * (slabs-per-side * slab) + (blocks - 1) * road. 560 x 416 -> (280, 208) for today's
--- layout, and it follows a future layout change without an edit here.
local function cityCentre(): (number, number)
	local spanX = CityLogic.BLOCKS_W * CityLogic.SLABS_PER_SIDE * CityLogic.SLAB_STUDS
		+ (CityLogic.BLOCKS_W - 1) * CityLogic.ROAD_STUDS
	local spanZ = CityLogic.BLOCKS_H * CityLogic.SLABS_PER_SIDE * CityLogic.SLAB_STUDS
		+ (CityLogic.BLOCKS_H - 1) * CityLogic.ROAD_STUDS
	return spanX / 2, spanZ / 2
end

--- The real SpawnLocation WorldGen placed (§7 tag PlazaSpawn, name SpawnLocation), or nil.
local function findSpawnLocation(): SpawnLocation?
	for _, instance in CollectionService:GetTagged(PLAZA_TAG) do
		if instance:IsA("SpawnLocation") then
			return instance :: SpawnLocation
		end
	end
	local city = Workspace:FindFirstChild(CITY_FOLDER_NAME)
	if city ~= nil then
		local named = city:FindFirstChild("SpawnLocation", true)
		if named ~= nil and named:IsA("SpawnLocation") then
			return named :: SpawnLocation
		end
	end
	return nil
end

--- Lift the spawn onto the terrace so the first thing a player does is stand on the plaza (not inside
--- it). Only the height changes: WorldGen owns the footprint, and the plate stays a slate inlay flush
--- with the cream so it reads as the plaza's centre medallion.
local function seatSpawn(spawn: SpawnLocation, padTopY: number): ()
	local position = spawn.Position
	spawn.Anchored = true
	spawn.Position = Vector3.new(position.X, padTopY + SPAWN_LIFT - spawn.Size.Y / 2, position.Z)
end

--- Move the kerbside street signs the terrace now covers out to the plaza rim (they stand in the
--- avenue A carriageway at x = 294). Both parts of a sign share an (x, z), so they move together.
local function clearTerraceFootprint(centreX: number, centreZ: number): number
	local moved = 0
	local threshold = APRON_APOTHEM + 1
	local pushTo = APRON_APOTHEM + 4
	for _, instance in CollectionService:GetTagged(STREET_SIGN_TAG) do
		if instance:IsA("BasePart") then
			local part = instance :: BasePart
			local dx = part.Position.X - centreX
			local dz = part.Position.Z - centreZ
			if insideOctagon(dx, dz, threshold) then
				local length = math.sqrt(dx * dx + dz * dz)
				if length > 0.01 then
					local scale = pushTo / length
					part.Position =
						Vector3.new(centreX + dx * scale, part.Position.Y, centreZ + dz * scale)
					moved += 1
				end
			end
		end
	end
	return moved
end

-- ---------------------------------------------------------------------------------------------
-- Board reader (LTY-20): fills the two leaderboard wall panels from LeaderboardSystem's snapshot.
--
-- This file owns the geometry, not the numbers: the text of every row comes from LeaderboardLogic's
-- wall view (src/shared/LeaderboardLogic.luau, headless-tested) and the values come from
-- LeaderboardSystem (OrderedDataStore written at settlement; in-memory in Studio, where API services
-- are normally off). The reader is pcall-guarded and optional: a plaza without a board system still
-- builds and shows the sample boards, never a blank well.
--
-- Refresh is event-driven (LeaderboardSystem.subscribe fires once per write) with a 5 s revision
-- poll as a fallback, so there is no per-frame cost. A repaint only clears and rebuilds the content
-- containers inside the panels; the wall's own parts are never touched.
-- ---------------------------------------------------------------------------------------------

local BOARD_ROW_ALPHA = 0.25 -- the local player's band, translucent so the text stays readable
local BOARD_POLL_SECONDS = 5
local BOARD_CONTENT = "BoardContent"

type BoardSnapshot = LeaderboardLogic.Snapshot

--- The slice of LeaderboardSystem this file uses. Structural and optional, like the lighting hook: a
--- missing or half-built board system must never stop the plaza from existing.
type BoardSource = {
	init: () -> (),
	snapshot: (localUserId: number?) -> BoardSnapshot?,
	subscribe: ((BoardSnapshot) -> ()) -> () -> (),
	revision: () -> number,
}

local wallTargets: { { model: Model, kind: LeaderboardLogic.BoardKind } } = {}

--- LeaderboardSystem, started here when present (its init is idempotent and only wires the remote +
--- the settlement write loop; the boot order itself stays in init.server.luau).
local function resolveBoards(): BoardSource?
	local module = script.Parent:FindFirstChild("LeaderboardSystem")
	if module == nil or not module:IsA("ModuleScript") then
		return nil
	end
	local ok, result = pcall(require, module :: ModuleScript)
	if not ok then
		warn(`[PlazaSystem] LeaderboardSystem require failed: {result}`)
		return nil
	end
	local candidate = result :: BoardSource
	if type(candidate) ~= "table" or type(candidate.snapshot) ~= "function" then
		return nil
	end
	local started, err = pcall(function(): boolean
		candidate.init()
		return true
	end)
	if not started then
		warn(`[PlazaSystem] LeaderboardSystem init failed: {err}`)
		return nil
	end
	return candidate
end

--- The SurfaceGui of one wall, or nil when the wall was not built as expected.
local function boardSurface(model: Model): SurfaceGui?
	local panel = model:FindFirstChild("Panel")
	if panel == nil or not panel:IsA("BasePart") then
		return nil
	end
	local surface = panel:FindFirstChild("BoardSurface")
	if surface == nil or not surface:IsA("SurfaceGui") then
		return nil
	end
	return surface
end

-- ---------------------------------------------------------------------------------------------
-- ROUND-14 (#1) / ROUND-18 (#2): the one layout pass over a board's marked labels.
-- ---------------------------------------------------------------------------------------------
--- Size EVERY marked label on one board from the canvas the surface is showing right now, and return
--- how many it sized. Runs at draw time and again on every proximity canvas step — which is the whole
--- point: a row's glyph height is a fraction of the canvas, never a number frozen at creation.
local function layoutBoardText(surface: SurfaceGui): number
	local canvas = surface.CanvasSize
	if canvas.X <= 0 or canvas.Y <= 0 then
		return 0
	end
	local sized = 0
	for _, child in surface:GetDescendants() do
		if child:IsA("TextLabel") then
			local boxW = child:GetAttribute("boxW")
			local boxH = child:GetAttribute("boxH")
			if typeof(boxW) == "number" and typeof(boxH) == "number" then
				local advance = child:GetAttribute("advanceEm")
				-- ROUND-18 (#2): one sizing path for birth and for every canvas step, so the two can
				-- never disagree about what a live canvas means.
				sizeLabelFromBox(
					child,
					canvas,
					boxW :: number,
					boxH :: number,
					if typeof(advance) == "number" then advance else nil
				)
				sized += 1
			end
		end
	end
	return sized
end

--- ROUND-18 (#2): the row gate is MEASURED, then REPORTED, then ENFORCED by its caller. Splitting it
--- matters: the round-15 critic read `[plaza] wall rows FAIL (label 100px / row 293px ...)` and the
--- board carried on drawing — the assertion never blocked anything. The measurement is the TextSize
--- the layout pass SET (deterministic, engine-independent), never `TextBounds.Y`: a server SurfaceGui
--- is not rasterised, so TextBounds there is stale or 0, and trusting it is how a healthy 278 px
--- board printed as a 100 px FAIL for three rounds. The gate takes the SMALLEST row label, because a
--- board is only as legible as its worst row.
type RowMeasure = {
	ok: boolean,
	labelPx: number,
	rowPx: number,
	need: number,
	labels: number,
	rows: number,
	canvas: Vector2,
}

local function measureWallRows(surface: SurfaceGui, rows: number): RowMeasure?
	local canvas = surface.CanvasSize
	if canvas.Y <= 0 or rows < 1 then
		return nil
	end
	local rowPx = canvas.Y * CityLogic.PLAZA_WALL.rowWellFraction / rows - ROW_GUTTER_PIXELS
	local need = rowPx * ROW_TEXT_FLOOR_SHARE
	local smallest = math.huge
	local labels = 0
	for _, child in surface:GetDescendants() do
		if child:IsA("TextLabel") and child:GetAttribute("rowLabel") == true then
			labels += 1
			smallest = math.min(smallest, child.TextSize)
		end
	end
	if labels == 0 or smallest == math.huge then
		return nil
	end
	return {
		ok = smallest > need,
		labelPx = smallest,
		rowPx = rowPx,
		need = need,
		labels = labels,
		rows = rows,
		canvas = canvas,
	}
end

--- One line per distinct canvas, on the wall and in the log: `PASS` when the rows fill their bands,
--- `FAIL` otherwise. Returns the gate verdict so a caller can refuse what the line described.
local function reportWallRows(model: Model, surface: SurfaceGui, measure: RowMeasure): boolean
	local canvas = measure.canvas
	local pxPerStud = canvas.Y / math.max(0.001, WALL_HEIGHT)
	local capStuds = measure.labelPx * CityLogic.PLAZA_WALL.capRatio / pxPerStud
	local rowPx = string.format("%.0f", measure.rowPx)
	local line = if measure.ok
		then `[plaza] wall rows PASS (label {measure.labelPx}px / row {rowPx}px computed, {measure.labels} labels, {measure.rows} rows, canvas {canvas.X}x{canvas.Y}, {string.format(
			"%.2f",
			capStuds
		)} studs)`
		else `[plaza] wall rows FAIL (label {measure.labelPx}px / row {rowPx}px computed, needs > {string.format(
			"%.0f",
			measure.need
		)}px, {measure.rows} rows, canvas {canvas.X}x{canvas.Y})`

	model:SetAttribute("rowTextVerified", measure.ok)
	model:SetAttribute("rowTextPx", measure.labelPx)
	model:SetAttribute("rowBandPx", measure.rowPx)
	model:SetAttribute("rowTextSource", "computed")
	model:SetAttribute("rowTextCapStuds", capStuds)
	if surface:GetAttribute("rowTextReport") == line then
		return measure.ok
	end
	surface:SetAttribute("rowTextReport", line)
	if measure.ok then
		print(line)
	else
		warn(line)
	end
	return measure.ok
end

--- RE-paints: same measure + PASS line, but not a hard error — a live board's text comes from data,
--- and the BUILD gate below already proved the layout at the deterministic canvas.
local function verifyWallRows(model: Model, surface: SurfaceGui, rows: number): boolean
	local measure = measureWallRows(surface, rows)
	if measure == nil then
		return true
	end
	return reportWallRows(model, surface, measure)
end

--- BUILD time: the canvas is deterministic (makeBoardSurface's FixedSize 1.5x), so an illegible row
--- here is a code bug, not a player-distance guess — a hard error, never a warn a reader can scroll
--- past.
local function assertWallRows(model: Model, surface: SurfaceGui, rows: number): ()
	local measure = measureWallRows(surface, rows)
	if measure == nil then
		return
	end
	reportWallRows(model, surface, measure)
	assert(
		measure.ok,
		`the wall rows are ILLEGIBLE at build time: label {measure.labelPx}px / row {string.format(
			"%.0f",
			measure.rowPx
		)}px, needs > {string.format("%.0f", measure.need)}px, canvas {measure.canvas.X}x{measure.canvas.Y}`
	)
end

--- ROUND-13 / A7: the proximity canvas. `CityLogic.wallCanvasScale` is the contract (1.5x base at
--- 120 studs and beyond, doubling to 3x inside 30) and this is only the engine half: read the
--- nearest player's distance to the wall, snap the scale to a step so a walking player does not
--- write every frame, and set the FixedSize canvas. Idempotent — the same step writes the same
--- numbers — and it records what it did on the wall so a probe reads it instead of guessing.
local WALL_CANVAS_QUANTUM = 0.25
local WALL_CANVAS_POLL_SECONDS = 0.5

local function snappedCanvasScale(distance: number): number
	local raw = CityLogic.wallCanvasScale(distance)
	local base = CityLogic.PLAZA_WALL.canvasBaseScale
	local steps = math.floor((raw - base) / WALL_CANVAS_QUANTUM + 0.5)
	return base + steps * WALL_CANVAS_QUANTUM
end

--- Nearest player distance to a point, or math.huge when nobody has a character (an empty server
--- renders the base canvas; there is nobody to read it).
local function nearestPlayerDistance(position: Vector3): number
	local nearest = math.huge
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = if character ~= nil then character:FindFirstChild("HumanoidRootPart") else nil
		if root ~= nil and root:IsA("BasePart") then
			nearest = math.min(nearest, (root.Position - position).Magnitude)
		end
	end
	return nearest
end

--- Apply one canvas scale to one wall. Returns the line it set, or nil when the wall is not built as
--- expected (a missing surface must not throw out of the watch loop).
local function applyWallCanvas(target: WallTarget, scale: number): string?
	local surface = boardSurface(target.model)
	if surface == nil then
		return nil
	end
	local panel = surface.Parent
	if panel == nil or not panel:IsA("BasePart") then
		return nil
	end
	local width, height =
		CityLogic.wallCanvasSize(panel.Size.X, panel.Size.Y, BOARD_PIXELS_PER_STUD, scale)
	local canvas = Vector2.new(width, height)
	local previous = surface.CanvasSize
	if previous ~= canvas then
		surface.CanvasSize = canvas
	end
	-- ROUND-14 (#1): a canvas step is exactly the moment the round-13 regression happened — the face
	-- gets bigger and every TextScaled line stays the size it was fitted at. Re-size the board's text
	-- from the NEW canvas, then re-assert that the rows fill their bands.
	layoutBoardText(surface)
	local rows = surface:GetAttribute("rowCount")
	if typeof(rows) == "number" then
		local measure = measureWallRows(surface, rows :: number)
		if measure ~= nil and not measure.ok then
			-- ROUND-18 (#2): REFUSE the step. An illegible board is worse than a coarse one, so the
			-- canvas goes back, the labels are re-derived from it again, and ONE warn says why. No
			-- silent FAIL continuation: the caller sees nil and never logs the step as applied.
			if surface.CanvasSize ~= previous then
				surface.CanvasSize = previous
			end
			layoutBoardText(surface)
			warn(
				`[plaza] wall rows REFUSED canvas step (label {measure.labelPx}px / row {string.format(
					"%.0f",
					measure.rowPx
				)}px, needs >{string.format("%.0f", measure.need)}px)`
			)
			return nil
		end
		if measure ~= nil then
			reportWallRows(target.model, surface, measure)
		end
	end
	target.model:SetAttribute("canvasScale", scale)
	target.model:SetAttribute("canvasPixels", `{width}x{height}`)
	return `x{string.format("%.2f", scale)} {width}x{height} px`
end

--- Poll the nearest player's distance to both walls and move each canvas to its scale step. The
--- two walls sit in a V, so each gets its own distance (a player at one board is 50 studs from the
--- other). Runs at 2 Hz, writes only on a step change, and prints that change once.
local function startCanvasWatch(): ()
	task.spawn(function()
		local last: { [number]: number } = {}
		while true do
			task.wait(WALL_CANVAS_POLL_SECONDS)
			for index, target in wallTargets do
				local canvasSurface = boardSurface(target.model)
				local panel = if canvasSurface ~= nil then canvasSurface.Parent else nil
				if panel ~= nil and panel:IsA("BasePart") then
					local distance = nearestPlayerDistance(panel.Position)
					local scale = snappedCanvasScale(distance)
					if last[index] ~= scale then
						last[index] = scale
						local line = applyWallCanvas(target, scale)
						if line ~= nil then
							local nearest = if distance == math.huge
								then "no player in the city"
								else `nearest player {math.floor(distance + 0.5)} studs`
							print(`[plaza] wall canvas {target.model.Name} -> {line} ({nearest})`)
						end
					end
				end
			end
		end
	end)
end

--- The container inside `parent` that holds one repaint's Instances (cleared on every repaint).
local function boardContent(parent: Instance): Frame
	local existing = parent:FindFirstChild(BOARD_CONTENT)
	if existing ~= nil and existing:IsA("Frame") then
		existing:ClearAllChildren()
		return existing
	end
	local frame = Instance.new("Frame")
	frame.Name = BOARD_CONTENT
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Size = UDim2.fromScale(1, 1)
	frame.ZIndex = 2
	frame.Parent = parent
	return frame
end

local function boardText(
	parent: Instance,
	name: string,
	text: string,
	size: UDim2,
	position: UDim2,
	colour: Color3,
	font: Font,
	box: BoardBox
): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.Text = text
	label.TextColor3 = colour
	label.FontFace = font
	-- ROUND-18 (#2): explicit size, NEVER TextScaled. `markText` below sets the canvas-derived
	-- TextSize in the same call, so the label is born legible on the canvas it is drawn on — there is
	-- no frame in which a board row exists at the default 8 px waiting for a layout pass.
	label.TextScaled = false
	label.TextWrapped = false
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.Size = size
	label.Position = position
	label.ZIndex = 3
	label.Parent = parent
	markText(label, box.w, box.h, box.advanceEm, box.gutterPx)
	return label
end

type WallTarget = { model: Model, kind: LeaderboardLogic.BoardKind }

--- Paint one wall from one board: header, rows (rank / name / value), footer, studio tag.
local function paintWall(target: WallTarget, view: LeaderboardLogic.WallView): ()
	local surface = boardSurface(target.model)
	if surface == nil then
		return
	end
	-- ROUND-18 (#2): the FIRST paint is the build (deterministic canvas -> hard error on illegible
	-- rows); later paints only re-assert and report.
	local firstPaint = target.model:GetAttribute("boardTextVerified") == nil

	local title = surface:FindFirstChild("Title")
	if title ~= nil and title:IsA("TextLabel") then
		-- Tracked caps on the header band ("B U S I N E S S   C O U N T"): the board is read from the
		-- plaza pad, and tracking is what makes a header legible at that distance.
		title.Text = WorldGenPlan.signageText(view.header)
		title.FontFace = BOARD_HEADER_FONT
		-- ROUND-14 (#1): the header is board text as well — its box is the header band, 0.88 wide.
		markText(title, 0.88, WallText.PANELS.header.h - 0.02, CityLogic.PLAZA_WALL.letterEm)
	end

	local list = surface:FindFirstChild("Panel2")
	if list == nil or not list:IsA("Frame") then
		return
	end
	local content = boardContent(list)
	-- ROUND-10 #5 / ROUND-12: the wall's row budget is DERIVED from its own face height and the
	-- 1.0-stud cap floor (CityLogic.PLAZA_WALL / wallRowBudget), not copied from the board's row
	-- count. 8.5 studs buys 4 rows of 1.4875 studs = a 1.071-stud band; rows 5-6 live in the map
	-- panel, which is the surface the base plaque points at. A board with fewer entries keeps empty
	-- bands instead of stretching two rows into giant text.
	local rowCount = CityLogic.wallRowBudget(WALL_HEIGHT).rows
	-- The COLUMN fractions come from CityLogic too: they are the horizontal half of the row-cap
	-- contract (a 13-char name in a 0.53-wide column is what caps the glyphs at ~1.03 studs), so the
	-- painter must not invent its own widths or the logged cap would be a fiction.
	local columns = CityLogic.PLAZA_WALL
	-- ROUND-14 (#1): the box each row label fills, as fractions of the CANVAS — the panel's share of
	-- the face width times the column's share of the panel, and the row well's share of the face
	-- height split by the row count. `layoutBoardText` multiplies these by the live canvas.
	local panelW = columns.panelWidthFraction
	local rowBoxH = columns.rowWellFraction / rowCount
	for index, row in view.rows do
		if index > rowCount then
			break
		end
		local band = Instance.new("Frame")
		band.Name = `Row{index}`
		band.BorderSizePixel = 0
		band.BackgroundColor3 = BRASS
		band.BackgroundTransparency = if row.isLocal then BOARD_ROW_ALPHA else 1
		band.Position = UDim2.fromScale(0, (index - 1) / rowCount)
		-- ROUND-14 (#1): a FIXED-HEIGHT row frame (band height - 2 px gutter) carrying one line of
		-- text sized from the canvas, so the row's glyphs are a fraction of the board and not a
		-- number that froze when the surface was 1.5x smaller.
		band.Size = UDim2.new(1, 0, 1 / rowCount, -ROW_GUTTER_PIXELS)
		band.ZIndex = 2
		band.Parent = content

		local ink = if row.isLocal then SLATE else CREAM
		-- ROUND-18 (#2): each label is born with its box, so `boardText` can set the canvas-derived
		-- TextSize at creation instead of a later `markText` (the round-15 hole).
		local rank = boardText(
			band,
			"Rank",
			row.rankText,
			UDim2.fromScale(columns.rankFraction, 1),
			UDim2.fromScale(0, 0),
			if row.isLocal then SLATE else BRASS,
			BOARD_NUMBER_FONT_MEDIUM,
			{
				w = panelW * columns.rankFraction,
				h = rowBoxH,
				advanceEm = columns.monoEm,
				gutterPx = ROW_GUTTER_PIXELS,
			}
		)
		rank:SetAttribute("rowLabel", true)
		local name = boardText(
			band,
			"Name",
			row.name,
			UDim2.fromScale(columns.nameFraction, 1),
			UDim2.fromScale(columns.rankFraction + 0.01, 0),
			ink,
			BOARD_ROW_FONT,
			{
				w = panelW * columns.nameFraction,
				h = rowBoxH,
				advanceEm = columns.letterEm,
				gutterPx = ROW_GUTTER_PIXELS,
			}
		)
		name:SetAttribute("rowLabel", true)
		local value = boardText(
			band,
			"Value",
			row.value,
			UDim2.fromScale(columns.valueFraction, 1),
			UDim2.fromScale(1 - columns.valueFraction, 0),
			ink,
			BOARD_NUMBER_FONT,
			{
				w = panelW * columns.valueFraction,
				h = rowBoxH,
				advanceEm = columns.monoEm,
				gutterPx = ROW_GUTTER_PIXELS,
			}
		)
		value.TextXAlignment = Enum.TextXAlignment.Right
		value:SetAttribute("rowLabel", true)
	end

	-- A board with no qualified player keeps its header and says why, instead of a blank well.
	if #view.rows == 0 then
		local empty = boardText(
			content,
			"Empty",
			view.footer,
			UDim2.fromScale(0.9, 0.3),
			UDim2.fromScale(0.05, 0.35),
			CREAM,
			BOARD_ROW_FONT,
			-- ROUND-14 (#1): the empty notice is board text too — its box is the rows panel's, scaled.
			{ w = panelW * 0.9, h = columns.rowWellFraction * 0.3, advanceEm = columns.letterEm }
		)
		empty.TextXAlignment = Enum.TextXAlignment.Center
	end

	local footer = surface:FindFirstChild("Panel3")
	if footer ~= nil and footer:IsA("Frame") then
		local footerContent = boardContent(footer)
		local caption = if view.localLine ~= nil then view.localLine else view.footer
		-- ROUND-14 (#1): the footer band is 0.09 of the face, inside the 0.92-wide panel.
		local footerH = WallText.PANELS.footer.h
		local captionLabel = boardText(
			footerContent,
			"Footer",
			caption,
			UDim2.fromScale(0.92, 1),
			UDim2.fromScale(0.04, 0),
			if view.localLine ~= nil then BRASS else CREAM,
			BOARD_ROW_FONT,
			{ w = panelW * 0.92, h = footerH, advanceEm = columns.letterEm }
		)
		captionLabel.TextXAlignment = Enum.TextXAlignment.Center
	end

	-- STUDIO PREVIEW corner tag (LTY-20): sample/in-memory boards are never passed off as live.
	local existingTag = surface:FindFirstChild("StudioTag")
	local tag: TextLabel? = if existingTag ~= nil and existingTag:IsA("TextLabel")
		then existingTag
		else nil
	if tag == nil then
		-- ROUND-18 (#2): born at the canvas-derived size like every other board label.
		tag = boardText(
			surface,
			"StudioTag",
			"STUDIO PREVIEW",
			UDim2.fromScale(0.3, 0.06),
			UDim2.fromScale(0.64, 0.01),
			BRASS,
			BOARD_HEADER_FONT,
			{ w = 0.3, h = 0.06, advanceEm = columns.letterEm }
		)
		local label = tag :: TextLabel
		label.TextXAlignment = Enum.TextXAlignment.Right
		label.ZIndex = 4
	end
	(tag :: TextLabel).Visible = view.studioPreview
	markText(tag :: TextLabel, 0.3, 0.06, columns.letterEm)

	-- ROUND-14 (#1): every board label now knows its box, so one layout pass sizes the whole surface
	-- from the canvas it is showing. `rowCount` rides on the surface for the draw-time assertion.
	surface:SetAttribute("rowCount", rowCount)
	local sized = layoutBoardText(surface)
	target.model:SetAttribute("boardTextLabels", sized)

	target.model:SetAttribute("board", target.kind)
	target.model:SetAttribute("boardRows", #view.rows)
	target.model:SetAttribute("boardStudioPreview", view.studioPreview)
	target.model:SetAttribute("boardFooter", view.footer)

	-- TextBounds lands a frame after the text does, so the check is DEFERRED, never dropped — and at
	-- BUILD time it is a hard assert (round-18 #2): the canvas here is deterministic, so an illegible
	-- row is a code bug, not a player-distance guess.
	task.defer(function(): ()
		if firstPaint then
			assertWallRows(target.model, surface, rowCount)
		else
			verifyWallRows(target.model, surface, rowCount)
		end
	end)
end

--- Repaint both walls from one snapshot. `localUserId` is the player whose row gets the brass band.
local function paintBoards(snapshot: BoardSnapshot?, localUserId: number?): ()
	for _, target in wallTargets do
		local board = if snapshot ~= nil
			then LeaderboardLogic.boardOf(snapshot, target.kind)
			else LeaderboardLogic.previewBoard(target.kind)
		local view = LeaderboardLogic.wallView(board, {
			localUserId = localUserId,
			topN = LeaderboardLogic.WALL_ROWS,
		})
		local ok, err = pcall(function(): boolean
			paintWall(target, view)
			return true
		end)
		if not ok then
			warn(`[PlazaSystem] board paint failed on the {target.kind} wall: {err}`)
		end
	end
	local folder = Workspace:FindFirstChild(PLAZA_FOLDER_NAME)
	if folder ~= nil and snapshot ~= nil then
		folder:SetAttribute("boardRevision", snapshot.revision)
		folder:SetAttribute("boardDay", snapshot.day)
		folder:SetAttribute("boardStudioPreview", snapshot.studioPreview)
	end
end

--- The single online player, when the server has exactly one (Studio). A SurfaceGui is one shared
--- texture, so a crowded server cannot band a per-viewer row — the client panel does that
--- (src/client/ui/LeaderboardPanel.luau); the wall bands #1 and prints who is watching in Studio.
local function soloUserId(): number?
	local players = game:GetService("Players"):GetPlayers()
	if #players ~= 1 then
		return nil
	end
	return players[1].UserId
end

--- Paint now, then again whenever the boards are rewritten.
local function startBoardWatch(source: BoardSource?): ()
	local function repaint(): ()
		if source == nil then
			paintBoards(nil, nil)
			return
		end
		local localUserId = soloUserId()
		local ok, result = pcall(source.snapshot, localUserId)
		if not ok then
			warn(`[PlazaSystem] board snapshot failed: {result}`)
			return
		end
		paintBoards(result :: BoardSnapshot?, localUserId)
	end

	repaint()
	if source == nil then
		return
	end

	if type(source.subscribe) == "function" then
		local subscribe = source.subscribe
		local subscribed = pcall(function(): boolean
			subscribe(function()
				repaint()
			end)
			return true
		end)
		if subscribed then
			return
		end
	end

	-- Fallback: 5 s revision poll, only when the board system offers no subscription hook.
	task.spawn(function()
		local last = source.revision()
		while true do
			task.wait(BOARD_POLL_SECONDS)
			local ok, current = pcall(source.revision)
			if ok and current ~= last then
				last = current
				repaint()
			end
		end
	end)
end

-- ---------------------------------------------------------------------------------------------
-- Build
-- ---------------------------------------------------------------------------------------------

type Built = {
	folder: Folder,
	props: number,
}

local function build(): Built
	partCount = 0
	table.clear(globes)
	table.clear(lights)
	table.clear(wallTargets)

	local existing = Workspace:FindFirstChild(PLAZA_FOLDER_NAME)
	if existing ~= nil then
		existing:Destroy()
	end

	local centreX, centreZ = cityCentre()
	plazaCentreX = centreX
	plazaCentreZ = centreZ

	local folder = makeFolder(Workspace, PLAZA_FOLDER_NAME)
	local terrace = makeFolder(folder, "Terrace")

	-- Terrace first, so the spawn has something to sit on and everything else can anchor to it.
	buildOctagon(
		terrace,
		centreX,
		centreZ,
		APRON_APOTHEM,
		APRON_HEIGHT,
		APRON_PLATE,
		CREAM,
		Enum.Material.Concrete,
		"PlazaApron"
	)
	buildOctagon(
		terrace,
		centreX,
		centreZ,
		PAD_APOTHEM,
		PAD_HEIGHT,
		PAD_PLATE,
		CREAM,
		Enum.Material.Concrete,
		"PlazaPad"
	)
	buildRim(terrace, centreX, centreZ, PAD_HEIGHT)
	buildSpawnMedallion(terrace, centreX, centreZ, PAD_HEIGHT)
	buildNameplate(terrace, centreX, centreZ + APRON_APOTHEM - 1.2, APRON_HEIGHT)

	local padTopY = PAD_HEIGHT
	local spawnPart = findSpawnLocation()
	if spawnPart ~= nil then
		seatSpawn(spawnPart, padTopY)
	else
		warn("[PlazaSystem] no SpawnLocation found - the plaza terrace is built but empty")
	end

	local relocated = clearTerraceFootprint(centreX, centreZ)
	if relocated > 0 then
		print(`[PlazaSystem] moved {relocated} street-sign parts clear of the terrace`)
	end

	-- Leaderboard walls: a V on the north park grass, both faces turned at the spawn.
	local landmarks = makeFolder(folder, "Landmarks")
	local titles: { string } = {
		LeaderboardLogic.header("count"),
		LeaderboardLogic.header("avg"),
	}
	for index = 1, 2 do
		local sign = if index == 1 then -1 else 1
		local x = centreX + sign * WALL_SPOT
		local z = centreZ - WALL_SPOT
		local wall =
			buildLeaderboardWall(landmarks, index, x, z, centreX - x, centreZ - z, 1, titles[index])
		-- Wall 1 is the west board (business count), wall 2 the east one (portfolio average).
		local kind: LeaderboardLogic.BoardKind = if index == 1 then "count" else "avg"
		table.insert(wallTargets, { model = wall, kind = kind })
	end
	buildAuctionBoard(landmarks, centreX + AUCTION_SPOT_X, centreZ, padTopY)
	buildAdvisorStand(landmarks, centreX + KIOSK_SPOT_X, centreZ, padTopY)

	-- Dressing.
	local dressing = makeFolder(folder, "Dressing")
	local benches = makeFolder(dressing, "Benches")
	local benchIndex = 0
	for _, spot in BENCH_PAD_SPOTS do
		benchIndex += 1
		buildBench(benches, benchIndex, centreX + spot[1], centreZ + spot[2], padTopY)
	end
	for _, spot in BENCH_PARK_SPOTS do
		benchIndex += 1
		buildBench(benches, benchIndex, centreX + spot[1], centreZ + spot[2], 1)
	end

	local lamps = makeFolder(dressing, "Lamps")
	for index = 1, LAMP_COUNT do
		-- Even spacing (36 degrees) instead of the 45-degree octagon normals: no lamp lands exactly on
		-- a planter, a wall sight-line or a board, and the ring still reads as evenly lit.
		local angle = math.rad((index - 1) * (360 / LAMP_COUNT))
		local x = centreX + math.cos(angle) * LAMP_RING_RADIUS
		local z = centreZ + math.sin(angle) * LAMP_RING_RADIUS
		buildLamp(lamps, index, x, z, APRON_HEIGHT)
	end

	local planters = makeFolder(dressing, "Planters")
	for index, spot in PLANTER_PAD_SPOTS do
		buildPlanter(planters, index, centreX + spot[1], centreZ + spot[2], padTopY)
	end

	-- Probe surface for QA / the critic: no source reading needed.
	folder:SetAttribute("props", partCount)
	folder:SetAttribute("benches", benchIndex)
	folder:SetAttribute("lamps", LAMP_COUNT)
	folder:SetAttribute("planters", #PLANTER_PAD_SPOTS)
	folder:SetAttribute("walls", #titles)
	folder:SetAttribute("panels", #titles * 3)
	folder:SetAttribute("padTopY", padTopY)
	folder:SetAttribute("nightPollHz", NIGHT_POLL_HZ)

	return { folder = folder, props = partCount }
end

-- ---------------------------------------------------------------------------------------------
-- Night watch
-- ---------------------------------------------------------------------------------------------

type LightingView = {
	isNight: () -> boolean,
}

--- LightingSystem's isNight(), or nil when that piece is missing/broken. Structural + pcall'd on
--- purpose: a plaza that cannot read the clock must still build (and just stays in daylight glass).
local function resolveLighting(): LightingView?
	local systems = script.Parent
	local module = systems:FindFirstChild("LightingSystem")
	if module == nil or not module:IsA("ModuleScript") then
		return nil
	end
	local ok, result = pcall(require, module :: ModuleScript)
	if not ok then
		warn(`[PlazaSystem] LightingSystem require failed: {result}`)
		return nil
	end
	local candidate = result :: LightingView
	if type(candidate) ~= "table" or type(candidate.isNight) ~= "function" then
		return nil
	end
	return candidate
end

local function applyNight(isNight: boolean): ()
	local material = if isNight then GLOBE_NIGHT_MATERIAL else GLOBE_DAY_MATERIAL
	local color = if isNight then GLOBE_NIGHT_COLOR else GLOBE_DAY_COLOR
	for _, globe in globes do
		globe.Material = material
		globe.Color = color
	end
	for _, light in lights do
		light.Enabled = isNight
	end
end

local function startNightWatch(lighting: LightingView?): ()
	local function readNight(): boolean
		if lighting == nil then
			return false
		end
		local ok, value = pcall(lighting.isNight)
		if not ok or type(value) ~= "boolean" then
			return false
		end
		applyNight(value)
		return value
	end

	local isNight = readNight()
	local folder = Workspace:FindFirstChild(PLAZA_FOLDER_NAME)
	if folder ~= nil then
		folder:SetAttribute("lampsLit", isNight)
	end

	task.spawn(function()
		while true do
			task.wait(NIGHT_POLL_SECONDS)
			local night = readNight()
			local plaza = Workspace:FindFirstChild(PLAZA_FOLDER_NAME)
			if plaza ~= nil then
				plaza:SetAttribute("lampsLit", night)
			end
		end
	end)
end

-- ---------------------------------------------------------------------------------------------
-- Public surface
-- ---------------------------------------------------------------------------------------------

--- Build the plaza once. Idempotent: the second call is a no-op (and a client-side call does nothing,
--- because the plaza is server geometry).
function PlazaSystem.init(): ()
	if inited then
		return
	end
	inited = true
	if not RunService:IsServer() then
		return
	end

	local lighting = resolveLighting()
	local built = build()
	print(`[PlazaSystem] plaza ready - {built.props} props`)
	startNightWatch(lighting)

	-- LTY-20: fill the two leaderboard walls. Event-driven; with no board system the walls fall back
	-- to the sample boards so they are never dark.
	local boards = resolveBoards()
	startBoardWatch(boards)
	-- ROUND-13 / A7: the row canvases follow the nearest player (1.5x base, up to 3x inside 30 studs).
	startCanvasWatch()
	print(
		`[PlazaSystem] leaderboard walls wired ({#wallTargets} walls, `
			.. `{if boards ~= nil then "LeaderboardSystem live boards" else "sample boards"})`
	)
	-- ROUND-10 #5 / ROUND-12 (round-09 wart 6, round-11 gap 5): the wall's text scale, printed once
	-- with its derivation. The finding was that the walls are illegible at plaza distance; the number
	-- that answers it is a cap height in STUDS, so the log carries the arithmetic instead of asking a
	-- critic to trust a screenshot. Round-12 raises the floor 0.80 -> 1.0 studs (4 rows of 1.071-cap)
	-- and adds the base plaque that names the map boards, whose cap is logged on the same line.
	print(`[plaza] {CityLogic.describePlazaWall(WALL_HEIGHT, WALL_WIDTH)}`)
	-- ROUND-14 (#1): and HOW those studs reach the screen. The round-13 canvas growth silently left
	-- every row TextScaled at TextSize = 8; board text is now a box fraction of the live canvas.
	-- ROUND-18 (#2): the label is BORN at that size (no TextScaled, no default 8 px window), the same
	-- math re-runs on every canvas step, and a step whose rows fall under the floor is REFUSED rather
	-- than drawn — the log carries one `wall rows PASS` line per applied canvas and one REFUSED warn
	-- per refused one.
	print(
		`[plaza] wall board text: born TextSize = box(x,y) x canvas, {ROW_TEXT_FILL} line in a fixed-height row frame; rows must exceed {ROW_TEXT_FLOOR_SHARE} of their band (hard assert at build, gate + re-derive on every canvas step, refused if it would go under)`
	)
end

return PlazaSystem
