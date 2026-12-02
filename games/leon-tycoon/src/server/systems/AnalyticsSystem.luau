--!strict
-- src/server/systems/AnalyticsSystem.luau
-- CORE-10: one analytics helper for the §12 funnel, economy and custom events.
--
-- Public surface (documents the stub it replaces):
--   AnalyticsSystem.init()                                  idempotent; wires PlayerRemoving cleanup
--   AnalyticsSystem.funnel(player, step): boolean            §12 funnel step, in order
--   AnalyticsSystem.economy(player, kind, sku, amount, balance): boolean
--                                                           kind "source" | "sink" (§12 economy SKUs)
--   AnalyticsSystem.custom(player, event, value?): boolean   §12 custom event (+ optional value)
--   AnalyticsSystem.walkFunnel(player)                       fire every step in order (QA command)
--   AnalyticsSystem.FUNNEL_STEPS / CUSTOM_EVENTS / isFunnelStep(step) / isCustomEvent(event)
--
-- Behaviour:
--   * Every call prints a one-line `[analytics] ...` trace, so a Studio playtest can be judged
--     from the output log alone (CORE-10-AC1: "each event payload logs in Studio without errors
--     and in funnel order"). Prints happen even when AnalyticsService is unavailable.
--   * AnalyticsService is resolved lazily and every engine call is pcall'd: Studio without API
--     access (or a future engine that dropped the service) degrades to the print + `false`, never
--     to an error in a gameplay path.
--   * Server-only: analytics events are logged server-side, where the balance is authoritative.
--   * The funnel's first step (`Join`) is fired by init() itself, so a playtest log shows a funnel
--     starting from the moment the player loaded; the later steps are fired by the systems that
--     own the action (placement, config, settlement, permits, campaign, upgrade, leaderboard).
--
-- §12 funnel order is the contract: Join -> AdvisedStart -> BusinessPlaced -> FirstConfigDone ->
-- FirstSettlementSeen -> FirstProfitDay -> PermitUnlocked2 -> CampaignStarted -> UpgradeBought ->
-- LeaderboardSeen. A step number is derived from that order, so dashboards read the same funnel a
-- designer reads. An unknown step name is a typo in a caller, so it warns and refuses (rather than
-- inventing a funnel step nobody will ever see again).

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

-- §12 funnel, in order. The index IS the step number sent to AnalyticsService.
local FUNNEL_NAME = "CoreFunnel"
local FUNNEL_STEPS: { string } = {
	"Join",
	"AdvisedStart",
	"BusinessPlaced",
	"FirstConfigDone",
	"FirstSettlementSeen",
	"FirstProfitDay",
	"PermitUnlocked2",
	"CampaignStarted",
	"UpgradeBought",
	"LeaderboardSeen",
}

local FUNNEL_STEP_INDEX: { [string]: number } = {}
for index, step in FUNNEL_STEPS do
	FUNNEL_STEP_INDEX[step] = index
end

-- §12 custom events. Other names are accepted (dashboards may add more) but warned about.
local CUSTOM_EVENTS: { string } = {
	"SettlementCompleted",
	"DecliningEntered",
	"Insolvency",
	"AuctionWon",
	"ManagerHired",
}

local CUSTOM_EVENT_SET: { [string]: true } = {}
for _, event in CUSTOM_EVENTS do
	CUSTOM_EVENT_SET[event] = true
end

-- In-experience currency name shown in the economy dashboard. The unified balance is cash.
local CURRENCY = "Cash"
-- §12: one currency flow per mutation, tagged by what caused it.
local TRANSACTION_TYPE = Enum.AnalyticsEconomyTransactionType.Gameplay.Name
local MAX_EVENT_NAME = 60

export type EconomyKind = "source" | "sink"

type AnalyticsServiceHandle = AnalyticsService

local AnalyticsSystem = {}
AnalyticsSystem.FUNNEL_NAME = FUNNEL_NAME
AnalyticsSystem.FUNNEL_STEPS = FUNNEL_STEPS
AnalyticsSystem.CUSTOM_EVENTS = CUSTOM_EVENTS
AnalyticsSystem.CURRENCY = CURRENCY

local analytics: AnalyticsServiceHandle? = nil
local serviceResolved = false
local inited = false
-- One funnel session id per player per server session: AnalyticsService needs it to stitch the
-- steps of one playthrough together.
local funnelSessions: { [Player]: string } = {}
local sessionCounter = 0

--- Sends, isolated as plain functions so every engine call can go through `pcall(fn, ...)`
--- (no closure has to narrow an optional local, which keeps --!strict happy and the call sites
--- obvious about what is being sent).
---
--- Each one is declared as returning `string?` and always returns nil: the declared return type is
--- what gives `pcall` a second return value to report a failure message through.
local function sendFunnel(
	service: AnalyticsServiceHandle,
	player: Player,
	step: string,
	index: number,
	session: string
): string?
	service:LogFunnelStepEvent(player, FUNNEL_NAME, session, index, step)
	return nil
end

local function sendEconomy(
	service: AnalyticsServiceHandle,
	player: Player,
	flow: Enum.AnalyticsEconomyFlowType,
	sku: string,
	amount: number,
	balance: number
): string?
	service:LogEconomyEvent(player, flow, CURRENCY, amount, balance, TRANSACTION_TYPE, sku)
	return nil
end

local function sendCustom(
	service: AnalyticsServiceHandle,
	player: Player,
	event: string,
	value: number?
): string?
	if value ~= nil then
		service:LogCustomEvent(player, event, value)
	else
		service:LogCustomEvent(player, event)
	end
	return nil
end

local function flowType(kind: string): Enum.AnalyticsEconomyFlowType
	if kind == "source" then
		return Enum.AnalyticsEconomyFlowType.Source
	end
	return Enum.AnalyticsEconomyFlowType.Sink
end

--- The service, resolved once. nil when this engine/session has no AnalyticsService.
local function service(): AnalyticsServiceHandle?
	if serviceResolved then
		return analytics
	end
	serviceResolved = true
	local resolved = pcall(function()
		analytics = game:GetService("AnalyticsService")
	end)
	if not resolved then
		analytics = nil
	end
	return analytics
end

local function sessionId(player: Player): string
	local existing = funnelSessions[player]
	if existing ~= nil then
		return existing
	end
	sessionCounter += 1
	local id = `{player.UserId}-{os.time()}-{sessionCounter}`
	funnelSessions[player] = id
	return id
end

--- Whether `step` is one of the §12 funnel steps.
function AnalyticsSystem.isFunnelStep(step: string): boolean
	return FUNNEL_STEP_INDEX[step] ~= nil
end

--- Whether `event` is one of the documented §12 custom events.
function AnalyticsSystem.isCustomEvent(event: string): boolean
	return CUSTOM_EVENT_SET[event] == true
end

--- Log one §12 funnel step. Returns false when the step is unknown or the event could not be sent
--- (the print trace still happened, so a playtest log always shows the funnel it walked).
function AnalyticsSystem.funnel(player: Player, step: string): boolean
	local index = FUNNEL_STEP_INDEX[step]
	if index == nil then
		warn(
			`[AnalyticsSystem] unknown funnel step "{step}" - expected one of `
				.. table.concat(FUNNEL_STEPS, " -> ")
		)
		return false
	end

	print(
		`[analytics] step {step} ({index}/{#FUNNEL_STEPS}) player={player.Name}:{player.UserId} `
			.. `funnel={FUNNEL_NAME}`
	)

	local active = service()
	if active == nil then
		return false
	end
	local session = sessionId(player)
	local sent, err = pcall(sendFunnel, active, player, step, index, session)
	if not sent then
		warn(`[AnalyticsSystem] funnel step {step} not sent: {err}`)
	end
	return sent
end

--- Log one economy mutation. `kind` is the currency flow ("source" for income, "sink" for spend),
--- `sku` the §12 identifier (`Sale_<commodity>`, `Stock_<archetype>`, `Wages`, ...), `amount` the
--- mutated magnitude (positive) and `balance` the balance the mutation returned.
function AnalyticsSystem.economy(
	player: Player,
	kind: string,
	sku: string,
	amount: number,
	balance: number
): boolean
	if kind ~= "source" and kind ~= "sink" then
		warn(`[AnalyticsSystem] economy kind must be "source" or "sink", got "{kind}"`)
		return false
	end
	local magnitude = math.abs(amount)
	if magnitude ~= magnitude or magnitude == math.huge or #sku == 0 or #sku > MAX_EVENT_NAME then
		warn(`[AnalyticsSystem] economy event refused (sku "{sku}", amount {amount})`)
		return false
	end
	if balance ~= balance or balance == math.huge or balance == -math.huge then
		warn(`[AnalyticsSystem] economy event refused: balance {balance} is not finite`)
		return false
	end

	print(
		`[analytics] economy {kind} {sku} amount={magnitude} balance={balance} `
			.. `player={player.Name}:{player.UserId}`
	)

	local active = service()
	if active == nil then
		return false
	end
	local sent, err = pcall(sendEconomy, active, player, flowType(kind), sku, magnitude, balance)
	if not sent then
		warn(`[AnalyticsSystem] economy event {sku} not sent: {err}`)
	end
	return sent
end

--- Log one custom event, optionally with a value (`SettlementCompleted` sends the city day).
function AnalyticsSystem.custom(player: Player, event: string, value: number?): boolean
	if #event == 0 or #event > MAX_EVENT_NAME then
		warn(`[AnalyticsSystem] custom event name refused (length {#event})`)
		return false
	end
	if not AnalyticsSystem.isCustomEvent(event) then
		warn(
			`[AnalyticsSystem] "{event}" is not one of the §12 custom events `
				.. `({table.concat(CUSTOM_EVENTS, ", ")}) - logging it anyway`
		)
	end

	local suffix = if value ~= nil then ` value={value}` else ""
	print(`[analytics] custom {event}{suffix} player={player.Name}:{player.UserId}`)

	local active = service()
	if active == nil then
		return false
	end
	local sent, err = pcall(sendCustom, active, player, event, value)
	if not sent then
		warn(`[AnalyticsSystem] custom event {event} not sent: {err}`)
	end
	return sent
end

--- Fire every §12 funnel step in order for one player. Used by the QA command
--- `Analytics.walkFunnel` and by the playtest that proves CORE-10-AC1: the output log then shows
--- ascending step numbers, which is exactly what a real first session walks.
--- Returns the report the QA command passes back to the caller.
function AnalyticsSystem.walkFunnel(player: Player): {
	sent: number,
	steps: number,
	order: string,
}
	local sent = 0
	for _, step in FUNNEL_STEPS do
		if AnalyticsSystem.funnel(player, step) then
			sent += 1
		end
	end
	return {
		sent = sent,
		steps = #FUNNEL_STEPS,
		order = table.concat(FUNNEL_STEPS, " -> "),
	}
end

--- Wire the session cleanup. Idempotent; safe to call from the bootstrap.
function AnalyticsSystem.init()
	if inited then
		return
	end
	inited = true

	if not RunService:IsServer() then
		-- Client copies of this module never log (the server owns the balance).
		return
	end

	Players.PlayerRemoving:Connect(function(player: Player)
		funnelSessions[player] = nil
	end)

	-- The funnel's first step is analytics' own lifecycle, so nothing else has to remember it.
	local function onPlayerAdded(player: Player)
		AnalyticsSystem.funnel(player, "Join")
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end

	local active = service()
	if active == nil then
		warn("[AnalyticsSystem] AnalyticsService unavailable - analytics stay in the output log")
	else
		print(
			`[AnalyticsSystem] ready - funnel "{FUNNEL_NAME}" ({#FUNNEL_STEPS} steps), `
				.. `{#CUSTOM_EVENTS} custom events`
		)
	end
end

return AnalyticsSystem
