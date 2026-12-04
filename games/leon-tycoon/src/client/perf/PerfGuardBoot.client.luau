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

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Game = ReplicatedStorage:WaitForChild("Game")

local PerfGuard = require(script.Parent:WaitForChild("PerfGuard"))
local PerfBudget = require(Game:WaitForChild("PerfBudget"))

-- `StartDeps.budget` is the SLICE of PerfBudget the boot audit reads (the guard must stay loadable
-- with no `require`, so that contract is structural), while the module itself carries extra public
-- members (LIFE_CAPS, BUCKETS, classifyInstance, summarise, ...). Luau table subtyping is by property
-- set, so the slice is named here rather than left to inference: one cast, at the injection site,
-- where the difference is visible. The guard's own calls stay checked against `PerfGuard.BudgetApi`.
local budget: PerfGuard.BudgetApi = PerfBudget :: PerfGuard.BudgetApi

PerfGuard.start({ budget = budget })

-- ── ROUND-14: CAPTURE-CONTRACT BOOT CHECK (B11, fourth round) ───────────────────────────────
-- THE GAP (raised in rounds 07/09/12/13, never shipped): every critic batch is judged against the
-- 1690 x 1080 reference frames, but the capture tool records whatever the Studio window happens to
-- be - round-13 was shot at 1383 x 825 and the round-12-ranked keeper-loop correction never landed.
-- A viewport that is silently smaller changes the vertical FOV of the shot, so an A/B against a
-- 1690x1080 reference compares two different framings.
--
-- This is a CONTRACT STATUS line, not an error: one print at boot, with the measured size and the
-- exact instruction, so a session that is about to capture at the wrong size cannot pass silently.
-- It also prints the OK line, because "no DEGRADED line" is not evidence anyone can grep for.
local CAPTURE_CONTRACT_WIDTH = 1690
local CAPTURE_CONTRACT_HEIGHT = 1080

local function reportCaptureContract(): ()
	local camera = workspace.CurrentCamera
	if camera == nil then
		-- A client script can boot a frame before the camera exists; one deferred retry is enough
		-- (the camera is created during the same load, never much later), and a second miss is
		-- reported as unknown rather than as passed.
		task.defer(function(): ()
			local late = workspace.CurrentCamera
			if late == nil then
				print(
					`[capture-contract] UNKNOWN: no Camera at boot - cannot check the {CAPTURE_CONTRACT_WIDTH}x{CAPTURE_CONTRACT_HEIGHT} capture contract`
				)
				return
			end
			local lateSize = late.ViewportSize
			if lateSize.X >= CAPTURE_CONTRACT_WIDTH and lateSize.Y >= CAPTURE_CONTRACT_HEIGHT then
				print(
					`[capture-contract] OK: viewport {lateSize.X}x{lateSize.Y} >= {CAPTURE_CONTRACT_WIDTH}x{CAPTURE_CONTRACT_HEIGHT}`
				)
			else
				print(
					`[capture-contract] DEGRADED: viewport {lateSize.X}x{lateSize.Y} < {CAPTURE_CONTRACT_WIDTH}x{CAPTURE_CONTRACT_HEIGHT} — resize the Studio window to {CAPTURE_CONTRACT_WIDTH}x{CAPTURE_CONTRACT_HEIGHT} before capture batches`
				)
			end
		end)
		return
	end
	local size = camera.ViewportSize
	if size.X >= CAPTURE_CONTRACT_WIDTH and size.Y >= CAPTURE_CONTRACT_HEIGHT then
		print(
			`[capture-contract] OK: viewport {size.X}x{size.Y} >= {CAPTURE_CONTRACT_WIDTH}x{CAPTURE_CONTRACT_HEIGHT}`
		)
		return
	end
	print(
		`[capture-contract] DEGRADED: viewport {size.X}x{size.Y} < {CAPTURE_CONTRACT_WIDTH}x{CAPTURE_CONTRACT_HEIGHT} — resize the Studio window to {CAPTURE_CONTRACT_WIDTH}x{CAPTURE_CONTRACT_HEIGHT} before capture batches`
	)
end

reportCaptureContract()
