--!strict
-- src/server/systems/QACommands.luau
-- Studio-only QA command surface. Real logic stays in the gameplay systems; these commands only
-- mutate state so a tester (or an agent playtest) can reach a scenario in one call.
--
-- HARD GUARD: the remote is created only when RunService:IsStudio() is true, so a published
-- server never exposes it. Client input is still validated like production input.
--
-- Remote: RemoteFunction `ReplicatedStorage.Remotes.QACommand`
--   invoke(server, command: string, args: { [string]: unknown }) -> { ok: boolean, result: unknown }
-- Commands:
--   setCash        { value: number }        absolute cash
--   getCash        {}                       current cash
--   setPermits     { value: 1..10 }         claimed permit chain slots
--   forceSettlement {}                      runs one settlement for the player now
--   setTimeOffset  { value: seconds }       adds to os.time() for the settlement clock:
--                                           SettlementSystem reads QACommands.state.timeOffset
--                                           (seconds, may be negative) and advances the city day
--                                           by it, so a tester can fast-forward to 06:00.

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = ReplicatedStorage:WaitForChild("Game")
local Net = require(Game:WaitForChild("Net"))
local DataSystem = require(script.Parent.DataSystem)

type ProfileData = DataSystem.ProfileData

local MAX_QA_CALLS_PER_MINUTE = 120
local MAX_CASH = 1_000_000_000
local MAX_PERMITS = 10
local MAX_TIME_OFFSET = 30 * 24 * 60 * 60 -- ±30 days

export type Response = {
	ok: boolean,
	result: unknown,
}

export type QAState = {
	-- Seconds added to os.time() by the settlement loop (see header). 0 = real time.
	timeOffset: number,
}

type Args = { [string]: unknown }
type Handler = (player: Player, args: Args) -> Response

local state: QAState = { timeOffset = 0 }
local inited = false
local calls = Net.limiter(MAX_QA_CALLS_PER_MINUTE)

local function fail(message: string): Response
	return { ok = false, result = message }
end

local function ok(result: unknown): Response
	return { ok = true, result = result }
end

--- A number argument inside [min, max], or nil when the client sent something else.
local function numberArg(args: Args, name: string, min: number, max: number): number?
	local value = args[name]
	if type(value) ~= "number" then
		return nil
	end
	if not Net.check.number(value, min, max) then
		return nil
	end
	return value
end

--- A whole number argument inside [min, max], or nil when it is missing / out of range.
local function intArg(args: Args, name: string, min: number, max: number): number?
	local value = args[name]
	if type(value) ~= "number" then
		return nil
	end
	if not Net.check.int(value, min, max) then
		return nil
	end
	return value
end

local function requireData(player: Player): ProfileData?
	local data = DataSystem.get(player)
	if data == nil then
		warn(`[QACommands] {player.Name} has no loaded profile yet`)
	end
	return data
end

--- SettlementSystem may not exist yet (other systems land independently): resolve it lazily.
local function loadSettlement(): unknown
	local sibling = script.Parent:FindFirstChild("SettlementSystem")
	if sibling == nil or not sibling:IsA("ModuleScript") then
		return nil
	end
	local loadModule = require :: (ModuleScript) -> unknown
	local loaded, module = pcall(loadModule, sibling)
	if not loaded then
		warn(`[QACommands] SettlementSystem failed to load: {module}`)
		return nil
	end
	return module
end

local function setCash(player: Player, args: Args): Response
	local data = requireData(player)
	if data == nil then
		return fail("profile not loaded")
	end
	local value = numberArg(args, "value", -MAX_CASH, MAX_CASH)
	if value == nil then
		return fail(`setCash needs args.value as a number in [-{MAX_CASH}, {MAX_CASH}]`)
	end
	data.cash = value
	return ok(data.cash)
end

local function getCash(player: Player, _args: Args): Response
	local data = requireData(player)
	if data == nil then
		return fail("profile not loaded")
	end
	return ok(data.cash)
end

local function setPermits(player: Player, args: Args): Response
	local data = requireData(player)
	if data == nil then
		return fail("profile not loaded")
	end
	local value = intArg(args, "value", 1, MAX_PERMITS)
	if value == nil then
		return fail(`setPermits needs args.value as an integer in [1, {MAX_PERMITS}]`)
	end
	data.permits = value
	return ok(data.permits)
end

local function forceSettlement(player: Player, _args: Args): Response
	local data = requireData(player)
	if data == nil then
		return fail("profile not loaded")
	end
	local module = loadSettlement()
	if type(module) ~= "table" then
		return fail("SettlementSystem is not available yet")
	end
	local runner = (module :: { [string]: unknown }).runSettlement
	if type(runner) ~= "function" then
		return fail("SettlementSystem.runSettlement is not a function")
	end
	local call = runner :: (Player, ProfileData) -> unknown
	local ran, result = pcall(call, player, data)
	if not ran then
		return fail(`settlement failed: {result}`)
	end
	return ok(result)
end

local function setTimeOffset(_player: Player, args: Args): Response
	local value = numberArg(args, "value", -MAX_TIME_OFFSET, MAX_TIME_OFFSET)
	if value == nil then
		return fail(
			`setTimeOffset needs args.value in [-{MAX_TIME_OFFSET}, {MAX_TIME_OFFSET}] seconds`
		)
	end
	state.timeOffset = value
	return ok(state.timeOffset)
end

local commands: { [string]: Handler } = {
	setCash = setCash,
	getCash = getCash,
	setPermits = setPermits,
	forceSettlement = forceSettlement,
	setTimeOffset = setTimeOffset,
}

local function handle(player: Player, command: string, args: Args): Response
	local handler = commands[command]
	if handler == nil then
		return fail(`unknown QA command "{command}"`)
	end
	return handler(player, args)
end

local function onServerInvoke(player: Player, command: string, args: Args?): Response
	if not calls:allow(tostring(player.UserId)) then
		return fail("rate limited")
	end
	if type(command) ~= "string" then
		return fail("command must be a string")
	end
	local safeArgs: Args = if type(args) == "table" then args else {}
	return handle(player, command, safeArgs)
end

--- Create the QA remote. No-op on a live (non-Studio) server, and idempotent.
local function init()
	if inited then
		return
	end
	inited = true
	if not RunService:IsStudio() then
		return
	end
	Net.remoteFunction("QACommand").OnServerInvoke = onServerInvoke
	print("[QACommands] Studio QA surface ready (RemoteFunction QACommand)")
end

local QACommands = {
	init = init,
	state = state,
}

return QACommands
