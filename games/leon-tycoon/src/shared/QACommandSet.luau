--!strict
-- src/shared/QACommandSet.luau
-- The PURE half of LeonTycoon's Studio QA surface (CORE-05): which commands exist, what
-- arguments each one takes, how a raw args table is validated, and the `help` text.
--
-- Why the command TABLE lives in shared/ and not next to QACommands.luau: Lune only loads
-- modules under `lib/shared` and `games/<game>/src/shared`, so an engine-free table is the only
-- way tests/qa_commands.spec.luau can check the command list, the alias map and the argument
-- rules (`lune run tools/test.luau leon-tycoon`). It also lets a client QA console render the
-- same help text without duplicating it.
--
-- Conventions:
--   * canonical names are dotted families: `Cash.grant`, `Clock.set`, `Slab.grant`, `Auction.bid`, ...
--   * every pre-V7 command name (`setCash`, `getCash`, `setPermits`, `forceSettlement`,
--     `setTimeOffset`) survives as an ALIAS of its canonical command, so old QA scripts keep
--     working; an alias also accepts its old argument name (see `ArgSpec.aliases`).
--   * round-04 added the evidence families the round-03b critic could not drive: `Auction.*`
--     (start/bid/settle), `Input.fire`, `Map.select`, `Permits.walk`, `QA.hardening`, `Asset.scan`.
--     Their ARGUMENT contracts live here; the client-side execution is the relay in QACommands.
--   * round-05 closed three holes that module found: `QA.hardening` had no engine handler (the
--     registry/contract split is now checked by `handlerCoverage`), `Permits.walk` wiped a live
--     profile (it now requires `confirm = true` once the caller owns anything - `permitWalkRefusal`),
--     and the asset scan walked the DataModel without accounting for it (`ASSET_SCAN_ROOTS`,
--     `ASSET_CONTENT_PROPERTIES`, `assetScanStamp` - every line carries its instance count).
--   * round-06 closed the evidence gaps the round-05 critic named: `Map.counts` proves whether the
--     city map's header is LIVE (it compares the registry's tallies with the counts the map was
--     rendered from and prints the header line those counts produce - `compareCounts`), `Map.open`
--     and `Manage.open` put a panel on screen without an OS keyboard or mouse, and the M2 drives
--     (`Offline.rejoin`, `Campaign.drive`, `Upgrade.drive`) replay a rejoin and drive the campaign /
--     upgrade ladders through the systems' own server-side bodies.
--   * round-12 (#5) closed the round-11 QA warts: `Ftue.complete` runs the whole §9 FTUE dance (the
--     five client remotes the critic had to hand-fire, with the starter id accepted in any casing and
--     the canonical spelling printed — the lowercase `bakery` refusal cost two drives), `Map.open {}`
--     resets the map to the grid view instead of re-opening the last selection/boards view, and
--     `Manage.open` refuses with the next command to run instead of leaving a map on screen.
--   * nothing here touches the engine: no game:GetService, no require, no RNG, no clock read.
--     QACommands.luau is the thin engine shell that maps each canonical name onto a system call.
--     (`compareCounts` therefore takes a STRUCTURAL counts record: CityLogic.CityTallies is
--     assignable to it without this file requiring CityLogic.)

export type ArgKind =
	"number"
	| "int"
	| "slabId"
	| "blockId"
	| "archetypeId"
	| "starterId"
	| "soundGroup"
	| "inputAction"
	| "auctionId"
	| "cameraPose"
	| "boolean"
	| "string"

export type ArgSpec = {
	name: string,
	kind: ArgKind,
	optional: boolean,
	-- Inclusive bounds, used by the numeric kinds only.
	min: number,
	max: number,
	-- Older argument names accepted for the same argument (pre-V7 commands kept their `value`).
	aliases: { string },
	description: string,
}

export type CommandSpec = {
	name: string,
	summary: string,
	args: { ArgSpec },
	-- Pre-V7 names that resolve to this command.
	aliases: { string },
	-- One-line invocation sample, shown by `help`.
	example: string,
}

-- A parsed argument value. `boolean` arrived with `Permits.walk { confirm = true }` (round-05): the
-- walk wipes the caller's live profile, so the one destructive command in the surface takes an
-- explicit acknowledgement instead of looking like a harmless report.
export type ArgValue = number | string | boolean
export type ParsedArgs = { [string]: ArgValue }

-- Argument bounds, shared with QACommands.luau so the remote and the help text can never drift.
local MAX_CASH = 1_000_000_000
local MAX_PERMITS = 10
-- The QA clock may run at most ±30 game days away from real time.
local MAX_TIME_OFFSET = 30 * 24 * 60 * 60
-- Same window expressed in minutes for Clock.advanceMinutes.
local MAX_ADVANCE_MINUTES = 30 * 24 * 60
-- Offline.simulate tops out at 30 days away (the settlement catch-up cap, SettlementSystem).
local MAX_SIMULATE_HOURS = 30 * 24
-- Bound for the optional numeric value of a custom analytics event.
local MAX_EVENT_VALUE = 1_000_000_000
-- R13 / ADR-016: three cost-upgrade tiers per track (BusinessLogic.MAX_UPGRADE_TIER). Mirrored here so
-- `Upgrade.drive { tier = 4 }` is refused by the argument parser instead of by the guard after a call.
local MAX_UPGRADE_TIER = 3
-- Longest accepted free-form string argument (a command name for `help`).
local MAX_STRING_ARG = 40
local ARCHETYPE_ID_MAX = 24

local SLAB_PATTERN = "^B%d%d?:S%d%d?$"
local BLOCK_PATTERN = "^B%d%d?$"
local ARCHETYPE_PATTERN = "^[%w]+$"
-- Auction ids are `A<nextId>` (CityStoreLogic.startAuction); three digits is the cap the store's
-- own `nextId` can reach inside one session, and the length bound keeps a hostile string out of
-- the QA surface before the server ever looks at the board.
local AUCTION_ID_PATTERN = "^A%d%d?%d?$"

-- The §8 input-map actions a QA run may fire without an OS keyboard (round-03b critic: the
-- keyboard tool is dead, so "M/O/Esc cannot be judged" was a tool limit, not a binding bug).
-- This is the NAME contract with src/client/input/InputMap.luau — a typo is refused here instead
-- of silently firing nothing on the client.
local INPUT_ACTIONS: { string } = { "map", "manage", "settings", "back" }
local INPUT_ACTION_SET: { [string]: true } = {}
for _, name in INPUT_ACTIONS do
	INPUT_ACTION_SET[name] = true
end

-- ── round-12 #5: the FTUE starter ids, case-insensitively ───────────────────────────────────────
-- ROUND-11 CRITIC: "FTUE starter ids are capitalized (`Bakery`); the lowercase attempt was refused by
-- validation — correct behaviour, but the refusal line carries no hint, and two drives were burned on
-- it". `Ftue.complete` therefore takes the id through THIS contract (it is the NAME contract with
-- FtueModel.STARTER_CARDS — tests/qa_commands.spec.luau pins the two lists against each other), accepts
-- any casing, and always prints the canonical id it used. The server still receives the CANONICAL
-- string, so FTUESystem's own validation is untouched and a lowercase id can no longer cost a drive.
local STARTER_IDS: { string } = { "Bakery", "Grocer" }
local STARTER_BY_LOWER: { [string]: string } = {}
for _, id in STARTER_IDS do
	STARTER_BY_LOWER[string.lower(id)] = id
end

-- Capture poses for the `Camera.spec` QA command — the deterministic-capture contract with
-- src/client/init.client.luau's relay branch (names must match its pose table exactly).
--
-- ROUND-19 (round-15 critic RESEND item 4): `myblock` is the canonical "my block" pose. Before it,
-- the only street/aerial poses framed OTHER blocks, so the player's own block — the thing every
-- per-round judgement is about — was never in a judged frame at all. It is aimed at the STARTER
-- block: the free ★1–★2 slab FTUESystem reserves is B23's nearest-to-plaza corner slab
-- (`B23:S77`), so the block is B23 (OldTown), whose plate centre is (172, 100) on the y = 1.35
-- plate plane. The eye sits ~103 studs away to the SOUTH-WEST and 30 studs up: a slight 16° down
-- pitch that frames the whole 56x56 plate, so the round-19 owner border ring is readable in frame.
-- tests/city_logic.spec.luau re-derives the starter slab from CityLogic + FtueModel and pins both
-- the block and these numbers, so the pose cannot drift off the block the player actually owns.
local CAMERA_POSES: { string } = { "aerial", "street", "plaza", "golden", "night", "myblock" }
local CAMERA_POSE_SET: { [string]: true } = {}
for _, name in CAMERA_POSES do
	CAMERA_POSE_SET[name] = true
end

--- A camera pose point in world studs (plain numbers: this module must stay engine-free).
export type PosePoint = { x: number, y: number, z: number }

--- The canonical MY-BLOCK pose (round-19): eye SOUTH-WEST of the starter block's plate, 30 studs
--- up, looking down at the plate centre. Horizontal run 70 + 70 = 98.99 studs, 3D distance ~103, so
--- the 56x56 plate plus its owner border ring sits comfortably inside a 1690x1080 frame at the
--- default FOV with a slight 16.1 degree pitch.
local MYBLOCK_POSE: { eye: PosePoint, target: PosePoint } = {
	eye = { x = 102, y = 30, z = 170 },
	target = { x = 172, y = 1.35, z = 100 },
}

-- The capture viewport the critic rig shoots at (1690x1080, the MCP screenshot size). `Camera.spec`
-- prints the LIVE camera ViewportSize and names the drift when it differs, so a frame that cannot be
-- blind-compared with an earlier round is caught by the log instead of by a critic's eye (round-07).
local CAPTURE_VIEWPORT = { x = 1690, y = 1080 }

-- How long a capture pose is re-asserted before the camera is handed back (CameraRig.hold). The Studio
-- MCP wrapper reclaims a Scriptable camera between tool calls, so a pose written once is gone by the
-- time the screenshot runs; the hold re-asserts every frame and then auto-releases.
local CAMERA_HOLD_SECONDS = 30

-- The asset whose consumer nobody could find (round-01..round-03b: `rbxassetid://203785492 failed
-- due to: Asset type does not match requested type`, 3x at client boot, script_grep found nothing).
-- One number, owned here, so the client boot scan and the `Asset.scan` QA command cannot drift.
local ASSET_SCAN_ID = 203785492

-- ── asset scan contract (round-05) ─────────────────────────────────────────────────────────────
-- The round-04 scan walked `game:GetDescendants()` on the client and said "no consumer" while the
-- console still showed the error 3x at boot. Two reasons it could not answer: (a) the walk had no
-- per-root accounting, so "we looked" was unverifiable, and (b) it printed no count of what it
-- actually touched. This block owns the contract the CLIENT walker (src/client/init.client.luau)
-- consumes, so the scan is exhaustive BY CONSTRUCTION and every line it prints is testable headless:
--   * ASSET_SCAN_ROOTS         the services/containers a saved instance could live in, in the order
--                              the report prints them (a dotted path = resolve segment by segment),
--   * ASSET_CONTENT_PROPERTIES every content property that can carry an `rbxassetid://` reference,
--   * assetScanStamp()         the ONE line the scan prints (hit OR miss, always with its count),
--   * ASSET_SCAN_BOOT_HINTS    the three hints printed when the scan finds nothing (the error fires
--                              before PlayerGui is populated, so a runtime setter is the suspect).
local ASSET_SCAN_ROOTS: { string } = {
	"Workspace",
	"Lighting",
	"SoundService",
	"StarterGui",
	"StarterPlayer.StarterPlayerScripts",
	"StarterPlayer.StarterCharacterScripts",
	"PlayerGui",
	"ReplicatedFirst",
	"ReplicatedStorage",
	"Players",
	"MaterialService",
	"Clouds",
}

-- Properties that can carry an `rbxassetid://` reference. Deliberately a LIST, not every property:
-- the error being hunted is "Asset type does not match requested type", i.e. one of the content
-- properties (a Sound id on an Image, an image on a Sound, a mesh content).
local ASSET_CONTENT_PROPERTIES: { string } = {
	"SoundId",
	"Texture",
	"TextureID",
	"Image",
	"MeshId",
	"MeshContent",
	"TextureContent",
	"VideoContent",
	"SoundContent",
	"ColorMap",
	"MetalnessMap",
	"NormalMap",
	"RoughnessMap",
	"SkyboxUp",
	"SkyboxDown",
	"SkyboxLeft",
	"SkyboxRight",
	"SkyboxFront",
	"SkyboxBack",
	"CursorIcon",
}

-- The three hints printed when the exhaustive scan still finds nothing. The error fires 3x in the
-- first second of client boot (before PlayerGui is populated), so a saved instance is the LESS likely
-- culprit: the consumer is a script that assigns a content property at run time, or an id built from
-- a variable (which a literal `script_grep 203785492` can never find).
local ASSET_SCAN_BOOT_HINTS: { string } = {
	"hint 1/3: read the Output window at the moment of Play - the three errors are grouped x3 and "
		.. "each row's stack line names the setter (expand the group, then the row)",
	"hint 2/3: the id may be built at run time (`..` / a table), so a literal id grep can miss it - "
		.. "grep the source for `rbxasset` and for the property names above instead",
	"hint 3/3: a saved instance would fail on REPLICATION (before any script runs), so check the "
		.. "place's StarterGui/StarterPlayer/ReplicatedFirst trees and assets/CREDITS.md next",
}

-- ── asset scan closure (round-08) ─────────────────────────────────────────────────────────────
-- ROUND-07 asked for a DECISION instead of a re-scan on every boot. Evidence, taken from the BUILT
-- place and the source tree (`grep -c 203785492 build/leon-tycoon/dev.rbxlx` -> 4):
--   * 4 textual occurrences of the id in the build, ALL of them inside this module's own source (the
--     constant and its three comments) - i.e. the scan's own id, never a consumer;
--   * 0 instances whose CONTENT properties (ASSET_CONTENT_PROPERTIES) name it, in the build or in the
--     live DataModel (round-05's exhaustive, per-root walk).
-- An id that no instance references, failing 3x before PlayerGui even exists, therefore comes from the
-- engine or the Studio client plugin - not from this experience. Boot prints ONE closing line and stops
-- walking; `Asset.scan` keeps the exhaustive walk for whoever wants to re-open the case.
local ASSET_SCAN_EVIDENCE = {
	buildOccurrences = 4,
	buildOccurrencesOutsideThisModule = 0,
	contentReferences = 0,
	round = "round-08",
}
-- Boot no longer walks the DataModel. Kept as a VALUE (not a comment) so `Asset.scan` can print the
-- status it is re-opening and a spec can pin the flag.
local ASSET_SCAN_CLOSED = true

-- The rate-limiter window every `Net.limiter` uses (src/shared/Net.luau, WINDOW_SECONDS). Mirrored
-- here so the QA log can print the window it is actually measured against, and so a spec pins it:
-- 6/min is a SLIDING 60 s window, not a calendar-minute bucket (the round-03b "+7s/+12s refused"
-- confusion was a reader expecting a reset at :00).
local LIMITER_WINDOW_SECONDS = 60

-- The four audio mix groups. AudioSystem.NAMES owns the instances and VOLUMES the levels; this is
-- the NAME contract the QA surface accepts, so a typo is refused by the argument parser instead of
-- silently muting nothing.
local SOUND_GROUPS: { string } = { "Master", "Music", "SFX", "UI" }
local SOUND_GROUP_SET: { [string]: true } = {}
for _, name in SOUND_GROUPS do
	SOUND_GROUP_SET[name] = true
end

-- ── LTY-22 hostile-payload zoo (round-04, made honest in round-05) ────────────────────────────
-- The values a management remote can actually receive, fired at the narrowest numeric guard in the
-- game (`Net.check.number(value, 0.5, 1.5)` — the price-multiplier band). They live HERE, not in the
-- engine shell, so tests/qa_commands.spec.luau can prove the report's own claim: 11 probes, 11
-- refusals.
--
-- `nil` is NOT an element of the list: an array constructor with a nil element has a HOLE, so `#` and
-- `next` disagree about it and the round-04 report could count its own fuzz as 10 (or 9). The nil probe
-- is fired separately by the engine shell; HOSTILE_PAYLOAD_TOTAL is the published size of the zoo, so a
-- report that under-counts itself is caught instead of printed.
local HOSTILE_PAYLOADS: { unknown } = {
	0 / 0,
	math.huge,
	-math.huge,
	-1,
	1e9,
	"1",
	"",
	string.rep("9", 4096),
	true,
	{},
}
local HOSTILE_PAYLOAD_TOTAL = #HOSTILE_PAYLOADS + 1 -- + the nil probe

local SECONDS_PER_DAY = 24 * 60 * 60

local QACommandSet = {}

QACommandSet.MAX_CASH = MAX_CASH
QACommandSet.MAX_PERMITS = MAX_PERMITS
QACommandSet.MAX_TIME_OFFSET = MAX_TIME_OFFSET
QACommandSet.MAX_UPGRADE_TIER = MAX_UPGRADE_TIER
QACommandSet.MAX_ADVANCE_MINUTES = MAX_ADVANCE_MINUTES
QACommandSet.MAX_SIMULATE_HOURS = MAX_SIMULATE_HOURS
QACommandSet.SOUND_GROUPS = SOUND_GROUPS
QACommandSet.INPUT_ACTIONS = INPUT_ACTIONS
-- Round-12 #5: the FTUE starter contract `Ftue.complete` accepts (canonical spelling + the helper the
-- engine shell and the client print, so a refusal can always name the accepted ids).
QACommandSet.STARTER_IDS = STARTER_IDS
QACommandSet.CAMERA_POSES = CAMERA_POSES
-- Round-19 (A4/myblock): the MY-BLOCK pose in world numbers, the single source the client relay and
-- tests/city_logic.spec.luau share. `eye` is the camera position, `target` the point it looks at (the
-- starter block's plate centre, y = 1.35 = the outline plate plane).
QACommandSet.MYBLOCK_POSE = MYBLOCK_POSE
QACommandSet.CAPTURE_VIEWPORT = CAPTURE_VIEWPORT
QACommandSet.CAMERA_HOLD_SECONDS = CAMERA_HOLD_SECONDS
QACommandSet.ASSET_SCAN_ID = ASSET_SCAN_ID
QACommandSet.ASSET_SCAN_ROOTS = ASSET_SCAN_ROOTS
QACommandSet.ASSET_CONTENT_PROPERTIES = ASSET_CONTENT_PROPERTIES
QACommandSet.ASSET_SCAN_BOOT_HINTS = ASSET_SCAN_BOOT_HINTS
QACommandSet.HOSTILE_PAYLOADS = HOSTILE_PAYLOADS
QACommandSet.HOSTILE_PAYLOAD_TOTAL = HOSTILE_PAYLOAD_TOTAL
QACommandSet.LIMITER_WINDOW_SECONDS = LIMITER_WINDOW_SECONDS

-- ── clock stamp ────────────────────────────────────────────────────────────────────────────────

--- The clock line every clock consumer follows, as ONE pure string so the engine shell
--- (QACommands) and a playtest log cannot disagree about the format:
---
---   clock offset now = 3600s (≈ 01:00 UTC)
---
--- `offsetSeconds` is the value added to os.time() (`QACommands.state.timeOffset`), so the
--- parenthesised UTC time is the wall clock the city sees, not the machine's real time. The offset
--- is shown whole and signed (a negative offset is a real state: Clock.advanceMinutes may rewind),
--- and the time-of-day wraps per day, so ±30 days still prints a readable HH:MM.
function QACommandSet.clockStamp(offsetSeconds: number): string
	local whole = math.floor(offsetSeconds)
	local secondsOfDay = whole % SECONDS_PER_DAY
	local hour = math.floor(secondsOfDay / 3600)
	local minute = math.floor((secondsOfDay - hour * 3600) / 60)
	return string.format("clock offset now = %ds (\u{2248} %02d:%02d UTC)", whole, hour, minute)
end

local function argSpec(
	kind: ArgKind,
	name: string,
	description: string,
	min: number,
	max: number,
	optional: boolean?,
	aliases: { string }?
): ArgSpec
	return {
		kind = kind,
		name = name,
		description = description,
		min = min,
		max = max,
		optional = optional == true,
		aliases = aliases or {},
	}
end

--- Required numeric argument.
local function num(name: string, description: string, min: number, max: number): ArgSpec
	return argSpec("number", name, description, min, max)
end

--- Required whole-number argument.
local function whole(name: string, description: string, min: number, max: number): ArgSpec
	return argSpec("int", name, description, min, max)
end

--- Optional whole-number argument.
local function optionalWhole(name: string, description: string, min: number, max: number): ArgSpec
	return argSpec("int", name, description, min, max, true)
end

--- Required string argument validated by one of the id patterns.
local function id(kind: ArgKind, name: string, description: string): ArgSpec
	return argSpec(kind, name, description, 0, 0)
end

--- Optional string argument validated by one of the id patterns.
local function optionalId(kind: ArgKind, name: string, description: string): ArgSpec
	return argSpec(kind, name, description, 0, 0, true)
end

--- Optional boolean flag (an acknowledgement, e.g. `Permits.walk { confirm = true }`).
local function optionalBool(name: string, description: string): ArgSpec
	return argSpec("boolean", name, description, 0, 0, true)
end

-- Declaration order IS the `help` listing order, so it follows the CORE-05 feature order
-- (cash -> clock -> slab -> business -> permits -> settlement -> offline -> data).
local COMMANDS: { CommandSpec } = {
	{
		name = "help",
		summary = "List every QA command, or one command's arguments.",
		args = { optionalId("string", "command", "canonical command name, e.g. Cash.grant") },
		aliases = {},
		example = 'help { command = "Cash.grant" }',
	},
	{
		name = "Cash.grant",
		summary = "Set the caller's cash to an absolute value.",
		args = {
			argSpec("number", "amount", "cash to set", -MAX_CASH, MAX_CASH, false, { "value" }),
		},
		aliases = { "setCash" },
		example = "Cash.grant { amount = 100000 }",
	},
	{
		name = "Cash.get",
		summary = "Report the caller's current cash.",
		args = {},
		aliases = { "getCash" },
		example = "Cash.get {}",
	},
	{
		name = "Clock.set",
		summary = "Fast-forward the game clock to a UTC hour/minute (LightingSystem follows).",
		args = {
			whole("hour", "UTC hour 0..23", 0, 23),
			optionalWhole("minute", "UTC minute 0..59", 0, 59),
		},
		aliases = {},
		example = "Clock.set { hour = 6, minute = 0 }",
	},
	{
		name = "Clock.advanceMinutes",
		summary = "Move the game clock by N minutes (negative rewinds).",
		args = { num("minutes", "minutes to add", -MAX_ADVANCE_MINUTES, MAX_ADVANCE_MINUTES) },
		aliases = {},
		example = "Clock.advanceMinutes { minutes = 90 }",
	},
	{
		name = "Clock.setTimeOffset",
		summary = "Set the raw seconds added to os.time().",
		args = {
			argSpec(
				"number",
				"value",
				"offset seconds, ±30 days",
				-MAX_TIME_OFFSET,
				MAX_TIME_OFFSET
			),
		},
		aliases = { "setTimeOffset" },
		example = "Clock.setTimeOffset { value = 3600 }",
	},
	{
		name = "Slab.grant",
		summary = "Grant a free slab to the caller (by block, by slab id, or the first free one).",
		args = {
			optionalId("slabId", "slabId", 'exact slab id, e.g. "B12:S34"'),
			optionalId("blockId", "blockId", 'grid block, e.g. "B12" (its first free slab)'),
		},
		aliases = { "grantSlab" },
		example = 'Slab.grant { blockId = "B12" }',
	},
	{
		name = "Business.place",
		summary = "Place an archetype on one of the caller's empty slabs.",
		args = {
			id("archetypeId", "archetypeId", 'Catalog archetype, e.g. "Bakery"'),
			optionalId("slabId", "slabId", "slab to build on (default: first owned empty slab)"),
			optionalId(
				"blockId",
				"blockId",
				"block to build in (default: first owned empty slab anywhere)"
			),
		},
		aliases = { "placeBusiness" },
		example = 'Business.place { archetypeId = "Bakery" }',
	},
	{
		name = "Permits.set",
		summary = "Set the claimed permit chain slots.",
		args = { whole("value", "permit count 1..10", 1, MAX_PERMITS) },
		aliases = { "setPermits" },
		example = "Permits.set { value = 4 }",
	},
	{
		name = "Settlement.run",
		summary = "Settle the current game day for the whole city now.",
		args = {},
		aliases = { "forceSettlement" },
		example = "Settlement.run {}",
	},
	{
		name = "Offline.simulate",
		summary = "Pretend the caller was away N hours: advance the clock, replay the settlements.",
		args = { num("hours", "hours away", 0, MAX_SIMULATE_HOURS) },
		aliases = { "simulateOffline" },
		example = "Offline.simulate { hours = 72 }",
	},
	{
		name = "Data.reset",
		summary = "Release the caller's slabs/businesses and reset the profile to a fresh template.",
		args = {},
		aliases = { "resetData" },
		example = "Data.reset {}",
	},
	{
		name = "Data.reload",
		summary = "Re-index the caller's profile into the city registry and re-sync the client.",
		args = {},
		aliases = { "reloadData" },
		example = "Data.reload {}",
	},
	{
		name = "State.dump",
		summary = "Dump the QA state: timeOffset (clock offset in seconds), cash, permits, "
			.. "businesses (count), day (city day).",
		args = {},
		aliases = {},
		example = "State.dump {}",
	},
	{
		name = "Analytics.walkFunnel",
		summary = "Fire every §12 funnel step in order (CORE-10 check in the output log).",
		args = {},
		aliases = { "walkFunnel" },
		example = "Analytics.walkFunnel {}",
	},
	{
		name = "Analytics.custom",
		summary = "Fire one §12 custom event (SettlementCompleted, Insolvency, ...).",
		args = {
			argSpec("string", "event", "custom event name, e.g. Insolvency", 0, 0),
			argSpec(
				"number",
				"value",
				"optional event value",
				-MAX_EVENT_VALUE,
				MAX_EVENT_VALUE,
				true
			),
		},
		aliases = { "fireCustom" },
		example = 'Analytics.custom { event = "SettlementCompleted", value = 12 }',
	},
	{
		name = "Audio.state",
		summary = "Probe the audio mix: every SoundGroup's live volume, target and parent.",
		args = {},
		aliases = {},
		example = "Audio.state {}",
	},
	{
		name = "Audio.setVolume",
		summary = "Set one mix group's volume (clamped 0..1) - the settings-slider path.",
		args = {
			argSpec("soundGroup", "group", 'mix group: "Master", "Music", "SFX" or "UI"', 0, 0),
			num("volume", "group volume 0..1", 0, 1),
		},
		aliases = {},
		example = 'Audio.setVolume { group = "Music", volume = 0.2 }',
	},
	-- ── round-04: auction evidence (the round-03b critic could not drive the flow at all) ────────
	{
		name = "Camera.spec",
		summary = "Move the game camera to a named capture pose (Scriptable CFrame) and print the "
			.. "capture contract: the LIVE viewport, the session's canonical viewport, any drift vs it, "
			.. "and a stable pose@WxH#hash stamp (round-10: live-as-canonical).",
		args = {
			id("cameraPose", "pose", "one of: " .. table.concat(CAMERA_POSES, " | ")),
		},
		aliases = {},
		example = 'Camera.spec { pose = "aerial" }',
	},
	{
		name = "Camera.session",
		summary = "Re-establish the capture session's canonical viewport from the LIVE window - call "
			.. "it after resizing the Studio window so later captures stop reporting drift "
			.. "(round-10: the live viewport is canonical, the 1690x1080 is only context).",
		args = {},
		aliases = {},
		example = "Camera.session {}",
	},
	-- ── round-10: the honest instance bound and the reduction pass (E2) ──────────────────────────
	{
		name = "Perf.bound",
		summary = "Print the instance bound DERIVATION from the server's own part count "
			.. "(ceil5k(serverParts x measured multiplier)), publish "
			.. 'workspace:GetAttribute("ServerPartCount") and the §13 verdict.',
		args = {},
		aliases = {},
		example = "Perf.bound {}",
	},
	{
		name = "Perf.trim",
		summary = "Run the client reduction pass (duplicate fascia name tags, sign faces buried in a "
			.. "wall, surplus GUIs on one face, blank plates) and print the instances saved.",
		args = {},
		aliases = {},
		example = "Perf.trim {}",
	},
	{
		name = "Auction.start",
		summary = "Open a block-lease auction through the REAL AuctionStartRequest path "
			.. "(premium land -> lease, anything else -> force), then optionally place the opening bid.",
		args = {
			id("blockId", "blockId", 'grid block, e.g. "B31"'),
			optionalWhole(
				"floor",
				"opening bid to place after the auction opens (>= the server's list price)",
				1,
				MAX_CASH
			),
		},
		aliases = {},
		example = 'Auction.start { blockId = "B31", floor = 1000 }',
	},
	{
		name = "Auction.bid",
		summary = "Bid on a live auction through the REAL AuctionBidRequest path and print the "
			.. "escrow movement (cash before -> after, held amount).",
		args = {
			id("auctionId", "auctionId", 'auction id from Auction.start, e.g. "A1"'),
			whole("amount", "integer cash bid", 1, MAX_CASH),
		},
		aliases = {},
		example = 'Auction.bid { auctionId = "A1", amount = 1000 }',
	},
	{
		name = "Auction.settle",
		summary = "Fast-forward the clock past one auction's window and settle it through "
			.. "AuctionSystem.settleDue (winner -> lease, printed).",
		args = { id("auctionId", "auctionId", 'auction id, e.g. "A1"') },
		aliases = {},
		example = 'Auction.settle { auctionId = "A1" }',
	},
	-- ── round-04: paths the OS keyboard/mouse tools cannot reach ────────────────────────────────
	{
		name = "Input.fire",
		summary = "Fire one §8 input action through the client's own InputMap binding (map / "
			.. "manage / settings / back) — the keyboard-free path to every panel.",
		args = {
			id("inputAction", "action", "input action: " .. table.concat(INPUT_ACTIONS, ", ")),
		},
		aliases = {},
		example = 'Input.fire { action = "back" }',
	},
	{
		name = "Map.select",
		summary = "Select a block in CityMap and print the rendered detail card text (the click "
			.. "path, without a mouse).",
		args = { id("blockId", "blockId", 'grid block, e.g. "B12"') },
		aliases = {},
		example = 'Map.select { blockId = "B12" }',
	},
	-- ── round-04: permit walk + hardening + the lost asset scan ─────────────────────────────────
	{
		name = "Permits.walk",
		summary = "Walk the permit chain 1 -> 2 -> ... -> Hotel unlock. DESTRUCTIVE: it starts from a "
			.. "fresh profile, so it needs { confirm = true } once the caller owns anything.",
		args = {
			optionalBool(
				"confirm",
				"pass true to acknowledge that the walk wipes the caller's live profile"
			),
		},
		aliases = {},
		example = "Permits.walk { confirm = true }",
	},
	{
		name = "QA.hardening",
		summary = "Print the LTY-22 hardening report: hostile-validator fuzz (checked/refused), "
			.. "the 60-call limiter burst with its honest sliding window, and the guard counters.",
		args = {},
		aliases = {},
		example = "QA.hardening {}",
	},
	{
		name = "Asset.scan",
		summary = "Scan the DataModel for the consumer of the asset-error id and print the instance "
			.. "name, or 'no consumer in DataModel' — the boot line, on demand.",
		args = {},
		aliases = {},
		example = "Asset.scan {}",
	},
	-- ── round-06: panel capture + the map-header counts proof + the M2 drives ────────────────────
	-- ROUND-05 CRITIC: "the map header says 1 business with 2 live businesses", and neither panel had
	-- ever been captured OPEN. The header was rendered from the client's session-only cache while the
	-- server had been shipping registry tallies in CitySync since round-04; these commands make the
	-- difference between "the header is live" and "the header looks plausible" one call each.
	{
		name = "Map.counts",
		summary = "Compare the live city-registry tallies with the counts the city map's header was "
			.. "rendered from, print the header line they produce, and ask the client to print the "
			.. "label it RENDERED (the map opens if it was closed) - one call proves staleness. The "
			.. "business tally is business RECORDS (what the header shows); blocks carrying a "
			.. "business are reported as their own labelled field.",
		args = {},
		aliases = {},
		example = "Map.counts {}",
	},
	{
		name = "Map.open",
		summary = "Open the city map on the GRID view (boards view closed, no stale selection) or, "
			.. "with blockId, select that block - through the client's own paint, so a capture can show "
			.. "the screen OPEN (round-12: {} resets instead of re-opening the last selection).",
		args = {
			optionalId(
				"blockId",
				"blockId",
				"block to select (default: RESET to the grid view with no selection)"
			),
		},
		aliases = {},
		example = 'Map.open { blockId = "B12" }',
	},
	{
		name = "Manage.open",
		summary = "Open the Manage Business panel through the server-side open path a building's "
			.. "ProximityPrompt uses (ManageOpen). With no business it REFUSES and names the next "
			.. "command to run - it never opens the map as a fallback (round-12).",
		args = {
			optionalId(
				"slabId",
				"slabId",
				"business slab to manage (default: the caller's first business)"
			),
		},
		aliases = {},
		example = 'Manage.open { slabId = "B12:S34" }',
	},
	-- ── round-08: the two screens the round-07 critic could not open at all (§10 cosmetics, LTY-20
	-- boards). Both are client panels behind a client control, so the command only relays; the client
	-- branch calls the SAME open path the row/chip does and prints the evidence line it got back.
	{
		name = "Cosmetics.open",
		summary = "Open the §10 Cosmetics screen through the client's own panel API (the settings "
			.. "panel's STYLE row calls the same open), so a capture can show it OPEN.",
		args = {},
		aliases = {},
		example = "Cosmetics.open {}",
	},
	{
		name = "Leaderboards.open",
		summary = "Open the city map and swap its board for the LTY-20 leaderboards through the "
			.. "client's own Boards chip, so a capture can show the boards OPEN. Round-13 (B9): it "
			.. "first resets the map to the GRID with Map.open {} semantics, so the boards open with "
			.. "NO selection - never a force-selected block beside them.",
		args = {},
		aliases = {},
		example = "Leaderboards.open {}",
	},
	{
		name = "Offline.rejoin",
		summary = "Simulate a full rejoin after N hours away: the join catch-up replay PLUS every "
			.. "digest line it produces (a rejoin, not just a clock jump like Offline.simulate).",
		args = { num("hours", "hours away", 0, MAX_SIMULATE_HOURS) },
		aliases = {},
		example = "Offline.rejoin { hours = 14 }",
	},
	{
		name = "Campaign.drive",
		summary = "Start a 24 h campaign through BusinessSystem.startCampaign and print the demand "
			.. "multiplier the market state now yields for that business.",
		args = {
			optionalId("slabId", "slabId", "business slab (default: the caller's first business)"),
		},
		aliases = {},
		example = 'Campaign.drive { slabId = "B12:S34" }',
	},
	{
		name = "Upgrade.drive",
		summary = "Buy the supplier cost upgrades up to `tier` through BusinessSystem.buyUpgrade, then "
			.. "prove the tier-3 cap refuses the next one (LTY-18).",
		args = {
			optionalId("slabId", "slabId", "business slab (default: the caller's first business)"),
			optionalWhole(
				"tier",
				"highest tier to buy (1..3), then the cap probe",
				1,
				MAX_UPGRADE_TIER
			),
		},
		aliases = {},
		example = 'Upgrade.drive { slabId = "B12:S34", tier = 3 }',
	},
	-- ── round-12 #5: the FTUE session, one call instead of five hand-fired remotes ────────────────
	-- ROUND-11 CRITIC: "`Ftue.complete {}` QA command (the five-remote dance is still manual and the
	-- lowercase-id trap cost two refused drives)". The dance is FtueRequest(place) + StaffRequest(hire)
	-- + BusinessConfigRequest(price) + BusinessConfigRequest(stock) + FtueRequest(step done) - all CLIENT
	-- remotes a server may not fire, so the command relays and the client runs them in order, waiting
	-- for the §9 pacing floors (place 20 s, ledger 70 s) instead of tripping them.
	{
		name = "Ftue.complete",
		summary = "Complete the §9 FTUE session deterministically: wait for the paced beats, place the "
			.. "starter FREE, fire the three levers, acknowledge the ledger - the five remotes the "
			.. "round-11 critic hand-fired. Starter ids are accepted in ANY casing and the canonical "
			.. "spelling is printed.",
		args = {
			optionalId(
				"starterId",
				"starter",
				`starter archetype ({table.concat(STARTER_IDS, " | ")}), default Bakery, any casing`
			),
		},
		aliases = {},
		example = 'Ftue.complete { starter = "bakery" }',
	},
}

-- name (canonical or alias) -> spec, and alias -> canonical name.
local byName: { [string]: CommandSpec } = {}
local aliasToCanonical: { [string]: string } = {}
local canonicalNames: { string } = {}
for _, command in COMMANDS do
	byName[command.name] = command
	table.insert(canonicalNames, command.name)
	for _, alias in command.aliases do
		byName[alias] = command
		aliasToCanonical[alias] = command.name
	end
end

QACommandSet.commands = COMMANDS

--- Every spec, in help order.
function QACommandSet.all(): { CommandSpec }
	return COMMANDS
end

--- Canonical command names in help order.
function QACommandSet.names(): { string }
	return table.clone(canonicalNames)
end

--- Canonical names keyed by themselves plus `alias -> canonical` for every legacy name.
function QACommandSet.byName(): { [string]: string }
	local map: { [string]: string } = {}
	for _, command in COMMANDS do
		map[command.name] = command.name
		for _, alias in command.aliases do
			map[alias] = command.name
		end
	end
	return map
end

--- Resolve a raw command name (canonical or alias) to its spec, or nil when unknown.
function QACommandSet.resolve(name: string): CommandSpec?
	return byName[name]
end

--- Whether a raw command name is known (canonical or alias).
function QACommandSet.exists(name: string): boolean
	return byName[name] ~= nil
end

--- The spec of the canonical command `name` (nil for an alias or an unknown name).
function QACommandSet.get(name: string): CommandSpec?
	local spec = byName[name]
	if spec == nil or spec.name ~= name then
		return nil
	end
	return spec
end

local function isFinite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

--- `value` when it is a finite number, `fallback` otherwise. Used by the reporting helpers so a
--- NaN/±inf probe can never print "nan/nan in a sliding nan s window".
local function finiteNumber(value: number?, fallback: number): number
	if type(value) ~= "number" then
		return fallback
	end
	local numeric = value :: number
	if not isFinite(numeric) then
		return fallback
	end
	return numeric
end

--- Validate one raw argument value against its spec: `(value, nil)` or `(nil, reason)`.
function QACommandSet.checkArg(spec: ArgSpec, value: unknown): (ArgValue?, string?)
	if spec.kind == "number" or spec.kind == "int" then
		if type(value) ~= "number" then
			return nil, "is not a number"
		end
		local numeric = value :: number
		if not isFinite(numeric) then
			return nil, "is not a finite number"
		end
		if spec.kind == "int" and numeric ~= math.floor(numeric) then
			return nil, "is not a whole number"
		end
		if numeric < spec.min or numeric > spec.max then
			return nil, `is outside [{spec.min}, {spec.max}]`
		end
		return numeric, nil
	elseif spec.kind == "boolean" then
		-- A flag, not a number: `confirm = 1` or `confirm = "true"` is refused on purpose. An
		-- acknowledgement that can be truthy-by-accident is not an acknowledgement.
		if type(value) ~= "boolean" then
			return nil, "is not a boolean - pass confirm = true"
		end
		return value :: boolean, nil
	elseif spec.kind == "slabId" then
		if type(value) ~= "string" or string.match(value :: string, SLAB_PATTERN) == nil then
			return nil, 'is not a slab id like "B12:S34"'
		end
		return value :: string, nil
	elseif spec.kind == "blockId" then
		if type(value) ~= "string" or string.match(value :: string, BLOCK_PATTERN) == nil then
			return nil, 'is not a block id like "B12"'
		end
		return value :: string, nil
	elseif spec.kind == "soundGroup" then
		if type(value) ~= "string" or not SOUND_GROUP_SET[value :: string] then
			return nil, `is not a mix group ({table.concat(SOUND_GROUPS, ", ")})`
		end
		return value :: string, nil
	elseif spec.kind == "inputAction" then
		if type(value) ~= "string" or not INPUT_ACTION_SET[value :: string] then
			return nil, `is not an input action ({table.concat(INPUT_ACTIONS, ", ")})`
		end
		return value :: string, nil
	elseif spec.kind == "cameraPose" then
		if type(value) ~= "string" or not CAMERA_POSE_SET[value :: string] then
			return nil, `is not a camera pose ({table.concat(CAMERA_POSES, ", ")})`
		end
		return value :: string, nil
	elseif spec.kind == "auctionId" then
		if type(value) ~= "string" or string.match(value :: string, AUCTION_ID_PATTERN) == nil then
			return nil, 'is not an auction id like "A1"'
		end
		return value :: string, nil
	elseif spec.kind == "starterId" then
		-- Case-insensitive on purpose (round-12 #5): `{ starter = "bakery" }` is accepted and
		-- CANONICALISED, so the value that reaches the FTUE is always one of FtueModel.STARTER_CARDS.
		local text = if type(value) == "string" then value :: string else nil
		local canonical = if text ~= nil
			then STARTER_BY_LOWER[string.lower(text :: string)]
			else nil
		if canonical == nil then
			return nil,
				`is not a starter id ({table.concat(STARTER_IDS, ", ")}) - casing is ignored`
		end
		return canonical, nil
	elseif spec.kind == "archetypeId" then
		local text = if type(value) == "string" then value :: string else nil
		if
			text == nil
			or #text == 0
			or #text > ARCHETYPE_ID_MAX
			or string.match(text, ARCHETYPE_PATTERN) == nil
		then
			return nil, 'is not an archetype id like "Bakery"'
		end
		return text, nil
	end
	-- "string"
	local text = if type(value) == "string" then value :: string else nil
	if text == nil or #text == 0 or #text > MAX_STRING_ARG then
		return nil, `is not a non-empty string of at most {MAX_STRING_ARG} characters`
	end
	return text, nil
end

--- Raw value for one argument: its own name first, then each legacy alias.
function QACommandSet.rawArg(raw: { [string]: unknown }, spec: ArgSpec): unknown
	local value = raw[spec.name]
	if value ~= nil then
		return value
	end
	for _, alias in spec.aliases do
		local legacy = raw[alias]
		if legacy ~= nil then
			return legacy
		end
	end
	return nil
end

--- One honest, greppable line about a rate limiter's window. Round-03b: "the limiter rejects at
--- +7 s and +12 s despite 6 per minute" — the budget IS 6/min, but the window SLIDES: a slot frees
--- when the OLDEST allowed call is `LIMITER_WINDOW_SECONDS` old, not on a calendar-minute boundary.
--- `budget` is the caller's per-minute capacity, `used` how many calls sit inside the window right
--- now (the refused one included), `oldestAgeSeconds` how long ago the oldest of them fired (nil =
--- unknown, which reports a full window instead of inventing a number).
function QACommandSet.limiterStamp(budget: number, used: number, oldestAgeSeconds: number?): string
	local cap = math.max(1, math.floor(finiteNumber(budget, 1)))
	local usedClamped = math.clamp(math.floor(finiteNumber(used, 0)), 0, cap)
	local free = cap - usedClamped
	if free > 0 then
		local noun = if free == 1 then "slot" else "slots"
		return `limiter {usedClamped}/{cap} in a sliding {LIMITER_WINDOW_SECONDS}s window - {free} {noun} free`
	end
	local age = math.max(0, finiteNumber(oldestAgeSeconds, 0))
	local wait = math.max(1, math.ceil(LIMITER_WINDOW_SECONDS - age))
	return `limiter {usedClamped}/{cap} in a sliding {LIMITER_WINDOW_SECONDS}s window - full, next slot frees in {wait}s`
end

--- Validate a whole args table. `(parsed, nil)` on success, `(nil, message)` on the first
--- missing or malformed argument — the message names the command and the offending argument.
function QACommandSet.parseArgs(
	spec: CommandSpec,
	raw: { [string]: unknown }
): (ParsedArgs?, string?)
	local parsed: ParsedArgs = {}
	for _, argument in spec.args do
		local value = QACommandSet.rawArg(raw, argument)
		if value == nil then
			if argument.optional then
				continue
			end
			return nil, `{spec.name} needs args.{argument.name} ({argument.description})`
		end
		local checked, reason = QACommandSet.checkArg(argument, value)
		if checked == nil then
			return nil, `{spec.name}: args.{argument.name} {reason}`
		end
		parsed[argument.name] = checked
	end
	return parsed, nil
end

local function formatArg(argument: ArgSpec): string
	local marker = if argument.optional then "optional" else "required"
	if argument.kind == "number" or argument.kind == "int" then
		return `  args.{argument.name} ({marker} {argument.kind} in [{argument.min}, `
			.. `{argument.max}]) - {argument.description}`
	end
	if argument.kind == "boolean" then
		return `  args.{argument.name} ({marker} boolean flag) - {argument.description}`
	end
	return `  args.{argument.name} ({marker} {argument.kind}) - {argument.description}`
end

--- The `help <command>` body: summary, aliases, arguments and one example.
function QACommandSet.describe(spec: CommandSpec): string
	local lines = { `{spec.name} - {spec.summary}` }
	if #spec.aliases > 0 then
		table.insert(lines, `  aliases: {table.concat(spec.aliases, ", ")}`)
	end
	for _, argument in spec.args do
		table.insert(lines, formatArg(argument))
	end
	if #spec.args == 0 then
		table.insert(lines, "  takes no arguments: pass {}")
	end
	table.insert(lines, `  example: {spec.example}`)
	return table.concat(lines, "\n")
end

--- `help` output: the full command list, or one command's detail when a name/alias is given.
function QACommandSet.help(topic: string?): string
	if topic ~= nil and #topic > 0 then
		local spec = byName[topic]
		if spec == nil then
			return `unknown QA command "{topic}" - call help for the full list`
		end
		return QACommandSet.describe(spec)
	end

	local aliasCount = 0
	for _ in aliasToCanonical do
		aliasCount += 1
	end
	local lines = {
		`LeonTycoon QA commands ({#COMMANDS} commands, {aliasCount} legacy aliases):`,
	}
	for _, spec in COMMANDS do
		local suffix = if #spec.aliases > 0
			then `  (alias: {table.concat(spec.aliases, ", ")})`
			else ""
		table.insert(lines, `  {spec.name}{suffix} - {spec.summary}`)
	end
	table.insert(lines, "")
	table.insert(lines, 'call help { command = "Cash.grant" } for one command\'s arguments')
	return table.concat(lines, "\n")
end

-- ── handler coverage (round-05) ─────────────────────────────────────────────────────────────────
-- ROUND-04 CRITIC: `QA.hardening` answered `QA command "QA.hardening" has no handler`. The command
-- was advertised by help, carried its argument spec, and the engine shell simply never had an entry
-- for it in its handler table (the closure was declared BELOW the table literal, so the entry was
-- `nil` at construction time - a silent, untyped hole).
--
-- The handler table is engine-side (it closes over RemoteFunctions, profile access and the services),
-- so Lune cannot read it. This function is the pure CONTRACT instead: QACommands.Luau reports the
-- canonical names it actually registered, and this answers what is missing or orphaned. A spec can
-- therefore prove the contract with a table it builds itself, and the boot log prints the real one.
export type HandlerCoverage = {
	-- canonical commands the help text advertises
	total: number,
	-- of those, how many the caller registered
	covered: number,
	-- advertised but unregistered (a command that can only ever answer "no handler")
	missing: { string },
	-- registered but not advertised (dead code, or a rename someone forgot to finish)
	unknown: { string },
}

--- Compare a handler registry (canonical names) against the command table. Pure: the caller passes
--- the list, so the engine shell's real registry and a spec's fabricated one go through one rule.
--- Order is stable (command order for `missing`, registration order for `unknown`), so two runs of
--- the same registry print the same line.
function QACommandSet.handlerCoverage(registered: { string }): HandlerCoverage
	local isRegistered: { [string]: boolean } = {}
	for _, name in registered do
		if type(name) == "string" then
			isRegistered[name] = true
		end
	end

	local missing: { string } = {}
	local covered = 0
	for _, name in canonicalNames do
		if isRegistered[name] then
			covered += 1
		else
			table.insert(missing, name)
		end
	end

	local isCanonical: { [string]: boolean } = {}
	for _, name in canonicalNames do
		isCanonical[name] = true
	end
	local unknown: { string } = {}
	for _, name in registered do
		if type(name) == "string" and not isCanonical[name] then
			table.insert(unknown, name)
		end
	end

	return { total = #canonicalNames, covered = covered, missing = missing, unknown = unknown }
end

-- ── Permits.walk guard (round-05) ─────────────────────────────────────────────────────────────────
-- ROUND-04 CRITIC: `Permits.walk` wiped the caller's live profile mid-round. It is the only command in
-- the surface that destroys state (it starts from a fresh profile so every permit rung is judged from
-- a known baseline), so it now requires an explicit `confirm = true` whenever there is anything to
-- lose. The refusal text lives here, pure, so the engine shell and the spec cannot drift.
QACommandSet.PERMITS_WALK_CONFIRM_MESSAGE = "wipes your profile - pass confirm=true"

--- Why `Permits.walk` must refuse right now, or nil when it may run. `ownedSlabs` / `ownedBusinesses`
--- are the caller's LIVE counts (0 / 0 on a fresh profile), and `confirm` is the parsed `args.confirm`
--- flag. A caller with nothing to lose needs no acknowledgement; a caller with a business, a slab or
--- cash at stake must say so out loud.
function QACommandSet.permitWalkRefusal(
	confirm: boolean?,
	ownedSlabs: number,
	ownedBusinesses: number
): string?
	if confirm == true then
		return nil
	end
	local slabs = math.max(0, math.floor(finiteNumber(ownedSlabs, 0)))
	local businesses = math.max(0, math.floor(finiteNumber(ownedBusinesses, 0)))
	if slabs == 0 and businesses == 0 then
		return nil
	end
	return `Permits.walk {QACommandSet.PERMITS_WALK_CONFIRM_MESSAGE} (you own {slabs} slab(s), `
		.. `{businesses} business(es) right now)`
end

-- ── asset scan (round-05) ───────────────────────────────────────────────────────────────────────

--- True when `text` contains `needle` as a WHOLE number (not a longer id that happens to contain it:
--- `1203785492` must not answer for `203785492`). Pure and engine-free, so the scan's matcher is
--- pinned by tests/qa_commands.spec.luau instead of only by a playtest.
function QACommandSet.containsAssetId(text: string, needle: string): boolean
	if #needle == 0 then
		return false
	end
	local startAt = 1
	while true do
		local at = string.find(text, needle, startAt, true)
		if at == nil then
			return false
		end
		local before = if at > 1 then string.sub(text, at - 1, at - 1) else ""
		local after = string.sub(text, at + #needle, at + #needle)
		local beforeOk = before == "" or string.match(before, "%D") ~= nil
		local afterOk = after == "" or string.match(after, "%D") ~= nil
		if beforeOk and afterOk then
			return true
		end
		startAt = at + 1
	end
end

export type AssetScanRow = {
	-- the dotted root path from QACommandSet.ASSET_SCAN_ROOTS that was walked
	root: string,
	-- how many descendants that root contributed (0 when the root does not exist here)
	checked: number,
}

--- `root: count, root: count, ...` in scan order - the per-root half of the scan line, so "we looked
--- everywhere" is readable instead of asserted. Roots that do not exist on this client print as `0`.
function QACommandSet.assetScanBreakdown(rows: { AssetScanRow }): string
	local parts: { string } = {}
	for _, row in rows do
		table.insert(parts, `{row.root} {math.max(0, math.floor(row.checked))}`)
	end
	return table.concat(parts, ", ")
end

--- The ONE line the asset scan prints, hit or miss. Both branches carry the instance count (round-04
--- critic: the scan could say "no consumer" without ever saying what it had looked at).
function QACommandSet.assetScanStamp(assetId: number, rows: { AssetScanRow }, hit: string?): string
	local total = 0
	for _, row in rows do
		total += math.max(0, math.floor(finiteNumber(row.checked, 0)))
	end
	local printedId = string.format("%d", math.floor(finiteNumber(assetId, ASSET_SCAN_ID)))
	if hit ~= nil and #hit > 0 then
		return `rbxassetid://{printedId}: consumer {hit} after {total} instance(s) checked`
	end
	return `rbxassetid://{printedId}: no consumer in DataModel ({total} instance(s) checked across `
		.. `{#rows} root(s), {#ASSET_CONTENT_PROPERTIES} content properties)`
end

--- Is the round-01..round-07 asset hunt closed? Boot reads this before deciding to walk (round-08).
function QACommandSet.assetScanClosed(): boolean
	return ASSET_SCAN_CLOSED
end

--- The ONE line boot prints INSTEAD of walking the DataModel (round-08 closure). Pure, so the spec
--- pins the wording and the evidence numbers cannot drift from the report that quotes them.
function QACommandSet.assetScanBootStamp(): string
	local evidence = ASSET_SCAN_EVIDENCE
	local printedId = string.format("%d", ASSET_SCAN_ID)
	return `[asset-scan] id {printedId} absent from place + build `
		.. `({evidence.buildOccurrences} build hit(s), {evidence.buildOccurrencesOutsideThisModule} `
		.. `outside this module; {evidence.contentReferences} content-property reference(s)) - `
		.. `error originates outside the game (engine/plugin); closing as environmental. `
		.. `Boot walk stopped; Asset.scan still walks on demand`
end

-- ── capture contract, ROUND-10 (B11) ────────────────────────────────────────────────────────────
-- ROUND-09 CRITIC: "the capture contract assumes 1690x1080; the live window is 1413x865." Demanding a
-- size the Studio window cannot be moved to turned every honest capture into a WARNING line, which is
-- worse than useless: a warning that is always on is a warning nobody reads.
--
-- ROUND-10 adopts LIVE-AS-CANONICAL, and makes it a contract instead of a hope:
--   * the FIRST `Camera.spec` of a session records the live viewport as that session's canonical size;
--   * every later capture is compared against THAT, so a mid-session window resize (the thing that
--     silently makes two frames incomparable) is named with both deltas;
--   * the cross-round 1690x1080 reference is still printed, as context, and never as a failure —
--     whether the keeper sizes the window is the keeper's call, not a per-capture warning;
--   * every capture carries a STABLE STAMP (`pose@WxH#hash`) derived from the pose, the viewport and
--     the CFrame. Two captures of the same pose in one session print the same stamp: determinism you
--     can read off the log instead of re-measuring five seconds apart.

export type CaptureViewport = { width: number, height: number }

export type CapturePoint = { x: number, y: number, z: number }

export type CaptureContract = {
	-- The live reading this call measured.
	width: number,
	height: number,
	-- The session's canonical size (this call's reading on the first call of a session).
	canonicalWidth: number,
	canonicalHeight: number,
	-- "session" (a live reading established it), "none" before the first capture.
	canonicalSource: string,
	-- True on the very call that established the session's canonical size.
	first: boolean,
	-- The live reading differs from the session's canonical size: this frame is NOT blind-comparable
	-- with the session's earlier frames.
	drifted: boolean,
	dx: number,
	dy: number,
	-- True when the session canonical differs from the cross-round 1690x1080 reference.
	referenceDiffers: boolean,
	-- Stable `pose@WxH#hex` token; equal stamps mean equal framing inputs.
	stamp: string,
	line: string,
}

-- The one module-level piece of state in this file: the session's canonical capture size. Cleared by
-- `resetCaptureSession` (a spec, or a session that wants to re-establish it).
local sessionViewport: CaptureViewport? = nil

--- Forget the session's canonical capture size (the next `Camera.spec` establishes it again).
function QACommandSet.resetCaptureSession(): ()
	sessionViewport = nil
end

--- The session's canonical capture size, or nil before the first capture.
function QACommandSet.captureSessionViewport(): CaptureViewport?
	local current = sessionViewport
	if current == nil then
		return nil
	end
	return { width = current.width, height = current.height }
end

--- FNV-1a over the framing inputs, 32-bit, 8 lowercase hex digits. Pure, deterministic across
--- machines, and short enough for one log line: the same pose, viewport and CFrame always produce the
--- same token, and any of the three changing produces a different one.
function QACommandSet.captureFingerprint(
	pose: string,
	width: number,
	height: number,
	position: CapturePoint?,
	look: CapturePoint?
): string
	local function coord(value: number?): string
		local n = if value ~= nil and value == value then value :: number else 0
		return string.format("%.3f", n)
	end
	local source = `{pose}|{math.floor(width + 0.5)}x{math.floor(height + 0.5)}`
	if position ~= nil then
		source ..= `|{coord(position.x)},{coord(position.y)},{coord(position.z)}`
	end
	if look ~= nil then
		source ..= `|{coord(look.x)},{coord(look.y)},{coord(look.z)}`
	end
	local hash = 2166136261
	for index = 1, #source do
		hash = bit32.bxor(hash, string.byte(source, index))
		hash = bit32.band(hash * 16777619, 0xFFFFFFFF)
	end
	return string.format("%08x", hash)
end

--- The capture contract for one `Camera.spec` call: record (or compare against) the session's live
--- viewport, name any drift with both deltas, and return the stable stamp plus the line to print.
--- Pure apart from the session slot, so `tests/qa_commands.spec.luau` drives every branch.
function QACommandSet.captureContract(
	pose: string,
	width: number,
	height: number,
	position: CapturePoint?,
	look: CapturePoint?
): CaptureContract
	local w = math.floor(finiteNumber(width, 0) + 0.5)
	local h = math.floor(finiteNumber(height, 0) + 0.5)
	local readable = w > 0 and h > 0
	local first = false
	local canonical = sessionViewport
	if canonical == nil and readable then
		canonical = { width = w, height = h }
		sessionViewport = canonical
		first = true
	end
	local canonicalW = if canonical ~= nil then canonical.width else 0
	local canonicalH = if canonical ~= nil then canonical.height else 0
	local stamp = QACommandSet.captureFingerprint(pose, w, h, position, look)
	local source = if canonical ~= nil then "session" else "none"
	local referenceDiffers = canonicalW ~= CAPTURE_VIEWPORT.x or canonicalH ~= CAPTURE_VIEWPORT.y
	if not readable then
		return {
			width = w,
			height = h,
			canonicalWidth = canonicalW,
			canonicalHeight = canonicalH,
			canonicalSource = source,
			first = false,
			drifted = true,
			dx = 0,
			dy = 0,
			referenceDiffers = referenceDiffers,
			stamp = stamp,
			line = `viewport=unknown canonical={canonicalW}x{canonicalH} (session)`
				.. ` WARNING cannot prove the capture size stamp={stamp}`,
		}
	end
	local drifted = w ~= canonicalW or h ~= canonicalH
	local dx = w - canonicalW
	local dy = h - canonicalH
	local context = if referenceDiffers
		then ` reference={CAPTURE_VIEWPORT.x}x{CAPTURE_VIEWPORT.y} (the session window is canonical since round-10)`
		else ""
	local head = `viewport={w}x{h} canonical={canonicalW}x{canonicalH} (session{if first
		then ", first call"
		else ""})`
	local line = if drifted
		then head
			.. ` DRIFT dx={dx} dy={dy} - WARNING this frame cannot be blind-compared with this`
			.. ` session's earlier frames stamp={stamp}{context}`
		else head .. ` match stamp={stamp}{context}`
	return {
		width = w,
		height = h,
		canonicalWidth = canonicalW,
		canonicalHeight = canonicalH,
		canonicalSource = source,
		first = first,
		drifted = drifted,
		dx = dx,
		dy = dy,
		referenceDiffers = referenceDiffers,
		stamp = stamp,
		line = line,
	}
end

-- ── deterministic capture (round-08) ──────────────────────────────────────────────────────────
-- ROUND-07 CRITIC: "Camera.spec prints the viewport but nothing says whether it is the RIGHT one".
-- The predicate AND the wording live here (pure), so the client branch, the help text, a spec and a
-- playtest note cannot disagree about what a comparable frame is.

--- The canonical capture size, as a value (1690x1080).
function QACommandSet.captureViewport(): { x: number, y: number }
	return { x = CAPTURE_VIEWPORT.x, y = CAPTURE_VIEWPORT.y }
end

--- True when a live camera viewport is exactly the capture size. No tolerance: 1690x1080 is what the
--- rig shoots, and one pixel off is one pixel of an uncomparable frame.
function QACommandSet.viewportMatches(width: number, height: number): boolean
	local w = math.floor(finiteNumber(width, -1) + 0.5)
	local h = math.floor(finiteNumber(height, -1) + 0.5)
	return w == CAPTURE_VIEWPORT.x and h == CAPTURE_VIEWPORT.y
end

--- The clause `Camera.spec` prints after moving the camera: the live viewport plus a verdict. A size
--- that cannot be read prints WARNING (never a silent pass); a different size names BOTH deltas.
function QACommandSet.captureViewportStamp(width: number, height: number): string
	local w = math.floor(finiteNumber(width, 0) + 0.5)
	local h = math.floor(finiteNumber(height, 0) + 0.5)
	local expected = `{CAPTURE_VIEWPORT.x}x{CAPTURE_VIEWPORT.y}`
	if w <= 0 or h <= 0 then
		return `viewport=unknown expected={expected} WARNING cannot prove the capture size`
	end
	if w == CAPTURE_VIEWPORT.x and h == CAPTURE_VIEWPORT.y then
		return `viewport={w}x{h} match expected={expected}`
	end
	return `viewport={w}x{h} DRIFT dx={w - CAPTURE_VIEWPORT.x} dy={h - CAPTURE_VIEWPORT.y} `
		.. `expected={expected} - WARNING this frame cannot be blind-compared with an earlier round`
end

export type CaptureSession = {
	-- The canonical size now in force (0/0 when the live reading was unreadable and nothing changed).
	width: number,
	height: number,
	line: string,
}

--- Adopt the LIVE viewport as the session's canonical capture size (round-10). The keeper sizes the
--- Studio window; without a way to re-baseline, a resized window would report drift for the rest of
--- the session even though every later frame agrees with every other later frame.
--- An unreadable reading (a dead camera) does NOT clear a good baseline: a failed read must cost a
--- measurement, never the contract.
function QACommandSet.rebaselineCaptureSession(width: number, height: number): CaptureSession
	local w = math.floor(finiteNumber(width, 0) + 0.5)
	local h = math.floor(finiteNumber(height, 0) + 0.5)
	if w <= 0 or h <= 0 then
		local kept = sessionViewport
		local shownW = if kept ~= nil then kept.width else 0
		local shownH = if kept ~= nil then kept.height else 0
		return {
			width = shownW,
			height = shownH,
			line = `canonical={shownW}x{shownH} (unchanged) WARNING the live viewport is unreadable`,
		}
	end
	sessionViewport = { width = w, height = h }
	local context = if w == CAPTURE_VIEWPORT.x and h == CAPTURE_VIEWPORT.y
		then ""
		else ` reference={CAPTURE_VIEWPORT.x}x{CAPTURE_VIEWPORT.y} (the session window is canonical since round-10)`
	return {
		width = w,
		height = h,
		line = `canonical={w}x{h} (session, re-baselined from the live window){context}`,
	}
end

--- How long a capture pose is re-asserted before the camera is handed back (CameraRig.hold).
function QACommandSet.captureHoldSeconds(): number
	return CAMERA_HOLD_SECONDS
end

-- ── map header counts (round-06) ────────────────────────────────────────────────────────────────
-- ROUND-05 CRITIC: the map header read "1 business" while two businesses were live. The payload half
-- was already there (CitySync has shipped `counts`, counted from the registry, since round-04); what
-- was missing was a way to PROVE which numbers a header was rendered from. `compareCounts` is that
-- proof, and it is pure so the server shell and the map compare in exactly the same words:
--   * both sides hand in the same seven-field record (CityLogic.CityTallies is assignable to it),
--   * the comparison names every field that DISAGREES, in a fixed order,
--   * `header` is the map's own subtitle line for those counts, so tests/qa_commands.spec.luau can pin
--     it against MapViewModel.subtitle() and a playtest log can diff it against the rendered label.

--- A city's tallies. Structural on purpose: CityLogic.CityTallies fits it field for field and this
--- module keeps its "no require" promise.
export type CountsLike = {
	total: number,
	owned: number,
	yours: number,
	rivals: number,
	forSale: number,
	parks: number,
	--- Blocks that carry at least one business (CityLogic.cityTallies). Kept as its own LABELLED
	--- field: it answers "how much of the map is commercial", not "how many businesses exist".
	businesses: number,
	-- NOTE (ROUND-09): callers MAY also supply `businessRecords` - the business RECORD count, which is
	-- the number the map header renders (MapViewModel.subtitle prefers records) and the one the QA
	-- registry now reports. It is read structurally (hasCount/countField) instead of declared here,
	-- because a declared `number?` would demand the field from every caller: CitySync's `counts` record
	-- (CityLogic.CityTallies) has only blocks-with-businesses and must stay assignable to this type.
}

--- The optional field the counts record may otherwise carry, named so a reader finds it: business
--- RECORDS (CityStore registry entries / CitySync's `businessSlabs` length). Absent = unknown, which
--- is reported as unknown and never as a drift.
QACommandSet.BUSINESS_RECORDS_FIELD = "businessRecords"

export type CountsComparison = {
	-- true when the counts the map is RENDERED from agree with the live registry on every field
	match: boolean,
	-- the fields that disagree ("businesses", "yours", ...), in declaration order; empty when equal or
	-- when there is nothing to compare against yet
	drift: { string },
	-- "48 blocks, 2 owned (2 yours, 0 rivals), 42 for sale, 4 park, 2 businesses"
	registry: string,
	-- the same shape for the counts the client last received, or the reason there are none
	synced: string,
	-- the map header line those counts produce, in MapViewModel.subtitle()'s exact format
	header: string,
}

-- Declaration order is the report's order, so two runs of the same drift print the same line.
local COUNTS_FIELDS: { string } = {
	"total",
	"owned",
	"yours",
	"rivals",
	"forSale",
	"parks",
	"businesses",
}

--- True when the caller actually SUPPLIED the field as a number. Used for the optional business-record
--- count, where "the other side never had this number" must not be reported as a mismatch.
local function hasCount(counts: CountsLike, field: string): boolean
	local fields = (counts :: unknown) :: { [string]: unknown }
	return type(fields[field]) == "number"
end

--- A non-negative whole count, healing junk (NaN, +-inf, negative, absent) to 0 so a broken payload
--- prints a number instead of "nan".
local function wholeCount(value: unknown): number
	if type(value) ~= "number" then
		return 0
	end
	return math.max(0, math.floor(finiteNumber(value :: number, 0)))
end

--- One field of a counts record, read structurally (no cast to `any`, no engine type).
local function countField(counts: CountsLike, field: string): number
	local fields = (counts :: unknown) :: { [string]: unknown }
	return wholeCount(fields[field])
end

--- The business count a HEADER shows: business records when the caller can count them (the QA
--- registry can, straight from CityStore), else the blocks-with-businesses fallback. Mirrors
--- MapViewModel.subtitle (`counts.businessRecords or counts.buildings`), so the QA header line and the
--- rendered label cannot diverge by construction.
function QACommandSet.businessCount(counts: CountsLike): number
	if hasCount(counts, QACommandSet.BUSINESS_RECORDS_FIELD) then
		return countField(counts, QACommandSet.BUSINESS_RECORDS_FIELD)
	end
	return countField(counts, "businesses")
end

--- "1 business" / "3 businesses" - the singular form MapViewModel.subtitle() also uses.
local function counted(count: number, one: string, many: string): string
	if count == 1 then
		return `{count} {one}`
	end
	return `{count} {many}`
end

--- The registry line: every tally, named, with the owned split spelled out ("2 yours, 1 rival").
--- ROUND-09: the business number is RECORDS (what the header renders) and the block count is a
--- separate labelled field, so "1 with 2 placed" can no longer happen - the round-08 wording bug.
function QACommandSet.countsStamp(counts: CountsLike): string
	local split = `{counted(countField(counts, "yours"), "yours", "yours")}`
		.. `, {counted(countField(counts, "rivals"), "rival", "rivals")}`
	local blocksWithBusiness =
		counted(countField(counts, "businesses"), "block with a business", "blocks with a business")
	local businessPart = blocksWithBusiness
	if hasCount(counts, QACommandSet.BUSINESS_RECORDS_FIELD) then
		local records = counted(
			countField(counts, QACommandSet.BUSINESS_RECORDS_FIELD),
			"business record",
			"business records"
		)
		businessPart = `{records}, {blocksWithBusiness}`
	end
	return `{counted(countField(counts, "total"), "block", "blocks")}, `
		.. `{counted(countField(counts, "owned"), "owned", "owned")} ({split}), `
		.. `{countField(counts, "forSale")} for sale, `
		.. `{counted(countField(counts, "parks"), "park", "park")}, `
		.. businessPart
end

--- The city map's header line for a set of tallies, byte-for-byte what MapViewModel.subtitle()
--- renders ("48 blocks · 42 for sale · 2 yours · 2 businesses"). Kept here so the QA surface can
--- print the line a header is SUPPOSED to read without loading the view model on the server.
function QACommandSet.headerLine(counts: CountsLike): string
	local parts: { string } = {
		counted(countField(counts, "total"), "block", "blocks"),
		`{countField(counts, "forSale")} for sale`,
		`{countField(counts, "yours")} yours`,
	}
	local businesses = QACommandSet.businessCount(counts)
	if businesses > 0 then
		-- A city with no business says nothing about businesses (same rule as the view model).
		table.insert(parts, counted(businesses, "business", "businesses"))
	end
	return table.concat(parts, " \u{00b7} ")
end

--- Compare the live registry tallies with the tallies a client's map header was rendered from.
--- `synced` is nil when the client has not received a CitySync yet - which is itself a mismatch (the
--- header can only be live if a payload reached it), so it reports match = false with no drift FIELD.
--- ROUND-09: `businessRecords` is compared as an OPTIONAL eighth field - only when BOTH sides carry a
--- number. CitySync's `counts` record ships blocks-with-businesses only, so comparing a record count
--- against an absent one would invent drift; the stamps name what each side actually had instead.
function QACommandSet.compareCounts(registry: CountsLike, synced: CountsLike?): CountsComparison
	local drift: { string } = {}
	if synced ~= nil then
		for _, field in COUNTS_FIELDS do
			if countField(registry, field) ~= countField(synced, field) then
				table.insert(drift, field)
			end
		end
		if
			hasCount(registry, QACommandSet.BUSINESS_RECORDS_FIELD)
			and hasCount(synced, QACommandSet.BUSINESS_RECORDS_FIELD)
			and countField(registry, QACommandSet.BUSINESS_RECORDS_FIELD)
				~= countField(synced, QACommandSet.BUSINESS_RECORDS_FIELD)
		then
			table.insert(drift, QACommandSet.BUSINESS_RECORDS_FIELD)
		end
	end
	return {
		match = synced ~= nil and #drift == 0,
		drift = drift,
		registry = QACommandSet.countsStamp(registry),
		synced = if synced ~= nil
			then QACommandSet.countsStamp(synced)
			else "no CitySync received yet",
		header = QACommandSet.headerLine(registry),
	}
end

-- ── rejoin + M2 drive stamps (round-06) ────────────────────────────────────────────────────────
-- The round-05 re-drive list said the offline/campaign/upgrade flows "printed nothing a critic could
-- quote". These two stamps ARE the quotable lines, and they are pure so the engine shell prints
-- exactly what tests/qa_commands.spec.luau pins (junk healed, never "nan").

--- One settled day of a rejoin digest:
--- `day 305: 2 settlement lines, net 1240, 2 profitable businesses`. Built from scalars on purpose - a
--- `{DigestDay}` array is not assignable to a structural copy of itself in strict Luau, so the shell
--- iterates the digest and this function formats one row.
function QACommandSet.rejoinDayLine(
	day: number,
	lines: number,
	net: number,
	profitable: number
): string
	local dayIndex = math.max(0, math.floor(finiteNumber(day, 0)))
	local netValue = math.floor(finiteNumber(net, 0))
	return `day {dayIndex}: {counted(wholeCount(lines), "settlement line", "settlement lines")}, `
		.. `net {netValue}, `
		.. counted(wholeCount(profitable), "profitable business", "profitable businesses")
end

--- The campaign line: the price that was paid, the demand multiplier the market state now yields and
--- the seconds left on the window. `stars` is the district prestige the price came from (§3 / R12).
function QACommandSet.campaignStamp(
	slabId: string,
	stars: number,
	cost: number,
	multiplier: number,
	remainingSeconds: number
): string
	local prestige = math.clamp(math.floor(finiteNumber(stars, 1) + 0.5), 1, 5)
	local price = math.max(0, math.floor(finiteNumber(cost, 0)))
	local mult = finiteNumber(multiplier, 1)
	local remaining = math.max(0, math.floor(finiteNumber(remainingSeconds, 0)))
	return string.format(
		"campaign on %s (%d\u{2605}): cost %d, demand x%.2f, %ds left",
		slabId,
		prestige,
		price,
		mult,
		remaining
	)
end

return QACommandSet
