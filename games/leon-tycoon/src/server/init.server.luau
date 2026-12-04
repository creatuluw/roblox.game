--!strict
-- src/server/init.server.luau
-- Server bootstrap: starts every system in dependency order (CORE-02).
-- Each system is a ModuleScript under Systems/ exposing .init() (idempotent).
--
-- ROUND-10 #5 BOOT EVIDENCE (round-09 wart 2: `[QA] auction wiring MISSING x4` in one boot, `ok x4`
-- in the next). Two changes, because there were two causes:
--   1. ORDER now puts AuctionSystem BEFORE QACommands. QACommands' wiring line samples the auction
--      remotes on a timer; starting 7th instead of 13th means the remotes exist while the sampler
--      sleeps, instead of relying on the sampler outlasting whatever ran in between.
--   2. The variable that actually moved the finish line was AuctionSystem's own `CityStore.init()`
--      DataStore read (now done AFTER the remotes are created - see that file), plus any earlier
--      system that yields. So the bootstrap also WAITS for the wiring (bounded, 5 s) and prints the
--      elapsed time, then reports one authoritative line. A slow boot is now a number to read
--      (`[boot] AuctionSystem slow: 1.42s`), never a mysterious MISSING.

local Systems = script:WaitForChild("systems")

-- Wiring watch budget (round-10 #5): long enough to outlast a cold DataStore key, short enough that
-- a genuinely unwired remote is still a boot-time failure.
local WIRING_WAIT_SECONDS = 5
local WIRING_POLL_SECONDS = 0.05
-- An init slower than this prints its own line: a boot order can only be blamed for a race if the
-- log names which system moved the finish line.
local SLOW_INIT_SECONDS = 0.25

local ORDER = {
	"DataSystem",
	"CitySystem",
	"BusinessSystem",
	"StaffSystem",
	"SettlementSystem",
	-- AuctionSystem moved up (round-10 #5): its remotes are what QACommands' wiring line samples.
	"AuctionSystem",
	"QACommands",
	"BuildingsSystem",
	"WorldGen",
	"RailSystem",
	"CityLife",
	"LightingSystem",
	"PlazaSystem",
	"LeaderboardSystem",
	"FTUESystem",
	"CosmeticsSystem",
	"AnalyticsSystem",
	"AudioSystem",
}

--- The wiring answer from the module that owns the remotes, or nil when it cannot be asked yet
--- (not required, not a module, no `remoteWiring` function). `pcall(require, ...)` is dynamically
--- typed, so the table is used without a hand-written annotation - the shape check does the work.
local function auctionWiring()
	local module = Systems:FindFirstChild("AuctionSystem")
	if module == nil then
		return nil
	end
	local ok, loaded = pcall(require, module)
	if not ok or type(loaded) ~= "table" then
		return nil
	end
	local probe = loaded.remoteWiring
	if type(probe) ~= "function" then
		return nil
	end
	local answered, report = pcall(probe)
	if not answered or type(report) ~= "table" then
		return nil
	end
	return report
end

--- Poll the wiring until it is complete or the budget runs out. Returns whether the four remotes
--- exist, how long the wait took, and the names that were still missing (`AuctionSystem did not
--- answer` when it never booted far enough to be asked).
local function waitForAuctionWiring(): (boolean, number, { string })
	local startedAt = os.clock()
	while true do
		local report = auctionWiring()
		local elapsed = os.clock() - startedAt
		if report ~= nil then
			local missing: { string }
			local reported = report.missing
			if reported ~= nil then
				missing = reported
			else
				missing = { "unknown (wiring report carried no names)" }
			end
			if report.ok == true then
				return true, elapsed, {}
			end
			if elapsed >= WIRING_WAIT_SECONDS then
				return false, elapsed, missing
			end
		elseif elapsed >= WIRING_WAIT_SECONDS then
			return false, elapsed, { "AuctionSystem did not answer" }
		end
		task.wait(WIRING_POLL_SECONDS)
	end
end

local slowInits: { string } = {}

for _, name in ORDER do
	local mod = Systems:FindFirstChild(name)
	if not mod then
		warn(`[boot] missing system: {name}`)
		continue
	end
	local ok, sys = pcall(require, mod)
	if not ok then
		warn(`[boot] {name} require failed: {sys}`)
		continue
	end
	if type(sys.init) ~= "function" then
		warn(`[boot] {name} has no init()`)
		continue
	end
	local startedAt = os.clock()
	local okInit, err = pcall(sys.init)
	local elapsed = os.clock() - startedAt
	if okInit then
		print(`[boot] {name} ok`)
		if elapsed >= SLOW_INIT_SECONDS then
			table.insert(slowInits, `{name} {string.format("%.2f", elapsed)}s`)
			print(
				`[boot] {name} slow: {string.format("%.2f", elapsed)}s - a system after it starts late`
			)
		end
	else
		warn(`[boot] {name} FAILED: {err}`)
	end
end

print("[server] LeonTycoon boot complete")

-- Round-10 #5: the one authoritative wiring line. QACommands' +1 s snapshot stays (it is the runtime
-- proof a QA bid can arrive), but THIS is the answer to "is the auction wired?", and it says how
-- long it took instead of leaving a MISSING to be explained by boot order.
do
	local wired, elapsed, missing = waitForAuctionWiring()
	local label = string.format("%.2f", elapsed)
	if wired then
		print(
			`[boot] auction wiring ok after {label}s `
				.. `(AuctionStartRequest / AuctionBidRequest / AuctionReply / AuctionSync; `
				.. `ORDER puts AuctionSystem before QACommands; remotes before the CityStore load)`
		)
	else
		local names = if #missing > 0 then table.concat(missing, ", ") else "none reported"
		warn(
			`[boot] auction wiring STILL MISSING after {label}s (bounded wait ${WIRING_WAIT_SECONDS}s): {names}`
		)
	end
	if #slowInits > 0 then
		print(
			`[boot] slow inits: {table.concat(slowInits, ", ")} (the only other way a later system starts late)`
		)
	end
end

-- ROUND-14 #4: canary bumped (round-13 gap 5: a round-13 build still printed round-12-2026-12-04, so
-- a critic could not tell which code state a session's log came from - self-identification is the
-- freshness proof). ORCHESTRATOR PROTOCOL from this round on: the label bumps EVERY round, even when
-- nothing else in this file changes.
print("[sync] code state round-19-2026-12-04")
-- The round's own manifest: a canary is only useful if it says what changed next to the stamp.
print(
	"[sync] round-14 #4: aerial pose (568,180,380) -> (420,0,208) with a 132-stud track run so the "
		.. "moving consist is IN the aerial frame + the night-sky pass + kerb-band field dressing "
		.. "(12 street trees / 4 kiosks / 8 parked cars, tags StreetTree/Kiosk/ParkedProp) + a "
		.. "capture-contract viewport check at client boot; the round-13 build printed "
		.. "round-12-2026-12-04, the round-12 build round-12-2026-12-04"
)
