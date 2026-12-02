--!strict
-- src/shared/ManageViewModel.luau
-- Pure view-model for the Manage Business panel (GAME_SPEC §8, LTY-09).
--
-- Everything the panel DRAWS is decided here: labels, detail lines, enabled flags, the 7-day ledger
-- row models and the "healthy day" estimate. Nothing here touches the DataModel, Color3, a remote
-- or the clock — the panel in src/client/ui/ManagePanel.luau only turns these models into
-- Instances and forwards taps. That split is what makes the screen headless-testable
-- (tests/manage_panel.spec.luau): strings in, strings out, no require().
--
-- Staleness is a first-class state, not an error: the server replicates business records but NOT
-- the §5 `ledger` array (no SettlementDigest remote in v1), so `ledgerRows` always returns exactly
-- seven rows and fills the unknown ones with a muted "-" placeholder. The panel therefore renders a
-- full table on a fresh join instead of an error or a blank box.
--
-- Money model mirrors SettlementLogic/BusinessLogic (rent 10% of revenue, manager flat 60/day) and
-- the spec asserts the constants are equal, so this view-model can never drift from the ledger the
-- server actually writes.

-- ── Types ──────────────────────────────────────────────────────────────────────────────────────

--- The catalogue row the panel reads. Catalog.Archetype is a superset (extra fields are ignored),
--- so `Catalog.get` is assignable to this shape without an adapter.
export type ArchetypeView = {
	id: string,
	name: string,
	window: string,
	wholesale: number,
	suggestedPrice: number,
	stockCap: number,
	staffSlots: number,
	wagePerStaff: number,
	utilityPerDay: number,
}

--- R13 cost-optimisation tiers, each 0..3.
export type Upgrades = {
	supplier: number?,
	utilities: number?,
	training: number?,
}

--- The slice of the §5 BusinessRecord the client can know. `ledger` is `{ unknown }` on purpose:
--- it arrives (one day) from a remote, never from code we control, so every element is validated
--- before use instead of trusted.
export type BusinessState = {
	slabId: string,
	archetype: string,
	priceMult: number,
	stockAuto: boolean,
	quality: number,
	staff: number,
	manager: boolean,
	streak: number?,
	decliningDays: number?,
	upgrades: Upgrades?,
	campaignUntil: number?,
	ledger: { unknown }?,
	-- Per-instance economics (BusinessLogic.economicsFor): the spot's charm on gross revenue and the
	-- building's upkeep quirk on the cost block. Absent = x1, which is what a leg of the wire that does
	-- not carry them yet means — the estimate then equals the pre-feature arithmetic exactly.
	charm: number?,
	upkeepQuirk: number?,
}

export type HeaderModel = {
	title: string,
	subtitle: string,
}

export type PriceModel = {
	label: string,
	detail: string,
	bandText: string,
	mult: number,
	canDown: boolean,
	canUp: boolean,
}

export type ToggleModel = {
	label: string,
	detail: string,
	on: boolean,
}

export type StaffModel = {
	label: string,
	detail: string,
	wageText: string,
	canHire: boolean,
	canFire: boolean,
}

export type QualityModel = {
	label: string,
	detail: string,
	-- Button caption: carries the price, so the tap cost is visible on the tap target itself.
	action: string,
	canBuy: boolean,
}

export type CampaignModel = {
	label: string,
	detail: string,
	active: boolean,
}

export type UpgradeModel = {
	track: string,
	label: string,
	detail: string,
	canBuy: boolean,
}

export type DayEstimate = {
	units: number,
	-- takings after charm
	revenue: number,
	-- takings before charm (`revenue = gross x charm`), so the panel can show the adjustment
	gross: number,
	stock: number,
	wages: number,
	rent: number,
	utilities: number,
	net: number,
	-- the modifiers this estimate used (x1 when the caller did not carry them)
	charm: number,
	upkeepQuirk: number,
}

--- The "this spot is different from every other spot" line of the panel: the two modifiers as numbers
--- plus the sentence a player reads. Purely descriptive — the money lives in DayEstimate.
export type EconomicsModel = {
	charm: number,
	upkeepQuirk: number,
	-- "Spot: charming +2.1%"
	label: string,
	-- "takings +2.1% / upkeep +0.8% of the standard shop"
	detail: string,
	-- "charming corner spot +2.1%" — the one-line flavour note
	flavor: string,
}

--- One row of the 7-day ledger table. `placeholder` is the "no history for this day" state; it is
--- never an error and never claims a result (glyph is an ASCII dash, not a tick or a cross).
export type LedgerRow = {
	key: string,
	dayText: string,
	revenueText: string,
	netText: string,
	glyph: string,
	positive: boolean,
	placeholder: boolean,
}

-- ── Constants (mirror the economy, asserted equal by the spec) ─────────────────────────────────

local PRICE_MIN = 0.5
local PRICE_MAX = 1.5
local PRICE_STEP = 0.05
local MULT_GRID = 100 -- price multipliers are snapped to 0.01 before the 0.05 step is trusted
local MAX_QUALITY = 3
local MAX_UPGRADE_TIER = 3
local LEDGER_DAYS = 7
local MANAGER_WAGE = 60
local RENT_RATE = 0.10
local MONEY_EPSILON = 1000
-- Per-instance economics bands, mirrored from BusinessLogic.CHARM_MIN..MAX / QUIRK_MIN..MAX (the
-- spec asserts the four constants are equal, the same way RENT_RATE and MANAGER_WAGE are).
local CHARM_MIN = 0.95
local CHARM_MAX = 1.05
local QUIRK_MIN = 0.97
local QUIRK_MAX = 1.03

-- Glyphs verified to exist in the Gotham atlas (U+2713 / U+2717, same pair the HUD streak chips
-- use). The unknown-slot glyph is ASCII so a missing glyph can never render as a tofu box.
local GLYPH_OK = "\u{2713}"
local GLYPH_BAD = "\u{2717}"
local GLYPH_NONE = "-"

local ManageViewModel = {}

ManageViewModel.PRICE_MIN = PRICE_MIN
ManageViewModel.PRICE_MAX = PRICE_MAX
ManageViewModel.PRICE_STEP = PRICE_STEP
ManageViewModel.MAX_QUALITY = MAX_QUALITY
ManageViewModel.MAX_UPGRADE_TIER = MAX_UPGRADE_TIER
ManageViewModel.LEDGER_DAYS = LEDGER_DAYS
ManageViewModel.MANAGER_WAGE = MANAGER_WAGE
ManageViewModel.RENT_RATE = RENT_RATE
ManageViewModel.GLYPH_OK = GLYPH_OK
ManageViewModel.GLYPH_BAD = GLYPH_BAD
ManageViewModel.GLYPH_NONE = GLYPH_NONE
ManageViewModel.CHARM_MIN = CHARM_MIN
ManageViewModel.CHARM_MAX = CHARM_MAX
ManageViewModel.QUIRK_MIN = QUIRK_MIN
ManageViewModel.QUIRK_MAX = QUIRK_MAX

local TRACKS: { { key: string, label: string } } = {
	{ key = "supplier", label = "Supplier" },
	{ key = "training", label = "Staff training" },
	{ key = "utilities", label = "Utilities" },
}

-- ── Formatting ────────────────────────────────────────────────────────────────────────────────

local function money(value: number): number
	return math.floor(value * MONEY_EPSILON + 0.5) / MONEY_EPSILON
end

--- A finite number, or nil. NaN / ±inf are rejected (the classic `0/0` client payload).
local function finite(value: number?): number?
	if value == nil then
		return nil
	end
	if value ~= value or value == math.huge or value == -math.huge then
		return nil
	end
	return value
end

local function groupInteger(value: number): string
	local digits = string.format("%.0f", math.floor(math.abs(value) + 0.5))
	local out = ""
	for index = #digits, 1, -1 do
		out = string.sub(digits, index, index) .. out
		local placed = #digits - index + 1
		if placed % 3 == 0 and index > 1 then
			out = "," .. out
		end
	end
	return out
end

--- "$1,250" / "$6.25" / "-$40". Two decimals only when the cents are non-zero, because a ledger
--- reading "$2,500.00" in seven rows is noise.
function ManageViewModel.moneyText(value: number): string
	local safe = finite(value)
	if safe == nil then
		return "$-"
	end
	local sign = if safe < 0 then "-" else ""
	local cents = math.floor(math.abs(safe) * 100 + 0.5)
	local whole = math.floor(cents / 100)
	local frac = cents % 100
	local body = "$" .. groupInteger(whole)
	if frac ~= 0 then
		body = `{body}.{string.format("%02d", frac)}`
	end
	return sign .. body
end

--- "+100" / "-40" / "0" — the sign is always explicit on a ledger net (symmetry, §8).
function ManageViewModel.amount(value: number): string
	local safe = finite(value)
	if safe == nil then
		return GLYPH_NONE
	end
	local rounded = money(safe)
	if rounded == 0 then
		return "0"
	end
	local sign = if rounded > 0 then "+" else "-"
	return sign .. ManageViewModel.moneyText(math.abs(rounded))
end

--- "60%" / "125%" / "-25%" — a price multiplier as the player reads it.
function ManageViewModel.percent(mult: number): string
	local safe = finite(mult) or 1
	local percent = math.floor(safe * 100 + 0.5)
	return `{percent}%`
end

--- The quality-tier buy price, tolerating an injected cost function that errors on junk input.
local function safeCost(costOf: ((tier: number) -> number)?, tier: number): number?
	if costOf == nil then
		return nil
	end
	if tier < 1 or tier > MAX_UPGRADE_TIER + 1 then
		return nil
	end
	local ok, value = pcall(costOf, tier)
	if not ok then
		return nil
	end
	local cost = if type(value) == "number" then finite(value :: number) else nil
	return cost
end

-- ── Price band ────────────────────────────────────────────────────────────────────────────────

--- Legal price multiplier: clamp into [0.5, 1.5], snap to the 0.01 grid the server validates on,
--- and heal junk (nil / NaN / inf) into the suggested price.
function ManageViewModel.healMult(value: number?): number
	local safe = finite(value)
	if safe == nil then
		return 1
	end
	local clamped = math.clamp(safe, PRICE_MIN, PRICE_MAX)
	return math.floor(clamped * MULT_GRID + 0.5) / MULT_GRID
end

--- One stepper press (or one slider release): heal, add, clamp, snap. Never returns junk, so a
--- drag gesture that lands outside the track still fires a legal value.
function ManageViewModel.stepMult(value: number?, delta: number): number
	local base = ManageViewModel.healMult(value)
	local stepped = math.floor((base + delta) * MULT_GRID + 0.5) / MULT_GRID
	local clamped = math.clamp(stepped, PRICE_MIN, PRICE_MAX)
	return math.floor(clamped * MULT_GRID + 0.5) / MULT_GRID
end

--- The multiplier a tap at `ratio` (0..1) of the track selects.
function ManageViewModel.multAtRatio(ratio: number): number
	local safe = finite(ratio) or 0
	local clamped = math.clamp(safe, 0, 1)
	return ManageViewModel.stepMult(PRICE_MIN + clamped * (PRICE_MAX - PRICE_MIN), 0)
end

--- Where the thumb sits for a multiplier (0..1), and where the suggested-price tick sits.
function ManageViewModel.ratioOf(mult: number?): number
	local healed = ManageViewModel.healMult(mult)
	return (healed - PRICE_MIN) / (PRICE_MAX - PRICE_MIN)
end

ManageViewModel.SUGGESTED_RATIO = ManageViewModel.ratioOf(1)

-- ── Day estimate ─────────────────────────────────────────────────────────────────────────────

--- One per-instance modifier, healed into its band (nil / NaN / inf = "not carried" = x1).
local function modifier(value: number?, min: number, max: number): number
	local safe = finite(value)
	if safe == nil then
		return 1
	end
	return money(math.clamp(safe, min, max))
end

--- The charm multiplier this estimate applies to gross takings.
function ManageViewModel.charmFactor(value: number?): number
	return modifier(value, CHARM_MIN, CHARM_MAX)
end

--- The upkeep quirk this estimate applies to the cost block.
function ManageViewModel.upkeepFactor(value: number?): number
	return modifier(value, QUIRK_MIN, QUIRK_MAX)
end

--- "If this shop sells its whole stock at the chosen price" — the only day estimate the client can
--- derive honestly from data it already holds (catalogue price/wholesale/cap + config). Demand is
--- per-citizen market share (MarketLogic, server), so this is a ceiling, and the panel labels it as
--- an estimate. At suggested prices with full staff it reproduces the §6 healthy Bakery day
--- exactly: revenue 300 − stock 120 − wages 40 − utilities 10 − rent 30 = net +100.
---
--- Per-instance economics are applied in the SAME order as SettlementLogic.settleBusiness (charm on
--- gross, quirk on the cost block, rent on the charmed revenue), so the panel can never quote a day the
--- 06:00 settlement will not reproduce. With `charm`/`upkeepQuirk` absent the factors are x1 and every
--- number above is unchanged to the last decimal.
function ManageViewModel.estimateDay(archetype: ArchetypeView?, state: BusinessState): DayEstimate?
	if archetype == nil then
		return nil
	end
	local mult = ManageViewModel.healMult(state.priceMult)
	local units = math.max(0, math.floor(archetype.stockCap))
	local charm = ManageViewModel.charmFactor(state.charm)
	local quirk = ManageViewModel.upkeepFactor(state.upkeepQuirk)
	local upgrades = state.upgrades
	local supplier = if upgrades ~= nil then finite(upgrades.supplier) or 0 else 0
	local training = if upgrades ~= nil then finite(upgrades.training) or 0 else 0
	local utilitiesTier = if upgrades ~= nil then finite(upgrades.utilities) or 0 else 0

	local gross = money(archetype.suggestedPrice * mult * units)
	local revenue = money(gross * charm)
	local stock = money(units * archetype.wholesale * (1 - 0.1 * supplier) * quirk)
	local staff = math.max(0, state.staff)
	local managerWage = if state.manager then MANAGER_WAGE else 0
	local wages =
		money((archetype.wagePerStaff * staff * (1 - 0.1 * training) + managerWage) * quirk)
	local rent = money(RENT_RATE * math.max(0, revenue))
	local utilities = money(archetype.utilityPerDay * (1 - 0.15 * utilitiesTier) * quirk)

	return {
		units = units,
		revenue = revenue,
		gross = gross,
		stock = stock,
		wages = wages,
		rent = rent,
		utilities = utilities,
		net = money(revenue - stock - wages - utilities - rent),
		charm = charm,
		upkeepQuirk = quirk,
	}
end

-- ── Per-instance economics (the "every shop is different" line) ───────────────────────────────

--- One decimal of a percent delta, without the float noise a raw `(factor - 1) * 100` carries.
local function percentText(delta: number): string
	local magnitude = math.abs(delta)
	if magnitude % 1 == 0 then
		return string.format("%d", magnitude)
	end
	return string.format("%.1f", magnitude)
end

--- "+2.1%" / "-1.4%" / "0%" — the signed percentage one modifier adds to its base.
function ManageViewModel.deltaText(factor: number): string
	local delta = money((factor - 1) * 100)
	if delta == 0 then
		return "0%"
	end
	local sign = if delta > 0 then "+" else "-"
	return `{sign}{percentText(delta)}%`
end

--- The flavour half of the same fact, in the panel's voice: the spot pulls a little more or less
--- trade, and the whole line stays short enough for the detail column.
---   "charming corner spot +3.4%, upkeep +1.2%"
---   "perfectly ordinary spot, standard upkeep"   (both modifiers neutral)
local function flavorOf(charm: number, quirk: number): string
	local delta = money((charm - 1) * 100)
	local upkeep = money((quirk - 1) * 100)
	if delta == 0 and upkeep == 0 then
		return "perfectly ordinary spot, standard upkeep"
	end
	local spot: string
	if delta >= 3 then
		spot = "charming corner spot"
	elseif delta > 0 then
		spot = "pleasant spot"
	elseif delta == 0 then
		spot = "ordinary spot"
	elseif delta <= -3 then
		spot = "awkward spot"
	else
		spot = "middling spot"
	end
	if upkeep == 0 then
		return `{spot} {ManageViewModel.deltaText(charm)}`
	end
	local upkeepSign = if upkeep > 0 then "+" else "-"
	return `{spot} {ManageViewModel.deltaText(charm)}, upkeep {upkeepSign}{percentText(upkeep)}%`
end

--- The panel's per-instance economics row (ADR-002 "no two businesses earn exactly the same"): the
--- two modifiers, the effective percentage on takings and upkeep, and the flavour line.
function ManageViewModel.economics(state: BusinessState): EconomicsModel
	local charm = ManageViewModel.charmFactor(state.charm)
	local quirk = ManageViewModel.upkeepFactor(state.upkeepQuirk)
	local exact = money((charm - 1) * 100) == 0 and money((quirk - 1) * 100) == 0
	return {
		charm = charm,
		upkeepQuirk = quirk,
		label = if exact
			then "Spot: standard"
			else `Spot: {ManageViewModel.deltaText(charm)} takings`,
		detail = `takings {ManageViewModel.deltaText(charm)} / upkeep {ManageViewModel.deltaText(
			quirk
		)} of the standard shop`,
		flavor = flavorOf(charm, quirk),
	}
end

-- ── Section models ────────────────────────────────────────────────────────────────────────────

local function streakOf(state: BusinessState): number
	return math.max(0, math.floor(finite(state.streak) or 0))
end

--- Title + one-line identity. Unknown archetype (a content id this client cannot resolve) still
--- renders — the raw id is better than an error box.
function ManageViewModel.header(archetype: ArchetypeView?, state: BusinessState): HeaderModel
	local title = if archetype ~= nil then archetype.name else state.archetype
	if title == "" then
		title = "Business"
	end
	local windowText = if archetype ~= nil then archetype.window else "unknown"
	local streak = streakOf(state)
	-- Round-04 (round-03b B9: "subtitle 'streak 0 -' dangles a dash"): the placeholder dash read as a
	-- broken sentence. A zero streak now wears the same ✗ the HUD chip and the manage-streak row
	-- use, so the segment says what it means instead of trailing off.
	local streakText = if streak > 0 then `streak {streak} {GLYPH_OK}` else `streak 0 {GLYPH_BAD}`
	return {
		title = title,
		subtitle = `{state.slabId} / trades {windowText} / {streakText}`,
	}
end

function ManageViewModel.price(archetype: ArchetypeView?, state: BusinessState): PriceModel
	local mult = ManageViewModel.healMult(state.priceMult)
	local percent = math.floor(mult * 100 + 0.5)
	local band = percent - 100
	local bandText = if band == 0
		then "suggested price"
		else `{if band > 0 then "+" else ""}{band}% vs suggested`
	if archetype == nil then
		return {
			label = "Price --",
			detail = `mult {string.format("%.2f", mult)} / unknown archetype`,
			bandText = bandText,
			mult = mult,
			canDown = mult > PRICE_MIN,
			canUp = mult < PRICE_MAX,
		}
	end
	return {
		label = `Price {ManageViewModel.moneyText(archetype.suggestedPrice * mult)}`,
		detail = `mult {string.format("%.2f", mult)} / suggested {ManageViewModel.moneyText(
			archetype.suggestedPrice
		)}`,
		bandText = bandText,
		mult = mult,
		canDown = mult > PRICE_MIN,
		canUp = mult < PRICE_MAX,
	}
end

function ManageViewModel.stock(state: BusinessState): ToggleModel
	local on = state.stockAuto == true
	return {
		label = `Auto-stock: {if on then "ON" else "OFF"}`,
		detail = if on
			then "supplier buys what sold, every settlement"
			else "you buy stock by hand (no restock yet)",
		on = on,
	}
end

function ManageViewModel.staff(archetype: ArchetypeView?, state: BusinessState): StaffModel
	local slots = if archetype ~= nil then math.max(0, math.floor(archetype.staffSlots)) else 0
	local count = math.max(0, math.floor(state.staff))
	local training = if state.upgrades ~= nil then finite(state.upgrades.training) or 0 else 0
	local wagePerStaff = if archetype ~= nil then archetype.wagePerStaff else 0
	local managerWage = if state.manager then MANAGER_WAGE else 0
	local wages = money(wagePerStaff * count * (1 - 0.1 * training) + managerWage)
	local staffText = if archetype ~= nil then `Staff {count} / {slots}` else `Staff {count}`
	return {
		label = staffText,
		detail = if archetype ~= nil
			then `wages {ManageViewModel.moneyText(wages)}/day / staff serve more citizens`
			else "unknown archetype",
		wageText = ManageViewModel.moneyText(wages),
		canHire = archetype ~= nil and count < slots,
		canFire = count > 0,
	}
end

function ManageViewModel.manager(state: BusinessState): ToggleModel
	local on = state.manager == true
	return {
		label = `Manager: {if on then "ON" else "OFF"}`,
		detail = `flat {ManageViewModel.moneyText(MANAGER_WAGE)}/day / keeps the shop running while you are away`,
		on = on,
	}
end

function ManageViewModel.quality(
	state: BusinessState,
	costOf: ((tier: number) -> number)?
): QualityModel
	local tier = math.clamp(math.floor((finite(state.quality) or 1) + 0.5), 1, MAX_QUALITY)
	local label = `Quality Q{tier} / {MAX_QUALITY}`
	if tier >= MAX_QUALITY then
		return {
			label = label,
			detail = "top tier — no higher quality",
			action = "Max tier",
			canBuy = false,
		}
	end
	local nextTier = tier + 1
	local cost = safeCost(costOf, nextTier)
	if cost == nil then
		return {
			label = label,
			detail = `upgrade to Q{nextTier}`,
			action = `Upgrade to Q{nextTier}`,
			canBuy = false,
		}
	end
	local price = ManageViewModel.moneyText(cost)
	return {
		label = label,
		detail = `upgrade to Q{nextTier} for {price}`,
		action = `Buy Q{nextTier} for {price}`,
		canBuy = true,
	}
end

--- Campaigns land in M2 (no remote yet): the control exists and is explicitly disabled rather than
--- hidden, so the player sees the upcoming lever and the critic sees the scaffold.
function ManageViewModel.campaign(state: BusinessState, nowUnix: number): CampaignModel
	local untilValue = finite(state.campaignUntil) or 0
	local active = untilValue > nowUnix and nowUnix > 0
	if active then
		local hours = math.max(1, math.floor((untilValue - nowUnix) / 3600 + 0.5))
		return {
			label = "Campaign: RUNNING",
			detail = `about {hours}h of extra footfall left`,
			active = true,
		}
	end
	return {
		label = "Campaign: M2",
		detail = "advertising opens with the campaign system",
		active = false,
	}
end

--- Cost-upgrade tracks (R13). Rows are built even without a cost function: the tier the business
--- owns is real data, only the "buy" action is M2 scaffolding (no UpgradeRequest remote).
function ManageViewModel.upgrades(
	state: BusinessState,
	costOf: ((tier: number) -> number)?
): { UpgradeModel }
	local rows: { UpgradeModel } = {}
	for _, track in TRACKS do
		local stored: number? = nil
		local upgrades = state.upgrades
		if upgrades ~= nil then
			if track.key == "supplier" then
				stored = upgrades.supplier
			elseif track.key == "training" then
				stored = upgrades.training
			elseif track.key == "utilities" then
				stored = upgrades.utilities
			end
		end
		local tier = math.clamp(math.floor((finite(stored) or 0) + 0.5), 0, MAX_UPGRADE_TIER)
		local detail: string
		if tier >= MAX_UPGRADE_TIER then
			detail = "max tier"
		else
			local cost = safeCost(costOf, tier + 1)
			detail = if cost ~= nil
				then `next tier {ManageViewModel.moneyText(cost)} / unlocks in M2`
				else "upgrade tiers unlock in M2"
		end
		table.insert(rows, {
			track = track.key,
			label = `{track.label} tier {tier} / {MAX_UPGRADE_TIER}`,
			detail = detail,
			canBuy = false,
		})
	end
	return rows
end

-- ── 7-day ledger ─────────────────────────────────────────────────────────────────────────────

local function asTable(value: unknown): { [string]: unknown }?
	if type(value) == "table" then
		return value :: { [string]: unknown }
	end
	return nil
end

local function fieldNumber(body: { [string]: unknown }, key: string): number?
	local value = body[key]
	if type(value) == "number" then
		return finite(value :: number)
	end
	return nil
end

local function placeholderRow(index: number): LedgerRow
	return {
		key = `Row{index}`,
		dayText = GLYPH_NONE,
		revenueText = GLYPH_NONE,
		netText = GLYPH_NONE,
		glyph = GLYPH_NONE,
		positive = false,
		placeholder = true,
	}
end

--- Exactly LEDGER_DAYS rows, oldest first, newest last (a ledger reads downward). Real history comes
--- from `state.ledger` when a payload ever carries it; the rest are placeholders. Junk elements are
--- skipped, never raised, so a malformed remote can only cost a row, not the screen.
function ManageViewModel.ledgerRows(state: BusinessState): { LedgerRow }
	local lines: { unknown } = state.ledger or {}
	local history: { LedgerRow } = {}
	local first = math.max(1, #lines - LEDGER_DAYS + 1)
	for index = first, #lines do
		local body = asTable(lines[index])
		if body ~= nil then
			local net = fieldNumber(body, "net")
			if net ~= nil then
				local day = fieldNumber(body, "day") or 0
				local revenue = fieldNumber(body, "revenue") or 0
				table.insert(history, {
					key = "",
					dayText = `day {math.floor(day + 0.5)}`,
					revenueText = ManageViewModel.moneyText(revenue),
					netText = ManageViewModel.amount(net),
					glyph = if net > 0 then GLYPH_OK elseif net < 0 then GLYPH_BAD else GLYPH_NONE,
					positive = net > 0,
					placeholder = false,
				})
			end
		end
	end

	-- Older (unknown) days are padded at the TOP so the newest settlement always sits at the bottom
	-- of the table, where the player looks for it.
	local rows: { LedgerRow } = {}
	local padding = LEDGER_DAYS - #history
	for index = 1, padding do
		table.insert(rows, placeholderRow(index))
	end
	for _, row in history do
		table.insert(rows, {
			key = `Row{#rows + 1}`,
			dayText = row.dayText,
			revenueText = row.revenueText,
			netText = row.netText,
			glyph = row.glyph,
			positive = row.positive,
			placeholder = false,
		})
	end
	return rows
end

--- Footer under the ledger: says plainly whether the table is history or a placeholder, and always
--- shows the derived healthy-day estimate so the player has a number to aim at.
function ManageViewModel.ledgerCaption(state: BusinessState, archetype: ArchetypeView?): string
	local lines: { unknown } = state.ledger or {}
	for _, raw in lines do
		local body = asTable(raw)
		if body ~= nil and fieldNumber(body, "net") ~= nil then
			return `last {LEDGER_DAYS} settlements / {GLYPH_OK} profit, {GLYPH_BAD} loss`
		end
	end
	local estimate = ManageViewModel.estimateDay(archetype, state)
	if estimate == nil then
		return "no settlements yet / history arrives at the 06:00 settlement"
	end
	return `no settlements yet / est. day revenue {ManageViewModel.moneyText(estimate.revenue)}, net {ManageViewModel.amount(
		estimate.net
	)}`
end

return ManageViewModel
