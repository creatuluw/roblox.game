--!strict
-- src/server/systems/AudioSystem.luau
-- CORE-11: the audio mix — Master / Music / SFX / UI SoundGroups with the spec'd volumes.
--
-- Public surface (documents the stub it replaces):
--   AudioSystem.init()                     idempotent; creates/repairs the groups under SoundService
--   AudioSystem.group(name): SoundGroup?    the live group for "Master" | "Music" | "SFX" | "UI"
--   AudioSystem.groups(): { [string]: SoundGroup }   snapshot of all four that exist
--   AudioSystem.probe(): MixProbe           live volumes + targets + parents (QA/playtest evidence)
--   AudioSystem.VOLUMES / NAMES            the contract other systems (settings UI) read
--   AudioSystem.setVolume(name, volume)     clamped 0..1 write, for a settings slider
--   AudioSystem.applySettings(settings)     profile.settings {music, sfx} -> group volumes
--
-- Mix (GAME_SPEC §7/§8): Master 0.9 with Music 0.55, SFX 0.8 and UI 0.7 nested under it, so the
-- settings screen's master slider scales everything while the three sliders stay independent.
-- Nesting is done by parenting Music/SFX/UI to Master (SoundGroup.Volume multiplies down the tree,
-- see the SoundGroup docs).
--
-- Why server-side: the groups must exist before any Sound assigns `Sound.SoundGroup`, and the
-- server is the first thing to run. SoundService children replicate to clients like any other
-- instance under a service, so a client Sound can reference `SoundService.Master.Music`; calling
-- init() on the client as well is harmless (every part of it is idempotent and no-ops when the
-- group already matches). Volume writes are the one thing to keep server-side: a client changing
-- a group volume only affects its own mix, which is exactly what the settings screen wants.
--
-- Persistence lives in the profile (`settings = { music = true, sfx = true }`, §5) — this module
-- only owns the mix objects; applySettings() turns the saved booleans into volumes.

local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local MASTER = "Master"
local MUSIC = "Music"
local SFX = "SFX"
local UI = "UI"

-- Parent group name first: the others are created as children of Master.
local NAMES: { string } = { MASTER, MUSIC, SFX, UI }

local VOLUMES: { [string]: number } = {
	[MASTER] = 0.9,
	[MUSIC] = 0.55,
	[SFX] = 0.8,
	[UI] = 0.7,
}

-- Everything except Master is nested under it (the master slider scales the whole mix).
local PARENT: { [string]: string } = {
	[MUSIC] = MASTER,
	[SFX] = MASTER,
	[UI] = MASTER,
}

-- The volume a profile settings toggle mutes to, and the level it comes back to.
local MUTED_VOLUME = 0

export type Settings = {
	music: boolean,
	sfx: boolean,
}

--- What AudioSystem.probe() answers: the mix as the engine currently has it, plus the design target
--- and each group's parent. `groups` is read from the live SoundGroup.Volume (NOT from VOLUMES), so
--- it proves what a client actually hears; `targets` is what init() asserts; `parents` proves the
--- nesting (Music/SFX/UI under Master, Master under SoundService and therefore absent from it).
export type MixProbe = {
	groups: { [string]: number },
	targets: { [string]: number },
	parents: { [string]: string },
	mix: string,
}

local AudioSystem = {}

AudioSystem.MASTER = MASTER
AudioSystem.NAMES = NAMES
AudioSystem.VOLUMES = VOLUMES

local groups: { [string]: SoundGroup? } = {}
local inited = false

--- The group of that name, reused when it already exists (idempotent: a Studio hot reload, a
--- client call after the server created them, or a designer-made group all end in the same state).
--- An unknown name is refused: the group's volume comes from VOLUMES, so inventing groups would
--- only ever create 0-volume orphans.
local function ensureGroup(name: string): SoundGroup?
	if VOLUMES[name] == nil then
		warn(`[AudioSystem] no such mix group "{name}" (expected Master, Music, SFX or UI)`)
		return nil
	end
	local parentName = PARENT[name]
	local container: Instance = SoundService
	if parentName ~= nil then
		local parent = ensureGroup(parentName)
		if parent == nil then
			return nil
		end
		container = parent
	end

	local existing = container:FindFirstChild(name)
	if existing ~= nil and existing:IsA("SoundGroup") then
		groups[name] = existing
		return existing
	end

	local created, group = pcall(function(): SoundGroup
		local soundGroup = Instance.new("SoundGroup")
		soundGroup.Name = name
		soundGroup.Volume = VOLUMES[name]
		soundGroup.Parent = container
		return soundGroup
	end)
	if not created then
		warn(`[AudioSystem] could not create SoundGroup "{name}": {group}`)
		return nil
	end
	groups[name] = group
	return group
end

--- The live group for a mix name, or nil when it does not exist (yet).
function AudioSystem.group(name: string): SoundGroup?
	local cached = groups[name]
	if cached ~= nil and cached.Parent ~= nil then
		return cached
	end
	return ensureGroup(name)
end

--- Snapshot of the groups that exist right now (settings UI reads this).
function AudioSystem.groups(): { [string]: SoundGroup }
	local found: { [string]: SoundGroup } = {}
	for _, name in NAMES do
		local group = AudioSystem.group(name)
		if group ~= nil then
			found[name] = group
		end
	end
	return found
end

--- Set one group's volume, clamped into the legal 0..1 range. Returns the volume applied.
function AudioSystem.setVolume(name: string, volume: number): number
	local group = AudioSystem.group(name)
	if group == nil then
		return 0
	end
	local clamped = math.clamp(volume, 0, 1)
	group.Volume = clamped
	return clamped
end

--- Turn the profile's saved sound toggles into group volumes (§5 `settings`). Music off mutes the
--- Music group only; SFX off mutes both SFX and UI, because both are "game sounds" to a player.
function AudioSystem.applySettings(settings: Settings): ()
	AudioSystem.setVolume(MUSIC, if settings.music then VOLUMES[MUSIC] else MUTED_VOLUME)
	local sfxVolume = if settings.sfx then VOLUMES[SFX] else MUTED_VOLUME
	AudioSystem.setVolume(SFX, sfxVolume)
	AudioSystem.setVolume(UI, if settings.sfx then VOLUMES[UI] else MUTED_VOLUME)
end

--- The mix as one greppable line: `Master 0.9, Music 0.55, SFX 0.8, UI 0.7`. Used by the boot print
--- AND by probe(), so the log a critic reads and the payload a QA command returns cannot drift.
function AudioSystem.describe(): string
	local parts: { string } = {}
	for _, name in NAMES do
		table.insert(parts, `{name} {VOLUMES[name]}`)
	end
	return table.concat(parts, ", ")
end

--- Live mix snapshot for QA and playtests (the `Audio.state` QA command returns it).
--- Idempotent: it repairs missing groups through the same ensureGroup() init() uses, so probing right
--- after a Studio hot reload still describes all four instead of half a mix.
function AudioSystem.probe(): MixProbe
	local live: { [string]: number } = {}
	local parents: { [string]: string } = {}
	for _, name in NAMES do
		local group = AudioSystem.group(name)
		if group == nil then
			live[name] = 0
			continue
		end
		live[name] = group.Volume
		local container = group.Parent
		if container ~= nil and container ~= SoundService then
			parents[name] = container.Name
		end
	end
	return {
		groups = live,
		targets = table.clone(VOLUMES),
		parents = parents,
		mix = AudioSystem.describe(),
	}
end

--- Create (or repair) the mix. Idempotent, and quiet about it: this runs on every server start and
--- may run again from a client or a Studio hot reload.
local function init(): ()
	if inited then
		return
	end
	inited = true

	local corrections = 0
	for _, name in NAMES do
		local group = ensureGroup(name)
		if group == nil then
			continue
		end
		-- Re-assert the design volumes: a hand-edited place file must not silently change the mix.
		local target = VOLUMES[name]
		if math.abs(group.Volume - target) > 0.001 then
			group.Volume = target
			corrections += 1
		end
	end

	local side = if RunService:IsServer() then "server" else "client"
	print(
		`[AudioSystem] {side} mix ready - {AudioSystem.describe()} `
			.. `(Music/SFX/UI nested under {MASTER}, {corrections} volume corrections)`
	)
end

AudioSystem.init = init

return AudioSystem
