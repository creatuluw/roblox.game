--!strict
-- src/shared/WorldGenPlan.luau
-- Deterministic city blockout plan (CORE-06, GAME_SPEC §7): the pure half of world generation.
--
-- plan() walks CityLogic's layout — 8x6 blocks of 7x7 slabs, the road grid between them, the
-- canal along the east edge, two canal bridges, the central plaza pad and the spawn — and
-- returns ONE flat list of PartSpecs: plain numbers, no Instances, no engine calls. The engine
-- half (src/server/systems/WorldGen.luau) turns specs into anchored Parts at runtime.
-- Engine-free on purpose, so tests/world_gen_plan.spec.luau runs it headlessly through Lune.
--
-- Geometry, all derived from CityLogic (block pitch = 7 slabs * 8 studs + 16 road = 72):
--   * city span   x 8 * 56 + 7 * 16 = 560, z 6 * 56 + 5 * 16 = 416; centre (280, 208)
--   * roads       one 16-stud strip on every block boundary: 7 east-west + 9 north-south
--                 (roads sit at -8 + r * 72, so the outer strips clip the city edge in half)
--   * canal       flush east of the last north-south road, 32 studs of teal water
--   * bridges     rows 1 and 4, 48 x 16, raised half a stud above the street so they read
--                 as bridges instead of zebra crossings
--   * plaza       brass pad + spawn on the city centre crossing, inside the 2x2 park blocks
--
-- Block outlines: one thin neon plate per block, tinted by the district's star rating, sunk to
-- y 1.35 at 0.88 transparency — a map hint under the camera's highest zoom, not a frame (the
-- client's 2D CityMap mirrors the same palette). The four park blocks wear the park-green tint
-- instead of their 5-star brick red, which used to read as bare dirt over the grass.
--
-- V2 streetscape (LTY-26 — the round-00 baseline had unmarked roads and an empty park):
--   * lane paint    two dashed centreline dashes per 72-stud segment on all 16 through roads,
--                   plus a 3-bar zebra crossing on all four approaches of every interior
--                   intersection. Street paint never collides.
--   * park          trees (trunk + two canopy balls) and brass benches on fixed slab positions
--                   inside the 2x2 park, jittered per slab by hash.
--   * street names  96 street names lying flat ON the ownership carpet (see below). Round-01 had
--                   22 kerbside posts with plates; those are gone.
--   * docks         three timber piers with mooring posts, brass lamps at both canal bridge
--                   ends, and the rail-station hint across the canal (pad, platform, tracks,
--                   lamps, station sign) tagged RailStation.
--
-- COMPOSITION (design/DECISIONS.md revision 2026-12-01b: "plots-first"): the city is NOT a carpet
-- of filler boxes any more. Every sellable slab is one of three things:
--   * an EMPTY PLOT (~90%) — the district paving, a district-coloured lot-line kerb grid and one
--     small brass for-sale plate at the corner nearest the road (tag ForSaleSign). Nothing is built
--     on it: the player's business is the visual protagonist. Slab parts also carry the Plot tag.
--   * an AMBIENCE slab (~10%, seeded) — one permanent NPC shop built from an injected kit source
--     (BuildingKit.planFor in the game), tagged Ambience. Selected per district by hash rank, so
--     the shops spread over the whole map, never inside the 2x2 park, never next to the spawn ring
--     and never more than two in a row.
--   * a LANDMARK slab (5) — one 35..48-stud tower per city quadrant plus the slender OldTown clock
--     tower, tagged Landmark. These are the aerial skyline's focal points.
-- The round-01 critic's blind read of the old filler carpet was "90% monotony, two-tone
-- checkerboard": red/slate roofs alternating block by block. Empty plots, 216 varied shopfronts
-- and five anchors kill that read.
--
-- Both injected sources are optional and every result is validated: no BuildingKit (or a failing
-- call) falls back to this module's own seeded boxes, so a cross-piece API change can never break
-- a city build. Every part this module creates on a sellable slab is named "Filler_<slabId>…" so
-- server/systems/FillerClear.luau removes it when a player builds there.
--
-- OWNERSHIP PRESENTATION (round-01 critic: the floating plate read as "a glowing pink curb line and
-- a hovering slab"; MT refs print the ownership colour onto the road). Four flat carpet strips per
-- block, one inside each bounding road, 2.5 studs wide at 25% transparency, tinted with the
-- district colour, tagged OwnerCarpet with a blockId attribute — a later builder re-tints them
-- from the block owner. The block's south and east strips carry the street name lying flat ON the
-- carpet (the 22 kerbside posts of round-01 are gone). The old block-outline plates stay, but sunk
-- to y 1.35 and 0.88/0.9 transparency: a map hint, not a glowing frame.
--
-- Palette: GAME_SPEC §7 / ADR-014 — brick #B5482F, cream #F2E8D5, slate #4A5568, canal teal
-- #2E8B8B, park green #5A8F4C, brass #D9A441, asphalt #3A3F46.
--
-- Determinism: no RNG anywhere. Per-slab variation (which slab is an ambience shop, the shop
-- archetype, the box height/wall/roof, the landmark heights, tree sizes) comes from a hash of the
-- slab id, and the ambience picks are hash-ranked inside a fixed per-district quota — so the same
-- CityLogic always yields the same list, in the same order, on every server and in every test run.

export type Rgb = {
	r: number,
	g: number,
	b: number,
}

--- Text rendered on a part by WorldGen (street names on the ownership carpet, the station sign).
--- The plan only carries the string: text layout is an Instance concern.
export type LabelSpec = {
	text: string,
	-- SurfaceGui resolution of the labelled face. Absent means WorldGen's default.
	pixelsPerStud: number?,
	-- Which face the text is drawn on: "Front" (absent: front AND back, the station-sign plate) or
	-- "Top" (one face, lying flat — the street names on the road carpet).
	face: string?,
	-- Text ink. Absent means WorldGen's cream plate ink.
	ink: Rgb?,
}

--- One part to create, positioned by CENTRE. Sizes are full sizes, not half-extents.
export type PartSpec = {
	name: string,
	x: number,
	y: number,
	z: number,
	sx: number,
	sy: number,
	sz: number,
	color: Rgb,
	-- Roblox Enum.Material NAME (the plan stays engine-free, so it carries strings).
	material: string,
	tags: { string },
	-- Optional see-through decoration (block outlines): 0..1, absent means opaque.
	transparency: number?,
	-- Collision override. Absent means "collides unless it is see-through decoration", which is
	-- what every structural part wants; street paint and tree canopies pass false explicitly.
	collide: boolean?,
	-- Enum.PartType NAME ("Block" when absent, plus "Ball" / "Cylinder").
	shape: string?,
	-- Rotation about the world Y axis in degrees (sign plates face the street they label).
	ry: number?,
	-- Optional text on the part (street names on the carpet, the station sign).
	label: LabelSpec?,
	-- Instance attributes WorldGen sets on the part (OwnerCarpet carries blockId + districtId so a
	-- later builder can re-tint a block's strips without a second registry).
	attributes: { [string]: string }?,
}

--- One part of a KIT building (the shape of BuildingKit.PartSpec). A kit source returns these
--- anchored anywhere — this module re-anchors the whole list on the target slab.
export type KitPart = {
	name: string,
	x: number,
	y: number,
	z: number,
	sx: number,
	sy: number,
	sz: number,
	color: Rgb,
	material: string,
	shape: string?,
	ry: number?,
	transparency: number?,
	collide: boolean?,
	label: LabelSpec?,
}

--- A kit building source: BuildingKit.planFor(archetypeId, seed, {maxStuds}) wrapped by the engine
--- half. `slabId` is passed so the wrapper can derive the kit's own per-slab seed; `maxStuds` is
--- the height ceiling (low for ambience shops, 48 for a landmark). May return nil / throw, and
--- anything it returns is validated before use.
export type KitSource = (archetypeId: string, slabId: string, maxStuds: number) -> { KitPart }?

--- What a filler source must return — the shape of BuildingKit.fillerSpec(seed). Injected into
--- plan() by the engine half so the plan itself stays require-free (and Lune-testable).
export type FillerSpec = {
	heightStuds: number,
	wallColor: Rgb,
	roofColor: Rgb,
	roofShape: string,
	windowPattern: string,
}

--- A filler source: deterministic in the seed alone. May return nil (the plan then falls back to
--- its own built-in filler), and anything it returns is validated before use.
export type FillerSource = (seed: number) -> FillerSpec?

export type PlanMeta = {
	slabCount: number,
	roadCount: number,
	-- Plots-first composition (revision 2026-12-01b).
	-- Empty plots (buyable, nothing built on them): one for-sale plate each.
	plotCount: number,
	plotPartCount: number,
	-- Lot-line kerb strips (6 + 6 per non-park block).
	kerbCount: number,
	-- NPC ambience shops, their parts, and how many came from the kit vs the box fallback.
	ambienceCount: number,
	ambiencePartCount: number,
	ambienceKitCount: number,
	ambienceFallbackCount: number,
	-- Landmarks: four quadrant towers + the OldTown clock tower.
	landmarkCount: number,
	landmarkPartCount: number,
	landmarkKitCount: number,
	-- Ownership carpet: four strips per block, two of them labelled with the street name.
	carpetCount: number,
	carpetLabelCount: number,
	-- One transparent outline plate per block (48 on the 8x6 grid).
	outlineCount: number,
	-- Street paint: lane dashes + crosswalk stripes (one part per dash / stripe).
	markingCount: number,
	dashCount: number,
	crosswalkCount: number,
	-- Street names painted on the carpet (no posts any more: the label rides the carpet strip).
	signCount: number,
	-- Park furniture, split into logical props and the parts they cost.
	parkPartCount: number,
	treeCount: number,
	benchCount: number,
	-- Canal furniture: piers, mooring posts, the rail-station platform and every lamp post.
	dockCount: number,
	total: number,
}

export type Plan = {
	parts: { PartSpec },
	meta: PlanMeta,
}

--- The slice of CityLogic this module needs. Structural on purpose: the real CityLogic is
--- assignable as-is, and the spec can drive the builder with a fake layout.
export type CityLayout = {
	BLOCKS_W: number,
	BLOCKS_H: number,
	SLABS_PER_SIDE: number,
	SLAB_STUDS: number,
	ROAD_STUDS: number,
	allBlockIds: () -> { string },
	slabsOfBlock: (block: string) -> { string },
	slabCenterWorld: (slab: string) -> (number, number),
	districtForBlock: (row: number, col: number) -> string,
	parseBlockId: (id: string) -> (number?, number?),
	-- In-block slab coordinates ("B11:S21" -> row 1, col 1, x 2, y 1): the plot plates, the
	-- ambience adjacency rule and the landmark anchors all work in block-local coordinates.
	parseSlabId: (id: string) -> (number?, number?, number?, number?),
	-- District prestige (CityLogic.districtData) — the outline tint and the map legend need it.
	districtData: (id: string) -> DistrictInfo?,
	-- District look (CityLogic.districtTheme): kerb colour/material and carpet tint. Optional so a
	-- fake layout keeps working; the plan falls back to the palette when it is missing.
	districtTheme: ((id: string) -> DistrictTheme?)?,
	-- The 2x2 central park: park blocks never get plots or buildings (they stay green).
	isParkCenter: (row: number, col: number) -> boolean,
}

--- Structurally identical to CityLogic.DistrictTheme (mirrored on purpose).
export type DistrictTheme = {
	id: string,
	slabMaterial: string,
	slabColor: Rgb,
	edgeMaterial: string,
	edgeColor: Rgb,
	outlineColor: Rgb,
}

--- Structurally identical to CityLogic.DistrictData (mirrored on purpose: this module stays
--- engine-free and require-free apart from its type contract, so the spec can pass a fake layout).
export type DistrictInfo = {
	id: string,
	stars: number,
	slabPrice: number,
	bandMix: { low: number, mid: number, high: number },
}

local SLAB_TAG = "Slab"
local ROAD_TAG = "Road"
local CANAL_TAG = "Canal"
local BRIDGE_TAG = "Bridge"
local PLAZA_TAG = "PlazaSpawn"
local OUTLINE_TAG = "BlockOutline"
-- V2 streetscape (LTY-26): street paint, kerbside name labels, park furniture, dock furniture.
local ROAD_MARK_TAG = "RoadMarking"
local STREET_SIGN_TAG = "StreetSign"
local PARK_TREE_TAG = "ParkTree"
local PARK_BENCH_TAG = "ParkBench"
local PIER_TAG = "Pier"
-- GAME_SPEC §7 world tag list: the rail station (platform, lamps, sign) carries this one.
local RAIL_TAG = "RailStation"
-- Plots-first composition (revision 2026-12-01b).
local PLOT_TAG = "Plot"
local FOR_SALE_TAG = "ForSaleSign"
local AMBIENCE_TAG = "Ambience"
local LANDMARK_TAG = "Landmark"
local OWNER_CARPET_TAG = "OwnerCarpet"
local KERB_TAG = "PlotKerb"

local PALETTE: { [string]: Rgb } = {
	brick = { r = 181, g = 72, b = 47 }, -- #B5482F
	cream = { r = 242, g = 232, b = 213 }, -- #F2E8D5
	slate = { r = 74, g = 85, b = 104 }, -- #4A5568
	canalTeal = { r = 46, g = 139, b = 139 }, -- #2E8B8B
	parkGreen = { r = 90, g = 143, b = 76 }, -- #5A8F4C
	brass = { r = 217, g = 164, b = 65 }, -- #D9A441
	asphalt = { r = 58, g = 63, b = 70 }, -- #3A3F46
}

-- Filler-prefixed names: every part the plan puts on a SELLABLE slab (plot plate, ambience shop,
-- landmark, clock tower) starts with "Filler_<slabId>", which is the prefix
-- server/systems/FillerClear.luau matches, so building on that slab removes it in one pass.
local FILLER_PREFIX = "Filler_"
-- Box fallback for an ambience shop / landmark when no kit source is available (or it failed):
-- the pre-V2 filler look, seeded per slab, so the composition survives a missing BuildingKit.
local FILLER_FOOTPRINT = 7
local FILLER_MIN_HEIGHT = 8
local FILLER_MAX_HEIGHT = 20
local FILLER_HEIGHT_SPREAD = 13 -- heights 8..20 studs, seeded per slab
local FILLER_WINDOW_EVERY = 3 -- every third box gets a window band
local FILLER_WINDOW_HEIGHT = 1.6
local FILLER_WINDOW_COLOR: Rgb = { r = 217, g = 232, b = 242 } -- glass tint #D9E8F2

-- Roof cap per roof family (BuildingKit.fillerSpec / the built-in fallback). Every shape is ONE
-- box on purpose: the aerial read comes from a varied roof HEIGHT and colour, not from extra parts.
--   flat     thin slate cap            parapet  chunky slate cornice
--   pitched  smaller, taller shingled crown (reads as a hip roof from above)
--   mansard  near-full-width shingled cap
local ROOF_CAPS: { [string]: { size: number, height: number, material: string } } = {
	flat = { size = 7.4, height = 0.5, material = "Slate" },
	parapet = { size = 7.9, height = 1.2, material = "Slate" },
	pitched = { size = 5.6, height = 1.9, material = "RoofShingles" },
	mansard = { size = 7.0, height = 1.0, material = "RoofShingles" },
}
local DEFAULT_ROOF_SHAPE = "flat"
local DEFAULT_WINDOW_PATTERN = "band"
-- Unknown shape/window strings from a filler source collapse to these instead of failing a build.
local ROOF_SHAPES: { [string]: boolean } = {
	flat = true,
	parapet = true,
	pitched = true,
	mansard = true,
}
local WINDOW_PATTERNS: { [string]: boolean } = { band = true, pair = true, trio = true }
-- Window band tint per BuildingKit window pattern, so the band varies with the seed too.
local WINDOW_COLORS: { [string]: Rgb } = {
	band = FILLER_WINDOW_COLOR,
	pair = { r = 170, g = 200, b = 216 },
	trio = PALETTE.brass,
}

-- Street paint: y is just above the road top (0.75) with a small overlap so the two faces never
-- z-fight. Street paint never collides (characters walk the road, not the paint).
local MARKING_COLOR: Rgb = PALETTE.brass -- #D9A441, the warm road-paint yellow
-- Zebra bars are cream (#F2E8D5), one step off the lane paint, so a crossing reads as paint
-- rather than as a second lane line.
local CROSSWALK_COLOR: Rgb = PALETTE.cream
local MARKING_CENTER_Y = 0.77
local MARKING_HEIGHT = 0.06
local MARKING_TAGS: { string } = { ROAD_MARK_TAG }

-- Lane dashes: two per 72-stud segment between junctions, so none lands inside an intersection.
local DASH_LENGTH = 14
local DASH_WIDTH = 1.1
local DASH_OFFSETS: { number } = { 17, 41 } -- from the previous junction centre, along the road

-- Crosswalks: three zebra bars per crossing, one crossing per approach (4 per intersection).
local CROSSWALK_BAR_COUNT = 3
local CROSSWALK_BAR_LENGTH = 14 -- across the road, inside the 16-stud carriageway
local CROSSWALK_BAR_WIDTH = 1.6
local CROSSWALK_BAR_PITCH = 2.6
local CROSSWALK_OFFSET = 11.5 -- from the junction centre: just outside the 8-stud junction box
-- The plaza pad covers the centre crossing (24x24 studs, half-diagonal ~17), so every dash or
-- crosswalk bar within this radius of the city centre is skipped instead of being hidden inside
-- the pad. Marking offsets from the centre start at 31 studs, so only the near-plaza pair goes.
local PLAZA_MARK_CLEAR = 26

-- ── Ownership carpet + street names (revision 2026-12-01b) ───────────────────────────────────
-- MT refs (docs/reference/visual-refs/monopoly-tycoon/mt_10, mt_12) print the ownership colour
-- straight onto the road, with the street name in it. Ours replaces the round-01 kerbside posts:
-- one flat strip inside each of a block's four bounding roads.
local CARPET_WIDTH = 2.5
-- Strip centre distance from the block edge. The strip spans 0..2.5 studs of asphalt, stopping at
-- the 2-stud sidewalk ledge CityLife lays along every block frontage (LifePlan.SIDEWALK_OFFSET).
local CARPET_INSET = 1.25
local CARPET_HEIGHT = 0.04
-- Road top is 0.75 and road paint spans 0.74..0.80, so the carpet (0.755..0.795) sits on the
-- asphalt without a coplanar face and still under the paint.
local CARPET_CENTER_Y = 0.775
local CARPET_TRANSPARENCY = 0.25
-- ~24 px per stud over a 2.5-stud band: the name fills the strip and reads at street level.
local CARPET_PIXELS_PER_STUD = 24
local CARPET_MATERIAL = "SmoothPlastic"

-- Street names. Every block labels the two edges the aerial hero camera sees (round-01 pose: from
-- the south-east): its SOUTH strip carries the east-west street below it, its EAST strip the
-- north-south street to its right. That names all 8 north-south lines (including the dock road
-- along the canal) and 6 of the 7 east-west ones — the two outer ring roads are the exception.
local STREET_NAMES_H: { string } = {
	"NORTH RIDGE", -- block row 1: the road on its far (max-z) side
	"GRAND PARADE", -- block row 2
	"PARK PROMENADE", -- block row 3: the central avenue through the park and plaza
	"MARKET AVENUE", -- block row 4
	"HARBOUR WAY", -- block row 5
	"SOUTH QUAY", -- block row 6: the south ring road
}
local STREET_NAMES_V: { string } = {
	"WEST GATE", -- block col 1: the west ring road
	"FISH QUAY", -- block col 2
	"TIMBER LANE", -- block col 3
	"OLD TOWN AVE", -- block col 4
	"CANAL STREET", -- block col 5
	"MARKET ROW", -- block col 6
	"BRASS WAY", -- block col 7
	"QUAY STREET", -- block col 8: the dock road along the canal
}
-- Cream ink on the carpet (the §7 palette's light role): the strip is the dark part.
local CARPET_INK: Rgb = PALETTE.cream

-- ── Empty plots (revision 2026-12-01b) ────────────────────────────────────────────────────────
-- A plot keeps its district paving and adds a lot-line kerb plus one small brass for-sale plate at
-- the corner nearest the block's road frontage.
local PLOT_PLATE_SIZE = 2.2
local PLOT_PLATE_THICKNESS = 0.12
-- |offset| + half the plate = 3.9, so the plate always stays inside the 8x8 slab, and 2.8 from the
-- centre keeps it clear of the 2-stud sidewalk ledge on a frontage slab.
local PLOT_PLATE_OFFSET = 2.8
-- A hair above the sidewalk ledge top (1.05), so a frontage plate rests on the ledge instead of
-- fighting it, and an interior plate floats 0.06 above the slab — invisible at this thickness.
local PLOT_PLATE_Y = 1.12
local PLOT_PLATE_COLOR: Rgb = PALETTE.brass
-- Brass METAL, deliberately not Neon: the round-01 critic read every glowing accent as an
-- artificiality giveaway, and a for-sale plate must not glow.
local PLOT_PLATE_MATERIAL = "Metal"

-- Lot-line kerbs: 6 interior slab boundaries per axis on every non-park block (the block's outer
-- ring already wears CitySystem's district kerb tint, and a sidewalk ledge covers its first 2
-- studs, so the grid stops at the perimeter). District edge colour/material, like CitySystem.
local KERB_WIDTH = 0.35
local KERB_HEIGHT = 0.16
-- Centre y: the slab top is 1.0 (SLAB_TOP_Y, declared further down) and the kerb stands 0.16 proud.
-- The 0.005 lift keeps the kerb's bottom face off the slab's top face (no coplanar z-fighting).
local KERB_CENTER_Y = 1.085
local KERB_PREFIX = "PlotKerb_"
local DEFAULT_KERB_COLOR: Rgb = PALETTE.cream
local DEFAULT_KERB_MATERIAL = "Concrete"

-- ── Ambience + landmarks (revision 2026-12-01b) ──────────────────────────────────────────────
-- ~10% of the sellable slabs carry a permanent NPC shop and the rest stay empty plots.
local AMBIENCE_FRACTION = 0.10
-- Low-rise band: the round-01 critic's read was that the city needs breathing room, not towers.
-- 24 studs leaves room for a 20-stud shopfront plus the kit's ±15% height jitter, and stays well
-- under the 35..48 landmark band and the 48-stud Hotel.
local AMBIENCE_MAX_STUDS = 24
-- The small-shop end of the catalog (DECISIONS 2026-12-01b: café, newsstand, florist, barbershop,
-- bookstore, deli). Ids the kit does not know still build: BuildingKit falls back to its default
-- shopfront identity, and the engine half maps an unknown id onto the nearest Catalog archetype
-- before it calls planFor.
local AMBIENCE_ARCHETYPES: { string } = {
	"Cafe",
	"Newsstand",
	"Florist",
	"Barbershop",
	"BookStore",
	"Deli",
}
-- Two shops may sit side by side, never three in a row: the accept rule rejects a slab that would
-- join an existing pair, so no slab ever ends up with more than two shop neighbours.
-- A block may not take more than this many shops (49 slabs): without a cap the hash rank still
-- leaves the odd block with a dozen shops and its neighbour with none, which reads as clustering.
local AMBIENCE_BLOCK_CAP = 6
-- The four in-block neighbours the adjacency rule counts.
local AMBIENCE_NEIGHBOURS: { { number } } = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
-- The ring around the spawn stays permanent-building-free: the FTUE offers a real, buildable plot
-- there (ADR-012), not a slab an NPC already occupies.
local AMBIENCE_SPAWN_CLEAR = 60

-- One landmark per city quadrant, plus the OldTown clock tower: five 35..48-stud anchors, the
-- aerial skyline's focal points (round-01 critic: "no focal point, no skyline"). The kit's only
-- 35+ identities are Hotel (48) and Theatre (40), and Theatre's -15% height jitter can land at 34,
-- under the landmark floor — so every quadrant anchor asks for the Hotel identity and takes its
-- variety from the per-slab seed (height, wall shade, roof, accent).
type LandmarkDef = {
	row: number,
	col: number,
	ix: number,
	iy: number,
	-- Kit archetype id, or "ClockTower" for the one landmark this module draws itself.
	archetype: string,
	maxStuds: number,
}

local LANDMARKS: { LandmarkDef } = {
	-- North-west quadrant (OldTown/Midtown border), south-west, north-east and south-east.
	{ row = 2, col = 2, ix = 4, iy = 4, archetype = "Hotel", maxStuds = 48 },
	{ row = 2, col = 7, ix = 4, iy = 4, archetype = "Hotel", maxStuds = 48 },
	{ row = 5, col = 2, ix = 4, iy = 4, archetype = "Hotel", maxStuds = 48 },
	{ row = 5, col = 7, ix = 4, iy = 4, archetype = "Hotel", maxStuds = 48 },
}

-- The OldTown clock tower: slender, brick, 40+ studs, four brass clock plates. Hand-drawn rather
-- than kit-built because BuildingKit has no tower identity, and it is the city's signature.
local CLOCK_ARCHETYPE = "ClockTower"
local CLOCK_ROW = 4
local CLOCK_COL = 2
local CLOCK_SLAB_X = 1
local CLOCK_SLAB_Y = 1
local CLOCK_PLINTH_SIZE = 6.4
local CLOCK_PLINTH_HEIGHT = 1.4
local CLOCK_SHAFT_SIZE = 3.6
local CLOCK_SHAFT_HEIGHT = 34
local CLOCK_BAND_SIZE = 4.4
local CLOCK_BAND_HEIGHT = 0.5
local CLOCK_STAGE_SIZE = 4.0
local CLOCK_STAGE_HEIGHT = 5.0
local CLOCK_PLATE_SIZE = 2.6
local CLOCK_PLATE_THICKNESS = 0.22
-- Two stacked shrinking caps approximate a spire (the palette has no cone primitive).
local CLOCK_SPIRE_SIZE = 3.2
local CLOCK_SPIRE_HEIGHT = 2.6
local CLOCK_CAP_SIZE = 2.2
local CLOCK_CAP_HEIGHT = 2.4
local CLOCK_FINIAL_SIZE = 0.9

-- Landmark box fallback (no kit source): a 35..47-stud shaft so the anchor is still there.
local LANDMARK_FALLBACK_MIN = 35
local LANDMARK_FALLBACK_SPREAD = 13 -- 35..47 studs
local LANDMARK_FALLBACK_WIDTH = 5.5
local LANDMARK_CROWN_COLOR: Rgb = PALETTE.brass

-- Central park furniture. Tree/bench slabs are fixed per park block (in-block x, y coords), so the
-- 2x2 park reads as four planted squares and never fights the plaza pad in the middle.
local PARK_TREE_SLABS: { { number } } = { { 2, 2 }, { 2, 5 }, { 5, 2 }, { 5, 5 }, { 4, 4 } }
local PARK_BENCH_SLABS: { { number } } = { { 2, 4 }, { 4, 6 }, { 6, 4 } }
local TREE_TRUNK_COLOR: Rgb = { r = 96, g = 70, b = 48 } -- bark brown (natural, not a city role)
local TREE_TRUNK_DIAMETER = 1.8
local TREE_TRUNK_MIN = 4.5
local TREE_TRUNK_SPREAD = 2 -- 4.5..6.5 studs of trunk
local FOLIAGE_COLORS: { Rgb } = {
	{ r = 90, g = 143, b = 76 }, -- #5A8F4C park green
	{ r = 76, g = 124, b = 64 },
	{ r = 106, g = 160, b = 88 },
}
local BENCH_COLOR: Rgb = PALETTE.brass
local BENCH_LEG_COLOR: Rgb = PALETTE.slate
local BENCH_SEAT_Y = 1.17 -- above the slab top (y = 1)

-- Canal furniture: three piers off the west bank, plus the rail station at the north bridge.
local PIER_Z: { number } = { 96, 168, 336 }
local PIER_PLANK_LENGTH = 12
local PIER_PLANK_WIDTH = 2.4
local PIER_PLANK_HEIGHT = 0.4
local PIER_DECK_Y = 0.98 -- plank centre: a palm's width above the water surface (0.75)
local PIER_WOOD: Rgb = { r = 110, g = 84, b = 58 } -- timber, a natural material colour
local MOORING_POST_SIZE = 0.8
local MOORING_POST_HEIGHT = 3.4
-- Rail-station sign hardware (the only labelled PLATE left: street names now ride the carpet).
local SIGN_POST_SIZE = 0.5
local SIGN_PLATE_WIDTH = 6.5
local SIGN_PLATE_HEIGHT = 2
local SIGN_PLATE_THICKNESS = 0.35
local SIGN_PIXELS_PER_STUD = 45 -- 6.5 x 2 studs -> ~290 x 90 px of text
-- Rail station: a forecourt pad east of the canal at the north bridge, tagged RailStation.
local STATION_Z = 28 -- the row-1 bridge centreline
local STATION_PAD_SIZE_X = 64
local STATION_PAD_SIZE_Z = 48
local STATION_PAD_HEIGHT = 0.6
local STATION_PLATFORM_SIZE_X = 40
local STATION_PLATFORM_SIZE_Z = 24
local STATION_PLATFORM_HEIGHT = 1.6
local STATION_NAME = "LEON CENTRAL"
-- Brass lamps: one pair per canal bridge end plus two on the station platform.
local LAMP_POLE_SIZE = 0.7
local LAMP_POLE_HEIGHT = 8.5
local LAMP_HEAD_SIZE = 1.4
local LAMP_GLOW: Rgb = { r = 255, g = 214, b = 150 } -- #FFD696 warm lamp

-- Block outlines: 56 x 56, one thin plate per block. Round-01 read them as "a hovering slab" and
-- "a glowing pink curb", so they are sunk onto the block floor and faded to a map hint: the road
-- carpet (OwnerCarpet) now carries the ownership colour at street level.
local OUTLINE_SIZE = 56
local OUTLINE_HEIGHT = 0.15
local OUTLINE_CENTER_Y = 1.35
local OUTLINE_TRANSPARENCY = 0.88
-- Park blocks: the Parkside 5-star tint is brick red, which over grass read as bare dirt. Park
-- blocks get a park-green plate instead, so the 2x2 central park reads green from every zoom.
local PARK_OUTLINE_TRANSPARENCY = 0.9

-- The plaza pad + spawn sit on the road crossing at the city centre; plots keep this clear so no
-- block clips the pad. (On this layout the four slabs inside the radius are park slabs and are
-- skipped by the park rule already — the clearance is the invariant, not a second filter.)
local PLAZA_CLEAR_RADIUS = 20

-- Slabs are 8x8x1 with the centre at y = 0.5, so the top face lands on y = 1: one stud above
-- ground level, which is what every later system (buildings, citizens, plot selection) assumes.
local SLAB_HEIGHT = 1
local SLAB_CENTER_Y = 0.5

-- Roads are thinner and lower than slabs (top face y = 0.75) so slab edges read as kerbs.
local ROAD_HEIGHT = 1
local ROAD_CENTER_Y = 0.25

local CANAL_WIDTH = 32
local CANAL_HEIGHT = 1
local CANAL_CENTER_Y = 0.25

local BRIDGE_LENGTH = 48
local BRIDGE_WIDTH = 16
local BRIDGE_HEIGHT = 1
-- Half a stud above the road top (0.75) — a raised deck, and no z-fighting with the canal.
local BRIDGE_CENTER_Y = 0.75
-- Block rows that get a bridge over the canal (1-based, matching CityLogic rows).
local BRIDGE_ROWS: { number } = { 1, 4 }

local PLAZA_PAD_SIZE = 24
local PLAZA_PAD_HEIGHT = 1
local PLAZA_PAD_CENTER_Y = 0.5

local SPAWN_SIZE = 12
local SPAWN_HEIGHT = 1
local SPAWN_CENTER_Y = 0.6

-- GAME_SPEC §7 / ADR-014. Shared between parts on purpose: specs are read-only downstream,
-- and one table per district keeps the plan small (2,373 parts, a handful of colour tables).

-- District -> slab colour (design/GAME_SPEC.md §3 districts, §7 palette).
local DISTRICT_COLORS: { [string]: Rgb } = {
	Docks = PALETTE.cream,
	OldTown = PALETTE.brick,
	Midtown = PALETTE.cream,
	Uptown = PALETTE.slate,
	Parkside = PALETTE.parkGreen,
}

-- District -> slab surface. Only the park blocks are grass; every other district is paved.
local DISTRICT_MATERIALS: { [string]: string } = {
	Docks = "Concrete",
	OldTown = "Concrete",
	Midtown = "Concrete",
	Uptown = "Concrete",
	Parkside = "Grass",
}

-- Filler wall shades per district: 2-3 muted cream/slate variants, picked by the slab's hash.
-- Kept next to the slab palette on purpose — the fallback boxes are the district's colour from far
-- out, so even a city without BuildingKit reads as five districts.
local WALL_SHADES: { [string]: { Rgb } } = {
	Docks = {
		{ r = 242, g = 232, b = 213 }, -- #F2E8D5 cream
		{ r = 227, g = 216, b = 195 },
		{ r = 250, g = 242, b = 226 },
	},
	OldTown = {
		{ r = 212, g = 198, b = 176 },
		{ r = 226, g = 212, b = 190 },
		{ r = 199, g = 184, b = 162 },
	},
	Midtown = {
		{ r = 242, g = 232, b = 213 },
		{ r = 231, g = 221, b = 203 },
		{ r = 250, g = 243, b = 228 },
	},
	Uptown = {
		{ r = 74, g = 85, b = 104 }, -- #4A5568 slate
		{ r = 92, g = 104, b = 124 },
		{ r = 58, g = 68, b = 85 },
	},
	Parkside = {
		{ r = 238, g = 234, b = 214 },
		{ r = 226, g = 226, b = 205 },
		{ r = 246, g = 242, b = 226 },
	},
}

-- Filler roofs alternate slate / brick by seed (MT reference: dark slate and terracotta mixes).
local ROOF_COLORS: { Rgb } = { PALETTE.slate, PALETTE.brick }

-- Block outline tint per district star rating: 1 teal, 2 yellow, 3 green, 4 purple, 5 red.
local STAR_COLORS: { [number]: Rgb } = {
	[1] = PALETTE.canalTeal, -- #2E8B8B
	[2] = PALETTE.brass, -- #D9A441
	[3] = PALETTE.parkGreen, -- #5A8F4C
	[4] = { r = 139, g = 75, b = 139 }, -- #8B4B8B
	[5] = PALETTE.brick, -- #B5482F
}

--- Precomputed city measurements for one layout (block pitch, span, centre, half road).
type Metrics = {
	blockPitch: number,
	spanX: number,
	spanZ: number,
	centerX: number,
	centerZ: number,
	roadHalf: number,
}

local WorldGenPlan = {}

-- Top face of every slab: the ground floor of every building (filler or business).
local SLAB_TOP_Y = SLAB_CENTER_Y + SLAB_HEIGHT / 2

WorldGenPlan.PALETTE = PALETTE
WorldGenPlan.SLAB_TOP_Y = SLAB_TOP_Y

local boundCity: CityLayout? = nil

--- Bind the layout module once (WorldGen does it at boot) so later callers can call plan()
--- without carrying CityLogic around.
function WorldGenPlan.bind(city: CityLayout): ()
	boundCity = city
end

local function metricsOf(layout: CityLayout): Metrics
	local blockSpan = layout.SLABS_PER_SIDE * layout.SLAB_STUDS
	local blockPitch = blockSpan + layout.ROAD_STUDS
	-- N blocks plus the N-1 roads between them (the outer roads hang half off the edge).
	local spanX = layout.BLOCKS_W * blockSpan + (layout.BLOCKS_W - 1) * layout.ROAD_STUDS
	local spanZ = layout.BLOCKS_H * blockSpan + (layout.BLOCKS_H - 1) * layout.ROAD_STUDS
	return {
		blockPitch = blockPitch,
		spanX = spanX,
		spanZ = spanZ,
		centerX = spanX / 2,
		centerZ = spanZ / 2,
		roadHalf = layout.ROAD_STUDS / 2,
	}
end

--- How many parts plan() will produce — used to size the result table up front. An upper bound
--- (the park and plaza clearances only ever remove some, and the ambience/landmark passes are
--- bounded by the slab count and a per-building kit ceiling).
local function planCapacity(layout: CityLayout): number
	local blocks = layout.BLOCKS_W * layout.BLOCKS_H
	local slabs = blocks * layout.SLABS_PER_SIDE * layout.SLABS_PER_SIDE
	local roads = (layout.BLOCKS_H + 1) + (layout.BLOCKS_W + 1)
	local furniture = 1 + #BRIDGE_ROWS + 2 -- canal + bridges + plaza pad + spawn
	-- Streetscape: paint, park props, dock furniture, ownership carpet + lot-line kerbs.
	local dashes = roads * layout.BLOCKS_W * #DASH_OFFSETS
	local crosswalks = layout.BLOCKS_W * layout.BLOCKS_H * 4 * CROSSWALK_BAR_COUNT
	local parkProps = 200 -- trees (3 parts) + benches (4 parts) across the 2x2 park
	local dockParts = #PIER_Z * 5 + 32
	local carpetParts = blocks * 4
	local kerbParts = blocks * (layout.SLABS_PER_SIDE - 1) * 2
	-- Plots-first composition: a for-sale plate per plot, a box fallback per ambience slab, and a
	-- generous kit ceiling so a real BuildingKit building never reallocates the table.
	local boxCeiling = 3
	local kitCeiling = 60
	return slabs * (1 + 1 + boxCeiling + math.ceil(kitCeiling / 5))
		+ roads
		+ furniture
		+ blocks
		+ dashes
		+ crosswalks
		+ parkProps
		+ carpetParts
		+ kerbParts
		+ dockParts
end

--- Stable hash of an id, kept inside 2^53 so doubles stay exact: FNV-style with a 31 multiplier
--- and a prime modulus. This is the whole "seeded RNG": the same slab id always yields the same
--- height, wall shade and roof, on every server and in every test run.
local function hashOf(id: string): number
	local hash = 7
	for index = 1, #id do
		hash = (hash * 31 + string.byte(id, index)) % 1000003
	end
	return hash
end

local function slabColor(district: string): Rgb
	local color = DISTRICT_COLORS[district]
	if color == nil then
		error(`WorldGenPlan: district "{district}" has no palette colour`)
	end
	return color
end

local function districtMaterial(district: string): string
	return DISTRICT_MATERIALS[district] or "Concrete"
end

--- The un-owned tint of a block: its district's outline colour (the same tint the outline plate and
--- the 2D CityMap use), except the park blocks which stay park green over grass.
local function districtTint(layout: CityLayout, row: number, col: number): Rgb
	if layout.isParkCenter(row, col) then
		return PALETTE.parkGreen
	end
	local district = layout.districtForBlock(row, col)
	local theme: DistrictTheme? = nil
	if layout.districtTheme ~= nil then
		theme = layout.districtTheme(district)
	end
	if theme ~= nil then
		return theme.outlineColor
	end
	local data = layout.districtData(district)
	local stars = if data ~= nil then data.stars else 1
	local starColor = STAR_COLORS[stars]
	if starColor == nil then
		error(`WorldGenPlan: district "{district}" has {stars} stars, no tint for it`)
	end
	return starColor
end

--- A district's kerb look (CitySystem paints the block ring with the same pair).
local function districtKerb(layout: CityLayout, district: string): (Rgb, string)
	local theme: DistrictTheme? = nil
	if layout.districtTheme ~= nil then
		theme = layout.districtTheme(district)
	end
	if theme == nil then
		return DEFAULT_KERB_COLOR, DEFAULT_KERB_MATERIAL
	end
	return theme.edgeColor, theme.edgeMaterial
end

-- Slab tags: the paving part keeps Slab (CitySystem themes every Slab-tagged part), and a plot
-- slab additionally carries Plot so a purchase/FTUE pass can find buildable empty lots.
local SLAB_TAGS: { string } = { SLAB_TAG }
local PLOT_SLAB_TAGS: { string } = { SLAB_TAG, PLOT_TAG }

--- One 8x8x1 slab per slab of every block, in CityLogic order ("B11:S11" first). Plot slabs are
--- tagged Plot on top of Slab; everything else about the paving is CitySystem's theme pass.
local function buildSlabs(
	layout: CityLayout,
	parts: { PartSpec },
	plotOf: { [string]: boolean }
): number
	local count = 0
	for _, block in layout.allBlockIds() do
		local row, col = layout.parseBlockId(block)
		if row == nil or col == nil then
			error(`WorldGenPlan: CityLogic returned malformed block id "{block}"`)
		end
		local district = layout.districtForBlock(row, col)
		local color = slabColor(district)
		local material = districtMaterial(district)
		for _, slab in layout.slabsOfBlock(block) do
			local x, z = layout.slabCenterWorld(slab)
			table.insert(parts, {
				name = slab,
				x = x,
				y = SLAB_CENTER_Y,
				z = z,
				sx = layout.SLAB_STUDS,
				sy = SLAB_HEIGHT,
				sz = layout.SLAB_STUDS,
				color = color,
				material = material,
				tags = if plotOf[slab] then PLOT_SLAB_TAGS else SLAB_TAGS,
			})
			count += 1
		end
	end
	return count
end

--- East-west and north-south road strips on every block boundary. The outer strips are
--- centred on the city edge (half of each hangs outside), which closes the grid visually.
local function buildRoads(layout: CityLayout, metrics: Metrics, parts: { PartSpec }): number
	local count = 0
	local roadLengthX = metrics.spanX + layout.ROAD_STUDS
	local roadLengthZ = metrics.spanZ + layout.ROAD_STUDS
	for row = 0, layout.BLOCKS_H do
		table.insert(parts, {
			name = `RoadH_{row}`,
			x = metrics.centerX,
			y = ROAD_CENTER_Y,
			z = row * metrics.blockPitch - metrics.roadHalf,
			sx = roadLengthX,
			sy = ROAD_HEIGHT,
			sz = layout.ROAD_STUDS,
			color = PALETTE.asphalt,
			-- Enum.Material.Asphalt applies to BaseParts (verified in the Roblox material enum), so
			-- the streets read as paving instead of navy slate.
			material = "Asphalt",
			tags = { ROAD_TAG },
		})
		count += 1
	end
	for col = 0, layout.BLOCKS_W do
		table.insert(parts, {
			name = `RoadV_{col}`,
			x = col * metrics.blockPitch - metrics.roadHalf,
			y = ROAD_CENTER_Y,
			z = metrics.centerZ,
			sx = layout.ROAD_STUDS,
			sy = ROAD_HEIGHT,
			sz = roadLengthZ,
			color = PALETTE.asphalt,
			-- Enum.Material.Asphalt applies to BaseParts (verified in the Roblox material enum), so
			-- the streets read as paving instead of navy slate.
			material = "Asphalt",
			tags = { ROAD_TAG },
		})
		count += 1
	end
	return count
end

--- Teal water strip flush against the east edge of the city (GAME_SPEC §7 Docks canal).
local function buildCanal(layout: CityLayout, metrics: Metrics, parts: { PartSpec })
	local eastEdge = metrics.spanX + layout.ROAD_STUDS
	table.insert(parts, {
		name = "Canal",
		x = eastEdge + CANAL_WIDTH / 2,
		y = CANAL_CENTER_Y,
		z = metrics.centerZ,
		sx = CANAL_WIDTH,
		sy = CANAL_HEIGHT,
		sz = metrics.spanZ + layout.ROAD_STUDS,
		color = PALETTE.canalTeal,
		-- Water is a Terrain material, not a Part one; glass keeps the depth cue.
		material = "Glass",
		tags = { CANAL_TAG },
	})
end

--- Bridges over the canal at the rows where the city's streets meet the Docks.
local function buildBridges(layout: CityLayout, metrics: Metrics, parts: { PartSpec })
	local canalX = metrics.spanX + layout.ROAD_STUDS + CANAL_WIDTH / 2
	for _, row in BRIDGE_ROWS do
		table.insert(parts, {
			name = `Bridge{row}`,
			x = canalX,
			y = BRIDGE_CENTER_Y,
			z = (row - 1) * metrics.blockPitch + (layout.SLABS_PER_SIDE * layout.SLAB_STUDS) / 2,
			sx = BRIDGE_LENGTH,
			sy = BRIDGE_HEIGHT,
			sz = BRIDGE_WIDTH,
			color = PALETTE.slate,
			material = "Plastic",
			tags = { BRIDGE_TAG },
		})
	end
end

--- Central plaza: a brass pad on the city centre crossing, plus the spawn pad on top of it.
local function buildPlaza(metrics: Metrics, parts: { PartSpec })
	table.insert(parts, {
		name = "PlazaPad",
		x = metrics.centerX,
		y = PLAZA_PAD_CENTER_Y,
		z = metrics.centerZ,
		sx = PLAZA_PAD_SIZE,
		sy = PLAZA_PAD_HEIGHT,
		sz = PLAZA_PAD_SIZE,
		color = PALETTE.brass,
		material = "Slate",
		tags = { PLAZA_TAG },
	})
	table.insert(parts, {
		name = "SpawnLocation",
		x = metrics.centerX,
		y = SPAWN_CENTER_Y,
		z = metrics.centerZ,
		sx = SPAWN_SIZE,
		sy = SPAWN_HEIGHT,
		sz = SPAWN_SIZE,
		color = PALETTE.slate,
		material = "Concrete",
		tags = { PLAZA_TAG },
	})
end

--- True when (x, z) is inside the plaza pad's footprint (plus `radius` of clearance).
local function insidePlaza(x: number, z: number, metrics: Metrics, radius: number): boolean
	local dx = x - metrics.centerX
	local dz = z - metrics.centerZ
	return dx * dx + dz * dz < radius * radius
end

--- Rotate a flat (x, z) offset by `degrees` about the world Y axis, the same way WorldGen's
--- CFrame.Angles(0, ry, 0) rotates a part — so a rotated bench keeps its legs under its seat.
local function rotateXZ(dx: number, dz: number, degrees: number): (number, number)
	if degrees == 0 then
		return dx, dz
	end
	local radians = math.rad(degrees)
	local cos = math.cos(radians)
	local sin = math.sin(radians)
	return dx * cos + dz * sin, -dx * sin + dz * cos
end

--- Street paint (GAME_SPEC §7 roads were bare asphalt): a dashed centreline on every through road
--- and a three-bar zebra crossing on all four approaches of every interior intersection.
--- Dashes sit between junctions (two per 72-stud segment) so none is painted inside a junction,
--- and the plaza pad keeps its own paint off. Returns (dashCount, crosswalkCount).
local function buildRoadMarkings(
	layout: CityLayout,
	metrics: Metrics,
	parts: { PartSpec }
): (number, number)
	local dashes = 0
	local crosswalks = 0
	local step = metrics.blockPitch

	for row = 0, layout.BLOCKS_H do
		local roadZ = row * step - metrics.roadHalf
		for col = 0, layout.BLOCKS_W - 1 do
			local junctionX = col * step - metrics.roadHalf
			for index, offset in DASH_OFFSETS do
				local x = junctionX + offset
				if not insidePlaza(x, roadZ, metrics, PLAZA_MARK_CLEAR) then
					dashes += 1
					table.insert(parts, {
						name = `DashH_{row}_{col}_{index}`,
						x = x,
						y = MARKING_CENTER_Y,
						z = roadZ,
						sx = DASH_LENGTH,
						sy = MARKING_HEIGHT,
						sz = DASH_WIDTH,
						color = MARKING_COLOR,
						material = "SmoothPlastic",
						tags = MARKING_TAGS,
						collide = false,
					})
				end
			end
		end
	end

	for col = 0, layout.BLOCKS_W do
		local roadX = col * step - metrics.roadHalf
		for row = 0, layout.BLOCKS_H - 1 do
			local junctionZ = row * step - metrics.roadHalf
			for index, offset in DASH_OFFSETS do
				local z = junctionZ + offset
				if not insidePlaza(roadX, z, metrics, PLAZA_MARK_CLEAR) then
					dashes += 1
					table.insert(parts, {
						name = `DashV_{col}_{row}_{index}`,
						x = roadX,
						y = MARKING_CENTER_Y,
						z = z,
						sx = DASH_WIDTH,
						sy = MARKING_HEIGHT,
						sz = DASH_LENGTH,
						color = MARKING_COLOR,
						material = "SmoothPlastic",
						tags = MARKING_TAGS,
						collide = false,
					})
				end
			end
		end
	end

	-- Zebra crossings only on interior intersections: the outer ring's roads hang half off the
	-- city edge, where a crossing would point at nothing.
	for col = 1, layout.BLOCKS_W - 1 do
		local junctionX = col * step - metrics.roadHalf
		for row = 1, layout.BLOCKS_H - 1 do
			local junctionZ = row * step - metrics.roadHalf
			if not insidePlaza(junctionX, junctionZ, metrics, PLAZA_MARK_CLEAR) then
				for side = 1, 2 do
					local direction = if side == 1 then -1 else 1
					local tag = if side == 1 then "A" else "B"
					-- Crossing the east-west road: bars run along the road, spaced across it.
					local crossX = junctionX + direction * CROSSWALK_OFFSET
					for bar = 1, CROSSWALK_BAR_COUNT do
						local offset = (bar - (CROSSWALK_BAR_COUNT + 1) / 2) * CROSSWALK_BAR_PITCH
						crosswalks += 1
						table.insert(parts, {
							name = `CrosswalkH_{col}_{row}_{tag}{bar}`,
							x = crossX,
							y = MARKING_CENTER_Y,
							z = junctionZ + offset,
							sx = CROSSWALK_BAR_LENGTH,
							sy = MARKING_HEIGHT,
							sz = CROSSWALK_BAR_WIDTH,
							color = CROSSWALK_COLOR,
							material = "SmoothPlastic",
							tags = MARKING_TAGS,
							collide = false,
						})
					end
					-- Crossing the north-south road: bars run along z, spaced across x.
					local crossZ = junctionZ + direction * CROSSWALK_OFFSET
					for bar = 1, CROSSWALK_BAR_COUNT do
						local offset = (bar - (CROSSWALK_BAR_COUNT + 1) / 2) * CROSSWALK_BAR_PITCH
						crosswalks += 1
						table.insert(parts, {
							name = `CrosswalkV_{col}_{row}_{tag}{bar}`,
							x = junctionX + offset,
							y = MARKING_CENTER_Y,
							z = crossZ,
							sx = CROSSWALK_BAR_WIDTH,
							sy = MARKING_HEIGHT,
							sz = CROSSWALK_BAR_LENGTH,
							color = CROSSWALK_COLOR,
							material = "SmoothPlastic",
							tags = MARKING_TAGS,
							collide = false,
						})
					end
				end
			end
		end
	end

	return dashes, crosswalks
end

--- Central park furniture: a trunk + two canopy balls per tree and brass benches, on fixed slab
--- positions inside each of the four park blocks. Per-slab hash jitters position, height and
--- foliage shade so the four squares do not look stamped. Returns (parts, trees, benches).
local function buildPark(
	layout: CityLayout,
	metrics: Metrics,
	parts: { PartSpec }
): (number, number, number)
	local added = 0
	local trees = 0
	local benches = 0
	local half = layout.SLAB_STUDS / 2

	for _, block in layout.allBlockIds() do
		local row, col = layout.parseBlockId(block)
		if row == nil or col == nil then
			error(`WorldGenPlan: CityLogic returned malformed block id "{block}"`)
		end
		if layout.isParkCenter(row, col) then
			local originX = (col - 1) * metrics.blockPitch
			local originZ = (row - 1) * metrics.blockPitch

			for index, coords in PARK_TREE_SLABS do
				local slabX = coords[1]
				local slabZ = coords[2]
				local x = originX + (slabX - 1) * layout.SLAB_STUDS + half
				local z = originZ + (slabZ - 1) * layout.SLAB_STUDS + half
				if not insidePlaza(x, z, metrics, PLAZA_CLEAR_RADIUS) then
					local slabId = `{block}:S{slabX}{slabZ}`
					local seed = hashOf(slabId)
					local jitterX = ((seed % 7) - 3) * 0.2
					local jitterZ = ((seed % 5) - 2) * 0.2
					local trunkHeight = TREE_TRUNK_MIN + seed % (TREE_TRUNK_SPREAD + 1)
					local canopy = 6 + seed % 3
					local leaf = FOLIAGE_COLORS[(seed % #FOLIAGE_COLORS) + 1]
					trees += 1
					added += 3
					table.insert(parts, {
						name = `ParkTree_{slabId}_{index}_Trunk`,
						x = x + jitterX,
						y = SLAB_TOP_Y + trunkHeight / 2,
						z = z + jitterZ,
						sx = TREE_TRUNK_DIAMETER,
						sy = trunkHeight,
						sz = TREE_TRUNK_DIAMETER,
						color = TREE_TRUNK_COLOR,
						material = "WoodPlanks",
						tags = { PARK_TREE_TAG },
					})
					table.insert(parts, {
						name = `ParkTree_{slabId}_{index}_Canopy`,
						x = x + jitterX,
						y = SLAB_TOP_Y + trunkHeight + canopy / 2 - 0.8,
						z = z + jitterZ,
						sx = canopy,
						sy = canopy,
						sz = canopy,
						color = leaf,
						material = "LeafyGrass",
						tags = { PARK_TREE_TAG },
						collide = false,
						shape = "Ball",
					})
					table.insert(parts, {
						name = `ParkTree_{slabId}_{index}_Crown`,
						x = x + jitterX,
						y = SLAB_TOP_Y + trunkHeight + canopy * 1.1,
						z = z + jitterZ,
						sx = canopy * 0.72,
						sy = canopy * 0.72,
						sz = canopy * 0.72,
						color = FOLIAGE_COLORS[(seed % #FOLIAGE_COLORS) + 1],
						material = "LeafyGrass",
						tags = { PARK_TREE_TAG },
						collide = false,
						shape = "Ball",
					})
				end
			end

			for index, coords in PARK_BENCH_SLABS do
				local slabX = coords[1]
				local slabZ = coords[2]
				local x = originX + (slabX - 1) * layout.SLAB_STUDS + half
				local z = originZ + (slabZ - 1) * layout.SLAB_STUDS + half
				if not insidePlaza(x, z, metrics, PLAZA_CLEAR_RADIUS) then
					local slabId = `{block}:S{slabX}{slabZ}`
					local seed = hashOf(slabId)
					-- Some benches face along the block, some across it, so the park does not read as a grid.
					local facing = if seed % 2 == 0 then 0 else 90
					benches += 1
					added += 4
					for leg = 1, 2 do
						local side = if leg == 1 then -1 else 1
						local legX, legZ = rotateXZ(side * 1.6, 0, facing)
						table.insert(parts, {
							name = `ParkBench_{slabId}_{index}_Leg{leg}`,
							x = x + legX,
							y = SLAB_TOP_Y + 0.5,
							z = z + legZ,
							sx = 0.5,
							sy = 1,
							sz = 1.4,
							color = BENCH_LEG_COLOR,
							material = "Concrete",
							tags = { PARK_BENCH_TAG },
							ry = facing,
						})
					end
					table.insert(parts, {
						name = `ParkBench_{slabId}_{index}_Seat`,
						x = x,
						y = SLAB_TOP_Y + BENCH_SEAT_Y,
						z = z,
						sx = 4.4,
						sy = 0.35,
						sz = 1.6,
						color = BENCH_COLOR,
						material = "Metal",
						tags = { PARK_BENCH_TAG },
						ry = facing,
					})
					local backX, backZ = rotateXZ(0, -0.65, facing)
					table.insert(parts, {
						name = `ParkBench_{slabId}_{index}_Back`,
						x = x + backX,
						y = SLAB_TOP_Y + BENCH_SEAT_Y + 0.75,
						z = z + backZ,
						sx = 4.4,
						sy = 1.1,
						sz = 0.3,
						color = BENCH_COLOR,
						material = "Metal",
						tags = { PARK_BENCH_TAG },
						ry = facing,
					})
				end
			end
		end
	end

	return added, trees, benches
end

--- One ownership carpet strip: a flat band of colour lying in the road along one block edge.
--- The two street-naming edges (south and east) carry the street name on their Top face; the other
--- two are plain. `ry` turns a north-south strip so its long axis follows the road and its text
--- runs with the street. WorldGen sets the blockId/districtId attributes and a later builder
--- re-tints these on purchase (CollectionService tag OwnerCarpet).
local function addCarpetStrip(
	parts: { PartSpec },
	layout: CityLayout,
	block: string,
	district: string,
	edge: string,
	x: number,
	z: number,
	ry: number,
	color: Rgb,
	label: string?
): ()
	local length = layout.SLABS_PER_SIDE * layout.SLAB_STUDS
	local tags: { string } = if label ~= nil
		then { OWNER_CARPET_TAG, STREET_SIGN_TAG }
		else { OWNER_CARPET_TAG }
	table.insert(parts, {
		name = `OwnerCarpet_{block}_{edge}`,
		x = x,
		y = CARPET_CENTER_Y,
		z = z,
		sx = length,
		sy = CARPET_HEIGHT,
		sz = CARPET_WIDTH,
		color = color,
		material = CARPET_MATERIAL,
		tags = tags,
		transparency = CARPET_TRANSPARENCY,
		collide = false,
		ry = ry,
		label = if label ~= nil
			then {
				text = label,
				pixelsPerStud = CARPET_PIXELS_PER_STUD,
				face = "Top",
				ink = CARPET_INK,
			}
			else nil,
		attributes = { blockId = block, districtId = district },
	})
end

--- Ownership carpet + street names (revision 2026-12-01b). Four strips per block, one inside each
--- bounding road: south and east carry the street name painted flat on the carpet, north and west
--- are plain. The tick is the district's own colour (park blocks stay park green), so the aerial
--- view reads the district map along the streets instead of off a hovering plate.
--- Returns (strips, labelled strips).
local function buildOwnerCarpets(
	layout: CityLayout,
	metrics: Metrics,
	parts: { PartSpec }
): (number, number)
	local count = 0
	local labelled = 0
	local span = layout.SLABS_PER_SIDE * layout.SLAB_STUDS
	for _, block in layout.allBlockIds() do
		local row, col = layout.parseBlockId(block)
		if row == nil or col == nil then
			error(`WorldGenPlan: CityLogic returned malformed block id "{block}"`)
		end
		local district = layout.districtForBlock(row, col)
		local color = districtTint(layout, row, col)
		local originX = (col - 1) * metrics.blockPitch
		local originZ = (row - 1) * metrics.blockPitch
		local centerX = originX + span / 2
		local centerZ = originZ + span / 2

		-- South edge: the east-west street below the block (row - 1).
		local southName = STREET_NAMES_H[row]
		count += 1
		if southName ~= nil then
			labelled += 1
		end
		addCarpetStrip(
			parts,
			layout,
			block,
			district,
			"S",
			centerX,
			originZ + span + CARPET_INSET,
			0,
			color,
			southName
		)
		-- North edge: plain.
		count += 1
		addCarpetStrip(
			parts,
			layout,
			block,
			district,
			"N",
			centerX,
			originZ - CARPET_INSET,
			0,
			color,
			nil
		)
		-- West edge: plain.
		count += 1
		addCarpetStrip(
			parts,
			layout,
			block,
			district,
			"W",
			originX - CARPET_INSET,
			centerZ,
			90,
			color,
			nil
		)
		-- East edge: the north-south street to the block's right (col).
		local eastName = STREET_NAMES_V[col]
		count += 1
		if eastName ~= nil then
			labelled += 1
		end
		addCarpetStrip(
			parts,
			layout,
			block,
			district,
			"E",
			originX + span + CARPET_INSET,
			centerZ,
			90,
			color,
			eastName
		)
	end
	return count, labelled
end

--- One brass lamp post: a metal pole with a warm Neon ball on top (lit at night by the neon).
local function addLamp(parts: { PartSpec }, index: number, x: number, z: number, baseY: number): ()
	table.insert(parts, {
		name = `Lamp_{index}_Pole`,
		x = x,
		y = baseY + LAMP_POLE_HEIGHT / 2,
		z = z,
		sx = LAMP_POLE_SIZE,
		sy = LAMP_POLE_HEIGHT,
		sz = LAMP_POLE_SIZE,
		color = PALETTE.brass,
		material = "Metal",
		tags = { RAIL_TAG },
	})
	table.insert(parts, {
		name = `Lamp_{index}_Head`,
		x = x,
		y = baseY + LAMP_POLE_HEIGHT + LAMP_HEAD_SIZE / 2,
		z = z,
		sx = LAMP_HEAD_SIZE,
		sy = LAMP_HEAD_SIZE,
		sz = LAMP_HEAD_SIZE,
		color = LAMP_GLOW,
		material = "Neon",
		tags = { RAIL_TAG },
		collide = false,
		shape = "Ball",
	})
end

--- Canal furniture (GAME_SPEC §7 Docks): three timber piers with mooring posts reaching into the
--- teal water, brass lamp posts at both canal bridge ends, and the rail-station hint across the
--- canal at the north bridge (forecourt pad, platform, track pair, lamps, station sign).
local function buildDocks(layout: CityLayout, metrics: Metrics, parts: { PartSpec }): number
	local count = 0
	local westBankX = metrics.spanX + layout.ROAD_STUDS -- 576: the canal's city-side bank
	local deckTopY = PIER_DECK_Y + PIER_PLANK_HEIGHT / 2

	for index, z in PIER_Z do
		local deckX = westBankX + PIER_PLANK_LENGTH / 2
		for plank = 1, 3 do
			local offset = (plank - 2) * PIER_PLANK_WIDTH
			count += 1
			table.insert(parts, {
				name = `Pier{index}_Plank{plank}`,
				x = deckX,
				y = PIER_DECK_Y,
				z = z + offset,
				sx = PIER_PLANK_LENGTH,
				sy = PIER_PLANK_HEIGHT,
				sz = PIER_PLANK_WIDTH,
				color = PIER_WOOD,
				material = "WoodPlanks",
				tags = { PIER_TAG },
			})
		end
		for post = 1, 2 do
			local side = if post == 1 then -1 else 1
			count += 1
			table.insert(parts, {
				name = `Pier{index}_Mooring{post}`,
				x = westBankX + PIER_PLANK_LENGTH - 1.6,
				y = deckTopY + MOORING_POST_HEIGHT / 2,
				z = z + side * 3.2,
				sx = MOORING_POST_SIZE,
				sy = MOORING_POST_HEIGHT,
				sz = MOORING_POST_SIZE,
				color = PALETTE.slate,
				material = "Metal",
				tags = { PIER_TAG },
			})
		end
	end

	-- Brass lamps at the city end of every canal bridge (the bridge deck top is y = 1.25).
	local bridgeTopY = BRIDGE_CENTER_Y + BRIDGE_HEIGHT / 2
	local lampIndex = 0
	for _, row in BRIDGE_ROWS do
		local bridgeZ = (row - 1) * metrics.blockPitch
			+ (layout.SLABS_PER_SIDE * layout.SLAB_STUDS) / 2
		for side = 1, 2 do
			local direction = if side == 1 then -1 else 1
			lampIndex += 1
			count += 2
			addLamp(parts, lampIndex, westBankX, bridgeZ + direction * 6.5, bridgeTopY)
		end
	end

	-- Rail station: a forecourt pad on the east bank at the north bridge, with the platform, a
	-- track pair, two platform lamps and the station sign. All of it is tagged RailStation.
	local bankX = westBankX + CANAL_WIDTH
	local padX = bankX + STATION_PAD_SIZE_X / 2
	local padY = STATION_PAD_HEIGHT / 2
	local platformY = STATION_PAD_HEIGHT + STATION_PLATFORM_HEIGHT / 2
	local platformTopY = STATION_PAD_HEIGHT + STATION_PLATFORM_HEIGHT

	table.insert(parts, {
		name = "RailStation_Forecourt",
		x = padX,
		y = padY,
		z = STATION_Z,
		sx = STATION_PAD_SIZE_X,
		sy = STATION_PAD_HEIGHT,
		sz = STATION_PAD_SIZE_Z,
		color = PALETTE.asphalt,
		material = "Asphalt",
		tags = { RAIL_TAG },
	})
	count += 1
	table.insert(parts, {
		name = "RailStation_Platform",
		x = padX + 6,
		y = platformY,
		z = STATION_Z,
		sx = STATION_PLATFORM_SIZE_X,
		sy = STATION_PLATFORM_HEIGHT,
		sz = STATION_PLATFORM_SIZE_Z,
		color = PALETTE.cream,
		material = "Concrete",
		tags = { RAIL_TAG },
	})
	count += 1
	for track = 1, 2 do
		count += 1
		table.insert(parts, {
			name = `RailStation_Track{track}`,
			x = bankX + 2 + track * 4,
			y = STATION_PAD_HEIGHT + 0.1,
			z = STATION_Z,
			sx = 0.6,
			sy = 0.2,
			sz = STATION_PAD_SIZE_Z - 4,
			color = PALETTE.slate,
			material = "Metal",
			tags = { RAIL_TAG },
			collide = false,
		})
	end
	for side = 1, 2 do
		local direction = if side == 1 then -1 else 1
		lampIndex += 1
		count += 2
		addLamp(parts, lampIndex, padX - 10, STATION_Z + direction * 10, platformTopY)
	end

	-- Station sign: post + labelled plate, same text-on-both-faces treatment as street signs.
	local signX = padX + 18
	local signZ = STATION_Z - 8
	table.insert(parts, {
		name = "RailStation_SignPost",
		x = signX,
		y = platformTopY + 3.5,
		z = signZ,
		sx = SIGN_POST_SIZE,
		sy = 7,
		sz = SIGN_POST_SIZE,
		color = PALETTE.slate,
		material = "Metal",
		tags = { RAIL_TAG },
	})
	table.insert(parts, {
		name = "RailStation_SignPlate",
		x = signX,
		y = platformTopY + 6.5,
		z = signZ,
		sx = SIGN_PLATE_WIDTH,
		sy = SIGN_PLATE_HEIGHT,
		sz = SIGN_PLATE_THICKNESS,
		color = PALETTE.brass,
		material = "Metal",
		tags = { RAIL_TAG },
		label = { text = STATION_NAME, pixelsPerStud = SIGN_PIXELS_PER_STUD },
	})
	count += 2

	return count
end

--- The built-in box look: the pre-V2 filler, still seeded per slab so heights, walls and roofs
--- vary per box.
--- Used whenever no filler source is injected, or the injected one fails a call (defensive: the
--- BuildingKit filler API is a cross-piece contract, and a city must always build).
local function fallbackFiller(district: string, seed: number): FillerSpec
	local shades = WALL_SHADES[district]
	if shades == nil then
		error(`WorldGenPlan: district "{district}" has no filler wall shades`)
	end
	return {
		heightStuds = FILLER_MIN_HEIGHT + seed % FILLER_HEIGHT_SPREAD,
		wallColor = shades[(seed % #shades) + 1],
		roofColor = ROOF_COLORS[(seed % #ROOF_COLORS) + 1],
		roofShape = DEFAULT_ROOF_SHAPE,
		windowPattern = if seed % 2 == 0 then "band" else "pair",
	}
end

local function isColor(value: Rgb): boolean
	return type(value) == "table"
		and type(value.r) == "number"
		and value.r >= 0
		and value.r <= 255
		and type(value.g) == "number"
		and value.g >= 0
		and value.g <= 255
		and type(value.b) == "number"
		and value.b >= 0
		and value.b <= 255
end

--- Validate whatever a filler source returned: clamp the height into the filler band, keep the two
--- colours only when they are real RGB, and collapse an unknown roof shape / window pattern onto
--- the defaults. Anything unusable returns nil, which sends the slab to fallbackFiller.
local function sanitizeFiller(spec: FillerSpec?): FillerSpec?
	if spec == nil then
		return nil
	end
	local height = spec.heightStuds
	if type(height) ~= "number" or height ~= height then
		return nil
	end
	if not isColor(spec.wallColor) or not isColor(spec.roofColor) then
		return nil
	end
	return {
		heightStuds = math.clamp(math.floor(height + 0.5), FILLER_MIN_HEIGHT, FILLER_MAX_HEIGHT),
		wallColor = spec.wallColor,
		roofColor = spec.roofColor,
		roofShape = if ROOF_SHAPES[spec.roofShape] then spec.roofShape else DEFAULT_ROOF_SHAPE,
		windowPattern = if WINDOW_PATTERNS[spec.windowPattern]
			then spec.windowPattern
			else DEFAULT_WINDOW_PATTERN,
	}
end

-- ── Plots-first composition (design/DECISIONS.md revision 2026-12-01b) ──────────────────────
-- Everything below decides WHICH slab is a plot, an ambience shop or a landmark, and emits the
-- parts for it. It is all pure and hash-seeded: no RNG, no engine, no order dependence.

--- One sellable slab the composition can build on: every non-park slab outside the plaza pad.
type SlabInfo = {
	id: string,
	block: string,
	row: number,
	col: number,
	-- In-block slab coordinates (1..SLABS_PER_SIDE), the block-local grid the adjacency rule,
	-- the plot-plate corner and the facade direction all work in.
	ix: number,
	iy: number,
	x: number,
	z: number,
	district: string,
}

--- Who gets what. `landmarkOf`/`ambienceOf`/`plotOf` are the lookup sets (by slab id), the two
--- lists carry the same slabs in a deterministic order so the part list is stable.
type Composition = {
	slabs: { SlabInfo },
	landmarkOf: { [string]: LandmarkDef },
	ambienceOf: { [string]: boolean },
	ambience: { SlabInfo },
	plotOf: { [string]: boolean },
	plots: { SlabInfo },
}

--- Slab id in CityLogic's format ("B<row><col>:S<x><y>"), so the composition can name a landmark
--- or a neighbour without walking the layout again.
local function slabIdOf(row: number, col: number, ix: number, iy: number): string
	return `B{row}{col}:S{ix}{iy}`
end

--- Every sellable slab, in CityLogic order: non-park blocks, minus the slabs under the plaza pad.
local function buildingSlabs(layout: CityLayout, metrics: Metrics): { SlabInfo }
	local slabs: { SlabInfo } = {}
	local clearRadiusSquared = PLAZA_CLEAR_RADIUS * PLAZA_CLEAR_RADIUS
	for _, block in layout.allBlockIds() do
		local row, col = layout.parseBlockId(block)
		if row == nil or col == nil then
			error(`WorldGenPlan: CityLogic returned malformed block id "{block}"`)
		end
		if not layout.isParkCenter(row, col) then
			local district = layout.districtForBlock(row, col)
			for _, id in layout.slabsOfBlock(block) do
				local _, _, ix, iy = layout.parseSlabId(id)
				if ix == nil or iy == nil then
					error(`WorldGenPlan: CityLogic returned malformed slab id "{id}"`)
				end
				local x, z = layout.slabCenterWorld(id)
				local dx = x - metrics.centerX
				local dz = z - metrics.centerZ
				if dx * dx + dz * dz >= clearRadiusSquared then
					table.insert(slabs, {
						id = id,
						block = block,
						row = row,
						col = col,
						ix = ix,
						iy = iy,
						x = x,
						z = z,
						district = district,
					})
				end
			end
		end
	end
	return slabs
end

--- True when the slab is within one slab (Chebyshev) of a landmark on its own block: the plots
--- that face a landmark stay empty, so each tower stands in a clearing instead of a crowd.
local function touchesLandmark(landmarkOf: { [string]: LandmarkDef }, info: SlabInfo): boolean
	for _, def in landmarkOf do
		if
			def.row == info.row
			and def.col == info.col
			and math.abs(def.ix - info.ix) <= 1
			and math.abs(def.iy - info.iy) <= 1
		then
			return true
		end
	end
	return false
end

--- How many ambience shops already sit on four in-block neighbours of (ix, iy): 0..4.
local function ambienceNeighbours(
	layout: CityLayout,
	ambienceOf: { [string]: boolean },
	row: number,
	col: number,
	ix: number,
	iy: number
): number
	local count = 0
	for _, offset in AMBIENCE_NEIGHBOURS do
		local nx = ix + offset[1]
		local ny = iy + offset[2]
		if
			nx >= 1
			and nx <= layout.SLABS_PER_SIDE
			and ny >= 1
			and ny <= layout.SLABS_PER_SIDE
			and ambienceOf[slabIdOf(row, col, nx, ny)]
		then
			count += 1
		end
	end
	return count
end

--- True when a shop here would join an existing PAIR: two shops may share an edge, a third may
--- not join them (that is what "never more than two adjacent ambience slabs" means), and because
--- the rule is checked from the new slab's side it also stops 2x2 clumps and L-shaped runs of 3.
local function joinsAmbiencePair(
	layout: CityLayout,
	ambienceOf: { [string]: boolean },
	info: SlabInfo
): boolean
	for _, offset in AMBIENCE_NEIGHBOURS do
		local nx = info.ix + offset[1]
		local ny = info.iy + offset[2]
		if
			nx >= 1
			and nx <= layout.SLABS_PER_SIDE
			and ny >= 1
			and ny <= layout.SLABS_PER_SIDE
			and ambienceOf[slabIdOf(info.row, info.col, nx, ny)]
			and ambienceNeighbours(layout, ambienceOf, info.row, info.col, nx, ny) > 0
		then
			return true
		end
	end
	return false
end

-- Golden-ratio step: hashOf is a 31-multiplier FNV, so two neighbouring slab ids differ by 1 (or
-- 31, or 31^2 ...) in the score — sorting on that walks the map in id order and piles every shop
-- into one block. Multiplying by the golden ratio turns a +1 step into +0.618 mod 1, which is the
-- most evenly scattered 1-D sequence there is, so the ranking reads as random but stays stable.
local GOLDEN_RATIO = 0.6180339887498949

--- Hash rank of one district's slabs. Ranking (instead of a left-to-right walk) is what spreads the
--- shops across a district: the accept order is pseudo-random but identical on every server.
local function rankBySeed(list: { SlabInfo }): { SlabInfo }
	local ranked: { { info: SlabInfo, score: number } } = table.create(#list)
	for _, info in list do
		local score = (hashOf(`{info.district}|{info.id}`) * GOLDEN_RATIO) % 1
		table.insert(ranked, { info = info, score = score })
	end
	table.sort(ranked, function(a, b): boolean
		if a.score ~= b.score then
			return a.score < b.score
		end
		return a.info.id < b.info.id
	end)
	local out: { SlabInfo } = table.create(#list)
	for index, entry in ranked do
		out[index] = entry.info
	end
	return out
end

--- The whole composition: 5 landmarks, then ~10% of the rest as ambience shops (one quota per
--- district, hash-ranked, never beside a landmark, never beside the spawn, never a run of three),
--- then every remaining sellable slab is an empty plot.
local function buildComposition(layout: CityLayout, metrics: Metrics): Composition
	local slabs = buildingSlabs(layout, metrics)
	local byId: { [string]: SlabInfo } = {}
	local byDistrict: { [string]: { SlabInfo } } = {}
	for _, info in slabs do
		byId[info.id] = info
		local bucket = byDistrict[info.district]
		if bucket == nil then
			bucket = {}
			byDistrict[info.district] = bucket
		end
		table.insert(bucket, info)
	end

	local landmarkOf: { [string]: LandmarkDef } = {}
	for _, def in LANDMARKS do
		local id = slabIdOf(def.row, def.col, def.ix, def.iy)
		if byId[id] ~= nil then
			landmarkOf[id] = def
		end
	end
	local clockId = slabIdOf(CLOCK_ROW, CLOCK_COL, CLOCK_SLAB_X, CLOCK_SLAB_Y)
	if byId[clockId] ~= nil then
		landmarkOf[clockId] = {
			row = CLOCK_ROW,
			col = CLOCK_COL,
			ix = CLOCK_SLAB_X,
			iy = CLOCK_SLAB_Y,
			archetype = CLOCK_ARCHETYPE,
			maxStuds = 48,
		}
	end

	local ambienceOf: { [string]: boolean } = {}
	local ambience: { SlabInfo } = {}
	local perBlock: { [string]: number } = {}
	local spawnClearSquared = AMBIENCE_SPAWN_CLEAR * AMBIENCE_SPAWN_CLEAR
	for _, bucket in byDistrict do
		-- 10% per district (rounded), so the shops spread over the whole map instead of piling into
		-- whichever district the scan reached first.
		local quota = math.floor(#bucket * AMBIENCE_FRACTION + 0.5)
		local picked = 0
		for _, info in rankBySeed(bucket) do
			if picked >= quota then
				break
			end
			local dx = info.x - metrics.centerX
			local dz = info.z - metrics.centerZ
			if
				not landmarkOf[info.id]
				and not touchesLandmark(landmarkOf, info)
				and dx * dx + dz * dz >= spawnClearSquared
				and not joinsAmbiencePair(layout, ambienceOf, info)
				and (perBlock[info.block] or 0) < AMBIENCE_BLOCK_CAP
			then
				ambienceOf[info.id] = true
				perBlock[info.block] = (perBlock[info.block] or 0) + 1
				table.insert(ambience, info)
				picked += 1
			end
		end
	end
	-- The buckets are a hash map; sort so the part list never depends on table iteration order.
	table.sort(ambience, function(a, b): boolean
		return a.id < b.id
	end)

	local plotOf: { [string]: boolean } = {}
	local plots: { SlabInfo } = {}
	for _, info in slabs do
		if landmarkOf[info.id] == nil and not ambienceOf[info.id] then
			plotOf[info.id] = true
			table.insert(plots, info)
		end
	end

	return {
		slabs = slabs,
		landmarkOf = landmarkOf,
		ambienceOf = ambienceOf,
		ambience = ambience,
		plotOf = plotOf,
		plots = plots,
	}
end

--- ── Empty plots ──────────────────────────────────────────────────────────────────────────────

--- One brass for-sale plate per plot, at the corner of the slab that faces the block's nearest
--- road. Named "Filler_<slabId>_ForSale" so FillerClear removes it the moment the slab is built on
--- (a later builder can also fade the ForSaleSign tag instead).
local function buildPlots(layout: CityLayout, composition: Composition, parts: { PartSpec }): number
	local count = 0
	local half = layout.SLABS_PER_SIDE / 2
	for _, info in composition.plots do
		local dirX = if info.ix <= half then -1 else 1
		local dirZ = if info.iy <= half then -1 else 1
		table.insert(parts, {
			name = `{FILLER_PREFIX}{info.id}_ForSale`,
			x = info.x + dirX * PLOT_PLATE_OFFSET,
			y = PLOT_PLATE_Y,
			z = info.z + dirZ * PLOT_PLATE_OFFSET,
			sx = PLOT_PLATE_SIZE,
			sy = PLOT_PLATE_THICKNESS,
			sz = PLOT_PLATE_SIZE,
			color = PLOT_PLATE_COLOR,
			material = PLOT_PLATE_MATERIAL,
			tags = { FOR_SALE_TAG, PLOT_TAG },
			collide = false,
		})
		count += 1
	end
	return count
end

--- Lot-line kerbs: 6 interior slab boundaries per axis on every non-park block, in the district's
--- kerb colour and material (the same pair CitySystem paints on the block's perimeter ring). Two
--- parts per line (one per axis), so the whole city's lot grid costs 576 parts.
local function buildPlotKerbs(layout: CityLayout, metrics: Metrics, parts: { PartSpec }): number
	local span = layout.SLABS_PER_SIDE * layout.SLAB_STUDS
	local count = 0
	for _, block in layout.allBlockIds() do
		local row, col = layout.parseBlockId(block)
		if row == nil or col == nil then
			error(`WorldGenPlan: CityLogic returned malformed block id "{block}"`)
		end
		if not layout.isParkCenter(row, col) then
			local color, material = districtKerb(layout, layout.districtForBlock(row, col))
			local originX = (col - 1) * metrics.blockPitch
			local originZ = (row - 1) * metrics.blockPitch
			for index = 1, layout.SLABS_PER_SIDE - 1 do
				-- Line across the block at a slab boundary (runs along X)…
				table.insert(parts, {
					name = `{KERB_PREFIX}{block}_Z{index}`,
					x = originX + span / 2,
					y = KERB_CENTER_Y,
					z = originZ + index * layout.SLAB_STUDS,
					sx = span,
					sy = KERB_HEIGHT,
					sz = KERB_WIDTH,
					color = color,
					material = material,
					tags = { KERB_TAG },
					collide = false,
				})
				-- …and the perpendicular one (runs along Z).
				table.insert(parts, {
					name = `{KERB_PREFIX}{block}_X{index}`,
					x = originX + index * layout.SLAB_STUDS,
					y = KERB_CENTER_Y,
					z = originZ + span / 2,
					sx = KERB_WIDTH,
					sy = KERB_HEIGHT,
					sz = span,
					color = color,
					material = material,
					tags = { KERB_TAG },
					collide = false,
				})
				count += 2
			end
		end
	end
	return count
end

--- ── Ambience shops + landmarks (kit-built, box fallback) ─────────────────────────────────────

-- A kit answer with fewer parts than this is treated as unusable (see callKitSource).
local KIT_MIN_PARTS = 3

local function isFinite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

--- Keep only the kit parts a BasePart can actually use; a broken part is dropped, not fatal.
--- Pass a kit label through only when it is a usable text spec; anything else degrades to an
--- unlabelled board rather than a draw failure.
local function sanitizeKitLabel(raw: unknown): LabelSpec?
	if type(raw) ~= "table" then
		return nil
	end
	local text = (raw :: any).text
	if type(text) ~= "string" or text == "" then
		return nil
	end
	local ink = (raw :: any).ink
	return {
		text = text,
		pixelsPerStud = if type((raw :: any).pixelsPerStud) == "number"
				and isFinite((raw :: any).pixelsPerStud)
			then (raw :: any).pixelsPerStud
			else nil,
		face = if type((raw :: any).face) == "string" then (raw :: any).face else nil,
		ink = if type(ink) == "table" and isColor(ink) then ink else nil,
	}
end

local function sanitizeKitPart(raw: KitPart): KitPart?
	if type(raw) ~= "table" then
		return nil
	end
	if
		type(raw.x) ~= "number"
		or type(raw.y) ~= "number"
		or type(raw.z) ~= "number"
		or type(raw.sx) ~= "number"
		or type(raw.sy) ~= "number"
		or type(raw.sz) ~= "number"
	then
		return nil
	end
	if
		not isFinite(raw.x)
		or not isFinite(raw.y)
		or not isFinite(raw.z)
		or not isFinite(raw.sx)
		or not isFinite(raw.sy)
		or not isFinite(raw.sz)
	then
		return nil
	end
	if raw.sx <= 0 or raw.sy <= 0 or raw.sz <= 0 then
		return nil
	end
	if not isColor(raw.color) then
		return nil
	end
	if type(raw.material) ~= "string" or raw.material == "" then
		return nil
	end

	return {
		name = if type(raw.name) == "string" and raw.name ~= "" then raw.name else "Part",
		x = raw.x,
		y = raw.y,
		z = raw.z,
		sx = raw.sx,
		sy = raw.sy,
		sz = raw.sz,
		color = raw.color,
		material = raw.material,
		shape = if type(raw.shape) == "string" then raw.shape else nil,
		ry = if type(raw.ry) == "number" and isFinite(raw.ry) then raw.ry else nil,
		transparency = if type(raw.transparency) == "number" and isFinite(raw.transparency)
			then math.clamp(raw.transparency, 0, 1)
			else nil,
		collide = if type(raw.collide) == "boolean" then raw.collide else nil,
		label = sanitizeKitLabel(raw.label),
	}
end

--- Call the injected kit source defensively: a missing, renamed or throwing kit must never break a
--- city build — it just sends that slab to the box fallback.
local function callKitSource(
	source: KitSource?,
	archetypeId: string,
	slabId: string,
	maxStuds: number
): { KitPart }?
	if source == nil then
		return nil
	end
	local ok, produced = pcall(source, archetypeId, slabId, maxStuds)
	if not ok or produced == nil then
		return nil
	end
	local parts: { KitPart } = {}
	for _, raw in produced do
		local clean = sanitizeKitPart(raw)
		if clean ~= nil then
			table.insert(parts, clean)
		end
	end
	-- Fewer than three parts is not a building (a single floating box reads worse than the plan's
	-- own seeded fallback), so treat it as a failed kit call.
	if #parts < KIT_MIN_PARTS then
		return nil
	end
	return parts
end

--- Facade direction of the slab, as the yaw that turns the kit's +Z front toward the nearest block
--- edge (the street a shop would face): 0 south (+Z), 90 east (+X), 180 north (-Z), 270 west (-X).
local function facingFor(layout: CityLayout, info: SlabInfo): number
	local toWest = info.ix
	local toEast = layout.SLABS_PER_SIDE + 1 - info.ix
	local toNorth = info.iy
	local toSouth = layout.SLABS_PER_SIDE + 1 - info.iy
	local best = toSouth
	local yaw = 0
	if toWest < best then
		best = toWest
		yaw = 270
	end
	if toEast < best then
		best = toEast
		yaw = 90
	end
	if toNorth < best then
		yaw = 180
	end
	return yaw
end

--- Instance-name safe fragment of a kit part name ("Rooftier 1" -> "Rooftier1").
local function nameFragment(value: string): string
	local clean = string.gsub(value, "[^%w_%-]", "")
	if clean == "" then
		return "Part"
	end
	return clean
end

--- Stand one kit building on one slab: its XZ bounding box is centred on the slab centre and its
--- bottom on the slab top (so a kit source that anchors at the origin, at a fixed slab or at
--- (0, 1, 0) all land correctly), then the whole list is yawed to face the nearest street. Parts
--- that would still hang past the 8x8 slab are dropped — the kit's own footprint invariant should
--- make that a no-op. Every part is named "<prefix>_<n>_<kitName>" and carries `tag`.
local function placeKitBuilding(
	layout: CityLayout,
	info: SlabInfo,
	parts: { PartSpec },
	kitParts: { KitPart },
	tag: string,
	prefix: string
): number
	local minX, maxX = math.huge, -math.huge
	local minZ, maxZ = math.huge, -math.huge
	local minY = math.huge
	for _, part in kitParts do
		minX = math.min(minX, part.x - part.sx / 2)
		maxX = math.max(maxX, part.x + part.sx / 2)
		minZ = math.min(minZ, part.z - part.sz / 2)
		maxZ = math.max(maxZ, part.z + part.sz / 2)
		minY = math.min(minY, part.y - part.sy / 2)
	end
	local shiftX = info.x - (minX + maxX) / 2
	local shiftZ = info.z - (minZ + maxZ) / 2
	local shiftY = SLAB_TOP_Y - minY
	local yaw = facingFor(layout, info)
	-- Half the slab plus a hair of tolerance: the kit's own footprint invariant should never need
	-- this filter, it only exists so a rogue kit part can never hang over a road.
	local limit = layout.SLAB_STUDS / 2 + 0.2
	local swapped = yaw == 90 or yaw == 270
	local added = 0
	for _, part in kitParts do
		local rx, rz = rotateXZ(part.x + shiftX - info.x, part.z + shiftZ - info.z, yaw)
		-- A 90/270 yaw swaps the part's world-space extents.
		local halfX = (if swapped then part.sz else part.sx) / 2
		local halfZ = (if swapped then part.sx else part.sz) / 2
		if math.abs(rx) + halfX <= limit and math.abs(rz) + halfZ <= limit then
			added += 1
			table.insert(parts, {
				name = `{prefix}_{added}_{nameFragment(part.name)}`,
				x = info.x + rx,
				y = part.y + shiftY,
				z = info.z + rz,
				sx = part.sx,
				sy = part.sy,
				sz = part.sz,
				color = part.color,
				material = part.material,
				tags = { tag },
				shape = part.shape,
				ry = if yaw == 0 then part.ry else (part.ry or 0) + yaw,
				transparency = part.transparency,
				collide = part.collide,
				label = part.label,
			})
		end
	end
	return added
end

--- The decorative look for a slab: the injected filler source (BuildingKit.fillerSpec) when it
--- answers sanely, otherwise this module's own seeded filler.
local function resolveFillerLook(
	district: string,
	seed: number,
	fillerSource: FillerSource?
): FillerSpec
	if fillerSource ~= nil then
		local ok, produced = pcall(fillerSource, seed)
		if ok then
			local clean = sanitizeFiller(produced)
			if clean ~= nil then
				return clean
			end
		end
	end
	return fallbackFiller(district, seed)
end

--- Box fallback for a slab the kit could not build: body + roof cap (+ a window band on every
--- third), the same look the pre-V2 city had, at the height and width the caller asks for.
local function addBoxBuilding(
	parts: { PartSpec },
	info: SlabInfo,
	look: FillerSpec,
	height: number,
	tag: string,
	prefix: string,
	seed: number,
	width: number
): number
	local cap = ROOF_CAPS[look.roofShape] or ROOF_CAPS[DEFAULT_ROOF_SHAPE]
	-- The cap follows the body width, so a slender landmark box does not wear a 7.4-stud hat.
	local capSize = math.min(cap.size, width + 0.4)
	table.insert(parts, {
		name = `{prefix}_Body`,
		x = info.x,
		y = SLAB_TOP_Y + height / 2,
		z = info.z,
		sx = width,
		sy = height,
		sz = width,
		color = look.wallColor,
		material = "Concrete",
		tags = { tag },
	})
	table.insert(parts, {
		name = `{prefix}_Roof`,
		x = info.x,
		y = SLAB_TOP_Y + height + cap.height / 2,
		z = info.z,
		sx = capSize,
		sy = cap.height,
		sz = capSize,
		color = look.roofColor,
		material = cap.material,
		tags = { tag },
	})
	local count = 2
	if seed % FILLER_WINDOW_EVERY == 0 then
		table.insert(parts, {
			name = `{prefix}_Win`,
			x = info.x,
			y = SLAB_TOP_Y + height * 0.62,
			z = info.z,
			sx = width + 0.25,
			sy = FILLER_WINDOW_HEIGHT,
			sz = width + 0.25,
			color = WINDOW_COLORS[look.windowPattern] or WINDOW_COLORS[DEFAULT_WINDOW_PATTERN],
			material = "Glass",
			tags = { tag },
			collide = false,
		})
		count += 1
	end
	return count
end

--- The ambience pass: one low-rise NPC shop per ambience slab. The archetype is seeded per slab,
--- the height ceiling keeps the shops low, and a kit failure just draws the box instead.
--- Returns (parts added, kit-built shops, box-built shops).
local function buildAmbience(
	layout: CityLayout,
	composition: Composition,
	parts: { PartSpec },
	kitSource: KitSource?,
	fillerSource: FillerSource?
): (number, number, number)
	local partCount = 0
	local kitCount = 0
	local boxCount = 0
	for _, info in composition.ambience do
		local seed = hashOf(`Ambience|{info.id}`)
		local archetype = AMBIENCE_ARCHETYPES[(seed % #AMBIENCE_ARCHETYPES) + 1]
		local prefix = `{FILLER_PREFIX}{info.id}_Amb`
		local kitParts = callKitSource(kitSource, archetype, info.id, AMBIENCE_MAX_STUDS)
		local added = 0
		if kitParts ~= nil then
			added = placeKitBuilding(layout, info, parts, kitParts, AMBIENCE_TAG, prefix)
		end
		if added > 0 then
			partCount += added
			kitCount += 1
		else
			local look = resolveFillerLook(info.district, seed, fillerSource)
			local height = math.clamp(look.heightStuds, FILLER_MIN_HEIGHT, AMBIENCE_MAX_STUDS)
			partCount += addBoxBuilding(
				parts,
				info,
				look,
				height,
				AMBIENCE_TAG,
				prefix,
				seed,
				FILLER_FOOTPRINT
			)
			boxCount += 1
		end
	end
	return partCount, kitCount, boxCount
end

--- Landmark box fallback (no kit source): a 35..47-stud shaft with a brass crown, cap and finial,
--- so the skyline keeps its anchors even without BuildingKit.
local function addLandmarkBox(
	parts: { PartSpec },
	info: SlabInfo,
	seed: number,
	fillerSource: FillerSource?,
	prefix: string
): number
	local look = resolveFillerLook(info.district, seed, fillerSource)
	local height = LANDMARK_FALLBACK_MIN + seed % LANDMARK_FALLBACK_SPREAD
	local width = LANDMARK_FALLBACK_WIDTH
	local cap = ROOF_CAPS[look.roofShape] or ROOF_CAPS[DEFAULT_ROOF_SHAPE]
	local capSize = math.min(cap.size, width + 0.4)
	table.insert(parts, {
		name = `{prefix}_Body`,
		x = info.x,
		y = SLAB_TOP_Y + height / 2,
		z = info.z,
		sx = width,
		sy = height,
		sz = width,
		color = look.wallColor,
		material = "Concrete",
		tags = { LANDMARK_TAG },
	})
	table.insert(parts, {
		name = `{prefix}_Cap`,
		x = info.x,
		y = SLAB_TOP_Y + height + cap.height / 2,
		z = info.z,
		sx = capSize,
		sy = cap.height,
		sz = capSize,
		color = look.roofColor,
		material = cap.material,
		tags = { LANDMARK_TAG },
	})
	table.insert(parts, {
		name = `{prefix}_Crown`,
		x = info.x,
		y = SLAB_TOP_Y + height + cap.height + 0.3,
		z = info.z,
		sx = width + 0.9,
		sy = 0.6,
		sz = width + 0.9,
		color = LANDMARK_CROWN_COLOR,
		material = "Metal",
		tags = { LANDMARK_TAG },
	})
	table.insert(parts, {
		name = `{prefix}_Finial`,
		x = info.x,
		y = SLAB_TOP_Y + height + cap.height + 1.0,
		z = info.z,
		sx = 1,
		sy = 1,
		sz = 1,
		color = LANDMARK_CROWN_COLOR,
		material = "Metal",
		tags = { LANDMARK_TAG },
		collide = false,
		shape = "Ball",
	})
	return 4
end

--- The OldTown clock tower: plinth, brick shaft, brass band, clock stage with a brass plate on each
--- face, two stacked caps for the spire and a brass finial — ~47.8 studs to the top.
local function buildClockTower(parts: { PartSpec }, info: SlabInfo): number
	local prefix = `{FILLER_PREFIX}{info.id}_Clock`
	local count = 0
	local function add(
		suffix: string,
		y: number,
		sx: number,
		sy: number,
		sz: number,
		color: Rgb,
		material: string,
		dx: number,
		dz: number
	): ()
		count += 1
		table.insert(parts, {
			name = `{prefix}_{suffix}`,
			x = info.x + dx,
			y = y,
			z = info.z + dz,
			sx = sx,
			sy = sy,
			sz = sz,
			color = color,
			material = material,
			tags = { LANDMARK_TAG },
		})
	end

	local plinthTop = SLAB_TOP_Y + CLOCK_PLINTH_HEIGHT
	add(
		"Plinth",
		SLAB_TOP_Y + CLOCK_PLINTH_HEIGHT / 2,
		CLOCK_PLINTH_SIZE,
		CLOCK_PLINTH_HEIGHT,
		CLOCK_PLINTH_SIZE,
		PALETTE.slate,
		"Slate",
		0,
		0
	)
	local shaftTop = plinthTop + CLOCK_SHAFT_HEIGHT
	add(
		"Shaft",
		plinthTop + CLOCK_SHAFT_HEIGHT / 2,
		CLOCK_SHAFT_SIZE,
		CLOCK_SHAFT_HEIGHT,
		CLOCK_SHAFT_SIZE,
		PALETTE.brick,
		"Brick",
		0,
		0
	)
	local bandTop = shaftTop + CLOCK_BAND_HEIGHT
	add(
		"Band",
		shaftTop + CLOCK_BAND_HEIGHT / 2,
		CLOCK_BAND_SIZE,
		CLOCK_BAND_HEIGHT,
		CLOCK_BAND_SIZE,
		PALETTE.brass,
		"Metal",
		0,
		0
	)
	local stageTop = bandTop + CLOCK_STAGE_HEIGHT
	local stageY = bandTop + CLOCK_STAGE_HEIGHT / 2
	add(
		"Stage",
		stageY,
		CLOCK_STAGE_SIZE,
		CLOCK_STAGE_HEIGHT,
		CLOCK_STAGE_SIZE,
		PALETTE.cream,
		"Concrete",
		0,
		0
	)

	-- One brass clock plate on each face of the stage.
	local reach = CLOCK_STAGE_SIZE / 2 + CLOCK_PLATE_THICKNESS / 2
	add(
		"ClockSouth",
		stageY,
		CLOCK_PLATE_SIZE,
		CLOCK_PLATE_SIZE,
		CLOCK_PLATE_THICKNESS,
		PALETTE.brass,
		"Metal",
		0,
		reach
	)
	add(
		"ClockNorth",
		stageY,
		CLOCK_PLATE_SIZE,
		CLOCK_PLATE_SIZE,
		CLOCK_PLATE_THICKNESS,
		PALETTE.brass,
		"Metal",
		0,
		-reach
	)
	add(
		"ClockEast",
		stageY,
		CLOCK_PLATE_THICKNESS,
		CLOCK_PLATE_SIZE,
		CLOCK_PLATE_SIZE,
		PALETTE.brass,
		"Metal",
		reach,
		0
	)
	add(
		"ClockWest",
		stageY,
		CLOCK_PLATE_THICKNESS,
		CLOCK_PLATE_SIZE,
		CLOCK_PLATE_SIZE,
		PALETTE.brass,
		"Metal",
		-reach,
		0
	)

	local spireTop = stageTop + CLOCK_SPIRE_HEIGHT
	add(
		"Spire",
		stageTop + CLOCK_SPIRE_HEIGHT / 2,
		CLOCK_SPIRE_SIZE,
		CLOCK_SPIRE_HEIGHT,
		CLOCK_SPIRE_SIZE,
		PALETTE.slate,
		"RoofShingles",
		0,
		0
	)
	local capTop = spireTop + CLOCK_CAP_HEIGHT
	add(
		"Cap",
		spireTop + CLOCK_CAP_HEIGHT / 2,
		CLOCK_CAP_SIZE,
		CLOCK_CAP_HEIGHT,
		CLOCK_CAP_SIZE,
		PALETTE.slate,
		"RoofShingles",
		0,
		0
	)
	count += 1
	table.insert(parts, {
		name = `{prefix}_Finial`,
		x = info.x,
		y = capTop + CLOCK_FINIAL_SIZE / 2,
		z = info.z,
		sx = CLOCK_FINIAL_SIZE,
		sy = CLOCK_FINIAL_SIZE,
		sz = CLOCK_FINIAL_SIZE,
		color = PALETTE.brass,
		material = "Metal",
		tags = { LANDMARK_TAG },
		collide = false,
		shape = "Ball",
	})
	return count
end

--- The landmark pass: one kit tower per quadrant plus the hand-built clock tower. Returns
--- (parts added, landmark count, kit-built landmarks).
local function buildLandmarks(
	layout: CityLayout,
	composition: Composition,
	parts: { PartSpec },
	kitSource: KitSource?,
	fillerSource: FillerSource?
): (number, number, number)
	local partCount = 0
	local count = 0
	local kitCount = 0
	for _, info in composition.slabs do
		local def = composition.landmarkOf[info.id]
		if def ~= nil then
			count += 1
			if def.archetype == CLOCK_ARCHETYPE then
				partCount += buildClockTower(parts, info)
			else
				local seed = hashOf(`Landmark|{info.id}`)
				local prefix = `{FILLER_PREFIX}{info.id}_Lm`
				local kitParts = callKitSource(kitSource, def.archetype, info.id, def.maxStuds)
				local added = 0
				if kitParts ~= nil then
					added = placeKitBuilding(layout, info, parts, kitParts, LANDMARK_TAG, prefix)
				end
				if added > 0 then
					partCount += added
					kitCount += 1
				else
					partCount += addLandmarkBox(parts, info, seed, fillerSource, prefix)
				end
			end
		end
	end
	return partCount, count, kitCount
end

--- One transparent neon plate per block, tinted by the district's stars. This is the zoomed-out
--- read of the city: the 8x6 block structure and the district tiers, visible from the camera's
--- highest zoom (the client's 2D CityMap paints the same palette). The four park blocks are the
--- exception: a 5-star brick-red plate over grass read as bare dirt, so they wear the park-green
--- tint (GAME_SPEC §7: the central park must read green).
local function buildOutlines(layout: CityLayout, metrics: Metrics, parts: { PartSpec }): number
	local count = 0
	local half = OUTLINE_SIZE / 2
	for _, block in layout.allBlockIds() do
		local row, col = layout.parseBlockId(block)
		if row == nil or col == nil then
			error(`WorldGenPlan: CityLogic returned malformed block id "{block}"`)
		end
		local color: Rgb
		local transparency = OUTLINE_TRANSPARENCY
		if layout.isParkCenter(row, col) then
			color = PALETTE.parkGreen
			transparency = PARK_OUTLINE_TRANSPARENCY
		else
			local district = layout.districtForBlock(row, col)
			local data = layout.districtData(district)
			local stars = if data ~= nil then data.stars else 1
			local starColor = STAR_COLORS[stars]
			if starColor == nil then
				error(
					`WorldGenPlan: district "{district}" has {stars} stars, no outline colour for it`
				)
			end
			color = starColor
		end
		table.insert(parts, {
			name = `BlockOutline_{block}`,
			x = (col - 1) * metrics.blockPitch + half,
			y = OUTLINE_CENTER_Y,
			z = (row - 1) * metrics.blockPitch + half,
			sx = OUTLINE_SIZE,
			sy = OUTLINE_HEIGHT,
			sz = OUTLINE_SIZE,
			color = color,
			material = "Neon",
			tags = { OUTLINE_TAG },
			transparency = transparency,
		})
		count += 1
	end
	return count
end

--- The whole blockout, in build order: the composition decision (plots / ambience / landmarks),
--- the slabs, the public realm (roads, canal, bridges, plaza, street paint, park, docks + rail),
--- then the ownership carpet, the lot-line kerbs, the empty-plot plates, the ambience shops, the
--- landmarks and finally the faded block outlines. The first spec is the first slab and the slab
--- run keeps its indices; decoration always trails the structural city.
---
--- `fillerSource` (BuildingKit.fillerSpec) and `kitSource` (BuildingKit.planFor) are injected by
--- the engine half. Both are optional and every result is validated, so the plan stays pure and a
--- missing/renamed kit API cannot break a city build: ambience shops and landmarks fall back to
--- this module's own seeded boxes.
function WorldGenPlan.plan(
	city: CityLayout?,
	fillerSource: FillerSource?,
	kitSource: KitSource?
): Plan
	local layout = city or boundCity
	if layout == nil then
		error("WorldGenPlan.plan: no layout bound - pass CityLogic or call WorldGenPlan.bind")
	end

	local metrics = metricsOf(layout)
	local composition = buildComposition(layout, metrics)
	local parts: { PartSpec } = table.create(planCapacity(layout))
	local slabCount = buildSlabs(layout, parts, composition.plotOf)
	local roadCount = buildRoads(layout, metrics, parts)
	buildCanal(layout, metrics, parts)
	buildBridges(layout, metrics, parts)
	buildPlaza(metrics, parts)
	local dashCount, crosswalkCount = buildRoadMarkings(layout, metrics, parts)
	local parkPartCount, treeCount, benchCount = buildPark(layout, metrics, parts)
	local dockCount = buildDocks(layout, metrics, parts)
	local carpetCount, carpetLabelCount = buildOwnerCarpets(layout, metrics, parts)
	local kerbCount = buildPlotKerbs(layout, metrics, parts)
	local plotPartCount = buildPlots(layout, composition, parts)
	local ambiencePartCount, ambienceKitCount, ambienceFallbackCount =
		buildAmbience(layout, composition, parts, kitSource, fillerSource)
	local landmarkPartCount, landmarkCount, landmarkKitCount =
		buildLandmarks(layout, composition, parts, kitSource, fillerSource)
	local outlineCount = buildOutlines(layout, metrics, parts)

	return {
		parts = parts,
		meta = {
			slabCount = slabCount,
			roadCount = roadCount,
			plotCount = #composition.plots,
			plotPartCount = plotPartCount,
			kerbCount = kerbCount,
			ambienceCount = #composition.ambience,
			ambiencePartCount = ambiencePartCount,
			ambienceKitCount = ambienceKitCount,
			ambienceFallbackCount = ambienceFallbackCount,
			landmarkCount = landmarkCount,
			landmarkPartCount = landmarkPartCount,
			landmarkKitCount = landmarkKitCount,
			carpetCount = carpetCount,
			carpetLabelCount = carpetLabelCount,
			outlineCount = outlineCount,
			markingCount = dashCount + crosswalkCount,
			dashCount = dashCount,
			crosswalkCount = crosswalkCount,
			signCount = carpetLabelCount,
			parkPartCount = parkPartCount,
			treeCount = treeCount,
			benchCount = benchCount,
			dockCount = dockCount,
			total = #parts,
		},
	}
end

--- The plan's own seed hash (0..1000002), exposed so the engine half can derive a kit seed for a
--- slab when BuildingKit does not offer one. Deterministic and engine-free like everything else.
function WorldGenPlan.hashOf(value: string): number
	return hashOf(value)
end

--- True when the plan gives `slabId` a permanent NPC shop. This is the single source of truth for
--- the ambience map of revision 2026-12-01b (other systems can ask instead of re-deriving a seeded
--- subset), and a placement guard can refuse a business on a slab an NPC already occupies.
function WorldGenPlan.isAmbienceSlab(slabId: string, city: CityLayout?): boolean
	local layout = city or boundCity
	if layout == nil then
		error("WorldGenPlan.isAmbienceSlab: no layout bound - pass CityLogic or call bind")
	end
	return buildComposition(layout, metricsOf(layout)).ambienceOf[slabId] == true
end

--- True when the plan puts a landmark (quadrant tower or the clock tower) on `slabId`.
function WorldGenPlan.isLandmarkSlab(slabId: string, city: CityLayout?): boolean
	local layout = city or boundCity
	if layout == nil then
		error("WorldGenPlan.isLandmarkSlab: no layout bound - pass CityLogic or call bind")
	end
	return buildComposition(layout, metricsOf(layout)).landmarkOf[slabId] ~= nil
end

--- Colour of a district's slabs (nil for an unknown district) — handy for UI legends.
function WorldGenPlan.colorOfDistrict(district: string): Rgb?
	return DISTRICT_COLORS[district]
end

return WorldGenPlan
