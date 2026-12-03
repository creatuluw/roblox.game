--!strict
-- src/server/init.server.luau
-- Server bootstrap: starts every system in dependency order (CORE-02).
-- Each system is a ModuleScript under Systems/ exposing .init() (idempotent).

local Systems = script:WaitForChild("systems")

local ORDER = {
	"DataSystem",
	"CitySystem",
	"BusinessSystem",
	"StaffSystem",
	"SettlementSystem",
	"QACommands",
	"BuildingsSystem",
	"WorldGen",
	"RailSystem",
	"CityLife",
	"LightingSystem",
	"PlazaSystem",
	"AuctionSystem",
	"LeaderboardSystem",
	"FTUESystem",
	"CosmeticsSystem",
	"AnalyticsSystem",
	"AudioSystem",
}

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
	local okInit, err = pcall(sys.init)
	if okInit then
		print(`[boot] {name} ok`)
	else
		warn(`[boot] {name} FAILED: {err}`)
	end
end

print("[server] LeonTycoon boot complete")

print("[sync] code state round-07-2026-12-02")
