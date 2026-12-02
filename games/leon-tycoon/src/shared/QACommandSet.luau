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
--   * canonical names are dotted families: `Cash.grant`, `Clock.set`, `Slab.grant`, ...
--   * every pre-V7 command name (`setCash`, `getCash`, `setPermits`, `forceSettlement`,
--     `setTimeOffset`) survives as an ALIAS of its canonical command, so old QA scripts keep
--     working; an alias also accepts its old argument name (see `ArgSpec.aliases`).
--   * nothing here touches the engine: no game:GetService, no require, no RNG, no clock read.
--     QACommands.luau is the thin engine shell that maps each canonical name onto a system call.

export type ArgKind =
	"number"
	| "int"
	| "slabId"
	| "blockId"
	| "archetypeId"
	| "soundGroup"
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

-- A parsed argument value. `boolean` is never produced today (no boolean arguments yet) but it
-- keeps `parseArgs` a total function for the kinds the QA surface may grow into.
export type ArgValue = number | string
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
-- Longest accepted free-form string argument (a command name for `help`).
local MAX_STRING_ARG = 40
local ARCHETYPE_ID_MAX = 24

local SLAB_PATTERN = "^B%d%d?:S%d%d?$"
local BLOCK_PATTERN = "^B%d%d?$"
local ARCHETYPE_PATTERN = "^[%w]+$"

-- The four audio mix groups. AudioSystem.NAMES owns the instances and VOLUMES the levels; this is
-- the NAME contract the QA surface accepts, so a typo is refused by the argument parser instead of
-- silently muting nothing.
local SOUND_GROUPS: { string } = { "Master", "Music", "SFX", "UI" }
local SOUND_GROUP_SET: { [string]: true } = {}
for _, name in SOUND_GROUPS do
	SOUND_GROUP_SET[name] = true
end

local SECONDS_PER_DAY = 24 * 60 * 60

local QACommandSet = {}

QACommandSet.MAX_CASH = MAX_CASH
QACommandSet.MAX_PERMITS = MAX_PERMITS
QACommandSet.MAX_TIME_OFFSET = MAX_TIME_OFFSET
QACommandSet.MAX_ADVANCE_MINUTES = MAX_ADVANCE_MINUTES
QACommandSet.MAX_SIMULATE_HOURS = MAX_SIMULATE_HOURS
QACommandSet.SOUND_GROUPS = SOUND_GROUPS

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

return QACommandSet
