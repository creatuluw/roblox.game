--!strict
-- src/client/input/CameraRig.luau
-- CORE-09 client half: the orbit tycoon camera.
--
-- GAME_SPEC §8: "Camera: orbit tycoon camera (wheel/pinch zoom 15–160 studs, pitch 20–75°)".
-- This module owns exactly that: a third-person orbit around the player's character, with
--   * zoom   — mouse wheel, touch pinch, gamepad L1/R1 (or the API): 15..160 studs, and
--   * orbit  — right-drag (desktop), one-finger world drag (touch), right stick (gamepad),
--              clamped to a 20°..75° pitch so the player never ends up under the pavement or
--              straight down a chimney.
--
-- WHAT IT DOES **NOT** DO (deliberately): it never touches the Humanoid, the ControlModule or the
-- walk speed, so §8's "walk: default thumbstick/keyboard" keeps working — the character walks with
-- WASD / the left stick exactly as before and the camera follows the HumanoidRootPart.
--
-- NOT FIGHTING A SCRIPTED CAMERA (the critic's screenshot rig):
--   1. The rig is ASLEEP until a user camera input arrives (wheel, drag, pinch, right stick). It
--      does nothing to Camera.CameraType or Camera.CFrame while asleep, so any script that owns
--      the camera in a Studio playtest is unaffected until the player actually grabs the camera.
--   2. If the camera is already Scriptable when an input arrives, another script owns it: the rig
--      logs once and stays asleep (`[camera] idle - another script owns the camera`).
--   3. While awake it re-checks Camera.CameraType every frame; if anyone else changes it away from
--      Scriptable the rig releases immediately and silently, without writing the camera again.
--   4. A script that wants the camera RIGHT NOW can release the rig in one line, because the same
--      ModuleScript instance is cached per client:
--          local CameraRig = require(ReplicatedStorage.Client.input.CameraRig)
--          local rig = CameraRig.current
--          if rig ~= nil then rig.release("screenshot") end
--      `release` restores CameraType.Custom and never touches the camera afterwards.
--   5. QA CAPTURE HOLD (round-08): `CameraRig.hold(cframe, seconds)` takes the camera for a bounded
--      window and RE-ASSERTS it every frame, because the Studio MCP screenshot wrapper resets a
--      Scriptable camera between tool calls - a pose written once is gone by the time the capture
--      runs. The hold releases itself (CameraType.Custom) when the window ends, so a playtest is
--      never left with a frozen camera, and `releaseHold()` is exported for the `stop` case.
--
-- Respawn: the focus point is resolved every frame, so a new character is followed automatically;
-- the rig releases on CharacterRemoving (a dead character has no focus, and a frozen camera during
-- the death screen would be worse than the default one) and re-engages on the next camera input.
--
-- Everything here is engine-bound (Camera, UserInputService, RenderStepped), so it is covered by
-- the Studio playtest in the task's VERIFY list rather than by a Lune spec; the pure math
-- (clampDistance / clampPitch / wrapYaw / offset) is a plain function of its arguments so a reader
-- can verify the §8 bounds by inspection.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

export type Limits = {
	minDistance: number,
	maxDistance: number,
	minPitch: number,
	maxPitch: number,
}

export type RigState = {
	-- Studs from the focus point to the camera eye.
	distance: number,
	-- Degrees above the horizon the camera sits at (20 = shallow, 75 = near top-down).
	pitch: number,
	-- Degrees around the character, -180..180.
	yaw: number,
}

export type Deps = {
	-- Defaults to workspace.CurrentCamera, resolved lazily (it can be nil during early boot).
	camera: Camera?,
	-- Defaults to HumanoidRootPart + FOCUS_HEIGHT.
	getFocus: (() -> Vector3?)?,
	onEngage: ((device: string) -> ())?,
	onRelease: ((reason: string) -> ())?,
}

export type Api = {
	-- Take the camera on behalf of `device`. False when a foreign script owns it.
	engage: (device: string) -> boolean,
	-- Hand the camera back to the default controller (idempotent).
	release: (reason: string) -> (),
	isEngaged: () -> boolean,
	-- A copy of the live (smoothed) state, for logs and the settings panel.
	state: () -> RigState,
	-- Wheel notches: positive zooms in. Returns the clamped target distance.
	zoom: (notches: number) -> number,
	-- Pixel-ish deltas: +x drags right, +y drags down. Returns nothing (state is clamped).
	orbit: (dx: number, dy: number) -> (),
	setDistance: (studs: number) -> number,
	setPitch: (degrees: number) -> number,
	reset: () -> (),
	describe: () -> string,
	destroy: () -> (),
}

local CameraRig = {}

--- §8 camera bounds. Exported so a settings screen or QA command can quote the same numbers.
CameraRig.MIN_DISTANCE = 15
CameraRig.MAX_DISTANCE = 160
CameraRig.MIN_PITCH = 20
CameraRig.MAX_PITCH = 75

CameraRig.LIMITS = {
	minDistance = CameraRig.MIN_DISTANCE,
	maxDistance = CameraRig.MAX_DISTANCE,
	minPitch = CameraRig.MIN_PITCH,
	maxPitch = CameraRig.MAX_PITCH,
} :: Limits

--- The live rig, set by build(). A screenshot/QA script can require this module and call
--- `CameraRig.current.release("screenshot")` to take the camera without a fight (see header).
CameraRig.current = nil :: Api?

-- ── QA capture hold (round-08) ────────────────────────────────────────────────────────────────
-- One hold at a time: a second `hold` from the same window REPLACES the pose and restarts the clock
-- instead of stacking connections. `HOLD_SECONDS` is the default window (QACommandSet mirrors it, so
-- the QA help text and this module cannot advertise different numbers).
local HOLD_SECONDS = 30

type Hold = {
	cframe: CFrame,
	deadline: number,
	-- When this pose started being re-asserted (round-10: the capture contract prints the age, so a
	-- frame can prove the hold was live rather than assuming it).
	startedAt: number,
	connection: RBXScriptConnection?,
}

local activeHold: Hold? = nil

--- Give the camera back after a hold: disconnect first (so no frame can re-assert), then restore the
--- default controller only when the camera is still the one we took.
local function releaseHold(reason: string?): ()
	local hold = activeHold
	if hold == nil then
		return
	end
	activeHold = nil
	local connection = hold.connection
	if connection ~= nil then
		connection:Disconnect()
	end
	local cam = workspace.CurrentCamera
	if cam ~= nil and cam.CameraType == Enum.CameraType.Scriptable then
		cam.CameraType = Enum.CameraType.Custom
	end
	print(`[camera] qa-hold released ({reason or "window"}) - camera handed back`)
end

local DEFAULT_DISTANCE = 62
local DEFAULT_PITCH = 46
local DEFAULT_YAW = 0

-- One wheel notch multiplies the distance: geometric zoom reads as linear to the eye.
local ZOOM_STEP = 1.14
-- Degrees of yaw / pitch per pixel of pointer drag.
local ORBIT_DEG_PER_PIXEL = 0.36
local PITCH_DEG_PER_PIXEL = 0.26
-- Gamepad: right stick orbits at this many degrees per second at full deflection, L1/R1 zoom at
-- this many notches per second.
local PAD_ORBIT_DEG_PER_SECOND = 130
local PAD_PITCH_DEG_PER_SECOND = 70
local PAD_ZOOM_PER_SECOND = 1.6
local PAD_DEADZONE = 0.18
-- Exponential smoothing rate (1/s) between the target state and the drawn state.
local SMOOTHING = 14
-- The camera looks at a point slightly above the feet, so the town (not the shoes) is centred.
local FOCUS_HEIGHT = 3
local BIND_NAME = "LeonTycoonCameraRig"

--- Clamp a distance into the §8 15..160 stud range. NaN falls back to the default distance.
function CameraRig.clampDistance(studs: number): number
	if studs ~= studs then
		return DEFAULT_DISTANCE
	end
	local clamped = math.clamp(studs, CameraRig.MIN_DISTANCE, CameraRig.MAX_DISTANCE)
	if clamped ~= clamped then
		return DEFAULT_DISTANCE
	end
	return clamped
end

--- Clamp a pitch into the §8 20..75° range. NaN falls back to the default pitch.
function CameraRig.clampPitch(degrees: number): number
	if degrees ~= degrees then
		return DEFAULT_PITCH
	end
	local clamped = math.clamp(degrees, CameraRig.MIN_PITCH, CameraRig.MAX_PITCH)
	if clamped ~= clamped then
		return DEFAULT_PITCH
	end
	return clamped
end

--- Wrap a yaw into -180..180 (pure; 180 stays 180, 540 becomes -180).
function CameraRig.wrapYaw(degrees: number): number
	if degrees ~= degrees or degrees == math.huge or degrees == -math.huge then
		return DEFAULT_YAW
	end
	local wrapped = degrees % 360
	if wrapped > 180 then
		wrapped -= 360
	end
	return wrapped
end

--- The offset (studs) from the focus point to the camera eye for one state.
--- yaw 0, pitch 0 puts the eye at +Z looking towards -Z; raising pitch lifts it.
function CameraRig.offset(distance: number, pitch: number, yaw: number): Vector3
	local pitchRad = math.rad(CameraRig.clampPitch(pitch))
	local yawRad = math.rad(CameraRig.wrapYaw(yaw))
	local horizontal = math.cos(pitchRad) * CameraRig.clampDistance(distance)
	return Vector3.new(
		math.sin(yawRad) * horizontal,
		math.sin(pitchRad) * CameraRig.clampDistance(distance),
		math.cos(yawRad) * horizontal
	)
end

--- Take the camera for a QA capture and KEEP it at `cframe` for `seconds` (default 30). Re-asserts
--- CameraType + CFrame every Heartbeat so a wrapper that resets the camera between tool calls cannot
--- move the frame, then hands the camera back by itself. Returns the window in seconds (0 = no camera
--- to hold). Engine-bound, so it is covered by the playtest, not by a Lune spec.
function CameraRig.hold(cframe: CFrame, seconds: number?): number
	local duration = HOLD_SECONDS
	if seconds ~= nil and seconds == seconds and seconds > 0 then
		duration = seconds :: number
	end
	local existing = activeHold
	if existing ~= nil then
		-- Same window, new pose: keep the single connection, move the target and restart the clock.
		existing.cframe = cframe
		existing.deadline = os.clock() + duration
		existing.startedAt = os.clock()
		local cam = workspace.CurrentCamera
		if cam ~= nil then
			cam.CameraType = Enum.CameraType.Scriptable
			cam.CFrame = cframe
		end
		return duration
	end
	local cam = workspace.CurrentCamera
	if cam == nil then
		return 0
	end
	-- The rig draws every frame while engaged, so it must let go BEFORE the hold takes over (and it
	-- re-engages on the next camera gesture, which is exactly the protocol in the header).
	local rig = CameraRig.current
	if rig ~= nil then
		rig.release("qa-hold")
	end
	cam.CameraType = Enum.CameraType.Scriptable
	cam.CFrame = cframe
	local hold: Hold = {
		cframe = cframe,
		deadline = os.clock() + duration,
		startedAt = os.clock(),
		connection = nil,
	}
	hold.connection = RunService.Heartbeat:Connect(function()
		if activeHold ~= hold then
			return
		end
		if os.clock() >= hold.deadline then
			releaseHold(`{math.floor(duration)}s window`)
			return
		end
		local live = workspace.CurrentCamera
		if live == nil then
			return
		end
		if live.CameraType ~= Enum.CameraType.Scriptable then
			live.CameraType = Enum.CameraType.Scriptable
		end
		live.CFrame = hold.cframe
	end)
	activeHold = hold
	print(
		`[camera] qa-hold {math.floor(duration)}s - re-asserting the Scriptable pose every frame `
			.. `(a wrapper reset cannot move it)`
	)
	return duration
end

--- True while a hold owns the camera. `Camera.spec` prints it, so "the pose is still held" is a log fact.
function CameraRig.holding(): boolean
	return activeHold ~= nil
end

--- The hold's live numbers, for the capture contract (round-10, B11). A capture that claims
--- determinism should be able to prove the pose was still being re-asserted WHEN the frame was taken,
--- and how much of the window is left before the camera is handed back.
export type HoldState = {
	holding: boolean,
	-- Seconds left before the hold releases itself (0 when nothing is held).
	remaining: number,
	-- Seconds since this pose started being re-asserted (0 when nothing is held).
	age: number,
	-- The held eye position, or nil when nothing is held.
	position: Vector3?,
}

--- Snapshot of the capture hold. Pure read: it never moves the camera or restarts the clock.
function CameraRig.holdState(): HoldState
	local hold = activeHold
	if hold == nil then
		return { holding = false, remaining = 0, age = 0, position = nil }
	end
	local now = os.clock()
	return {
		holding = true,
		remaining = math.max(0, hold.deadline - now),
		age = math.max(0, now - hold.startedAt),
		position = hold.cframe.Position,
	}
end

--- Drop a hold early (the `stop`/teardown case). Idempotent.
function CameraRig.releaseHold(): ()
	releaseHold("caller")
end

local function isGamepad(kind: Enum.UserInputType): boolean
	return string.sub(kind.Name, 1, 7) == "Gamepad"
end

--- Count live touches in a keyed touch table (no `#` on a dictionary).
local function touchCount(touches: { [InputObject]: Vector3? }): number
	local count = 0
	for _, position in touches do
		if position ~= nil then
			count += 1
		end
	end
	return count
end

--- Distance between the first two live touches (0 when fewer than two).
local function touchSpread(touches: { [InputObject]: Vector3? }): number
	local first: Vector3? = nil
	local second: Vector3? = nil
	for _, position in touches do
		if position == nil then
			continue
		end
		if first == nil then
			first = position
		elseif second == nil then
			second = position
		end
	end
	if first == nil or second == nil then
		return 0
	end
	return (first - second).Magnitude
end

--- Build the rig. Returns its API; the caller keeps it for the session (see CameraRig.current).
function CameraRig.build(deps: Deps?): Api
	local config: Deps = deps or {}

	-- target = what the input asked for, current = what is drawn (smoothed towards target).
	local target: RigState =
		{ distance = DEFAULT_DISTANCE, pitch = DEFAULT_PITCH, yaw = DEFAULT_YAW }
	local current: RigState =
		{ distance = DEFAULT_DISTANCE, pitch = DEFAULT_PITCH, yaw = DEFAULT_YAW }

	-- owned: we set CameraType.Scriptable ourselves and therefore must hand it back.
	-- engaged: the user has taken the camera (we draw every frame).
	local owned = false
	local engaged = false
	local foreignLogged = false

	local dragging = false
	local touches: { [InputObject]: Vector3? } = {}
	local pinchStart: number? = nil
	local stick = Vector2.zero
	local zoomHeld = 0
	local connections: { RBXScriptConnection } = {}

	local function camera(): Camera?
		local explicit = config.camera
		if explicit ~= nil then
			return explicit
		end
		return workspace.CurrentCamera
	end

	local function focusPoint(): Vector3?
		local getFocus = config.getFocus
		if getFocus ~= nil then
			local point = getFocus()
			if point ~= nil then
				return point
			end
		end
		local player = Players.LocalPlayer
		if player == nil then
			return nil
		end
		local character = player.Character
		if character == nil then
			return nil
		end
		local root = character:FindFirstChild("HumanoidRootPart")
		if root == nil or not root:IsA("BasePart") then
			return nil
		end
		return root.Position + Vector3.new(0, FOCUS_HEIGHT, 0)
	end

	local function apply(): ()
		local cam = camera()
		if cam == nil then
			return
		end
		local focus = focusPoint()
		if focus == nil then
			return
		end
		local eye = focus + CameraRig.offset(current.distance, current.pitch, current.yaw)
		cam.CFrame = CFrame.lookAt(eye, focus)
	end

	local release: (reason: string) -> ()

	local function engage(device: string): boolean
		local cam = camera()
		if cam == nil then
			return false
		end
		if not owned then
			if cam.CameraType == Enum.CameraType.Scriptable then
				-- Someone else (screenshot rig, cutscene) owns the view. Stay out of the way and say
				-- so once instead of fighting over Camera.CFrame every frame.
				if not foreignLogged then
					foreignLogged = true
					print(
						"[camera] idle - another script owns the camera (Scriptable); not engaging"
					)
				end
				return false
			end
			cam.CameraType = Enum.CameraType.Scriptable
			owned = true
		end
		if not engaged then
			engaged = true
			foreignLogged = false
			apply()
			local onEngage = config.onEngage
			if onEngage ~= nil then
				onEngage(device)
			end
		end
		return true
	end

	release = function(reason: string): ()
		dragging = false
		touches = {}
		pinchStart = nil
		stick = Vector2.zero
		zoomHeld = 0
		if not engaged and not owned then
			return
		end
		engaged = false
		if owned then
			owned = false
			local cam = camera()
			-- Only write if the camera is still ours: when someone else already took it (that is
			-- why the type changed) writing here would be the fight we are trying to avoid.
			if cam ~= nil and cam.CameraType == Enum.CameraType.Scriptable then
				cam.CameraType = Enum.CameraType.Custom
			end
		end
		local onRelease = config.onRelease
		if onRelease ~= nil then
			onRelease(reason)
		end
	end

	local function render(dt: number): ()
		if not owned then
			return
		end
		local cam = camera()
		if cam == nil then
			return
		end
		if cam.CameraType ~= Enum.CameraType.Scriptable then
			-- An external script moved the camera off Scriptable: hand it over without a write.
			release("camera-type-changed")
			return
		end
		-- Held gamepad input integrates per frame so it is framerate-independent.
		if stick.Magnitude > PAD_DEADZONE then
			target.yaw = CameraRig.wrapYaw(target.yaw - stick.X * PAD_ORBIT_DEG_PER_SECOND * dt)
			target.pitch =
				CameraRig.clampPitch(target.pitch + stick.Y * PAD_PITCH_DEG_PER_SECOND * dt)
		end
		if zoomHeld ~= 0 then
			target.distance = CameraRig.clampDistance(
				target.distance * ZOOM_STEP ^ (zoomHeld * PAD_ZOOM_PER_SECOND * dt)
			)
		end
		local alpha = 1 - math.exp(-SMOOTHING * math.max(dt, 0))
		current.distance += (target.distance - current.distance) * alpha
		current.pitch += (target.pitch - current.pitch) * alpha
		current.yaw = CameraRig.wrapYaw(current.yaw + (target.yaw - current.yaw) * alpha)
		apply()
	end

	local api = {} :: Api

	function api.engage(device: string): boolean
		return engage(device)
	end

	function api.release(reason: string): ()
		release(reason)
	end

	function api.isEngaged(): boolean
		return engaged
	end

	function api.state(): RigState
		return { distance = current.distance, pitch = current.pitch, yaw = current.yaw }
	end

	function api.zoom(notches: number): number
		if notches ~= notches then
			return target.distance
		end
		target.distance = CameraRig.clampDistance(target.distance * ZOOM_STEP ^ notches)
		if engaged then
			apply()
		end
		return target.distance
	end

	function api.orbit(dx: number, dy: number): ()
		if dx ~= dx or dy ~= dy then
			return
		end
		target.yaw = CameraRig.wrapYaw(target.yaw - dx * ORBIT_DEG_PER_PIXEL)
		target.pitch = CameraRig.clampPitch(target.pitch + dy * PITCH_DEG_PER_PIXEL)
	end

	function api.setDistance(studs: number): number
		target.distance = CameraRig.clampDistance(studs)
		return target.distance
	end

	function api.setPitch(degrees: number): number
		target.pitch = CameraRig.clampPitch(degrees)
		return target.pitch
	end

	function api.reset(): ()
		target.distance = DEFAULT_DISTANCE
		target.pitch = DEFAULT_PITCH
		target.yaw = DEFAULT_YAW
		current.distance = DEFAULT_DISTANCE
		current.pitch = DEFAULT_PITCH
		current.yaw = DEFAULT_YAW
		if engaged then
			apply()
		end
	end

	function api.describe(): string
		-- ASCII only (the HUD's round-00 lesson: exotic glyphs fall back to tofu boxes).
		return `{math.floor(current.distance)} studs, pitch {math.floor(current.pitch)} deg, yaw {math.floor(
			current.yaw
		)} deg`
	end

	function api.destroy(): ()
		if activeHold ~= nil then
			releaseHold("destroy")
		end
		release("destroy")
		RunService:UnbindFromRenderStep(BIND_NAME)
		for _, connection in connections do
			connection:Disconnect()
		end
		table.clear(connections)
		if CameraRig.current == api then
			CameraRig.current = nil
		end
	end

	-- ── Input ───────────────────────────────────────────────────────────────────────────────────
	-- Every branch below is a USER camera gesture: this is the only thing that wakes the rig up.

	local function onInputBegan(input: InputObject, processed: boolean): ()
		if processed then
			return
		end
		local kind = input.UserInputType
		if kind == Enum.UserInputType.MouseButton2 then
			dragging = true
			engage("mouse-drag")
			return
		end
		if kind == Enum.UserInputType.Touch then
			touches[input] = input.Position
			local live = touchCount(touches)
			if live == 2 then
				pinchStart = touchSpread(touches)
			end
			engage("touch")
			return
		end
		if isGamepad(kind) then
			if input.KeyCode == Enum.KeyCode.ButtonL1 then
				zoomHeld = -1
				engage("gamepad")
			elseif input.KeyCode == Enum.KeyCode.ButtonR1 then
				zoomHeld = 1
				engage("gamepad")
			end
		end
	end

	local function onInputChanged(input: InputObject, processed: boolean): ()
		local kind = input.UserInputType
		if processed then
			return
		end
		if kind == Enum.UserInputType.MouseWheel then
			engage("mouse-wheel")
			-- Wheel up reports +Z: that is "closer", so feed the negative into zoom().
			api.zoom(-input.Position.Z)
			return
		end
		if kind == Enum.UserInputType.MouseMovement then
			if dragging then
				api.orbit(input.Delta.X, input.Delta.Y)
			end
			return
		end
		if kind == Enum.UserInputType.Touch then
			local previous: Vector3? = touches[input]
			if previous == nil then
				return
			end
			touches[input] = input.Position
			if touchCount(touches) >= 2 then
				local spread = touchSpread(touches)
				local start = pinchStart
				if start ~= nil and start > 0 and spread > 0 then
					-- Fingers apart (spread grows) zooms in: distance scales inversely.
					target.distance = CameraRig.clampDistance(target.distance / (spread / start))
				end
				pinchStart = spread
				return
			end
			api.orbit(input.Position.X - previous.X, input.Position.Y - previous.Y)
			return
		end
		if isGamepad(kind) and input.KeyCode == Enum.KeyCode.Thumbstick2 then
			stick = Vector2.new(input.Position.X, input.Position.Y)
			if stick.Magnitude > PAD_DEADZONE then
				engage("gamepad")
			end
		end
	end

	-- `processed` is deliberately ignored here: a released button/stick must always clear our held
	-- state (see below).
	local function onInputEnded(input: InputObject, _processed: boolean): ()
		local kind = input.UserInputType
		if kind == Enum.UserInputType.MouseButton2 then
			dragging = false
			return
		end
		if kind == Enum.UserInputType.Touch then
			touches[input] = nil
			if touchCount(touches) < 2 then
				pinchStart = nil
			end
			return
		end
		-- Held-state release runs even for a processed event: a zoom that never stops because a GUI
		-- ate the button-up would be worse than a stale frame of stick.
		if isGamepad(kind) then
			if input.KeyCode == Enum.KeyCode.ButtonL1 or input.KeyCode == Enum.KeyCode.ButtonR1 then
				zoomHeld = 0
			elseif input.KeyCode == Enum.KeyCode.Thumbstick2 then
				stick = Vector2.zero
			end
		end
	end

	table.insert(connections, UserInputService.InputBegan:Connect(onInputBegan))
	table.insert(connections, UserInputService.InputChanged:Connect(onInputChanged))
	table.insert(connections, UserInputService.InputEnded:Connect(onInputEnded))

	-- Respawn cleanup: a dead character has no focus point, so give the view back instead of
	-- freezing it. The next camera gesture re-engages on the new character.
	local player = Players.LocalPlayer
	if player ~= nil then
		table.insert(
			connections,
			player.CharacterRemoving:Connect(function()
				release("respawn")
			end)
		)
	end

	RunService:BindToRenderStep(BIND_NAME, Enum.RenderPriority.Camera.Value + 1, render)

	CameraRig.current = api

	return api
end

return CameraRig
