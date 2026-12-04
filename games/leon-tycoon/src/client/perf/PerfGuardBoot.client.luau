--!strict
-- src/client/perf/PerfGuardBoot.client.luau
-- LTY-30 client entry for the perf guard (src/client/perf/PerfGuard.luau).
--
-- WHY ITS OWN SCRIPT: `init.client.luau` is shared ground that several waves edit at once, while this
-- layer must run exactly once, on every client, and outlive any single screen. It boots from its own
-- RunContext=Client script — the same mechanism JuiceClient.client.luau uses under
-- `emitLegacyScripts = false`, so no bootstrap edit is needed and a failure here cannot take the HUD
-- down with it.
--
-- `PerfGuard.start` is idempotent: if a later wave calls it from the bootstrap as well, the second
-- call returns the same snapshot and no second Heartbeat connection or boot print appears.
--
-- ROUND-09: this script also injects `PerfBudget` (ReplicatedStorage.Game.PerfBudget) into the guard,
-- because PerfGuard must not `require` anything at load time (its spec luau.loads it from disk with
-- no require available). One dependency, wired here, visible at the boot site.
--
-- ROUND-14: the same boot site carries the CAPTURE-CONTRACT check (B11): one status line reporting
-- the camera's ViewportSize against the 1690x1080 frame every critic batch is judged at, so a
-- session that would capture at the wrong size says so in its own log instead of passing silently.
--
-- ROUND-19 (round-15 critic RESEND item 5): "the host script demonstrably executed, zero error
-- lines, but reportCaptureContract never printed, and the window violated the contract for half the
-- session unflagged". Two fixes, both structural:
--   1. THE BOOT LINE NOW RUNS BEFORE ANYTHING ELSE. It sits above every `WaitForChild`, module
--      require and `PerfGuard.start` call, so no dependency, yield or throw can starve it. Even if
--      everything below this block explodes, the line exists in the log.
--   2. THE CONTRACT IS RE-CHECKED, not just boot-checked. The line prints again on the first
--      rendered frame after a 2 s settle (by then the camera has its real ViewportSize), and on
--      EVERY `ViewportSize` change the line prints again AND the capture session re-anchors through
--      QACommandSet.rebaselineCaptureSession — the same re-anchor `Camera.session` performs. A
--      window resized mid-session is therefore flagged and adopted in the same frame.
--
-- The line format is stable and greppable: `[capture-contract] viewport 1690x1080 OK|DEGRADED WxH`.

local CAPTURE_CONTRACT_WIDTH = 1690
local CAPTURE_CONTRACT_HEIGHT = 1080
-- How long the client needs before the camera's ViewportSize is the real window (GUIs, topbar and
-- the Studio viewport settle inside this window), and the settle reprint happens on the first
-- RENDERED frame after it.
local CAPTURE_SETTLE_SECONDS = 2

--- The one contract line, in the format the critic greps: `viewport 1690x1080 OK 1690x1080` or
--- `viewport 1690x1080 DEGRADED 1383x825`. Pure apart from its arguments, so the format cannot drift
--- between the three call sites below. UNKNOWN covers "no camera yet" honestly.
local function captureContractLine(size: Vector2, hasCamera: boolean): string
	local status: string
	if not hasCamera then
		status = "UNKNOWN"
	elseif size.X >= CAPTURE_CONTRACT_WIDTH and size.Y >= CAPTURE_CONTRACT_HEIGHT then
		status = "OK"
	else
		status = "DEGRADED"
	end
	return `[capture-contract] viewport {CAPTURE_CONTRACT_WIDTH}x{CAPTURE_CONTRACT_HEIGHT} {status} {size.X}x{size.Y}`
end

--- Print the contract line (and, when degraded, the one instruction that fixes it). Called at boot
--- BEFORE anything can yield, again after the 2 s settle, and on every viewport change.
local function reportCaptureContract(): ()
	local camera = workspace.CurrentCamera
	local size = if camera ~= nil then camera.ViewportSize else Vector2.zero
	print(captureContractLine(size, camera ~= nil))
	if camera == nil then
		return
	end
	if size.X >= CAPTURE_CONTRACT_WIDTH and size.Y >= CAPTURE_CONTRACT_HEIGHT then
		return
	end
	print(
		`[capture-contract] resize the Studio window to {CAPTURE_CONTRACT_WIDTH}x{CAPTURE_CONTRACT_HEIGHT} before capture batches (live {size.X}x{size.Y})`
	)
end

-- ── FIX 1: the boot line, before every WaitForChild / require / PerfGuard.start ────────────────
reportCaptureContract()
if workspace.CurrentCamera == nil then
	-- A client can boot a frame before the camera exists. One deferred retry, still far above the
	-- heavy work below, so the FIRST line in the log is never the only evidence printed.
	task.defer(reportCaptureContract)
end

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Game = ReplicatedStorage:WaitForChild("Game")
local QACommandSet = require(Game:WaitForChild("QACommandSet"))

local PerfGuard = require(script.Parent:WaitForChild("PerfGuard"))
local PerfBudget = require(Game:WaitForChild("PerfBudget"))

-- `StartDeps.budget` is the SLICE of PerfBudget the boot audit reads (the guard must stay loadable
-- with no `require`, so that contract is structural), while the module itself carries extra public
-- members (LIFE_CAPS, BUCKETS, classifyInstance, summarise, ...). Luau table subtyping is by property
-- set, so the slice is named here rather than left to inference: one cast, at the injection site,
-- where the difference is visible. The guard's own calls stay checked against `PerfGuard.BudgetApi`.
local budget: PerfGuard.BudgetApi = PerfBudget :: PerfGuard.BudgetApi

PerfGuard.start({ budget = budget })

-- ── FIX 2: settle reprint + viewport watch (round-19 B11) ──────────────────────────────────────
local viewportConnection: RBXScriptConnection? = nil

--- Watch one camera's ViewportSize. Every change prints the contract line and re-anchors the capture
--- session to the live window, exactly like the `Camera.session` QA command, so a mid-session resize
--- is adopted (and its old frames are named as drift) instead of silently invalidating captures.
local function watchViewport(camera: Camera): ()
	if viewportConnection ~= nil then
		viewportConnection:Disconnect()
	end
	viewportConnection = camera:GetPropertyChangedSignal("ViewportSize"):Connect(function(): ()
		reportCaptureContract()
		local live = camera.ViewportSize
		if live.X <= 0 or live.Y <= 0 then
			return
		end
		local session = QACommandSet.rebaselineCaptureSession(live.X, live.Y)
		print(`[capture-contract] Camera.session re-anchored -> {session.line}`)
	end)
end

task.spawn(function(): ()
	task.wait(CAPTURE_SETTLE_SECONDS)
	-- The FIRST rendered frame after the settle: one yield, so the reprint is not racing the same
	-- frame the window was resized in.
	RunService.RenderStepped:Wait()
	reportCaptureContract()
	local camera = workspace.CurrentCamera
	if camera ~= nil then
		watchViewport(camera)
	end
	-- A camera replaced after boot (Studio playtest start, respawn with a custom camera) gets its own
	-- watcher; the previous connection is dropped in watchViewport.
	workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function(): ()
		reportCaptureContract()
		local live = workspace.CurrentCamera
		if live ~= nil then
			watchViewport(live)
		end
	end)
end)
