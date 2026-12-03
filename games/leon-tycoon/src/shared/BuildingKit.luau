--!strict
-- src/shared/BuildingKit.luau
-- LTY-23, GAME_SPEC §7: the archetype building kit. The PURE half of "a placed business becomes a
-- building you can walk up to". One archetype + one slab id in, one flat list of PartSpecs out —
-- plain numbers, no Instances, no engine calls, no RNG, no require() (so Lune can run it).
--
-- Split of work: BuildingKit (shared, pure) decides WHAT a building looks like and WHERE its parts
-- sit; BuildingsSystem (src/server/systems/) only creates Instances, the prompt, the sign face and
-- the night-time window glow. Engine-free on purpose: tests/building_kit.spec.luau runs it headlessly.
--
-- WHAT ONE BUILDING IS (all coordinates relative to the slab centre, y absolute world):
--   * Body          7 x h x 7 on the slab top (y = 1) — the mass every archetype shares.
--   * Cornice       overhanging band closing the top of the wall (brass from ★4, slate below).
--   * Ground floor  6.4 studs: shopfront glass panes + brass door frame + door + sill/transom
--                   + corner pilasters. Three ground styles: shopfront / stall (kiosk counter,
--                   Newsstand) / lobby (tall glazed portal: Hotel, Cinema, Theatre, Clothes Store).
--   * Awning        striped fabric canopy over the shopfront (Bakery, Cafe, Diner, Bar).
--   * Upper floors  at least 4.8 studs each, every one a string course + a window row (three
--                   patterns: band / pair / trio) + one window per side wall.
--   * Roof          a DISTINCT silhouette per archetype family:
--                     flat     thin slab + rooftop unit + vent         (Newsstand)
--                     parapet  four parapet walls + brass coping      (Grocer, Clothes, Cinema)
--                     pitched  four tapering shingle tiers + ridge    (Bakery, Butcher)
--                     awning   flat roof, the canopy is the identity  (Cafe, Diner, Bar)
--                     mansard  two steep shingle tiers + dormers      (Book Store, Theatre)
--                     tower    three setback crowns + brass spire     (Hotel)
--   * Sign          a Neon board over the shopfront (marquee-sized for Cinema / Theatre) on a
--                   mounted frame, plus BRASS accents throughout (door frame, sill, ridge, coping).
--   * Fascia        the NAME board between the shopfront head and the Neon sign: cream capitals on
--                   a brick or brass board with brass rails, 5.6 x 1.05 studs (readable at 15..25
--                   studs). The plan carries the text, the drawer builds the SurfaceGui.
--   * Identity      the CONSTANT layer on top of the fascia: an accent band in the archetype's
--                   GAME_SPEC §7 accent colour, and ONE small signature marker (<= 1.2 studs) in a
--                   brass plate standing on that band, centered over the fascia. The marker's
--                   SILHOUETTE (ring / cube / wedge / sphere / diamond / chevron) is the archetype's
--                   learnable mark; the Neon sign is then mounted above it. Every instance of an
--                   archetype wears the same band colour and the same mark — that is the recognition
--                   contract — while the seed keeps varying height, hue, window pattern, door
--                   position and the blade sign on top of it.
--   * Blade         the cross-street board a block-corner shop hangs on its side wall, name on
--                   both faces; only on intersection-adjacent slabs.
--   * Signature     per-archetype detail: the oven chimney through the Bakery/Butcher roof, and a
--                   Neon rooftop board for the night trade (Diner, Bar, Cinema).
--
-- Palettes: GAME_SPEC §7 / ADR-014 — cream #F2E8D5, slate #4A5568, brick #B5482F, brass #D9A441,
-- canal teal #2E8B8B, park green #5A8F4C, glass tint #D9E8F2, warm lamp #FFD696 (night glow).
-- Materials are Roblox Enum.Material NAMES (the plan stays engine-free): Plaster / Concrete / Brick
-- walls, RoofShingles / Slate roofs, Glass windows, Neon signs, Metal + Fabric trim, WoodPlanks door.
--
-- SEEDED VARIATION (GAME_SPEC §7 "per-instance seeded variation", LTY-23 AC1): every plan derives
-- one 0..99999 seed from (archetypeId, slabId) via hashId, and that seed drives
--   * hue jitter  ±4% per channel on walls / roof / seeded accent,
--   * height jitter ±25% around the archetype base height, clamped to 12..48 studs,
--   * window pattern (band / pair / trio) and the sign + awning STRIPE accent colour,
--   * ground-floor arrangement: where the shop door sits in the facade (left / centre / right), and
--     which side a kiosk counter takes — so three shops of one archetype differ at street level.
-- The IDENTITY layer above (fascia accent band + signature marker + awning scallop tint) is
-- deliberately NOT seeded: it is what makes two instances of one archetype recognisably the same
-- shop. tests/building_kit.spec.luau proves the two layers separately (identity constant across
-- slabs, variation different per slab) and proves city-wide uniqueness on the real 2,352-slab grid.
--
-- STREET ORIENTATION (round-02 critic gap #1: "every street pose shows blank walls"): a slab
-- touches roads on up to two block edges, so the kit no longer assumes the +Z face. facadeYaw()
-- picks the block edge nearest the slab (ties resolve to +Z, the kit's default front) and stamps
-- that angle on every part as `yaw`; the drawer turns each part about the part's own centre by it
-- AND rotates the part's offset from the slab centre by it (BuildingsSystem.createPart:
-- CFrame.new(centre) * CFrame.Angles(0, rad(yaw), 0) * CFrame.new(localOffset)). Positions stay in
-- the slab's frame, so the 8x8 invariant is checkable exactly as written and a spec can prove the
-- shopfront ends up facing the street with a fake layout.
--
-- SIGNAGE (round-02 critic gap #3: "signage unreadable/absent at street level"): every plan now
-- carries a fascia board over the shopfront (>= 5.6 x 1.05 studs, cream text on a brick or brass
-- board, brass rails top and bottom) plus, on the ~8% of slabs that sit on a block corner
-- (intersection-adjacent), a blade board on the cross-street side wall read from both directions.
-- The plan only positions the boards and describes the text (`label`, the same shape WorldGenPlan
-- labels parts with); the engine drawer builds the SurfaceGui — the kit stays engine-free.
--
-- FACADE DEPTH: ground-floor glass and every upper window are recessed WINDOW_REVEAL (0.3) studs
-- behind their sill/head bars, so the facade reads as a wall with openings instead of a decal.
--
-- planFor(archetypeId, seed, opts) is the seed-driven entry point the V2 world builder calls for
-- ambience shops and landmarks: same geometry, but centred on the origin (the caller re-anchors it
-- on a slab) and with the body height clamped to opts.maxStuds (floors recomputed to fit). Unknown
-- ids never throw — they get the generic low-rise shopfront — so a design id the Catalog has not
-- grown yet (a florist) still builds a real building.
-- Wall material follows the wall colour (cream → plaster, slate → concrete) with a seed-picked
-- painted-brick variant, so neighbouring shops do not share a surface.
-- Same (archetype, slab) always yields the identical plan; two slabs practically never match.
--
-- GEOMETRY INVARIANT: no part may leave the 8x8 slab. plan() enforces |dx|,|dz| <= 4 and errors
-- otherwise (a kit bug must be loud, not a building hanging over a road).
--
-- fillerSpec(seed) is the decorative-filler variant of the same table: the V2 world builder (WorldGen)
-- uses it per slab so empty plots read as a dense stylized city instead of 2,352 flat pads. That
-- signature is a cross-piece contract — keep it stable.

export type Rgb = {
	r: number,
	g: number,
	b: number,
}

--- ROUND-08 SIGNAGE: the name a shop shouts at the street — a BillboardGui hung in the air over the
--- physical fascia board. A painted SurfaceGui dies at 15..25 studs once a capture is compressed
--- (four rounds of OCR/VLM evidence: zero readable signs anywhere), whereas a BillboardGui draws its
--- text at SCREEN resolution whatever the distance — that is the whole reason a name survives.
--- The kit stays engine-free: it carries the text and the stud extents, the drawer builds the Gui.
export type BillboardSpec = {
	text: string,
	-- Width / height in STUDS. A BillboardGui's Size scale components ARE stud extents, so a 6 x 1.5
	-- sign is world-proportional and its label still renders at screen resolution.
	sizeX: number,
	sizeY: number,
	-- Studs above the board this sign hangs over (StudsOffset.Y), clear of the fascia and its band.
	offsetY: number,
	-- Studs at which the engine stops drawing it (BillboardGui.MaxDistance).
	maxDistance: number,
	-- Text ink. Absent means the drawer's white shop ink.
	ink: Rgb?,
	-- Backing plate colour (dark, so white caps have contrast against any wall behind them).
	backing: Rgb?,
	-- Backing opacity as BackgroundTransparency: 0 = solid, 1 = invisible.
	backingAlpha: number?,
}

--- Text the engine drawer paints onto a board (mirrors WorldGenPlan.LabelSpec so the same drawer
--- habits work in both halves). The kit only says WHAT to write and WHERE; SurfaceGuis are engine
--- objects and are never created here.
export type LabelSpec = {
	text: string,
	-- Which face(s) carry the text: "Back" (the +Z street face — the default for a fascia board),
	-- "Front", "Both" (front and back, a plate read from either side), "Top" (lying flat) or
	-- "Sides" (both ±X faces of a blade projecting from a side wall).
	face: string?,
	-- Text ink. Absent means the drawer's cream street ink.
	ink: Rgb?,
	-- SurfaceGui resolution. Absent means the drawer's default.
	pixelsPerStud: number?,
}

--- One part to create, positioned by CENTRE. Sizes are full sizes, not half-extents.
--- `tags` tables are shared read-only constants: consumers may iterate, never mutate.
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
	-- Rotation about the world Y axis in degrees, applied by the drawer about the part's own centre.
	-- The positions are ALREADY rotated around the slab centre (see the header), so this only turns
	-- the part itself; 0/90/180/270 are the only values a plan produces.
	yaw: number?,
	-- Roblox Enum.PartType NAME ("Block" / "Ball" / "Cylinder"). Absent means a Block. Only the
	-- identity marker asks for anything else (a sphere mark), so a drawer that ignores this field
	-- still draws a building — it just squares off the ball.
	shape: string?,
	-- Rotation about the part's own Z axis in degrees, applied after `yaw` (so it stays in the
	-- facade's plane). The diamond and chevron marks are boxes raked in that plane.
	roll: number?,
	-- Text the drawer paints on this part's labelled face (fascia board, blade board, Neon board).
	label: LabelSpec?,
	-- ROUND-08: the screen-resolution name sign hung over this part (the fascia board). The board's
	-- SurfaceGui is still painted — this is the readable layer ADDED on top of it.
	billboard: BillboardSpec?,
	-- ROUND-08 second layer: the SAME name, hung above the ROOFLINE. A BillboardGui faces the camera,
	-- so a roof-level tag names a shop from every azimuth — including from behind, which is exactly
	-- the direction the canonical street pose views its nearest shops from (see the ROOF TAG block
	-- below). Anchored on the fascia board part too, at a much larger StudsOffset.Y.
	roofTag: BillboardSpec?,
}

--- The slice of Catalog.Archetype a building needs (Catalog.Archetype is a superset).
export type ArchetypeView = {
	id: string,
	name: string,
	-- Trading window: "day", "night" or "all". Night-trading venues ("night"/"all") get
	-- terracotta roofs and lit brass/brick accents.
	window: string,
}

export type PlanMeta = {
	-- Body height in studs, already height-jittered, clamped to 12..48 and to opts.maxStuds.
	height: number,
	footprint: number,
	-- Roof family the plan drew: flat / parapet / pitched / awning / mansard / tower.
	roofShape: string,
	-- Window row variant: band / pair / trio.
	windowPattern: string,
	-- Upper storeys above the ground floor (0 for a single-storey building).
	floors: number,
	-- World y of the highest part of the silhouette (body + roof crown).
	topY: number,
	-- Facade direction the whole part list was rotated by: 0 (+Z) / 90 (+X) / 180 (-Z) / 270 (-X).
	yaw: number,
	-- True when the slab sits on a block corner, so the plan drew a cross-street blade board.
	bladeSign: boolean,
	-- Seeded ground-floor door offset from the facade centre (-0.75 / 0 / +0.75).
	doorOffset: number,
	-- The archetype's CONSTANT signature mark (ring / cube / wedge / sphere / diamond / chevron).
	-- The drawer stores it as a model attribute so QA reads it instead of parsing part names.
	marker: string,
	-- The archetype's constant identity accent (fascia band + marker colour, a §7 palette colour).
	identityAccent: Rgb,
}

--- Optional arguments for planFor. Every field is optional: the world builder only passes maxStuds
--- (and the slab id, so the kit can decide intersection adjacency itself).
export type PlanOptions = {
	-- Height ceiling in studs. Floors are recomputed so the building fits under it.
	maxStuds: number?,
	-- Slab the building will stand on. Used only to decide the blade-sign flag.
	slabId: string?,
	-- Explicit facade yaw, when the caller already knows the street direction.
	yaw: number?,
	-- Explicit blade-sign decision (the engine half computes it from the block bounds).
	bladeSign: boolean?,
}

export type Plan = {
	parts: { PartSpec },
	meta: PlanMeta,
}

--- The slice of CityLogic this module needs. Structural on purpose: the real CityLogic is
--- assignable as-is, and a spec can drive the builder with a fake layout.
export type CityLayout = {
	slabCenterWorld: (slab: string) -> (number, number),
	-- Block-local position of a slab, i.e. `CityLogic.parseSlabId` (row, col, x, y). An id it cannot
	-- parse keeps the kit's +Z front, so the facade direction degrades instead of erroring.
	parseSlabId: (slab: string) -> (number?, number?, number?, number?),
	-- Slabs per block edge, i.e. `CityLogic.SLABS_PER_SIDE` (the block bounds the facade measures to).
	SLABS_PER_SIDE: number,
}

--- Everything the per-instance seed decides (see the header).
export type Variation = {
	heightStuds: number,
	hueFactor: number,
	roofShape: string,
	windowPattern: string,
	accentColor: Rgb,
	-- Seeded ground-floor arrangement: door offset along the facade, kiosk counter side, board colour.
	doorOffset: number,
	counterSide: number,
	boardColor: Rgb,
}

--- The decorative filler block the V2 world builder draws on an unsold slab.
export type FillerSpec = {
	heightStuds: number,
	wallColor: Rgb,
	roofColor: Rgb,
	roofShape: string,
	windowPattern: string,
}

local BUILDING_TAG = "Building"
local DOOR_TAG = "Door"
local SIGN_TAG = "Sign"
local WINDOW_TAG = "Window"
local ACCENT_TAG = "Accent"
local ROOF_TAG = "Roof"
-- The constant identity layer: the fascia band, the marker's brass frame and the marker itself.
-- Tagged separately so a QA pass (or a future cosmetics skin) can find the identity parts without
-- parsing names.
local IDENTITY_TAG = "Identity"
local MARKER_TAG = "Marker"

local BODY_TAGS: { string } = { BUILDING_TAG }
local DOOR_TAGS: { string } = { BUILDING_TAG, DOOR_TAG }
local DOOR_WINDOW_TAGS: { string } = { BUILDING_TAG, DOOR_TAG, WINDOW_TAG }
local SIGN_TAGS: { string } = { BUILDING_TAG, SIGN_TAG }
local WINDOW_TAGS: { string } = { BUILDING_TAG, WINDOW_TAG }
local ACCENT_TAGS: { string } = { BUILDING_TAG, ACCENT_TAG }
local ROOF_TAGS: { string } = { BUILDING_TAG, ROOF_TAG }
local IDENTITY_TAGS: { string } = { BUILDING_TAG, ACCENT_TAG, IDENTITY_TAG }
local MARKER_TAGS: { string } = { BUILDING_TAG, ACCENT_TAG, IDENTITY_TAG, MARKER_TAG }

-- Slab top face: WorldGenPlan makes every slab 8x8x1 with its centre at y = 0.5.
local SLAB_TOP_Y = 1
local FOOTPRINT = 8
local HALF_FOOTPRINT = FOOTPRINT / 2
-- The body is 7x7 so a one-stud kerb of slab shows on every side; FACADE_Z is the front plane.
local BODY_SIZE = 7
local HALF_BODY = BODY_SIZE / 2
local FACADE_Z = HALF_BODY

-- Height band (§7): a shopfront at 12 exceeds nothing, the Hotel caps at 48.
local MIN_HEIGHT = 12
local MAX_HEIGHT = 48

-- Storeys: ground floor 6.4 studs (a 5-stud door plus the shopfront head and the awning), and
-- every upper storey at least FLOOR_HEIGHT tall — a storey that short could not hold the window
-- row once it is clamped clear of the sign board.
local GROUND_FLOOR_HEIGHT = 6.4
local FLOOR_HEIGHT = 4.8
local MIN_UPPER_FLOOR_FRACTION = 0.75

-- Facade depth: the glass of the shopfront and of every upper window sits this far BEHIND the front
-- face of its sill/head bars, so a street camera sees openings in a wall instead of flat decals.
local WINDOW_REVEAL = 0.3
-- Bar plane: the sill/head/jamb bars stand this far proud of the wall face, and the glass of an
-- upper window sits WINDOW_REVEAL behind their front face (the reveal is computed at the use site,
-- because it depends on the window's own depth).
local WINDOW_BAR_Z = 0.31
local WINDOW_BAR_DEPTH = 0.3
local HEAD_BAR_HEIGHT = 0.18

local CORNICE_SIZE = 7.56
local CORNICE_HEIGHT = 0.34

local BAND_SIZE = 7.24
local BAND_HEIGHT = 0.2

-- Ground floor: door, frame, shopfront glass.
local DOOR_WIDTH = 2.6
local DOOR_HEIGHT = 5
local DOOR_DEPTH = 0.24
local DOOR_FRAME = 0.18
local DOOR_FRAME_HEIGHT = 5.2
local DOOR_FRAME_DEPTH = 0.34
local DOOR_LINTEL_HEIGHT = 0.22
local HANDLE_SIZE: { number } = { 0.14, 0.5, 0.12 }

local PANE_HEIGHT = 3.85
local PANE_BOTTOM = 1.35
local PANE_DEPTH = 0.3
local PANE_OUTER = 3.3
local SILL_HEIGHT = 0.2
local TRANSOM_HEIGHT = 0.24
-- How far a sill/head bar overhangs its pane on each side.
local BAR_OVERHANG = 0.16
local PILASTER_SIZE = 0.32
local PILASTER_HEIGHT = 5.3
-- Ground-floor glass plane: the pane's front face sits WINDOW_REVEAL behind the shopfront bars.
local SHOP_BAR_Z = 0.25
local SHOP_BAR_DEPTH = 0.3
local SHOP_GLASS_Z = SHOP_BAR_Z + SHOP_BAR_DEPTH / 2 - WINDOW_REVEAL - PANE_DEPTH / 2
-- A pane narrower than this stops reading as a window, so a seeded door shift that would squeeze
-- one below it is not applied to that pane (it is simply omitted).
local MIN_PANE_WIDTH = 1
-- Seeded ground-floor arrangements: door left / centred / right on the facade.
local DOOR_SHIFTS: { number } = { -0.75, 0, 0.75 }

-- Upper floors: one window row per storey, plus one window on each side wall.
local UPPER_WINDOW_HEIGHT = 1.7
local UPPER_WINDOW_DEPTH = 0.26
local SIDE_WINDOW_DEPTH = 3.4

-- Awning: five alternating fabric stripes just under the ground-floor head.
local AWNING_STRIPES = 5
local AWNING_SPAN = 6.9
local AWNING_DEPTH = 0.44
local AWNING_Z = FACADE_Z + 0.24
local AWNING_HEIGHT = 0.2
-- Canopy centre above the slab top: over the shopfront head bars, under the ground-floor band.
local AWNING_RISE = 5.7

-- Roof families.
local ROOF_SLAB = 7.34
local ROOF_SLAB_HEIGHT = 0.5
local PARAPET_SPAN = 7.4
local PARAPET_THICK = 0.3
local PARAPET_Z = 3.55
local PARAPET_HEIGHT = 1.1

-- Sign: mounted above the ground floor, marquee-sized for the two big venues. Its rise is unchanged
-- from the pre-identity kit (the first window row and the next floor's string course are already only
-- just clear of it), so the identity mark takes its room from the FASCIA instead (see below).
local SIGN_WIDTH = 4.2
local SIGN_HEIGHT = 1.2
local MARQUEE_WIDTH = 6.4
local MARQUEE_HEIGHT = 1.6
local SIGN_RISE = 1.5
local SIGN_FRAME_LIP = 0.4
-- The board and its frame are mounted PROUD of the facade (past the string courses and window
-- panes), so a sign can sit anywhere vertically without cutting the wall detail.
local SIGN_FRAME_Z = FACADE_Z + 0.2
local SIGN_FRAME_DEPTH = 0.16
local SIGN_Z = FACADE_Z + 0.34
local SIGN_DEPTH = 0.24

-- Fascia board (round-02 critic gap #3): the shop's NAME board, hung on the facade between the
-- shopfront head and the Neon sign. >= 5.6 x 1.05 studs so the text stays readable from 15..25
-- studs away; cream ink on a brick or brass board with a brass rail over and under it.
--
-- LTY-23 identity extension: the board now sits directly on the shopfront head (it used to float a
-- stud higher), which buys the vertical space for the accent band and the signature marker above it.
-- That stack is the CONSTANT layer: every instance of an archetype wears the same accent band and the
-- same mark, while the seed still varies height, hue, window pattern, door position and blade sign.
local FASCIA_WIDTH = 5.6
local FASCIA_HEIGHT = 1.05
local FASCIA_DEPTH = 0.28
local FASCIA_Z = FACADE_Z + 0.14
local FASCIA_RAIL_HEIGHT = 0.1
-- Height of the fascia board's lower edge above the slab top: it now sits on the shopfront head
-- (above the shopfront transom, which ends at 6.68, and just over the awning canopy at 6.8), which is
-- what frees the bay the accent band and the signature mark stand in.
local FASCIA_BOTTOM_RISE = 5.82
-- Gap between the fascia top and the underside of the Neon sign frame (the pre-identity constant).
local FASCIA_GAP = 0.04

-- The accent band: a full-width stripe in the archetype identity colour, sitting on top of the
-- fascia board — the constant colour cue a player learns (brick = oven trade, teal = goods...).
local FASCIA_BAND_HEIGHT = 0.16
local FASCIA_BAND_WIDTH = 6.2
local FASCIA_BAND_GAP = 0.03
local FASCIA_BAND_DEPTH = 0.2

-- The signature marker: ONE mark standing on the band, centered over the fascia, inside a brass
-- plate. Its bay is what the lowered fascia freed under the Neon sign (~0.65 studs), so it is small
-- on purpose: an emblem, not a sculpture. MARKER_MAX is the hard cap the design allows.
local MARKER_MAX = 1.2
local MARKER_MIN = 0.5
-- The mark may tuck under the Neon board's brass frame lip (it is mounted against the sign), but it
-- never touches the board itself: the board's bottom edge is the hard ceiling for the bay.
local MARKER_BOARD_CLEARANCE = 0.03
-- Marker depth: the body is 7x7 inside an 8x8 slab, so only the 0.5 studs between the wall face and
-- the slab edge are free for anything mounted proud of the facade (the budget the fascia board and
-- the Neon sign already spend). The mark is therefore a badge: its SILHOUETTE in the facade plane
-- carries the identity, and it never reaches past the slab edge.
local MARKER_FRAME_LIP = 0.1
local MARKER_FRAME_DEPTH = 0.08
local MARKER_DEPTH = 0.4
local MARKER_DEPTH_ON_BOARD = 0.2
-- SurfaceGui resolution of a shop board: 50 px per stud renders a 5.6 x 1.05 stud fascia crisply
-- (and stays inside the engine's texture limit), so the name reads from 15..25 studs away.
local LABEL_PIXELS_PER_STUD = 50
-- planFor() has no district argument, so it builds in the mid-prestige palette (cream wall, slate
-- trim): the cheapest half of the city reads that way, and it keeps NPC shops off the brass trim
-- that marks an ★4+ player business.
local PLAN_FOR_STARS = 3
-- Archetype id used when a caller hands planFor something that is not a usable string.
local DEFAULT_ID = "Shop"

-- ROUND-08 SIGNAGE — the name technology change.
-- Rounds 05-08 of critic evidence agree on one thing: a SurfaceGui painted on a 5.6 x 1.05 stud
-- fascia is legible to its author and to nobody after a screenshot is compressed. OCR and three
-- VLMs read ZERO shop signs in every street pose at 15..25 studs, while the very same frames read
-- awnings and two-band walls correctly. The fix is not a bigger SurfaceGui; it is a different
-- renderer: a BillboardGui is a camera-facing quad whose TextLabel is rasterised at SCREEN
-- resolution, so the glyphs never resample no matter how far the board is or how hard the capture
-- is compressed. Size's SCALE components are stud extents, so the sign stays world-proportional
-- (6 x 1.5 studs) and still fills the frame the way a painted board would.
-- The physical board stays: that is what a player walks up to. The BillboardGui hangs over it as
-- the shouting layer, and both carry the same string.
local BILLBOARD_INK: Rgb = { r = 255, g = 255, b = 255 } -- white caps: maximum contrast per §7
local BILLBOARD_BACKING: Rgb = { r = 74, g = 85, b = 104 } -- slate #4A5568 plate behind the caps
local BILLBOARD_SIZE_X = 6 -- studs wide: fills the 7-stud facade without reaching the 8x8 edge
local BILLBOARD_SIZE_Y = 1.5 -- studs tall: ~1.1-stud caps (~34 px at 25 studs on a 1690x1080 frame)
local BILLBOARD_OFFSET_Y = 2 -- studs above the fascia board's centre (the FLOOR: see below)
local BILLBOARD_MAX_DISTANCE = 150 -- studs: past this a name is a shape, not a pixel, anyway
local BILLBOARD_BACKING_ALPHA = 0.15 -- BackgroundTransparency: readable plate, wall still visible

-- WHERE THE TAG ACTUALLY HANGS (round-08: why the offset is not the constant 2).
-- A BillboardGui draws a camera-facing quad whose text is rasterised at SCREEN resolution, but with
-- AlwaysOnTop = false it is still depth-tested, so a tag is only readable while nothing stands
-- between it and the camera. Two things do:
--   * the shop's own Neon sign board, which sits one bay ABOVE the fascia — exactly where a 2-stud
--     lift lands (fascia centre 7.3 -> tag 9.3, Neon board 8.9..10.1), so a constant-2 tag is
--     half-swallowed by the shop's own sign;
--   * from the canonical street camera (36,13,36 -> 0,7,0) the shop's own MASS: that camera stands
--     INSIDE block B11 looking at its north-west corner, so the shops nearest to it face away and
--     their fascia boards sit on the far side of their roofs.
-- So every business carries TWO screen-resolution tags, both anchored on the fascia board part:
--   * `billboard` — clears the Neon board (lift computed per plan from the sign's top edge, never
--                    under BILLBOARD_OFFSET_Y): the physical board's shouting layer.
--   * `roofTag`   — clears the whole SILHOUETTE (roof crowns and spire included), so no part of the
--                    building can occlude it from a street camera at any azimuth. This is the layer
--                    an OCR pass reads, and the one that survives capture compression at 20..40
--                    studs because the glyphs are never resampled.
local BILLBOARD_SIGN_GAP = 0.18 -- studs between the Neon board's top frame edge and the tag's bottom
local ROOF_TAG_SIZE_X = 5 -- smaller than the fascia tag: a roof board, not a second facade sign
local ROOF_TAG_SIZE_Y = 1.25
local ROOF_TAG_LIFT = 1.5 -- studs from the silhouette's highest point to the tag's bottom edge
local ROOF_TAG_BACKING_ALPHA = 0.3 -- BackgroundTransparency: a lighter plate, it stands in open sky

-- Blade board: the cross-street sign a corner shop hangs on its side wall. Two faces (±X) so the
-- name reads from both directions of the cross street.
local BLADE_HEIGHT = 1
local BLADE_LENGTH = 2.6
local BLADE_THICK = 0.22
-- Centre of the blade on the side wall plane (proud of the wall, inside the 8x8 slab).
local BLADE_X = HALF_BODY + 0.16
local BLADE_LIFT = 4.4
-- How far toward the street corner the blade hangs (its centre along the side wall).
local BLADE_Z = 1.9
local BLADE_FRAME_LIP = 0.16

-- Per-instance variation.
local HUE_STEPS = 9
local HUE_STEP = 0.01
-- Height jitter: ±25% around the archetype base in 5% steps (11 buckets centred on 1.0).
local HEIGHT_STEPS = 11
local HEIGHT_STEP = 0.05
local HASH_MODULUS = 100000
local HASH_MULTIPLIER = 31

-- Default block edge length, matching CityLogic.SLABS_PER_SIDE (the layout may report its own).
local DEFAULT_SLABS_PER_SIDE = 7

-- Filler band: the decorative blocks stay lower than a real business (§7 12–48 is for businesses).
local FILLER_MIN_HEIGHT = 8
local FILLER_HEIGHT_SPREAD = 13

-- Height in studs per archetype (§7: 12–48 studs by archetype). Anything unknown is a low
-- single-storey shopfront rather than an error: the build must never fail on content drift.
-- The ambience family (Cafe/Newsstand/Florist/Barbershop/BookStore/Deli — the ids WorldGenPlan
-- sprinkles over the plots) is in the table too, so a low-rise NPC shop gets a real identity.
local HEIGHTS: { [string]: number } = {
	Bakery = 14,
	Grocer = 14,
	Cafe = 14,
	Newsstand = 14,
	Butcher = 14,
	BookStore = 14,
	Florist = 14,
	Barbershop = 14,
	Deli = 14,
	Fishmonger = 14,
	Tailor = 14,
	Pottery = 14,
	Diner = 20,
	Bar = 20,
	ClothesStore = 20,
	Cinema = 32,
	Theatre = 40,
	Hotel = 48,
}
local DEFAULT_HEIGHT = 14

-- Display names for the fascia/blade board. plan() takes the name from the Catalog row (its name is
-- authoritative); planFor only gets an id, so it reads this table and falls back to the id itself.
local DISPLAY_NAMES: { [string]: string } = {
	Bakery = "BAKERY",
	Grocer = "GROCER",
	Cafe = "CAFE",
	Newsstand = "NEWSSTAND",
	Butcher = "BUTCHER",
	BookStore = "BOOK STORE",
	Florist = "FLORIST",
	Barbershop = "BARBERSHOP",
	Deli = "DELI",
	Fishmonger = "FISHMONGER",
	Tailor = "TAILOR",
	Pottery = "POTTERY",
	Diner = "DINER",
	Bar = "BAR",
	ClothesStore = "CLOTHES STORE",
	Cinema = "CINEMA",
	Theatre = "THEATRE",
	Hotel = "HOTEL",
}

-- GAME_SPEC §7 / ADR-014.
local CREAM: Rgb = { r = 242, g = 232, b = 213 } -- #F2E8D5
local SLATE: Rgb = { r = 74, g = 85, b = 104 } -- #4A5568
local BRICK: Rgb = { r = 181, g = 72, b = 47 } -- #B5482F
local BRASS: Rgb = { r = 217, g = 164, b = 65 } -- #D9A441
local CANAL_TEAL: Rgb = { r = 46, g = 139, b = 139 } -- #2E8B8B
local PARK_GREEN: Rgb = { r = 90, g = 143, b = 76 } -- #5A8F4C
local GLASS_TINT: Rgb = { r = 217, g = 232, b = 242 } -- #D9E8F2
-- Night window glow: warm amber, one step off brass so the lit shopfronts read as one city.
local LAMP_GLOW: Rgb = { r = 255, g = 214, b = 150 } -- #FFD696

-- Sign + awning accents: shopfronts are painted, night venues are lit (per §7's warm palette).
local DAY_ACCENTS: { Rgb } = { CANAL_TEAL, PARK_GREEN, BRASS }
local NIGHT_ACCENTS: { Rgb } = { BRASS, BRICK, CANAL_TEAL }

-- Wall material by wall colour: cream plaster, slate concrete, and painted brick on cheap plots.
local PLASTER = "Plaster"
local CONCRETE = "Concrete"
local PAINTED_BRICK = "Brick"

-- Filler walls: muted variants of the palette, so a street of fillers still reads as Leon's city.
local FILLER_WALLS: { Rgb } = {
	{ r = 242, g = 232, b = 213 }, -- cream
	{ r = 227, g = 216, b = 195 },
	{ r = 250, g = 242, b = 226 },
	{ r = 74, g = 85, b = 104 }, -- slate
	{ r = 92, g = 104, b = 124 },
	{ r = 181, g = 72, b = 47 }, -- brick
}
local FILLER_ROOFS: { Rgb } = { SLATE, BRICK, { r = 84, g = 96, b = 116 } }
-- Filler roofs stay to shapes WorldGen can draw from boxes alone (no crowns, no awnings).
local FILLER_ROOF_SHAPES: { string } = { "flat", "parapet", "pitched", "mansard" }

local WINDOW_PATTERNS: { string } = { "band", "pair", "trio" }

-- The six signature marks the kit can draw (the silhouette half of an archetype's identity).
local MARKERS: { string } = { "ring", "cube", "wedge", "sphere", "diamond", "chevron" }

-- Prestige from which walls are slated and trim is brass (§7 "Uptown slate").
local SLATE_STARS = 4

--- One archetype's building identity: the CONSTANT visual layer (never seed-dependent). Which roof
--- family, which ground-floor style, whether it wears a shopfront awning or a marquee sign, plus the
--- two fields a player learns to read at a glance: the accent colour of the fascia band and the
--- signature mark mounted above it. Content, not geometry. `tone` mirrors Catalog's `window` column
--- (night venues paint brass/brick and take a terracotta roof); the kit keeps its own copy because it
--- must stay require-free, and tests/building_kit.spec.luau cross-checks the copy against
--- Catalog.identity() — accent, marker, ground style and roof family — so it cannot drift silently.
type Identity = {
	roofShape: string,
	-- "shopfront" (glass panes) | "stall" (kiosk counter) | "lobby" (glazed portal).
	ground: string,
	awning: boolean,
	marquee: boolean,
	-- "day" (shopfront paint) | "night" (lit venue: brass/brick accents, terracotta roof).
	tone: string,
	-- Oven stack through the pitched roof (the two baker-family shops).
	chimney: boolean,
	-- Neon board on the roofline: the night trade's skyline cue.
	roofSign: boolean,
	-- The identity accent: fascia band + marker colour, a GAME_SPEC §7 palette colour. Constant per
	-- archetype (the SEEDED accent on the Neon sign and awning stripes is the random layer).
	accent: Rgb,
	-- The signature mark above the fascia: ring / cube / wedge / sphere / diamond / chevron.
	marker: string,
}

local IDENTITIES: { [string]: Identity } = {
	Bakery = {
		accent = BRICK,
		marker = "sphere",
		roofShape = "pitched",
		ground = "shopfront",
		awning = true,
		marquee = false,
		tone = "day",
		chimney = true,
		roofSign = false,
	},
	Grocer = {
		accent = CANAL_TEAL,
		marker = "diamond",
		roofShape = "parapet",
		ground = "shopfront",
		awning = false,
		marquee = false,
		tone = "day",
		chimney = false,
		roofSign = false,
	},
	Cafe = {
		accent = PARK_GREEN,
		marker = "ring",
		roofShape = "awning",
		ground = "shopfront",
		awning = true,
		marquee = false,
		tone = "day",
		chimney = false,
		roofSign = false,
	},
	Butcher = {
		accent = BRICK,
		marker = "wedge",
		roofShape = "pitched",
		ground = "shopfront",
		awning = false,
		marquee = false,
		tone = "day",
		chimney = true,
		roofSign = false,
	},
	Newsstand = {
		accent = CANAL_TEAL,
		marker = "wedge",
		roofShape = "flat",
		ground = "stall",
		awning = false,
		marquee = false,
		tone = "day",
		chimney = false,
		roofSign = false,
	},
	Florist = {
		accent = PARK_GREEN,
		marker = "sphere",
		roofShape = "awning",
		ground = "stall",
		awning = true,
		marquee = false,
		tone = "day",
		chimney = false,
		roofSign = false,
	},
	Barbershop = {
		accent = SLATE,
		marker = "chevron",
		roofShape = "parapet",
		ground = "shopfront",
		awning = false,
		marquee = false,
		tone = "day",
		chimney = false,
		roofSign = false,
	},
	Deli = {
		accent = BRICK,
		marker = "cube",
		roofShape = "pitched",
		ground = "shopfront",
		awning = true,
		marquee = false,
		tone = "day",
		chimney = false,
		roofSign = false,
	},
	Diner = {
		accent = BRICK,
		marker = "chevron",
		roofShape = "awning",
		ground = "shopfront",
		awning = true,
		marquee = false,
		tone = "night",
		chimney = false,
		roofSign = true,
	},
	ClothesStore = {
		accent = SLATE,
		marker = "wedge",
		roofShape = "parapet",
		ground = "lobby",
		awning = false,
		marquee = false,
		tone = "day",
		chimney = false,
		roofSign = false,
	},
	BookStore = {
		accent = CANAL_TEAL,
		marker = "cube",
		roofShape = "mansard",
		ground = "shopfront",
		awning = false,
		marquee = false,
		tone = "day",
		chimney = false,
		roofSign = false,
	},
	Bar = {
		accent = BRASS,
		marker = "chevron",
		roofShape = "awning",
		ground = "shopfront",
		awning = true,
		marquee = false,
		tone = "night",
		chimney = false,
		roofSign = true,
	},
	Cinema = {
		accent = BRASS,
		marker = "diamond",
		roofShape = "parapet",
		ground = "lobby",
		awning = false,
		marquee = true,
		tone = "night",
		chimney = false,
		roofSign = true,
	},
	Theatre = {
		accent = BRASS,
		marker = "cube",
		roofShape = "mansard",
		ground = "lobby",
		awning = false,
		marquee = true,
		tone = "night",
		chimney = false,
		roofSign = false,
	},
	Hotel = {
		accent = BRASS,
		marker = "ring",
		roofShape = "tower",
		ground = "lobby",
		awning = false,
		marquee = false,
		tone = "night",
		chimney = false,
		roofSign = false,
	},
	-- Ambience-only street shops: the three WorldGenPlan names (Florist / Barbershop / Deli, above)
	-- plus three the ambience family can grow into. Their identities are already designed, so a
	-- content id added later builds a recognisable shop instead of a generic box.
	Fishmonger = {
		accent = CANAL_TEAL,
		marker = "ring",
		roofShape = "flat",
		ground = "stall",
		awning = false,
		marquee = false,
		tone = "day",
		chimney = false,
		roofSign = false,
	},
	Tailor = {
		accent = SLATE,
		marker = "sphere",
		roofShape = "mansard",
		ground = "shopfront",
		awning = false,
		marquee = false,
		tone = "day",
		chimney = false,
		roofSign = false,
	},
	Pottery = {
		accent = PARK_GREEN,
		marker = "diamond",
		roofShape = "awning",
		ground = "stall",
		awning = true,
		marquee = false,
		tone = "day",
		chimney = false,
		roofSign = false,
	},
}

local DEFAULT_IDENTITY: Identity = {
	roofShape = "flat",
	ground = "shopfront",
	awning = false,
	marquee = false,
	tone = "day",
	chimney = false,
	roofSign = false,
	-- A content id the kit has not met yet still gets a neutral, distinct identity: a slate cube.
	-- (Slate's three designed markers are wedge / chevron / sphere, so the fallback never imitates a
	-- real archetype.)
	accent = SLATE,
	marker = "cube",
}

--- One window pane in a row: offset from the facade centre and its width.
type Pane = {
	dx: number,
	width: number,
}

local PANE_ROWS: { [string]: { Pane } } = {
	band = { { dx = 0, width = 5.6 } },
	pair = { { dx = -1.5, width = 2.3 }, { dx = 1.5, width = 2.3 } },
	trio = { { dx = -2.3, width = 1.5 }, { dx = 0, width = 1.5 }, { dx = 2.3, width = 1.5 } },
}

--- Roof tiers per shape: each tier is a smaller box stacked on the one below (an axis-aligned
--- ziggurat reads as a stylized shingle roof from the tycoon camera, and needs no rotation).
type Tier = {
	size: number,
	height: number,
}

local PITCH_TIERS: { Tier } = {
	{ size = 7.5, height = 0.6 },
	{ size = 5.9, height = 0.55 },
	{ size = 4.3, height = 0.5 },
	{ size = 2.5, height = 0.45 },
}

local MANSARD_TIERS: { Tier } = {
	{ size = 7.2, height = 1.15 },
	{ size = 5.9, height = 1 },
	{ size = 4.6, height = 0.45 },
}

local TOWER_TIERS: { Tier } = {
	{ size = 6.2, height = 1.15 },
	{ size = 5, height = 1 },
	{ size = 3.7, height = 0.9 },
}

--- Everything a part placements needs: the slab centre plus the colours, sizes and variants the
--- seed and the district prestige decided.
type Ctx = {
	cx: number,
	cz: number,
	baseY: number,
	height: number,
	topY: number,
	floors: number,
	floorHeight: number,
	wall: Rgb,
	wallMaterial: string,
	roof: Rgb,
	roofMaterial: string,
	trim: Rgb,
	trimMaterial: string,
	accent: Rgb,
	pattern: string,
	-- The sign board over the shopfront, so the first window row can clear it.
	signY: number,
	signHalf: number,
	-- The name board hung under the Neon sign (fascia), and the text it carries.
	fasciaY: number,
	-- Centre of the accent band (the identity colour cue). nil when a squeezed plan had to drop it.
	bandY: number?,
	-- The archetype's constant identity: accent colour + signature mark, and where the mark sits.
	identityAccent: Rgb,
	marker: string,
	markerY: number,
	markerSize: number,
	-- True when the plan had no bay above the fascia (very squat building): the mark then hangs on
	-- the board's top front edge instead of standing on the band.
	markerOnBoard: boolean,
	name: string,
	board: Rgb,
	-- Seeded ground-floor arrangement: door offset along the facade, kiosk counter side (+1 / -1).
	doorOffset: number,
	counterSide: number,
	-- Local ±X side the blade board hangs on (nil when the slab is not intersection-adjacent).
	bladeSide: number?,
	-- Facade rotation the whole part list is turned by (degrees about Y).
	yaw: number,
}

type Placer = {
	parts: { PartSpec },
	cx: number,
	cz: number,
}

local BuildingKit = {}

BuildingKit.SLAB_TOP_Y = SLAB_TOP_Y
BuildingKit.FOOTPRINT = FOOTPRINT
BuildingKit.HALF_FOOTPRINT = HALF_FOOTPRINT
BuildingKit.DEFAULT_HEIGHT = DEFAULT_HEIGHT
BuildingKit.MIN_HEIGHT = MIN_HEIGHT
BuildingKit.MAX_HEIGHT = MAX_HEIGHT
BuildingKit.GLASS_TINT = GLASS_TINT
BuildingKit.LAMP_GLOW = LAMP_GLOW
BuildingKit.WINDOW_PATTERNS = WINDOW_PATTERNS
BuildingKit.MARKERS = MARKERS
BuildingKit.MARKER_MAX = MARKER_MAX
BuildingKit.MARKER_MIN = MARKER_MIN
BuildingKit.WINDOW_REVEAL = WINDOW_REVEAL
BuildingKit.CREAM = CREAM
BuildingKit.BRICK = BRICK
BuildingKit.BRASS = BRASS

-- ROUND-08 signage contract, exported so a spec can assert the numbers WITHOUT a live Instance.
BuildingKit.BILLBOARD = {
	-- Size in STUDS: the scale components of BillboardGui.Size are world extents, and the label's
	-- glyphs are still drawn at screen resolution whatever the distance.
	sizeX = BILLBOARD_SIZE_X,
	sizeY = BILLBOARD_SIZE_Y,
	-- The MINIMUM lift over the fascia board; the plan raises it when the Neon board is in the way.
	offsetY = BILLBOARD_OFFSET_Y,
	maxDistance = BILLBOARD_MAX_DISTANCE,
	backingAlpha = BILLBOARD_BACKING_ALPHA,
	ink = BILLBOARD_INK,
	backing = BILLBOARD_BACKING,
	signGap = BILLBOARD_SIGN_GAP,
}

-- ROUND-08 rooftop-tag contract (the layer no building can occlude).
BuildingKit.BILLBOARD_ROOF = {
	sizeX = ROOF_TAG_SIZE_X,
	sizeY = ROOF_TAG_SIZE_Y,
	lift = ROOF_TAG_LIFT,
	backingAlpha = ROOF_TAG_BACKING_ALPHA,
	maxDistance = BILLBOARD_MAX_DISTANCE,
	ink = BILLBOARD_INK,
	backing = BILLBOARD_BACKING,
}

--- The shout layer for one name, as plan data. Every plan that draws a fascia board (a placed
--- business AND an ambience NPC shop — they share buildFascia) calls this, so the street read can
--- never differ between a player's shop and the NPC shop next door. `offsetY` comes from the plan
--- (it depends on where that shop's Neon board sits); the default is the documented floor.
function BuildingKit.billboardFor(text: string, offsetY: number?): BillboardSpec
	return {
		text = text,
		sizeX = BILLBOARD_SIZE_X,
		sizeY = BILLBOARD_SIZE_Y,
		offsetY = if offsetY ~= nil then offsetY else BILLBOARD_OFFSET_Y,
		maxDistance = BILLBOARD_MAX_DISTANCE,
		ink = BILLBOARD_INK,
		backing = BILLBOARD_BACKING,
		backingAlpha = BILLBOARD_BACKING_ALPHA,
	}
end

--- The rooftop name tag (the always-visible layer). `offsetY` is measured from the fascia board's
--- centre, like the fascia tag — both hang on the same part, so a plan only carries one anchor.
function BuildingKit.roofTagFor(text: string, offsetY: number): BillboardSpec
	return {
		text = text,
		sizeX = ROOF_TAG_SIZE_X,
		sizeY = ROOF_TAG_SIZE_Y,
		offsetY = offsetY,
		maxDistance = BILLBOARD_MAX_DISTANCE,
		ink = BILLBOARD_INK,
		backing = BILLBOARD_BACKING,
		backingAlpha = ROOF_TAG_BACKING_ALPHA,
	}
end

local boundCity: CityLayout? = nil

--- Bind the layout module once (BuildingsSystem does it at boot) so later callers can call
--- plan() without carrying CityLogic around.
function BuildingKit.bind(city: CityLayout): ()
	boundCity = city
end

--- Tiny deterministic string hash: h = (h * 31 + byte) % 100000. Same string, same number, on
--- every platform — the only source of per-instance variation in the kit.
function BuildingKit.hashId(value: string): number
	local hash = 0
	for index = 1, #value do
		local byte = string.byte(value, index)
		hash = (hash * HASH_MULTIPLIER + byte) % HASH_MODULUS
	end
	return hash
end

--- The variation seed for one archetype on one slab: both inputs matter, so the same slab would
--- never look identical for two different businesses.
---
--- hashId is a byte-sum hash, so `B21:S12` and `B21:S13` differ by ONE. Feeding that straight into the
--- variation picks (each a `seed / divisor % count` slice) left neighbouring slabs on the same slice
--- most of the time: three bakeries in a row came out with one height, one wall shade and one door
--- position (round-03 gap: "no two instances may look identical" has to hold for NEIGHBOURS, which is
--- exactly where a weak seed shows). The avalanche below scatters a one-unit difference across all the
--- bits the picks read, while staying exact in doubles: every factor stays under 2^53.
local MIX_BITS = 0x100000000 -- 2^32: the seed space (the old 0..99999 space was too narrow)
local MIX_MULTIPLIER = 0x45D9F3B -- the lowbias32 constant: the standard 32-bit integer avalanche
local MIX_SHIFT = 16

--- 32-bit multiply, exactly. A plain `a * b` here would need 64 bits, which a double cannot hold, so
--- the high and low 16-bit halves are multiplied separately and recombined (each product stays under
--- 2^48, well inside the 2^53 a double represents exactly).
local function mul32(a: number, b: number): number
	local low16 = a % 65536
	local high16 = (a - low16) / 65536
	local low = low16 * b
	local high = (high16 * b) % 65536
	return (low + high * 65536) % MIX_BITS
end

--- Scatter a small integer across all 32 bits (xor-shift, multiply, three rounds). The variation picks
--- each read a different slice of the seed, so a weak mix made neighbours agree: with the raw
--- byte-sum hash, `B21:S14` and `B21:S24` differed by 31 and three bakeries in a row came out with
--- the same height, wall shade and door position.
local function scramble(value: number): number
	local x = math.floor(math.abs(value)) % MIX_BITS
	for round = 1, 3 do
		x = bit32.bxor(x, bit32.rshift(x, MIX_SHIFT))
		if round < 3 then
			x = mul32(x, MIX_MULTIPLIER)
		end
	end
	return x
end

--- The seed is a full 32-bit value: 100,000 was too narrow a space to promise that two archetypes on
--- one slab, or two slabs of one archetype, never land on the same seed (and the old byte-sum hash did
--- exactly that for neighbours).
function BuildingKit.seedFor(archetypeId: string, slabId: string): number
	-- Both halves enter separately, so two archetypes on one slab are as different as two slabs of one
	-- archetype, and the mix runs before the picks read it.
	local combined = BuildingKit.hashId(archetypeId) * HASH_MODULUS + BuildingKit.hashId(slabId)
	return scramble(combined)
end

--- Building height in studs for an archetype id (§7: 14 for shops up to 48 for the Hotel).
--- This is the BASE height; plan() jitters it by ±25% (clamped to 12..48).
function BuildingKit.heightFor(archetypeId: string): number
	return HEIGHTS[archetypeId] or DEFAULT_HEIGHT
end

--- The name printed on the fascia and blade boards for an archetype id, in CAPITALS. plan() prefers
--- the Catalog row's own name (authoritative); this is what planFor has to work from, and an
--- unknown id falls back to its own upper-cased id so a shelf space always reads as something.
function BuildingKit.displayName(archetypeId: string): string
	local known = DISPLAY_NAMES[archetypeId]
	if known ~= nil then
		return known
	end
	local upper = string.upper(archetypeId)
	if upper == "" then
		return "SHOP"
	end
	return upper
end

--- The exact cos/sin pair for a yaw in degrees. The four cardinal angles come back exact (0/1/-1), so
--- a rotated plan is bit-identical on every machine instead of picking up 6e-17 of trig noise.
local function rotationFor(yaw: number): (number, number)
	local normalized = ((yaw % 360) + 360) % 360
	if normalized == 0 then
		return 1, 0
	elseif normalized == 90 then
		return 0, 1
	elseif normalized == 180 then
		return -1, 0
	elseif normalized == 270 then
		return 0, -1
	end
	local radians = math.rad(normalized)
	return math.cos(radians), math.sin(radians)
end

--- Block-local (x, y) of a slab, 1..slabsPerSide, or nil when the layout cannot say. Mirrors what
--- CityLogic.parseSlabId returns; a fake layout in a spec only has to answer this one question.
local function slabIndex(slabId: string, layout: CityLayout): (number?, number?)
	local ok, _, _, x, y = pcall(layout.parseSlabId, slabId)
	if not ok then
		return nil, nil
	end
	if type(x) ~= "number" or type(y) ~= "number" then
		return nil, nil
	end
	return x, y
end

local function slabsPerSideOf(layout: CityLayout): number
	local side = layout.SLABS_PER_SIDE
	if type(side) ~= "number" or side < 1 then
		return DEFAULT_SLABS_PER_SIDE
	end
	return math.floor(side)
end

--- Facade yaw for a slab: 0 (+Z) / 90 (+X) / 180 (-Z) / 270 (-X), i.e. the block edge this slab sits
--- closest to — the street a shop on it would face. A block's roads run along its four edges, so the
--- distance to the edge is the slab's index from it. Ties resolve in the order south (+Z, the kit's
--- natural front), east, north, west, so an interior slab keeps facing +Z. A layout that cannot
--- report block-local positions gets yaw 0: the unrotated kit front.
function BuildingKit.facadeYaw(slabId: string, city: CityLayout?): number
	local layout = city or boundCity
	if layout == nil then
		return 0
	end
	local x, y = slabIndex(slabId, layout)
	if x == nil or y == nil then
		return 0
	end
	local side = slabsPerSideOf(layout)
	local best = side + 1 - y -- south (+Z)
	local yaw = 0
	if x < best then -- west (-X)
		best = x
		yaw = 270
	end
	if side + 1 - x < best then -- east (+X)
		best = side + 1 - x
		yaw = 90
	end
	if y < best then -- north (-Z)
		yaw = 180
	end
	return yaw
end

--- True when the slab sits on a block corner, i.e. two of its edges are streets. That is where the
--- kit hangs its cross-street blade board (a mid-block shop only has one street to be read from).
function BuildingKit.isIntersectionSlab(slabId: string, city: CityLayout?): boolean
	local layout = city or boundCity
	if layout == nil then
		return false
	end
	local x, y = slabIndex(slabId, layout)
	if x == nil or y == nil then
		return false
	end
	local side = slabsPerSideOf(layout)
	local onXEdge = x == 1 or x == side
	local onYEdge = y == 1 or y == side
	return onXEdge and onYEdge
end

--- World (x, z) direction the facade points at for a yaw: 0 south, 90 east, 180 north, 270 west.
--- (+Z is south because CityLogic maps the slab's block row onto world z.)
function BuildingKit.facingOf(yaw: number): string
	local normalized = ((yaw % 360) + 360) % 360
	if normalized == 90 then
		return "east"
	elseif normalized == 180 then
		return "north"
	elseif normalized == 270 then
		return "west"
	end
	return "south"
end

--- Wall colour for a district prestige: cream from ★1 to ★3, slate at ★4 and above.
function BuildingKit.wallColor(stars: number): Rgb
	if stars >= SLATE_STARS then
		return SLATE
	end
	return CREAM
end

--- The identity (roof family + ground style) of an archetype; unknown ids get the plain shopfront.
function BuildingKit.identityFor(archetypeId: string): Identity
	return IDENTITIES[archetypeId] or DEFAULT_IDENTITY
end

--- Upper storeys that fit above the ground floor for a body height (0 for a single storey).
function BuildingKit.floorsFor(height: number): number
	local spare = height - GROUND_FLOOR_HEIGHT
	if spare < FLOOR_HEIGHT * MIN_UPPER_FLOOR_FRACTION then
		return 0
	end
	-- Whole storeys only, so every one of them is at least FLOOR_HEIGHT tall (the surplus goes
	-- into taller storeys rather than into a short one with no room for its window row).
	return math.max(1, math.floor(spare / FLOOR_HEIGHT))
end

--- Deterministic 1..count pick from one integer slice of a seed. No RNG: the same seed and the
--- same divisor always pick the same entry, on every server and in every test run.
local function pick(seed: number, divisor: number, count: number): number
	local slice = math.floor(math.abs(seed) / divisor) % count
	return slice + 1
end

local function scaled(channel: number, factor: number): number
	return math.clamp(math.floor(channel * factor + 0.5), 0, 255)
end

--- The same colour with a deterministic hue/brightness shift (one factor per building).
local function shifted(color: Rgb, factor: number): Rgb
	return {
		r = scaled(color.r, factor),
		g = scaled(color.g, factor),
		b = scaled(color.b, factor),
	}
end

local function isNightVenue(window: string): boolean
	return window ~= "day"
end

--- The same colour tinted `amount` (0..1) toward another — used to derive the awning scallop from
--- the archetype identity accent, so the canopy edge still names the archetype while the stripes
--- keep the seeded accent (the random layer).
local function tinted(color: Rgb, toward: Rgb, amount: number): Rgb
	local function channel(a: number, b: number): number
		return math.clamp(math.floor(a + (b - a) * amount + 0.5), 0, 255)
	end
	return {
		r = channel(color.r, toward.r),
		g = channel(color.g, toward.g),
		b = channel(color.b, toward.b),
	}
end

--- Wall material: slate walls are concrete, cream walls are plaster, cheap plots get painted
--- brick (a second, seed-picked material so neighbours do not share a surface).
local function wallMaterialFor(color: Rgb, seed: number): string
	if color.r < 110 then
		return CONCRETE
	end
	return if pick(seed, 11, 3) == 1 then PAINTED_BRICK else PLASTER
end

local function roofMaterialFor(roofShape: string): string
	if roofShape == "pitched" or roofShape == "mansard" then
		return "RoofShingles"
	end
	return "Slate"
end

--- The per-instance variation for (archetypeId, seed): height, hue, window pattern, accent colour,
--- ground-floor arrangement. Pure, deterministic, and the only place the jitter ranges live.
function BuildingKit.variation(archetypeId: string, seed: number): Variation
	local base = BuildingKit.heightFor(archetypeId)
	-- ±25% in 5% steps (11 buckets centred on 1.0), then clamped into the §7 12..48 band.
	local centre = math.floor(HEIGHT_STEPS / 2) + 1
	local heightFactor = 1 + (pick(seed, HEIGHT_STEPS, HEIGHT_STEPS) - centre) * HEIGHT_STEP
	-- Heights land on a half-stud grid rather than a whole one: a 14-stud shopfront only has six whole
	-- studs of band (12..17.5 after the §7 floor), which made whole-stud rounding collapse the jitter
	-- into a handful of heights. Half studs keep every one of the eleven jitter buckets visible, which
	-- is what stops a street of one archetype from looking like one building repeated.
	local rawHeight = math.floor(base * heightFactor * 2 + 0.5) / 2
	local height = math.clamp(rawHeight, MIN_HEIGHT, MAX_HEIGHT)

	local identity = BuildingKit.identityFor(archetypeId)
	-- Night venues are painted brass/brick (they trade after dark); day shops teal/green/brass.
	local accents = if identity.tone == "night" then NIGHT_ACCENTS else DAY_ACCENTS

	return {
		heightStuds = height,
		-- ±4% per channel (9 buckets centred on 1.0).
		hueFactor = 1 + (pick(seed, 3, HUE_STEPS) - 5) * HUE_STEP,
		roofShape = identity.roofShape,
		windowPattern = WINDOW_PATTERNS[pick(seed, 97, #WINDOW_PATTERNS)],
		accentColor = accents[pick(seed, 29, #accents)],
		doorOffset = DOOR_SHIFTS[pick(seed, 5, #DOOR_SHIFTS)],
		counterSide = if pick(seed, 17, 2) == 1 then -1 else 1,
		-- The fascia board is the one surface that must NOT follow the shop's accent palette: a
		-- brick or brass board keeps the cream lettering legible at 15..25 studs (critic gap #3).
		boardColor = if pick(seed, 19, 2) == 1 then BRICK else BRASS,
	}
end

--- One part, given its centre as an offset from the slab centre plus an absolute world y.
--- One part, given its centre as an offset from the slab centre plus an absolute world y. `label`
--- (optional) is text the engine drawer paints on the part's labelled face.
local function emit(
	place: Placer,
	name: string,
	dx: number,
	y: number,
	dz: number,
	size: { number },
	color: Rgb,
	material: string,
	tags: { string },
	label: LabelSpec?,
	billboard: BillboardSpec?
): ()
	table.insert(place.parts, {
		name = name,
		x = place.cx + dx,
		y = y,
		z = place.cz + dz,
		sx = size[1],
		sy = size[2],
		sz = size[3],
		color = color,
		material = material,
		tags = tags,
		yaw = 0,
		label = label,
		billboard = billboard,
	})
end

--- Part-name suffix for a mirrored pair (-1 → L, 1 → R), so instance names stay readable.
local function sideName(side: number): string
	return if side < 0 then "L" else "R"
end

--- Body + the overhanging cornice that closes the wall (§7 stylized-realistic massing).
local function buildBody(place: Placer, ctx: Ctx): ()
	emit(
		place,
		"Body",
		0,
		ctx.baseY + ctx.height / 2,
		0,
		{ BODY_SIZE, ctx.height, BODY_SIZE },
		ctx.wall,
		ctx.wallMaterial,
		BODY_TAGS
	)
	emit(
		place,
		"Cornice",
		0,
		ctx.topY - CORNICE_HEIGHT / 2,
		0,
		{ CORNICE_SIZE, CORNICE_HEIGHT, CORNICE_SIZE },
		ctx.trim,
		ctx.trimMaterial,
		ACCENT_TAGS
	)
end

--- The brass shop door with its frame, lintel and handle. `dx` lets the kiosk ground style put the
--- door beside its counter. The part named "Door" carries the ProximityPrompt.
local function emitDoor(
	place: Placer,
	ctx: Ctx,
	dx: number,
	width: number,
	color: Rgb,
	material: string,
	tags: { string }
): ()
	local base = ctx.baseY
	emit(
		place,
		"Door",
		dx,
		base + DOOR_HEIGHT / 2,
		FACADE_Z + DOOR_DEPTH / 2,
		{ width, DOOR_HEIGHT, DOOR_DEPTH },
		color,
		material,
		tags
	)

	local postX = width / 2 + DOOR_FRAME / 2
	local postY = base + DOOR_FRAME_HEIGHT / 2
	local postZ = FACADE_Z + DOOR_FRAME_DEPTH / 2
	emit(
		place,
		"DoorFrameL",
		dx - postX,
		postY,
		postZ,
		{ DOOR_FRAME, DOOR_FRAME_HEIGHT, DOOR_FRAME_DEPTH },
		ctx.trim,
		ctx.trimMaterial,
		ACCENT_TAGS
	)
	emit(
		place,
		"DoorFrameR",
		dx + postX,
		postY,
		postZ,
		{ DOOR_FRAME, DOOR_FRAME_HEIGHT, DOOR_FRAME_DEPTH },
		ctx.trim,
		ctx.trimMaterial,
		ACCENT_TAGS
	)
	emit(
		place,
		"DoorLintel",
		dx,
		base + DOOR_HEIGHT + DOOR_LINTEL_HEIGHT / 2,
		postZ,
		{ width + DOOR_FRAME * 2, DOOR_LINTEL_HEIGHT, DOOR_FRAME_DEPTH },
		ctx.trim,
		ctx.trimMaterial,
		ACCENT_TAGS
	)
	emit(
		place,
		"DoorHandle",
		dx + width / 2 - 0.5,
		base + DOOR_HEIGHT * 0.46,
		FACADE_Z + DOOR_DEPTH + 0.07,
		HANDLE_SIZE,
		BRASS,
		"Metal",
		ACCENT_TAGS
	)
end

--- Two shopfront glass panes flanking the door, with a sill, a transom and corner pilasters.
--- `doorX` is the door's centre offset along the facade and `doorHalf` where its frame ends, so the
--- panes follow a seeded door shift instead of assuming a centred door (round-02: three shops of one
--- archetype must differ at street level). The glass sits WINDOW_REVEAL behind its sill/head bars.
local function emitShopPanes(place: Placer, ctx: Ctx, doorX: number, doorHalf: number): ()
	local base = ctx.baseY
	local paneY = base + PANE_BOTTOM + PANE_HEIGHT / 2
	local sillWidth = PANE_OUTER * 2
	for _, side in { -1, 1 } do
		-- The door frame edge on this side, and the pane running from there out to the pilaster.
		local inner = doorX + side * doorHalf
		local outer = side * PANE_OUTER
		local width = math.abs(outer - inner)
		if width >= MIN_PANE_WIDTH then
			local centre = (outer + inner) / 2
			local barWidth = width + BAR_OVERHANG
			emit(
				place,
				`ShopPane{sideName(side)}`,
				centre,
				paneY,
				FACADE_Z + SHOP_GLASS_Z,
				{ width, PANE_HEIGHT, PANE_DEPTH },
				GLASS_TINT,
				"Glass",
				WINDOW_TAGS
			)
			emit(
				place,
				`ShopSill{sideName(side)}`,
				centre,
				base + PANE_BOTTOM - SILL_HEIGHT / 2,
				FACADE_Z + SHOP_BAR_Z,
				{ barWidth, SILL_HEIGHT, SHOP_BAR_DEPTH },
				ctx.trim,
				ctx.trimMaterial,
				ACCENT_TAGS
			)
			emit(
				place,
				`ShopHead{sideName(side)}`,
				centre,
				base + PANE_BOTTOM + PANE_HEIGHT + TRANSOM_HEIGHT / 2,
				FACADE_Z + SHOP_BAR_Z,
				{ barWidth, TRANSOM_HEIGHT, SHOP_BAR_DEPTH },
				ctx.trim,
				ctx.trimMaterial,
				ACCENT_TAGS
			)
		end
	end
	-- One transom band across the shopfront head: a single bar cannot cut through the door, because
	-- it sits above the door head, and it is what frames the glass from the street.
	emit(
		place,
		"ShopTransom",
		0,
		base + PANE_BOTTOM + PANE_HEIGHT + TRANSOM_HEIGHT + TRANSOM_HEIGHT / 2,
		FACADE_Z + SHOP_BAR_Z,
		{ sillWidth, TRANSOM_HEIGHT, SHOP_BAR_DEPTH },
		ctx.trim,
		ctx.trimMaterial,
		ACCENT_TAGS
	)
	for _, side in { -1, 1 } do
		emit(
			place,
			`Pilaster{sideName(side)}`,
			side * (HALF_BODY - 0.08),
			base + PILASTER_HEIGHT / 2,
			FACADE_Z + 0.05,
			{ PILASTER_SIZE, PILASTER_HEIGHT, PILASTER_SIZE },
			ctx.trim,
			ctx.trimMaterial,
			ACCENT_TAGS
		)
	end
end

--- Ground style 1 of 3: glass shopfront (a bakery, grocer, book store...). The seed decides where
--- the door sits (left / centre / right) and the panes fill the rest of the facade.
local function buildShopfrontGround(place: Placer, ctx: Ctx): ()
	local doorX = ctx.doorOffset
	emitDoor(place, ctx, doorX, DOOR_WIDTH, BRASS, "WoodPlanks", DOOR_TAGS)
	emitShopPanes(place, ctx, doorX, DOOR_WIDTH / 2 + DOOR_FRAME + 0.06)
end

--- Ground style 2 of 3: kiosk — a counter on one side, the door on the other (Newsstand, Florist).
--- The seed decides which side the counter takes, so two kiosks on one street are not clones.
local function buildStallGround(place: Placer, ctx: Ctx): ()
	local base = ctx.baseY
	-- A true mirror of the layout (-1) or the archetype's own (+1): every x is multiplied, never
	-- offset, or a mirrored kiosk would put its posters through its own door.
	local mirror = ctx.counterSide
	local counterX = mirror * -1.55
	-- The lower apron only covers the counter half: the kiosk door sits beside it.
	emit(
		place,
		"StallBase",
		counterX,
		base + 1.1,
		FACADE_Z + 0.15,
		{ 3.6, 2.2, 0.3 },
		ctx.wall,
		ctx.wallMaterial,
		BODY_TAGS
	)
	emit(
		place,
		"StallCounter",
		counterX,
		base + 2.34,
		FACADE_Z + 0.24,
		{ 3.6, 0.28, 0.48 },
		ctx.trim,
		ctx.trimMaterial,
		ACCENT_TAGS
	)
	emit(
		place,
		"StallShutter",
		counterX,
		base + 3.55,
		FACADE_Z + 0.13,
		{ 3.6, 1.5, 0.26 },
		ctx.roof,
		"Metal",
		ACCENT_TAGS
	)
	for index, dx in { -2.4, -0.7 } do
		emit(
			place,
			`StallPoster{index}`,
			mirror * dx,
			base + 3.55,
			FACADE_Z + 0.29,
			{ 1.1, 0.9, 0.1 },
			ctx.accent,
			"Neon",
			WINDOW_TAGS
		)
	end
	emitDoor(place, ctx, mirror * 2.25, 1.5, BRASS, "WoodPlanks", DOOR_TAGS)
end

--- Ground style 3 of 3: tall glazed lobby portal — a step, wide frame, double glass doors and the
--- brass kick plate (Hotel, Cinema, Theatre, Clothes Store).
local function buildLobbyGround(place: Placer, ctx: Ctx): ()
	local base = ctx.baseY
	emit(
		place,
		"LobbyStep",
		0,
		base + 0.11,
		FACADE_Z + 0.37,
		{ 4.6, 0.22, 0.22 },
		ctx.trim,
		ctx.trimMaterial,
		ACCENT_TAGS
	)
	emitDoor(place, ctx, 0, 3.4, GLASS_TINT, "Glass", DOOR_WINDOW_TAGS)
	-- The frame is drawn by emitDoor; a lobby also gets a centre mullion and a kick plate.
	emit(
		place,
		"DoorMullion",
		0,
		base + DOOR_HEIGHT / 2,
		FACADE_Z + DOOR_DEPTH + 0.05,
		{ 0.14, DOOR_HEIGHT - 0.4, 0.16 },
		BRASS,
		"Metal",
		ACCENT_TAGS
	)
	emit(
		place,
		"DoorKick",
		0,
		base + 0.4,
		FACADE_Z + DOOR_DEPTH + 0.04,
		{ 3.4, 0.3, 0.14 },
		BRASS,
		"Metal",
		ACCENT_TAGS
	)
	emitShopPanes(place, ctx, 0, 3.4 / 2 + DOOR_FRAME + 0.06)
end

--- The striped fabric awning over the shopfront: the street-level "we are open" read of the kit.
local function buildAwning(place: Placer, ctx: Ctx): ()
	local stripeWidth = AWNING_SPAN / AWNING_STRIPES
	local y = ctx.baseY + AWNING_RISE
	for index = 1, AWNING_STRIPES do
		local dx = -AWNING_SPAN / 2 + stripeWidth * (index - 0.5)
		local color = if index % 2 == 1 then ctx.accent else CREAM
		emit(
			place,
			`Awning{index}`,
			dx,
			y,
			AWNING_Z,
			{ stripeWidth, AWNING_HEIGHT, AWNING_DEPTH },
			color,
			"Fabric",
			ACCENT_TAGS
		)
	end
	-- The valance (the awning's scalloped edge) wears the archetype identity accent, tinted toward
	-- cream so it reads as a softer fabric stripe: the canopy edge names the archetype even when the
	-- seeded stripes happen to be the neighbouring hue.
	emit(
		place,
		"AwningValance",
		0,
		y - AWNING_HEIGHT / 2 - 0.125,
		AWNING_Z + AWNING_DEPTH / 2 - 0.05,
		{ AWNING_SPAN, 0.25, 0.1 },
		tinted(ctx.identityAccent, CREAM, 0.32),
		"Fabric",
		IDENTITY_TAGS
	)
end

--- Upper storeys: one string course, one front window row and one side window per side per floor.
local function buildUpperFloors(place: Placer, ctx: Ctx): ()
	if ctx.floors <= 0 then
		return
	end
	local winHeight = math.min(UPPER_WINDOW_HEIGHT, ctx.floorHeight * 0.55)
	local panes = PANE_ROWS[ctx.pattern] or PANE_ROWS.band
	-- Glass plane of an upper window: WINDOW_REVEAL behind the front face of its bars.
	local glassZ = WINDOW_BAR_Z + WINDOW_BAR_DEPTH / 2 - WINDOW_REVEAL - UPPER_WINDOW_DEPTH / 2
	for floor = 1, ctx.floors do
		local bandY = ctx.baseY + GROUND_FLOOR_HEIGHT + (floor - 1) * ctx.floorHeight
		emit(
			place,
			`Band{floor}`,
			0,
			bandY,
			0,
			{ BAND_SIZE, BAND_HEIGHT, BAND_SIZE },
			ctx.trim,
			ctx.trimMaterial,
			ACCENT_TAGS
		)

		-- The sign board is mounted over the shopfront, so the first row clears it instead of
		-- being half covered by it on a building with short storeys.
		local winY = bandY + ctx.floorHeight * 0.55
		if floor == 1 then
			winY = math.max(winY, ctx.signY + ctx.signHalf + winHeight / 2 + 0.1)
		end
		local rowLeft = HALF_BODY
		local rowRight = -HALF_BODY
		for index, pane in panes do
			rowLeft = math.min(rowLeft, pane.dx - pane.width / 2)
			rowRight = math.max(rowRight, pane.dx + pane.width / 2)
			emit(
				place,
				`Window{floor}_{index}`,
				pane.dx,
				winY,
				FACADE_Z + glassZ,
				{ pane.width, winHeight, UPPER_WINDOW_DEPTH },
				GLASS_TINT,
				"Glass",
				WINDOW_TAGS
			)
			-- Sill under the pane: the bar that makes the reveal legible from the street.
			emit(
				place,
				`WindowSill{floor}_{index}`,
				pane.dx,
				winY - winHeight / 2 - SILL_HEIGHT / 2,
				FACADE_Z + WINDOW_BAR_Z,
				{ pane.width + BAR_OVERHANG, SILL_HEIGHT, WINDOW_BAR_DEPTH },
				ctx.trim,
				ctx.trimMaterial,
				ACCENT_TAGS
			)
		end
		-- One lintel across the whole row closes the openings from above (a single bar always
		-- clears the panes because it sits over the tallest of them).
		emit(
			place,
			`WindowLintel{floor}`,
			(rowLeft + rowRight) / 2,
			winY + winHeight / 2 + HEAD_BAR_HEIGHT / 2,
			FACADE_Z + WINDOW_BAR_Z,
			{ rowRight - rowLeft + BAR_OVERHANG * 2, HEAD_BAR_HEIGHT, WINDOW_BAR_DEPTH },
			ctx.trim,
			ctx.trimMaterial,
			ACCENT_TAGS
		)
		-- Side walls: without these the building reads as a paper-thin facade from the camera.
		-- Same reveal: the glass sits WINDOW_REVEAL behind the side sill bars.
		for _, side in { -1, 1 } do
			emit(
				place,
				`SideWindow{floor}{sideName(side)}`,
				side * (HALF_BODY + glassZ),
				winY,
				0,
				{ UPPER_WINDOW_DEPTH, winHeight, SIDE_WINDOW_DEPTH },
				GLASS_TINT,
				"Glass",
				WINDOW_TAGS
			)
			emit(
				place,
				`SideSill{floor}{sideName(side)}`,
				side * (HALF_BODY + WINDOW_BAR_Z),
				winY - winHeight / 2 - SILL_HEIGHT / 2,
				0,
				{ WINDOW_BAR_DEPTH, SILL_HEIGHT, SIDE_WINDOW_DEPTH + BAR_OVERHANG },
				ctx.trim,
				ctx.trimMaterial,
				ACCENT_TAGS
			)
		end
	end
end

--- Flat roof: thin slab, a rooftop plant unit and a brass vent (Newsstand, awning family).
local function buildFlatRoof(place: Placer, ctx: Ctx): ()
	emit(
		place,
		"Roof",
		0,
		ctx.topY + ROOF_SLAB_HEIGHT / 2,
		0,
		{ ROOF_SLAB, ROOF_SLAB_HEIGHT, ROOF_SLAB },
		ctx.roof,
		"Slate",
		ROOF_TAGS
	)
	emit(
		place,
		"RoofUnit",
		-1.1,
		ctx.topY + ROOF_SLAB_HEIGHT + 0.42,
		1.1,
		{ 2.2, 0.85, 2.2 },
		ctx.trim,
		"Metal",
		ROOF_TAGS
	)
	emit(
		place,
		"RoofVent",
		2,
		ctx.topY + ROOF_SLAB_HEIGHT + 0.6,
		-1.4,
		{ 0.34, 1.2, 0.34 },
		BRASS,
		"Metal",
		ACCENT_TAGS
	)
end

--- Parapet roof: four walls standing on the roof edge with brass coping (Grocer, Clothes, Cinema).
local function buildParapetRoof(place: Placer, ctx: Ctx): ()
	local wallY = ctx.topY + PARAPET_HEIGHT / 2
	local capY = ctx.topY + PARAPET_HEIGHT - 0.06
	local capMaterial = "Metal"
	emit(
		place,
		"Roof",
		0,
		ctx.topY + ROOF_SLAB_HEIGHT / 2,
		0,
		{ 7.1, ROOF_SLAB_HEIGHT, 7.1 },
		ctx.roof,
		"Slate",
		ROOF_TAGS
	)
	-- The four parapet walls, named by side so a later system can hang signage on the front one.
	emit(
		place,
		"ParapetFront",
		0,
		wallY,
		PARAPET_Z,
		{ PARAPET_SPAN, PARAPET_HEIGHT, PARAPET_THICK },
		ctx.wall,
		ctx.wallMaterial,
		ROOF_TAGS
	)
	emit(
		place,
		"ParapetBack",
		0,
		wallY,
		-PARAPET_Z,
		{ PARAPET_SPAN, PARAPET_HEIGHT, PARAPET_THICK },
		ctx.wall,
		ctx.wallMaterial,
		ROOF_TAGS
	)
	for _, side in { -1, 1 } do
		emit(
			place,
			`ParapetSide{sideName(side)}`,
			side * PARAPET_Z,
			wallY,
			0,
			{ PARAPET_THICK, PARAPET_HEIGHT, PARAPET_SPAN },
			ctx.wall,
			ctx.wallMaterial,
			ROOF_TAGS
		)
	end
	-- Brass coping closes the parapet and gives the roofline a bright edge against the sky.
	emit(
		place,
		"CopingFront",
		0,
		capY,
		PARAPET_Z,
		{ PARAPET_SPAN, 0.12, PARAPET_THICK + 0.08 },
		ctx.trim,
		capMaterial,
		ACCENT_TAGS
	)
	emit(
		place,
		"CopingBack",
		0,
		capY,
		-PARAPET_Z,
		{ PARAPET_SPAN, 0.12, PARAPET_THICK + 0.08 },
		ctx.trim,
		capMaterial,
		ACCENT_TAGS
	)
	for _, side in { -1, 1 } do
		emit(
			place,
			`CopingSide{sideName(side)}`,
			side * PARAPET_Z,
			capY,
			0,
			{ PARAPET_THICK + 0.08, 0.12, PARAPET_SPAN },
			ctx.trim,
			capMaterial,
			ACCENT_TAGS
		)
	end
end

--- Two or four tapering shingle tiers stacked into a hip/mansard silhouette, plus the ridge cap.
local function buildTierRoof(place: Placer, ctx: Ctx, tiers: { Tier }, prefix: string): number
	local y = ctx.topY
	for index, tier in tiers do
		emit(
			place,
			`{prefix}{index}`,
			0,
			y + tier.height / 2,
			0,
			{ tier.size, tier.height, tier.size },
			ctx.roof,
			ctx.roofMaterial,
			ROOF_TAGS
		)
		y += tier.height
	end
	return y
end

--- Pitched roof: four shingle tiers + a brass ridge (Bakery, Butcher).
local function buildPitchedRoof(place: Placer, ctx: Ctx): ()
	local top = buildTierRoof(place, ctx, PITCH_TIERS, "RoofTier")
	emit(place, "Ridge", 0, top + 0.11, 0, { 2.7, 0.22, 0.9 }, BRASS, "Metal", ACCENT_TAGS)
end

--- Mansard roof: two steep shingle tiers, a flat cap and two lit dormers (Book Store, Theatre).
local function buildMansardRoof(place: Placer, ctx: Ctx): ()
	local top = buildTierRoof(place, ctx, MANSARD_TIERS, "RoofTier")
	local firstTier = MANSARD_TIERS[1]
	if firstTier ~= nil then
		local dormerY = ctx.topY + firstTier.height * 0.45
		local dormerZ = firstTier.size / 2 + 0.11
		for _, side in { -1, 1 } do
			emit(
				place,
				`Dormer{sideName(side)}`,
				side * 1.5,
				dormerY,
				dormerZ,
				{ 1, 0.85, 0.22 },
				GLASS_TINT,
				"Glass",
				WINDOW_TAGS
			)
			emit(
				place,
				`DormerHood{sideName(side)}`,
				side * 1.5,
				dormerY + 0.5,
				dormerZ + 0.06,
				{ 1.24, 0.14, 0.34 },
				ctx.trim,
				ctx.trimMaterial,
				ACCENT_TAGS
			)
		end
	end
	emit(place, "Ridge", 0, top + 0.1, 0, { 2.6, 0.2, 2.6 }, BRASS, "Metal", ACCENT_TAGS)
end

--- Tower roof: three setback crowns in the wall colour + a brass spire (Hotel).
local function buildTowerRoof(place: Placer, ctx: Ctx): ()
	emit(place, "Roof", 0, ctx.topY + 0.22, 0, { 7.2, 0.44, 7.2 }, ctx.roof, "Slate", ROOF_TAGS)
	local y = ctx.topY + 0.44
	for index, tier in TOWER_TIERS do
		emit(
			place,
			`Crown{index}`,
			0,
			y + tier.height / 2,
			0,
			{ tier.size, tier.height, tier.size },
			ctx.wall,
			ctx.wallMaterial,
			ROOF_TAGS
		)
		if index == 1 then
			-- A brass band between roof and crown reads as the building's name-plate course.
			emit(
				place,
				"CrownBand",
				0,
				y + tier.height + 0.09,
				0,
				{ tier.size + 0.2, 0.18, tier.size + 0.2 },
				ctx.trim,
				ctx.trimMaterial,
				ACCENT_TAGS
			)
			y += 0.18
		end
		y += tier.height
	end
	emit(place, "Spire", 0, y + 1, 0, { 0.6, 2, 0.6 }, BRASS, "Metal", ACCENT_TAGS)
	emit(place, "SpireCap", 0, y + 2.1, 0, { 1, 0.2, 1 }, BRASS, "Metal", ACCENT_TAGS)
end

local ROOF_BUILDERS: { [string]: (Placer, Ctx) -> () } = {
	flat = buildFlatRoof,
	parapet = buildParapetRoof,
	pitched = buildPitchedRoof,
	mansard = buildMansardRoof,
	tower = buildTowerRoof,
	awning = buildFlatRoof,
}

local GROUND_BUILDERS: { [string]: (Placer, Ctx) -> () } = {
	shopfront = buildShopfrontGround,
	stall = buildStallGround,
	lobby = buildLobbyGround,
}

--- Per-archetype signature details: the oven stack through the pitched roof, and the neon board
--- the night trade stands on its roofline. Cheap parts, but they are what separates a Bar from a
--- Diner from across the city (§7 "no two instances read as clones").
local function buildSignature(place: Placer, ctx: Ctx, identity: Identity): ()
	if identity.chimney then
		-- A real chimney passes through the roof tiers, so the overlap here is deliberate.
		emit(place, "Chimney", -2.4, ctx.topY + 1.45, -1, { 1, 1.8, 1 }, BRICK, "Brick", ROOF_TAGS)
		emit(
			place,
			"ChimneyCap",
			-2.4,
			ctx.topY + 2.43,
			-1,
			{ 1.25, 0.16, 1.25 },
			SLATE,
			"Slate",
			ROOF_TAGS
		)
	end

	if identity.roofSign then
		-- Parapet roofs stand on a lower slab (their walls are the roofline), so the posts start
		-- on the slab that is actually there for each family.
		local base = ctx.topY + (if identity.roofShape == "parapet" then 0.4 else 0.5)
		for _, side in { -1, 1 } do
			emit(
				place,
				`RoofSignPost{sideName(side)}`,
				side * 1.7,
				base + 0.85,
				2.5,
				{ 0.16, 1.7, 0.16 },
				ctx.trim,
				ctx.trimMaterial,
				ACCENT_TAGS
			)
		end
		emit(
			place,
			"RoofSign",
			0,
			base + 2.2,
			2.5,
			{ 4, 1, 0.2 },
			ctx.accent,
			"Neon",
			SIGN_TAGS,
			-- The night trade's rooftop board carries the name too (D19: no blank glowing boxes).
			{ text = ctx.name, face = "Back", ink = CREAM, pixelsPerStud = LABEL_PIXELS_PER_STUD }
		)
	end
end

--- How far above the fascia board's centre the fascia tag has to hang so the shop's own Neon board
--- cannot occlude it: the board's top frame edge + the gap + half the tag's height, never under the
--- documented floor of 2. Worked example (14-stud Bakery: fascia centre 7.35, sign top 10.25) gives
--- a 3.80-stud lift, so the tag spans 10.43..11.93 — clear of the sign, still under the first
--- window row, and 6 studs wide across the 7-stud facade.
local function billboardLiftFor(ctx: Ctx): number
	local signTop = ctx.signY + ctx.signHalf
	local lift = signTop + BILLBOARD_SIGN_GAP + BILLBOARD_SIZE_Y / 2 - ctx.fasciaY
	return math.max(BILLBOARD_OFFSET_Y, lift)
end

--- The named fascia board over the shopfront (round-02 critic gap #3): the board the shop's NAME is
--- printed on, hung between the shopfront head and the Neon sign. Cream ink on a brick or brass
--- board with a brass rail over and under it, >= 5.6 x 1.05 studs so the name still reads 15..25
--- studs down the street. The plan only describes the text (`label`); the drawer builds the
--- SurfaceGui.
local function buildFascia(place: Placer, ctx: Ctx): ()
	local y = ctx.fasciaY
	local railY = FASCIA_HEIGHT / 2 - FASCIA_RAIL_HEIGHT / 2 - 0.01
	for _, side in { -1, 1 } do
		emit(
			place,
			`FasciaRail{sideName(side)}`,
			0,
			y + side * railY,
			FASCIA_Z + 0.02,
			{ FASCIA_WIDTH + 0.2, FASCIA_RAIL_HEIGHT, FASCIA_DEPTH + 0.06 },
			BRASS,
			"Metal",
			ACCENT_TAGS
		)
	end
	emit(
		place,
		"FasciaBoard",
		0,
		y,
		FASCIA_Z,
		{ FASCIA_WIDTH, FASCIA_HEIGHT, FASCIA_DEPTH },
		ctx.board,
		"SmoothPlastic",
		SIGN_TAGS,
		{ text = ctx.name, face = "Back", ink = CREAM, pixelsPerStud = LABEL_PIXELS_PER_STUD },
		-- ROUND-08: the same name, hung over the board as a BillboardGui so it renders at SCREEN
		-- resolution instead of board resolution (see the BILLBOARD block above).
		BuildingKit.billboardFor(ctx.name, billboardLiftFor(ctx))
	)
	-- The identity band caps the board in the archetype accent colour: the constant colour cue of
	-- the archetype, identical on every instance of it (the shop's seeded accent only paints the
	-- Neon board and the awning stripes).
	local bandY = ctx.bandY
	if bandY ~= nil then
		emit(
			place,
			"FasciaBand",
			0,
			bandY,
			FASCIA_Z,
			{ FASCIA_BAND_WIDTH, FASCIA_BAND_HEIGHT, FASCIA_BAND_DEPTH },
			ctx.identityAccent,
			"SmoothPlastic",
			IDENTITY_TAGS
		)
	end
end

--- The signature mark: ONE small emblem standing on the accent band, centered over the fascia, in a
--- brass backing plate. The SILHOUETTE is the archetype's (`identity.marker`), so a player learns six
--- shapes and can name a shop from across the street. Every shape is drawn from boxes plus one Ball
--- and stays inside a `markerSize` cube (<= 1.2 studs), so swapping the mark never changes the
--- building's massing.
local function buildMarker(place: Placer, ctx: Ctx): ()
	local size = ctx.markerSize
	local y = ctx.markerY
	-- Mount plane: the plate is flush to the wall and the mark stands in front of it. A squeezed plan
	-- whose bay collapsed hangs the mark on the name board's top front edge instead (markerOnBoard).
	local onBoard = ctx.markerOnBoard
	local wallZ = if onBoard then FASCIA_Z + FASCIA_DEPTH / 2 else FACADE_Z
	local frameZ = wallZ + MARKER_FRAME_DEPTH / 2
	local depth = if onBoard then MARKER_DEPTH_ON_BOARD else MARKER_DEPTH
	local coreZ = wallZ + MARKER_FRAME_DEPTH + depth / 2
	local accent = ctx.identityAccent

	emit(
		place,
		"MarkerFrame",
		0,
		y,
		frameZ,
		{ size + MARKER_FRAME_LIP, size + MARKER_FRAME_LIP, MARKER_FRAME_DEPTH },
		BRASS,
		"Metal",
		IDENTITY_TAGS
	)

	local marker = ctx.marker
	if marker == "sphere" then
		-- A ball: the roundest of the six marks (the bread mark).
		emit(
			place,
			"MarkerCore",
			0,
			y,
			coreZ + 0.01,
			{ size, size, size },
			accent,
			"SmoothPlastic",
			MARKER_TAGS
		)
		local core = place.parts[#place.parts]
		if core ~= nil then
			core.shape = "Ball"
		end
		return
	end

	if marker == "cube" then
		emit(
			place,
			"MarkerCore",
			0,
			y,
			coreZ,
			{ size, size, depth },
			accent,
			"SmoothPlastic",
			MARKER_TAGS
		)
		return
	end

	if marker == "diamond" then
		-- A square raked 45° in the facade plane: a diamond from the street.
		emit(
			place,
			"MarkerCore",
			0,
			y,
			coreZ,
			{ size * 0.72, size * 0.72, depth },
			accent,
			"SmoothPlastic",
			MARKER_TAGS
		)
		local core = place.parts[#place.parts]
		if core ~= nil then
			core.roll = 45
		end
		return
	end

	if marker == "chevron" then
		-- Two bars raked towards each other into a "^" over the door (the retron arrow of the night
		-- trade): the left bar rises to the right, the right bar falls, and their tips meet at the top.
		local barLength = size * 0.85
		local barHeight = size * 0.32
		local rake = size * 0.22
		for _, side in { -1, 1 } do
			emit(
				place,
				if side < 0 then "MarkerCore" else "MarkerArm2",
				side * rake,
				y,
				coreZ,
				{ barLength, barHeight, depth },
				accent,
				"SmoothPlastic",
				MARKER_TAGS
			)
			local bar = place.parts[#place.parts]
			if bar ~= nil then
				bar.roll = if side < 0 then 38 else -38
			end
		end
		return
	end

	if marker == "ring" then
		-- Four bars in a square: a hollow ring reads as the one open mark at street distance.
		local outer = size
		local barWidth = size * 0.26
		local barDepth = depth
		emit(
			place,
			"MarkerCore",
			0,
			y + outer / 2 - barWidth / 2,
			coreZ,
			{ outer, barWidth, barDepth },
			accent,
			"SmoothPlastic",
			MARKER_TAGS
		)
		emit(
			place,
			"MarkerBar2",
			0,
			y - outer / 2 + barWidth / 2,
			coreZ,
			{ outer, barWidth, barDepth },
			accent,
			"SmoothPlastic",
			MARKER_TAGS
		)
		for _, side in { -1, 1 } do
			emit(
				place,
				if side < 0 then "MarkerBar3" else "MarkerBar4",
				side * (outer / 2 - barWidth / 2),
				y,
				coreZ,
				{ barWidth, outer - barWidth * 2, barDepth },
				accent,
				"SmoothPlastic",
				MARKER_TAGS
			)
		end
		return
	end

	-- "wedge": three shrinking slabs, a stepped triangle with its apex up (the cleaver mark).
	local steps = 3
	local stepHeight = size / steps
	for step = 1, steps do
		local width = size * (1 - (step - 1) * 0.34)
		emit(
			place,
			if step == 1 then "MarkerCore" else `MarkerStep{step}`,
			0,
			y - size / 2 + stepHeight * (step - 0.5),
			coreZ,
			{ width, stepHeight, depth },
			accent,
			"SmoothPlastic",
			MARKER_TAGS
		)
	end
end

--- The cross-street blade board: a corner shop's second sign, on the side wall that faces the other
--- street (read from both directions of it). Only emitted when the slab touches two streets.
local function buildBlade(place: Placer, ctx: Ctx): ()
	local side = ctx.bladeSide
	if side == nil then
		return
	end
	local x = side * BLADE_X
	local y = ctx.baseY + BLADE_LIFT
	emit(place, "BladeFrame", x, y, BLADE_Z, {
		BLADE_THICK + BLADE_FRAME_LIP,
		BLADE_HEIGHT + BLADE_FRAME_LIP,
		BLADE_LENGTH + BLADE_FRAME_LIP,
	}, ctx.trim, ctx.trimMaterial, ACCENT_TAGS)
	emit(
		place,
		"BladeSign",
		x,
		y,
		BLADE_Z,
		{ BLADE_THICK, BLADE_HEIGHT, BLADE_LENGTH },
		ctx.board,
		"SmoothPlastic",
		SIGN_TAGS,
		{ text = ctx.name, face = "Sides", ink = CREAM, pixelsPerStud = LABEL_PIXELS_PER_STUD }
	)
end

--- The Neon sign over the shopfront, on a mounted frame; marquee-sized for Cinema and Theatre.
local function buildSign(place: Placer, ctx: Ctx, identity: Identity): ()
	local width = if identity.marquee then MARQUEE_WIDTH else SIGN_WIDTH
	local height = if identity.marquee then MARQUEE_HEIGHT else SIGN_HEIGHT
	local y = ctx.signY
	emit(
		place,
		"SignFrame",
		0,
		y,
		SIGN_FRAME_Z,
		{ width + SIGN_FRAME_LIP, height + 0.3, SIGN_FRAME_DEPTH },
		ctx.trim,
		ctx.trimMaterial,
		ACCENT_TAGS
	)
	emit(
		place,
		"Sign",
		0,
		y,
		SIGN_Z,
		{ width, height, SIGN_DEPTH },
		ctx.accent,
		"Neon",
		SIGN_TAGS,
		-- ROUND-08 / D19: a blank glowing box wastes the archetype differentiation. Until now only a
		-- PLAYER's business had its name painted on this board (BuildingsSystem did it after the
		-- fact), so every ambience shop in the city wore a nameless Neon rectangle. The plan names
		-- the board, so every drawer that paints labels names every shop.
		{ text = ctx.name, face = "Back", ink = CREAM, pixelsPerStud = LABEL_PIXELS_PER_STUD }
	)
end

--- The lowest rung of the legibility ladder: the ROOF name tag. Hung above the whole silhouette
--- (roof crowns, spires, chimney caps — whatever the family drew), it is the one name on a building
--- that nothing in front of it can hide, and a BillboardGui faces the camera, so it reads from every
--- azimuth instead of only from the street the shop faces. Called AFTER every other builder has
--- emitted, because the lift is measured from the real top of the part list.
local function attachRoofTag(place: Placer, ctx: Ctx): ()
	local top = ctx.topY
	for _, part in place.parts do
		local partTop = part.y + part.sy / 2
		if partTop > top then
			top = partTop
		end
	end
	local lift = top + ROOF_TAG_LIFT + ROOF_TAG_SIZE_Y / 2 - ctx.fasciaY
	for _, part in place.parts do
		if part.name == "FasciaBoard" then
			part.roofTag = BuildingKit.roofTagFor(ctx.name, lift)
			return
		end
	end
end

--- No part may leave the 8x8 slab: a kit bug has to be loud, not a building hanging over a road.
local function validateFootprint(parts: { PartSpec }, cx: number, cz: number): ()
	for _, part in parts do
		local dx = math.abs(part.x - cx)
		local dz = math.abs(part.z - cz)
		if dx > HALF_FOOTPRINT or dz > HALF_FOOTPRINT then
			error(
				`BuildingKit: part "{part.name}" is {dx}x{dz} from the slab centre, outside the 8x8 slab`
			)
		end
	end
end

--- Everything one plan needs once the caller's height ceiling, facade direction and blade decision
--- are resolved: the archetype's identity inputs, the seed, and where the slab sits.
type Request = {
	archetypeId: string,
	-- Display name for the fascia/blade boards, already upper-cased.
	name: string,
	-- Catalog trading window ("day" / "night" / "all"): picks the roof colour.
	window: string,
	seed: number,
	stars: number,
	cx: number,
	cz: number,
	-- Height ceiling in studs (nil = the archetype's own §7 band).
	maxStuds: number?,
	-- Facade rotation in degrees the drawer has to turn the parts by about the slab centre. It also
	-- aims the blade board at the cross street.
	yaw: number,
	-- Draw the cross-street blade board?
	bladeSign: boolean,
	-- Block-local slab index, needed to know which side the cross street is on.
	slabX: number?,
	slabY: number?,
	slabSide: number?,
}

--- The body height a request allows: the seed's jittered height, pulled under the caller's ceiling.
--- A ceiling below the §7 floor wins (a squat kiosk still beats no building at all).
local function clampHeight(height: number, maxStuds: number?): number
	if maxStuds == nil then
		return height
	end
	local ceiling = math.floor(maxStuds + 0.5)
	if ceiling < MIN_HEIGHT then
		return math.max(3, ceiling)
	end
	return math.clamp(height, MIN_HEIGHT, ceiling)
end

--- Stamp the facade rotation on every part. The positions stay in the slab's own frame: the drawer
--- turns each part about the slab centre by this angle (see the header), which keeps the plan's
--- 8x8 footprint invariant checkable exactly as written — a 90/180/270 turn of a set of offsets that
--- already fit the square fits it too.
local function stampYaw(parts: { PartSpec }, yaw: number): ()
	if yaw == 0 then
		return
	end
	local normalized = ((yaw % 360) + 360) % 360
	for _, part in parts do
		part.yaw = normalized
	end
end

--- The block edges this slab touches, as world directions {x, z} (+Z = south).
local function touchedEdges(x: number, y: number, side: number): { { number } }
	local out: { { number } } = {}
	if x == 1 then
		table.insert(out, { -1, 0 })
	end
	if x == side then
		table.insert(out, { 1, 0 })
	end
	if y == 1 then
		table.insert(out, { 0, -1 })
	end
	if y == side then
		table.insert(out, { 0, 1 })
	end
	return out
end

--- The local ±X side the blade board hangs on: whichever local side points at a STREET edge that is
--- not the facade, once the plan is rotated by `yaw`. nil when the slab only touches one street.
local function bladeSideFor(x: number, y: number, side: number, yaw: number): number?
	local cos, sin = rotationFor(yaw)
	-- Where the local +Z (facade) and local +X point after the rotation.
	local faceX, faceZ = sin, cos
	local xX, xZ = cos, -sin
	for _, edge in touchedEdges(x, y, side) do
		local edgeX, edgeZ = edge[1], edge[2]
		local isFacade = edgeX == faceX and edgeZ == faceZ
		if not isFacade then
			if edgeX == xX and edgeZ == xZ then
				return 1
			end
			if edgeX == -xX and edgeZ == -xZ then
				return -1
			end
		end
	end
	return nil
end

--- The building itself: body, ground floor, awning, upper floors, roof family, signature, Neon sign,
--- fascia board, then the blade board — rotated and validated. Shared by plan() and planFor() so the
--- two entry points can never drift apart.
local function buildPlan(request: Request): Plan
	local variation = BuildingKit.variation(request.archetypeId, request.seed)
	local identity = BuildingKit.identityFor(request.archetypeId)
	-- Night-trading venues (window "night" or "all") get the terracotta roof; day shops slate.
	local night = isNightVenue(request.window)
	local height = clampHeight(variation.heightStuds, request.maxStuds)
	local floors = BuildingKit.floorsFor(height)
	local upperHeight = height - GROUND_FLOOR_HEIGHT
	local topY = SLAB_TOP_Y + height
	local wallColor = BuildingKit.wallColor(request.stars)
	local boardHalf = (if identity.marquee then MARQUEE_HEIGHT else SIGN_HEIGHT) / 2
	-- The Neon board keeps its historic rise over the shopfront; a ceiling under the §7 floor pulls it
	-- down so it stays on the wall instead of floating over the roof.
	local signY =
		math.min(SLAB_TOP_Y + GROUND_FLOOR_HEIGHT + SIGN_RISE + boardHalf, topY - boardHalf - 0.25)
	-- The frame is 0.15 taller than the board on each side, so clearance uses the frame's top.
	local signHalf = boardHalf + 0.15
	local floorHeight = if floors > 0 then upperHeight / floors else 0

	-- The identity stack, bottom-up: the NAME board now sits on the shopfront head (it used to float a
	-- stud higher), the accent band caps it, and the archetype's signature mark stands on that band
	-- under the Neon board. This is the CONSTANT layer: identical on every instance of an archetype, in
	-- every district, whatever the seed rolled.
	local fasciaTop = SLAB_TOP_Y + FASCIA_BOTTOM_RISE + FASCIA_HEIGHT
	-- A plan squeezed under the §7 floor pulls the name board down with the sign, so the two never
	-- overlap (only a sub-12-stud world-builder ceiling can get here).
	local fasciaTopMax = signY - boardHalf - FASCIA_GAP
	if fasciaTop > fasciaTopMax then
		fasciaTop = fasciaTopMax
	end
	local fasciaBottom = fasciaTop - FASCIA_HEIGHT

	-- The mark's bay is what the lowered fascia freed between the name board and the Neon sign. When it
	-- cannot hold the band AND a readable mark, the band is dropped and the mark moves onto the board's
	-- top edge instead, so an archetype never loses its identity.
	local bayTop = signY - boardHalf - MARKER_BOARD_CLEARANCE
	local bandBottom = fasciaTop + FASCIA_BAND_GAP
	local bandTop = bandBottom + FASCIA_BAND_HEIGHT
	local bandY: number? = (bandBottom + bandTop) / 2
	local markerBottom = bandTop
	local markerOnBoard = false
	if bandTop + MARKER_MIN > bayTop then
		bandY = nil
		markerBottom = fasciaTop
		if markerBottom + MARKER_MIN > bayTop then
			markerOnBoard = true
			markerBottom = fasciaTop - MARKER_MIN / 2
		end
	end
	local markerSize = if markerOnBoard
		then MARKER_MIN
		else math.clamp(bayTop - markerBottom, MARKER_MIN, MARKER_MAX)
	local markerY = markerBottom + markerSize / 2

	local bladeSide = nil
	if request.bladeSign and request.slabX ~= nil and request.slabY ~= nil then
		bladeSide = bladeSideFor(
			request.slabX,
			request.slabY,
			request.slabSide or DEFAULT_SLABS_PER_SIDE,
			request.yaw
		)
	end

	local ctx: Ctx = {
		cx = request.cx,
		cz = request.cz,
		baseY = SLAB_TOP_Y,
		height = height,
		topY = topY,
		floors = floors,
		floorHeight = floorHeight,
		wall = shifted(wallColor, variation.hueFactor),
		wallMaterial = wallMaterialFor(wallColor, request.seed),
		-- Night venues wear terracotta roofs, day shops slate (§7). Both get the seed's hue shift.
		roof = shifted(if night then BRICK else SLATE, variation.hueFactor),
		roofMaterial = roofMaterialFor(identity.roofShape),
		-- Brass trim from ★4 up, slate below: the district prestige read at street level.
		trim = if request.stars >= SLATE_STARS then BRASS else SLATE,
		trimMaterial = if request.stars >= SLATE_STARS then "Metal" else "Slate",
		accent = shifted(variation.accentColor, variation.hueFactor),
		pattern = variation.windowPattern,
		signY = signY,
		signHalf = signHalf,
		fasciaY = fasciaBottom + FASCIA_HEIGHT / 2,
		bandY = bandY,
		-- The CONSTANT layer: never hue-jittered, never seed-dependent, so two bakeries on opposite
		-- sides of the city wear the exact same band and the exact same mark.
		identityAccent = identity.accent,
		marker = identity.marker,
		markerY = markerY,
		markerSize = markerSize,
		markerOnBoard = markerOnBoard,
		name = request.name,
		board = shifted(variation.boardColor, variation.hueFactor),
		doorOffset = variation.doorOffset,
		counterSide = variation.counterSide,
		bladeSide = bladeSide,
		yaw = request.yaw,
	}

	local place: Placer = { parts = table.create(56), cx = request.cx, cz = request.cz }

	buildBody(place, ctx)
	local ground = GROUND_BUILDERS[identity.ground] or buildShopfrontGround
	ground(place, ctx)
	if identity.awning then
		buildAwning(place, ctx)
	end
	buildUpperFloors(place, ctx)
	local roof = ROOF_BUILDERS[identity.roofShape] or buildFlatRoof
	roof(place, ctx)
	buildSignature(place, ctx, identity)
	buildSign(place, ctx, identity)
	buildFascia(place, ctx)
	buildMarker(place, ctx)
	buildBlade(place, ctx)
	-- ROUND-08: the roof-level tag last, so it measures the finished silhouette.
	attachRoofTag(place, ctx)

	stampYaw(place.parts, request.yaw)
	-- The offsets are the slab-local ones the drawer rotates, so the invariant holds for the parts
	-- that really get placed (a quarter turn of a set that fits the square still fits it).
	validateFootprint(place.parts, request.cx, request.cz)

	local silhouetteTop = topY
	for _, part in place.parts do
		local partTop = part.y + part.sy / 2
		if partTop > silhouetteTop then
			silhouetteTop = partTop
		end
	end

	local doorOffset = 0
	if identity.ground == "shopfront" then
		doorOffset = variation.doorOffset
	elseif identity.ground == "stall" then
		doorOffset = variation.counterSide * -2.25
	end

	return {
		parts = place.parts,
		meta = {
			height = height,
			footprint = FOOTPRINT,
			roofShape = identity.roofShape,
			windowPattern = variation.windowPattern,
			floors = floors,
			topY = silhouetteTop,
			yaw = ((request.yaw % 360) + 360) % 360,
			bladeSign = bladeSide ~= nil,
			doorOffset = doorOffset,
			marker = identity.marker,
			identityAccent = identity.accent,
		},
	}
end

--- The whole building for one archetype on one slab, in build order: body, ground floor, awning,
--- upper floors, roof family, then the signage. `stars` is the district prestige, which picks the
--- wall colour and the trim metal; `city` defaults to the bound layout. The list comes back rotated
--- so the shopfront faces the street nearest the slab (see facadeYaw), and every part carries the
--- `yaw` the drawer has to apply to the part itself.
---
--- `opts.bladeSign` lets the engine half hand in its own intersection-adjacency decision; absent, the
--- kit decides it from the same layout.
function BuildingKit.plan(
	archetype: ArchetypeView,
	slabId: string,
	stars: number,
	city: CityLayout?,
	opts: PlanOptions?
): Plan
	local layout = city or boundCity
	if layout == nil then
		error("BuildingKit.plan: no city layout bound - pass CityLogic or call BuildingKit.bind")
	end

	local centerX, centerZ = layout.slabCenterWorld(slabId)
	local options = opts
	local yaw = if options ~= nil and options.yaw ~= nil
		then options.yaw
		else BuildingKit.facadeYaw(slabId, layout)
	local bladeSign = if options ~= nil and options.bladeSign ~= nil
		then options.bladeSign
		else BuildingKit.isIntersectionSlab(slabId, layout)
	local slabX, slabY = slabIndex(slabId, layout)
	-- The Catalog name is authoritative (it is what the prompt and the Neon board already show).
	local name = if archetype.name ~= ""
		then string.upper(archetype.name)
		else BuildingKit.displayName(archetype.id)

	return buildPlan({
		archetypeId = archetype.id,
		name = name,
		window = archetype.window,
		seed = BuildingKit.seedFor(archetype.id, slabId),
		stars = stars,
		cx = centerX,
		cz = centerZ,
		maxStuds = if options ~= nil then options.maxStuds else nil,
		yaw = yaw,
		bladeSign = bladeSign,
		slabX = slabX,
		slabY = slabY,
		slabSide = slabsPerSideOf(layout),
	})
end

--- The seed-driven entry point the V2 world builder calls: one archetype id, one seed, one building
--- centred on the origin (the caller re-anchors it on a slab and rotates it to the street).
---
---   * `opts.maxStuds` clamps the body height — floors are recomputed so the plan fits under it.
---   * The part OFFSETS are the slab-local ones (the caller re-anchors them on its slab); `yaw`
---     carries the facade rotation the drawer must apply. Without `opts.yaw` it is the nearest-street
---     angle for `opts.slabId`, which is exactly the rotation WorldGenPlan applies to the list.
---   * Unknown / non-string ids, junk seeds and missing options never throw: the kit falls back to
---     its generic low-rise shopfront, so content drift can never fail a city build.
function BuildingKit.planFor(archetypeId: string, seed: number, opts: PlanOptions?): Plan
	local options = opts
	local id = if type(archetypeId) == "string" and archetypeId ~= ""
		then archetypeId
		else DEFAULT_ID
	local safeSeed = if type(seed) == "number" and seed == seed then seed else 0
	local maxStuds = if options ~= nil
			and type(options.maxStuds) == "number"
			and options.maxStuds > 0
		then options.maxStuds
		else nil
	local slabId = if options ~= nil and type(options.slabId) == "string"
		then options.slabId
		else nil
	local yaw = 0
	if options ~= nil and type(options.yaw) == "number" then
		yaw = options.yaw
	end

	-- The rotation the caller will apply: an explicit yaw, else the street this slab faces.
	local slabX, slabY, slabSide = nil, nil, nil
	local layout = boundCity
	if layout ~= nil and slabId ~= nil then
		if options == nil or type(options.yaw) ~= "number" then
			yaw = BuildingKit.facadeYaw(slabId, layout)
		end
		local x, y = slabIndex(slabId, layout)
		slabX, slabY = x, y
		slabSide = slabsPerSideOf(layout)
	end

	local bladeSign = false
	if options ~= nil and type(options.bladeSign) == "boolean" then
		bladeSign = options.bladeSign
	elseif slabId ~= nil and layout ~= nil then
		bladeSign = BuildingKit.isIntersectionSlab(slabId, layout)
	end

	local identity = BuildingKit.identityFor(id)
	local window = if identity.tone == "night" then "night" else "day"

	return buildPlan({
		archetypeId = id,
		name = BuildingKit.displayName(id),
		window = window,
		seed = safeSeed,
		-- planFor has no district argument: mid-prestige palette (cream walls, slate trim), which is
		-- what a shopfront in the cheap half of the city wears anyway.
		stars = PLAN_FOR_STARS,
		cx = 0,
		cz = 0,
		maxStuds = maxStuds,
		yaw = yaw,
		bladeSign = bladeSign,
		slabX = slabX,
		slabY = slabY,
		slabSide = slabSide,
	})
end

--- Decorative filler building for an unsold slab (V2 world builder contract). Deterministic in
--- `seed` alone: height 8..20 studs, a muted palette wall, slate/terracotta roof, and a roof shape
--- and window pattern from the filler-safe subsets. Two calls with the same seed are identical.
function BuildingKit.fillerSpec(seed: number): FillerSpec
	local height = FILLER_MIN_HEIGHT + pick(seed, 3, FILLER_HEIGHT_SPREAD) - 1
	return {
		heightStuds = height,
		wallColor = FILLER_WALLS[pick(seed, 7, #FILLER_WALLS)],
		roofColor = FILLER_ROOFS[pick(seed, 11, #FILLER_ROOFS)],
		roofShape = FILLER_ROOF_SHAPES[pick(seed, 13, #FILLER_ROOF_SHAPES)],
		windowPattern = WINDOW_PATTERNS[pick(seed, 17, #WINDOW_PATTERNS)],
	}
end

return BuildingKit
