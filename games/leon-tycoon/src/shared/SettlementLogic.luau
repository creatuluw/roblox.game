--!strict
-- src/shared/SettlementLogic.luau
-- Pure daily-settlement math for ONE LeonTycoon business, plus the player-level cash rules
-- (design/GAME_SPEC.md R5 profit, R6 streak, R7 insolvency, R8 permit gate, R10 spoilage).
--
-- Engine-free and require-free on purpose: every input (revenue, units, staff, upgrades,
-- ledger) is a parameter, so tests/settlement_logic.spec.luau runs the whole day headlessly
-- through Lune and the server's 06:00 settlement can replay offline days deterministically
-- (ADR-002) with the same code path.
--
-- Money model (GAME_SPEC §3, healthy Bakery day):
--   net = revenue - stock - wages - utilities - rent, rent = 10% of revenue
--   revenue 300 - stock 120 - wages 40 - utilities 10 - rent 30 = net +100
--
-- Every money term is quantized to 1e-3 BEFORE it is summed, so the ledger is bit-stable
-- across replays and platforms (GAME_SPEC §11 "floats quantized 1e-3").
--
-- Revenue arrives ALREADY declining-adjusted from MarketLogic: this module never re-applies
-- the declining factor to money, it only tracks the declining STATE (days counter).

export type Upgrades = {
	supplier: number,
	utilities: number,
	training: number,
}

export type LedgerEntry = {
	day: number,
	revenue: number,
	stock: number,
	wages: number,
	rent: number,
	utilities: number,
	net: number,
}

export type SettleParams = {
	-- Day index of this settlement (ClockLogic.dayIndexAt), stamped on the ledger entry.
	day: number,
	-- Revenue for the day from MarketLogic, already multiplied by decliningFactor.
	revenue: number,
	-- suggestedPrice * priceMult; kept in the contract for v1 diagnostics / UI, not for rent.
	effectivePrice: number,
	-- Units actually sold (from MarketLogic) and units bought for the day.
	unitsSold: number,
	stockUnits: number,
	-- Optional auto-stock cap; when set, the day buys at most this many units.
	stockCap: number?,
	wholesale: number,
	staff: number,
	wagePerStaff: number,
	utilityPerDay: number,
	upgrades: Upgrades,
	manager: boolean,
	-- District stars: unused for rent in v1 (rent is always 10% of revenue).
	districtStars: number?,
	streak: number,
	decliningDays: number,
	-- Previous ledger entries, oldest first, at most LEDGER_SIZE of them.
	ledger: { LedgerEntry }?,
}

export type SettlementResult = {
	net: number,
	stock: number,
	wages: number,
	utilities: number,
	rent: number,
	spoilageUnits: number,
	spoilageNote: string,
	streak: number,
	decliningDays: number,
	ledger: { LedgerEntry },
}

export type CashResult = {
	cash: number,
	negativeStreak: number,
	insolvent: boolean,
}

export type SurrenderParams = {
	slabs: number,
	businesses: number,
}

export type SurrenderResult = {
	slabsRelisted: boolean,
	businessesCleared: boolean,
	starterRestored: boolean,
}

-- Landlord rent is a flat share of revenue (GAME_SPEC §3, R5).
local RENT_RATE = 0.10
-- Half of the unsold stock is destroyed at settlement (R10, sell-out discipline).
local SPOILAGE = 0.5
-- Flat daily wage of a hired manager, on top of staff wages.
local MANAGER_WAGE = 60
-- A business enters the declining state after this many consecutive loss days.
local DECLINE_THRESHOLD_DAYS = 3
-- Demand multiplier step once declining: -10%, compounding (first declining day is -10%).
local DECLINE_STEP = 0.9
-- Two consecutive negative settlements at 06:00 means insolvency (R7).
local INSOLVENCY_CONSECUTIVE = 2
-- Days of history kept per business (R5: a 7-day ledger ring).
local LEDGER_SIZE = 7
-- Cash a surrendered player restarts with, plus a free slab and starter business (R7).
local STARTER_CASH = 500

local SettlementLogic = {}

SettlementLogic.RENT_RATE = RENT_RATE
SettlementLogic.SPOILAGE = SPOILAGE
SettlementLogic.MANAGER_WAGE = MANAGER_WAGE
SettlementLogic.DECLINE_THRESHOLD_DAYS = DECLINE_THRESHOLD_DAYS
SettlementLogic.DECLINE_STEP = DECLINE_STEP
SettlementLogic.INSOLVENCY_CONSECUTIVE = INSOLVENCY_CONSECUTIVE
SettlementLogic.LEDGER_SIZE = LEDGER_SIZE
SettlementLogic.STARTER_CASH = STARTER_CASH

--- Money quantization to 1e-3, half-up. Applied to every term before summing so replays
--- (offline catch-up, tests) reproduce the ledger bit-for-bit.
local function money(value: number): number
	return math.floor(value * 1000 + 0.5) / 1000
end

--- Demand multiplier for a business in the declining state: 1 until DECLINE_THRESHOLD_DAYS
--- consecutive loss days, then DECLINE_STEP compounding per extra day (-10%, -19%, ...).
--- Quantized to 1e-3 so the market maths never carries float noise into revenue.
function SettlementLogic.decliningFactor(decliningDays: number): number
	if decliningDays < DECLINE_THRESHOLD_DAYS then
		return 1
	end
	return money(DECLINE_STEP ^ (decliningDays - DECLINE_THRESHOLD_DAYS + 1))
end

--- Units destroyed at settlement: SPOILAGE of whatever was stocked but not sold.
--- Auto-restock buys exactly what sold, so this is 0 on the default path; the manual-stock
--- path (v2) and over-ordering are what pay the sell-out discipline price.
function SettlementLogic.spoilageUnits(stockUnits: number, unitsSold: number): number
	local unsold = math.max(0, stockUnits - unitsSold)
	return money(unsold * SPOILAGE)
end

--- Settlement of one business's trading day: stock, wages, utilities, rent, net, spoilage,
--- streak / declining counters and the 7-day ledger ring.
---
--- Spoilage is computed BEFORE costs (it is a property of what was bought, not of the net);
--- the spoilage note is descriptive only — spoiled units are already paid for inside `stock`.
function SettlementLogic.settleBusiness(params: SettleParams): SettlementResult
	local buyUnits = params.stockUnits
	local cap = params.stockCap
	if cap ~= nil then
		buyUnits = math.min(buyUnits, cap)
	end

	local spoilage = SettlementLogic.spoilageUnits(buyUnits, params.unitsSold)
	local spoilageNote: string
	if spoilage > 0 then
		spoilageNote = `{spoilage} units spoiled at settlement`
	else
		spoilageNote = "no spoilage (restock matched sales)"
	end

	-- Cost terms, each quantized before summing.
	local supplierMult = 1 - 0.1 * params.upgrades.supplier
	local stock = money(buyUnits * params.wholesale * supplierMult)
	local trainingMult = 1 - 0.1 * params.upgrades.training
	local managerWage = if params.manager then MANAGER_WAGE else 0
	local wages = money(params.wagePerStaff * params.staff * trainingMult + managerWage)
	local utilitiesMult = 1 - 0.15 * params.upgrades.utilities
	local utilities = money(params.utilityPerDay * utilitiesMult)
	local revenue = money(params.revenue)
	local rent = money(RENT_RATE * revenue)

	local net = money(revenue - stock - wages - utilities - rent)

	local streak = if net > 0 then params.streak + 1 else 0
	local decliningDays = if net < 0 then params.decliningDays + 1 else 0

	local ledger: { LedgerEntry } = {}
	if params.ledger ~= nil then
		for _, entry in params.ledger do
			table.insert(ledger, entry)
		end
	end
	table.insert(ledger, {
		day = params.day,
		revenue = revenue,
		stock = stock,
		wages = wages,
		rent = rent,
		utilities = utilities,
		net = net,
	})
	while #ledger > LEDGER_SIZE do
		table.remove(ledger, 1)
	end

	return {
		net = net,
		stock = stock,
		wages = wages,
		utilities = utilities,
		rent = rent,
		spoilageUnits = spoilage,
		spoilageNote = spoilageNote,
		streak = streak,
		decliningDays = decliningDays,
		ledger = ledger,
	}
end

--- Player cash after a settlement batch. `nets` is every settled business's net for the day;
--- the negative streak is what drives insolvency, so it is carried in explicitly.
function SettlementLogic.settleCash(
	cash: number,
	nets: { number },
	prevNegativeStreak: number?
): CashResult
	local total = 0
	for _, net in nets do
		total += net
	end
	local nextCash = money(cash + total)
	local negativeStreak = if nextCash < 0 then (prevNegativeStreak or 0) + 1 else 0
	return {
		cash = nextCash,
		negativeStreak = negativeStreak,
		insolvent = negativeStreak >= INSOLVENCY_CONSECUTIVE,
	}
end

--- The forced-loss event (R7): slabs relist to the city, the businesses are cleared and the
--- player restarts with the starter package (cash STARTER_CASH, zero businesses).
--- Pure marker — the city layer performs the actual relist / clear / grant.
function SettlementLogic.surrenderValue(params: SurrenderParams): SurrenderResult
	return {
		slabsRelisted = params.slabs >= 0,
		businessesCleared = params.businesses >= 0,
		starterRestored = true,
	}
end

return SettlementLogic
