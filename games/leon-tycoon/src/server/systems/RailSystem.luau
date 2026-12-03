--!strict
-- src/server/systems/RailSystem.luau
-- ROUND-08 gap 1 (round-07 critic): "ACTIVE rail consist in the aerial frustum - the cars exist but
-- never move." WorldGenPlan builds the two-car consist at the station (`RailTrain_*` parts, tag
-- `RailTrain`) and the track pair it stands on (`RailStation_Track1/2`, tag `RailStation`), but both
-- are STATIC geometry: the aerial frame the tile asks for has no life beat in it.
--
-- What this system does, and what it deliberately does not:
--   * it moves the EXISTING tagged parts. It creates no geometry and re-parents nothing, so a moving
--     consist can never desync the world plan from the specs that pin its part counts.
--   * the path comes from the tagged TRACK, not from a number in this file: the axis is the track
--     part's LookVector and the usable run is its Size.Z, so if the station ever moves in
--     WorldGenPlan the train follows it.
--   * the motion is a ping-pong along that axis with a DWELL at each end (a train that stops at the
--     platform instead of bouncing off nothing), computed by `offsetAt` - a pure function of elapsed
--     time, so two captures taken N seconds apart are reproducible rather than random.
--   * it is SILENT in steady state: one summary line + one self-check line at init, then no prints.
--     The server Heartbeat is throttled to UPDATE_HZ (30) because 10 parts do not need 240 writes a
--     second to read as motion from 400 studs up.
--
-- Ownership note: the engine half (CollectionService, Heartbeat, BasePart.CFrame) is not Lune-testable,
-- so `offsetAt` stays a plain function of its arguments and `selfCheck()` PROVES its extremes and its
-- bound at boot (the `[rail] curve ... bounded=true` line). A Lune spec would need that curve in
-- src/shared, which this round's file ownership did not include - see the report's design notes.

local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

--- Tag owned by WorldGenPlan (src/shared/WorldGenPlan.luau) - quoted, not guessed.
local TRAIN_TAG = "RailTrain"
--- The station tag; only the track parts under it are used, and only for the path.
local STATION_TAG = "RailStation"
--- The south track part is the axis/run reference (both tracks are parallel and equal length).
local TRACK_NAME = "RailStation_Track1"
--- `RailTrain_Car2_Stripe` -> 2. A name without that shape counts as car 0 (such a part still moves
--- with the consist; it is simply not counted as a car).
local CAR_PATTERN = "^RailTrain_Car(%d+)_"

--- How long to wait for WorldGen to publish the tagged parts (boot order is not this module's call).
local WAIT_SECONDS = 20
--- Motion shape: one leg end to end, a dwell, then back. A 2 x (12 + 5) s cycle is slow enough to read
--- as "the train is running" and fast enough that a 10 s capture window catches displacement.
local LEG_SECONDS = 12
local DWELL_SECONDS = 5
--- The consist may overhang the modelled track run by this much at each end: the track pair is 44 studs
--- and the consist 38, so faithful travel is 3 studs - unreadable from the aerial frame. 6 studs keeps
--- both noses over the forecourt pad (48 x 64) at the extremes.
local OVERRUN_STUDS = 6
--- Server Heartbeat updates per second. Motion this slow needs nothing more.
local UPDATE_HZ = 30

export type Consist = {
	parts: { BasePart },
	bases: { CFrame },
	axis: Vector3,
	travel: number,
	runStuds: number,
	consistStuds: number,
	cars: number,
}

local RailSystem = {}

--- Fluid, C1 easing: the consist accelerates out of a dwell and coasts into the next one instead of
--- starting at full speed (a linear ping-pong reads as a glitch from above).
local function smoothstep(t: number): number
	if t ~= t then
		return 0
	end
	local x = math.clamp(t, 0, 1)
	return x * x * (3 - 2 * x)
end

--- The consist's displacement (studs) along the track at `elapsed` seconds. PURE: a function of its
--- arguments only, so two runs (and two captures) agree.
---
--- Shape of one cycle (2 x (leg + dwell) seconds), starting at the STATION end:
---   [0, dwell)                    -> -travel  (standing at the platform)
---   [dwell, dwell + leg)          -> -travel .. +travel (running out, eased)
---   [dwell + leg, 2 dwell + leg)  -> +travel  (standing at the far end)
---   [.., cycle)                   -> +travel .. -travel (running back, eased)
function RailSystem.offsetAt(
	elapsed: number,
	travel: number,
	legSeconds: number,
	dwellSeconds: number
): number
	if elapsed ~= elapsed or travel ~= travel or travel <= 0 then
		return 0
	end
	local leg = if legSeconds == legSeconds and legSeconds > 0 then legSeconds else 1
	local dwell = if dwellSeconds == dwellSeconds and dwellSeconds >= 0 then dwellSeconds else 0
	local cycle = 2 * (leg + dwell)
	if cycle <= 0 then
		return 0
	end
	local phase = math.max(elapsed, 0) % cycle
	if phase < dwell then
		return -travel
	end
	if phase < dwell + leg then
		return -travel + 2 * travel * smoothstep((phase - dwell) / leg)
	end
	if phase < 2 * dwell + leg then
		return travel
	end
	return travel - 2 * travel * smoothstep((phase - 2 * dwell - leg) / leg)
end

--- The boot self-check: samples the phase boundaries, then sweeps a whole cycle and proves the curve
--- never leaves -travel..+travel. Returns the ONE line init prints (never a silent pass).
function RailSystem.selfCheck(travel: number, legSeconds: number, dwellSeconds: number): string
	local cycle = 2 * (legSeconds + dwellSeconds)
	local atSouth = RailSystem.offsetAt(0, travel, legSeconds, dwellSeconds)
	local atNorth = RailSystem.offsetAt(dwellSeconds + legSeconds, travel, legSeconds, dwellSeconds)
	local bounded = true
	local samples = 400
	for step = 0, samples do
		local value = RailSystem.offsetAt(step * cycle / samples, travel, legSeconds, dwellSeconds)
		if math.abs(value) > travel + 1e-6 then
			bounded = false
		end
	end
	local endsParked = math.abs(atSouth + travel) < 1e-6 and math.abs(atNorth - travel) < 1e-6
	return `curve cycle={math.floor(cycle)}s dwell={dwellSeconds}s leg={legSeconds}s `
		.. `travel=+-{math.floor(travel * 100) / 100} studs bounded={tostring(bounded)} `
		.. `ends=({math.floor(atSouth * 100) / 100},{math.floor(atNorth * 100) / 100}) `
		.. `ends_parked={tostring(endsParked)}`
end

--- The car number in a part name, or 0 when the name does not carry one.
local function carOf(name: string): number
	local captured = string.match(name, CAR_PATTERN)
	if captured == nil then
		return 0
	end
	return tonumber(captured) or 0
end

--- Half-extent of `part` along `axis` (studs), from its actual orientation.
local function halfExtentAlong(part: BasePart, axis: Vector3): number
	local cframe = part.CFrame
	return math.abs(axis:Dot(cframe.RightVector)) * part.Size.X * 0.5
		+ math.abs(axis:Dot(cframe.UpVector)) * part.Size.Y * 0.5
		+ math.abs(axis:Dot(cframe.LookVector)) * part.Size.Z * 0.5
end

--- The track part that defines the axis and the run: `RailStation_Track1` by name, else the longest
--- station-tagged part whose name carries "RailStation_Track".
local function findTrack(): BasePart?
	local named: BasePart? = nil
	local longest: BasePart? = nil
	for _, instance in CollectionService:GetTagged(STATION_TAG) do
		if
			instance:IsA("BasePart") and string.find(instance.Name, "RailStation_Track", 1, true)
		then
			local part = instance :: BasePart
			if named == nil and part.Name == TRACK_NAME then
				named = part
			end
			local best = longest
			if best == nil or part.Size.Z > best.Size.Z then
				longest = part
			end
		end
	end
	return named or longest
end

--- Read the tagged consist and its path into one measurable record. Nil until WorldGen published BOTH
--- the cars and the track (a consist with no track has no axis, and a wrong axis is worse than a still
--- train).
local function collect(): Consist?
	local track = findTrack()
	if track == nil then
		return nil
	end
	local axis = track.CFrame.LookVector
	local runStuds = track.Size.Z
	local parts: { BasePart } = {}
	local bases: { CFrame } = {}
	local cars: { [number]: boolean } = {}
	local carCount = 0
	local minProjection = math.huge
	local maxProjection = -math.huge
	for _, instance in CollectionService:GetTagged(TRAIN_TAG) do
		if instance:IsA("BasePart") then
			local part = instance :: BasePart
			table.insert(parts, part)
			table.insert(bases, part.CFrame)
			local car = carOf(part.Name)
			if car > 0 and cars[car] == nil then
				cars[car] = true
				carCount += 1
			end
			local centre = part.Position:Dot(axis)
			local half = halfExtentAlong(part, axis)
			minProjection = math.min(minProjection, centre - half)
			maxProjection = math.max(maxProjection, centre + half)
		end
	end
	if #parts == 0 then
		return nil
	end
	local consistStuds = math.max(maxProjection - minProjection, 0)
	-- Faithful travel is (run - consist) / 2; the overrun buys a readable displacement at both ends.
	local travel = math.max((runStuds - consistStuds) / 2 + OVERRUN_STUDS, 0)
	return {
		parts = parts,
		bases = bases,
		axis = axis,
		travel = travel,
		runStuds = runStuds,
		consistStuds = consistStuds,
		cars = carCount,
	}
end

--- Poll for the tagged parts (boot order is the bootstrap's call, not this module's), then give up with
--- ONE warning instead of silently doing nothing.
local function awaitConsist(): Consist?
	local deadline = os.clock() + WAIT_SECONDS
	while os.clock() < deadline do
		local consist = collect()
		if consist ~= nil then
			return consist
		end
		task.wait(0.25)
	end
	return collect()
end

local running = false
local connection: RBXScriptConnection? = nil
local live: Consist? = nil
local elapsed = 0

--- Park every part back on its planned CFrame (used by stop()).
local function park(consist: Consist): ()
	for index, part in consist.parts do
		if part.Parent ~= nil then
			part.CFrame = consist.bases[index]
		end
	end
end

--- Start the consist. Idempotent (the bootstrap calls .init() once; a QA re-arm may call it again).
function RailSystem.init(): ()
	if running then
		return
	end
	running = true
	task.spawn(function()
		local consist = awaitConsist()
		if consist == nil then
			warn(
				`[rail] no {TRAIN_TAG}/{STATION_TAG}-tagged parts after {WAIT_SECONDS}s - the consist `
					.. `stays still (is WorldGen in the boot ORDER before RailSystem?)`
			)
			running = false
			return
		end
		live = consist
		print(
			`[rail] consist {consist.cars} car(s) / {#consist.parts} part(s) on a `
				.. `{math.floor(consist.runStuds)}-stud track (consist `
				.. `{math.floor(consist.consistStuds)} studs): travel +-`
				.. `{math.floor(consist.travel * 100) / 100} studs, leg {LEG_SECONDS}s, `
				.. `dwell {DWELL_SECONDS}s, {UPDATE_HZ} Hz`
		)
		print(`[rail] {RailSystem.selfCheck(consist.travel, LEG_SECONDS, DWELL_SECONDS)}`)
		if consist.travel <= 0 then
			warn(
				`[rail] no travel room: run {math.floor(consist.runStuds)} studs, consist `
					.. `{math.floor(consist.consistStuds)} studs - the consist stays parked`
			)
			return
		end
		local accumulator = 0
		local throttle = 1 / UPDATE_HZ
		connection = RunService.Heartbeat:Connect(function(dt: number): ()
			if live ~= consist then
				return
			end
			accumulator += math.max(dt, 0)
			if accumulator < throttle then
				return
			end
			elapsed += accumulator
			accumulator = 0
			local offset = RailSystem.offsetAt(elapsed, consist.travel, LEG_SECONDS, DWELL_SECONDS)
			local shift = consist.axis * offset
			for index, part in consist.parts do
				if part.Parent ~= nil then
					part.CFrame = consist.bases[index] + shift
				end
			end
		end)
	end)
end

--- Stop the motion and park the consist back on its planned positions.
function RailSystem.stop(): ()
	local active = connection
	connection = nil
	if active ~= nil then
		active:Disconnect()
	end
	local consist = live
	live = nil
	running = false
	elapsed = 0
	if consist ~= nil then
		park(consist)
	end
end

--- One line of live state (a playtest can quote it; there are no prints per tick).
function RailSystem.describe(): string
	local consist = live
	if consist == nil then
		return "[rail] consist not running"
	end
	local offset = RailSystem.offsetAt(elapsed, consist.travel, LEG_SECONDS, DWELL_SECONDS)
	return `[rail] t={math.floor(elapsed)}s offset={math.floor(offset * 100) / 100} of +-`
		.. `{math.floor(consist.travel * 100) / 100} studs, {consist.cars} car(s), `
		.. `{#consist.parts} part(s)`
end

return RailSystem
