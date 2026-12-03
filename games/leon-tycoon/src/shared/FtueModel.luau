--!strict
-- src/shared/FtueModel.luau
-- LTY-27: the FTUE's PURE half (GAME_SPEC §9, ADR-012 starter economics).
--
-- Everything a first session needs to *decide* lives here and nowhere else: the timeline as a state
-- machine, the starter-slab choice (nearest free ★1–★2 slab), the starter-card list, the §9 copy
-- (greeting / walk / budget / ledger lines), the beacon and HUD-arrow geometry, and the
-- `tutorialDone` persistence shape. The server (src/server/systems/FTUESystem.luau) and the client
-- (src/client/ftue/FtueController.luau) are the two thin engine shells around it, so the machine is
-- unit-tested headlessly instead of only in a playtest.
--
-- ── Why this module requires NOTHING ────────────────────────────────────────────────────────────
-- lib/shared and src/shared modules are required by the Lune runner by path, and no shared module in
-- this repo requires another one (grep: no top-level `require` in src/shared/*.luau). So the two
-- strings the FTUE shares with the advisor — the "≈" mark and the budget sentence — are repeated
-- here ON PURPOSE and pinned by tests/ftue_model.spec.luau against AdvisorLogic.budgetLine, so the
-- FTUE card and the advisor card can never quote different words for the same numbers. Money
-- grouping is copied from AdvisorLogic.money for the same reason (and tested against it).
--
-- ── The timeline (§9, verbatim beats) ──────────────────────────────────────────────────────────
--   0–5 s    greet      one advisor line, no popups
--   5–20 s   walk       arrow + beacon to the reserved starter slab (~40 studs out at best)
--   20–40 s  place      pick Bakery or Grocer, placed FREE, +200 signing bonus (cash 500 → 700)
--   40–70 s  levers     accept the suggested price / hire 2 staff / auto stock-order ON
--   < 2 min  ledger     settlement is 06:00 tomorrow, 3 profitable days = next permit; tutorialDone
--   then     done       a returning player skips straight to the settlement digest (M2 already sends
--                       it on join), so the FTUE shows nothing at all.
-- The windows are TARGETS, not deadlines: `minElapsed` is the earliest a step may be acknowledged,
-- and a player who dawdles is never pushed faster than their own reading. A resumed session
-- (`timed == false`) is not subject to them at all — the player already paid that time once.
--
-- ── ADR-012 starter economics (the one place the FTUE bends the normal placement path) ──────────
--   * the starter slab is GRANTED, not bought: the entitlement is one free ★1–★2 slab;
--   * the starter business is placed FREE (buildCost is waived, everything else is validated);
--   * the signing bonus is +200 on placement, so the wallet reads 500 → 700 (§9 acceptance);
--   * the starter business opens with ZERO staff: the player is the first shopkeeper, which is what
--     makes §9's "hire 2 staff" lever a real action instead of a no-op on an already-full counter.
--     With the two hires in, a Bakery's day cost is stock 120 + wages 40 + utilities 10 = 170 —
--     exactly the number §9 quotes in "your day costs ≈ 170; you hold 700".

export type Step = "greet" | "walk" | "place" | "levers" | "ledger" | "done"

export type Levers = {
	price: boolean,
	staff: boolean,
	stock: boolean,
}

--- The machine's live state. `startedAt` is the shell's own clock (os.clock seconds); `timed` is
--- true only for a profile that has never finished the FTUE (§9 pacing applies to it).
export type State = {
	step: Step,
	startedAt: number,
	timed: boolean,
}

--- One candidate plot as the server sees it. `owned`/`business`/`park` are the three ways a slab is
--- NOT available; everything else about the city is the server's business, not this module's.
export type Candidate = {
	slabId: string,
	x: number,
	z: number,
	stars: number,
	owned: boolean?,
	business: boolean?,
	park: boolean?,
}

export type Origin = {
	x: number,
	z: number,
}

--- A starter card: the two archetypes §9 offers, and the one-line pitch under each name.
export type StarterCard = {
	id: string,
	blurb: string,
}

export type LedgerCard = {
	title: string,
	line1: string,
	line2: string,
	cta: string,
}

export type EdgeArrow = {
	-- Pixel offset from the HUD centre, on the inset edge of the viewport.
	x: number,
	y: number,
	-- Clockwise degrees for Frame.Rotation; 0 = pointing up (away from the HUD centre).
	angle: number,
}

--- The facts a step change depends on. Every field is optional: an absent fact is "not yet true",
--- which is exactly what a join half-way through a tutorial looks like.
export type Facts = {
	tutorialDone: boolean?,
	hasStarterSlab: boolean?,
	hasBusiness: boolean?,
	levers: Levers?,
}

--- One lever row on the card.
export type LeverLine = {
	id: string,
	text: string,
	-- True once the record already satisfies it (the card ticks it off).
	done: boolean,
}

--- The wire contract between FTUESystem and FtueController (one remote, both directions described).
export type SyncPayload = {
	step: Step,
	-- "greet" | "resume" | "returning" | "city-full"
	reason: string,
	slabId: string?,
	archetype: string?,
	-- slab centre in world studs, for the beacon arrow (nil when there is no reserved slab)
	x: number?,
	z: number?,
	cash: number,
	bonus: number,
	walkStuds: number,
	staffTarget: number,
	tutorialDone: boolean,
	levers: Levers,
	settlementHour: number,
	permitDays: number,
}

local EM_DASH = "\u{2014}"
local APPROX = "\u{2248}"

-- §9 timeline. Order is the machine's order; `STEP_MIN_SECONDS` is the earliest a step may be
-- acknowledged by a FIRST session (pacing floor, never a deadline).
local STEP_ORDER: { Step } = { "greet", "walk", "place", "levers", "ledger", "done" }
local STEP_MIN_SECONDS: { [Step]: number } = {
	greet = 0,
	walk = 5,
	place = 20,
	levers = 40,
	ledger = 70,
	done = 70,
}

--- §9 step 3: the two archetypes a first shop may be, plus a plain pitch line (no markup).
local STARTER_CARDS: { StarterCard } = {
	{ id = "Bakery", blurb = "Fresh bread and pastry, all day" },
	{ id = "Grocer", blurb = "Fruit, veg and the daily staples" },
}

--- §9 step 2/3: the starter entitlement and the signing bonus (ADR-012).
local STARTER_STARS_MAX = 2
local SIGNING_BONUS = 200
local STARTER_CASH = 500
--- §9 step 4: how many people §9's hire lever wants behind the counter, capped by the archetype.
local STAFF_TARGET = 2
--- §9 step 5: settlement runs at 06:00 real time; 3 profitable days unlock the next permit (R4).
local SETTLEMENT_HOUR = 6
local PERMIT_DAYS = 3

--- The beacon part the server builds on the reserved slab (§7 palette: canal teal #2E8B8B).
--- Data only, so a builder that changes the plant is a table edit and the spec keeps asserting the
--- §7 colour instead of trusting a literal buried in instance code.
local BEACON = {
	name = "FtueBeacon",
	width = 1,
	height = 20,
	-- §7 canal teal, verbatim
	colour = "#2E8B8B",
	transparency = 0.55,
	material = "Neon",
	canCollide = false,
}

--- The two request kinds FtueRequest carries (the server validates the name, never trusts it).
local REQUEST = {
	place = "place",
	step = "step",
}

--- The profile flags the FTUE owns (§5 `flags`). `advisorDone` rides along because the LTY-21 advisor
--- card is the same teaching surface: once the FTUE is over the advisor speaks through that card
--- without the tutorial steering it.
local FLAGS_DONE = {
	tutorialDone = true,
	advisorDone = true,
}

--- The module's exported shape. Declared explicitly because every function below is attached to an
--- initially-empty table and calls its siblings through it: without this annotation Luau's recursive
--- module inference widens `nextStep` to `(string) -> string?` and the Step union is lost.
export type Module = {
	EM_DASH: string,
	APPROX: string,
	STARTER_CARDS: { StarterCard },
	SIGNING_BONUS: number,
	STARTER_CASH: number,
	STAFF_TARGET: number,
	STARTER_STARS_MAX: number,
	SETTLEMENT_HOUR: number,
	PERMIT_DAYS: number,
	BEACON: {
		name: string,
		width: number,
		height: number,
		colour: string,
		transparency: number,
		material: string,
		canCollide: boolean,
	},
	REQUEST: { place: string, step: string },
	FLAGS_DONE: { tutorialDone: boolean, advisorDone: boolean },
	STEP_ORDER: { Step },
	STEP_MIN_SECONDS: { [Step]: number },
	GREETING: string,
	money: (number?) -> string,
	budgetLine: (number?, number?) -> string,
	isStep: (unknown) -> boolean,
	stepIndex: (string) -> number,
	nextStep: (Step) -> Step?,
	minElapsed: (Step) -> number,
	finished: (Step) -> boolean,
	newState: (Step, number, boolean) -> State,
	canAdvance: (State, Step, number) -> (boolean, string?),
	stepForFacts: (Facts) -> Step,
	advance: (State, number, Facts) -> (State, Step?),
	describe: (State, string?, number?) -> string,
	staffTarget: (number?) -> number,
	starterStaff: (number?) -> number,
	leversSatisfied: (
		{
			priceMult: number?,
			staff: number?,
			stockAuto: boolean?,
			staffSlots: number?,
		}
	) -> Levers,
	leversDone: (Levers?) -> boolean,
	leverLines: (Levers, number?) -> { LeverLine },
	isStarterCard: (unknown) -> boolean,
	starterCard: (string) -> StarterCard?,
	cashAfterStarter: (number?) -> number,
	isStarterStars: (number?) -> boolean,
	distance: (number, number, number, number) -> number,
	chooseStarterSlab: ({ Candidate }, Origin) -> (string?, number?, number?),
	walkLine: (number?) -> string,
	ledgerCard: (number?, number?) -> LedgerCard,
	edgeArrow: (number?, number?, number, number, number?) -> EdgeArrow,
	syncPayload: (SyncFields) -> SyncPayload,
	decodeSync: (unknown) -> SyncPayload,
	validRequest: (unknown) -> string?,
	doneFlags: () -> { tutorialDone: boolean, advisorDone: boolean },
	tutorialDone: (unknown) -> boolean,
}

local FtueModel: Module = {} :: Module

FtueModel.EM_DASH = EM_DASH
FtueModel.APPROX = APPROX
FtueModel.STARTER_CARDS = STARTER_CARDS
FtueModel.SIGNING_BONUS = SIGNING_BONUS
FtueModel.STARTER_CASH = STARTER_CASH
FtueModel.STAFF_TARGET = STAFF_TARGET
FtueModel.STARTER_STARS_MAX = STARTER_STARS_MAX
FtueModel.SETTLEMENT_HOUR = SETTLEMENT_HOUR
FtueModel.PERMIT_DAYS = PERMIT_DAYS
FtueModel.BEACON = BEACON
FtueModel.REQUEST = REQUEST
FtueModel.FLAGS_DONE = FLAGS_DONE
FtueModel.STEP_ORDER = STEP_ORDER
FtueModel.STEP_MIN_SECONDS = STEP_MIN_SECONDS
FtueModel.GREETING = `Welcome to LeonTycoon {EM_DASH} your first shop is waiting`

-- ── Number hygiene (mirrors AdvisorLogic so the two cards can never disagree) ──────────────────

local function finite(value: unknown, fallback: number): number
	if type(value) ~= "number" then
		return fallback
	end
	local number = value :: number
	if number ~= number or number == math.huge or number == -math.huge then
		return fallback
	end
	return number
end

local function roundHalfUp(value: number): number
	if value >= 0 then
		return math.floor(value + 0.5)
	end
	return -math.floor(-value + 0.5)
end

local function groupInteger(value: number): string
	local digits = string.format("%.0f", math.floor(math.abs(value) + 0.5))
	local out = ""
	for index = #digits, 1, -1 do
		out = string.sub(digits, index, index) .. out
		if (#digits - index + 1) % 3 == 0 and index > 1 then
			out = "," .. out
		end
	end
	return out
end

--- "170" / "1,250" / "-25" — whole units, grouped, no currency sign (same as AdvisorLogic.money).
function FtueModel.money(value: number?): string
	local safe = roundHalfUp(finite(value, 0))
	if safe < 0 then
		return "-" .. groupInteger(safe)
	end
	return groupInteger(safe)
end

--- The §9 / LTY-21-AC1 budget sentence: "your day costs ≈ 170; you hold 700".
--- Byte-identical to AdvisorLogic.budgetLine by contract (tests/ftue_model.spec.luau compares them),
--- including the "nothing to pay yet" form that drops the cost half.
function FtueModel.budgetLine(dayCost: number?, cash: number?): string
	local cost = roundHalfUp(finite(dayCost, 0))
	local pocket = roundHalfUp(finite(cash, 0))
	if cost <= 0 then
		return `you hold {FtueModel.money(pocket)}`
	end
	return `your day costs {APPROX} {FtueModel.money(cost)}; you hold {FtueModel.money(pocket)}`
end

-- ── The machine ───────────────────────────────────────────────────────────────────────────────

--- True when `value` is one of the six step names (a remote payload carries a string, not a type).
function FtueModel.isStep(value: unknown): boolean
	if type(value) ~= "string" then
		return false
	end
	for _, step in STEP_ORDER do
		if step == value then
			return true
		end
	end
	return false
end

--- 1-based position in the timeline ("greet" = 1, "done" = 6); 0 for anything unknown.
function FtueModel.stepIndex(step: string): number
	for index, known in STEP_ORDER do
		if known == step then
			return index
		end
	end
	return 0
end

--- The step after `step`, or nil at the end of the timeline.
function FtueModel.nextStep(step: Step): Step?
	local index = FtueModel.stepIndex(step)
	if index == 0 or index >= #STEP_ORDER then
		return nil
	end
	return STEP_ORDER[index + 1]
end

--- The earliest second (from the first spawn) at which `step` may be entered.
function FtueModel.minElapsed(step: Step): number
	return STEP_MIN_SECONDS[step] or 0
end

--- True when the timeline is over.
function FtueModel.finished(step: Step): boolean
	return step == "done"
end

--- A fresh machine state. `timed` = the §9 pacing floors apply (a profile that has never finished).
function FtueModel.newState(step: Step, startedAt: number, timed: boolean): State
	return { step = step, startedAt = finite(startedAt, 0), timed = timed }
end

--- May the machine move to `target` now?
--- Returns (ok, reason): "order" when the target is not the very next step, "too-fast" when the §9
--- pacing floor has not elapsed, "done" when the timeline is already over.
function FtueModel.canAdvance(state: State, target: Step, now: number): (boolean, string?)
	if state.step == "done" then
		return false, "done"
	end
	local expected = FtueModel.nextStep(state.step)
	if expected == nil or expected ~= target then
		return false, "order"
	end
	if state.timed then
		local elapsed = finite(now, 0) - state.startedAt
		if elapsed < FtueModel.minElapsed(target) then
			return false, "too-fast"
		end
	end
	return true, nil
end

--- The step a player's own facts imply — the join/resume rule, with no clock in it. This is what the
--- server derives the FIRST sync from, so a rejoin resumes instead of restarting the greeting.
function FtueModel.stepForFacts(facts: Facts): Step
	if facts.tutorialDone == true then
		return "done"
	end
	if facts.hasBusiness == true then
		local levers = facts.levers
		if levers ~= nil and FtueModel.leversDone(levers) then
			return "ledger"
		end
		return "levers"
	end
	if facts.hasStarterSlab == true then
		return "place"
	end
	return "greet"
end

--- Does the fact that OPENS the step after `step` hold? One row per beat of §9, so the machine
--- reads as the timeline: the walk and the starter card both need the reserved slab, the levers need
--- the placed business, the ledger needs the three levers, and `done` needs the persisted flag.
local function openingFactHolds(step: Step, facts: Facts): boolean
	if step == "greet" or step == "walk" then
		-- 5–20 s: the walk is open as soon as the city has reserved a plot to walk to.
		return facts.hasStarterSlab == true
	end
	if step == "place" then
		-- 20–40 s: the starter card closes once the business exists.
		return facts.hasBusiness == true
	end
	if step == "levers" then
		-- 40–70 s: price + two hires + auto-stock.
		return FtueModel.leversDone(facts.levers)
	end
	if step == "ledger" then
		-- < 2 min: the explainer is acknowledged, which is what persists tutorialDone.
		return facts.tutorialDone == true
	end
	return false
end

--- One pure transition: apply the facts (and the §9 pacing floor) ONCE.
--- Returns the new state plus the step that was entered (nil when nothing moved) — the caller uses
--- the second value to fire its sync, so no shell has to diff two states to find out what happened.
---
--- NOTE the difference from `stepForFacts`: that one is the JOIN rule (derive where a player stands
--- from the profile alone, so a rejoin resumes mid-tutorial). This one is the RUN rule — it only ever
--- moves to the very next beat, so owning a shop can never fast-forward a session past the greeting,
--- the beacon and the starter card the player has not seen yet.
function FtueModel.advance(state: State, now: number, facts: Facts): (State, Step?)
	local candidate: Step? = FtueModel.nextStep(state.step)
	if candidate == nil then
		return state, nil
	end
	local target: Step = candidate
	if not openingFactHolds(state.step, facts) then
		return state, nil
	end
	local ok = FtueModel.canAdvance(state, target, now)
	if not ok then
		return state, nil
	end
	local advanced: State = {
		step = target,
		startedAt = state.startedAt,
		timed = state.timed,
	}
	return advanced, target
end

--- The one-line evidence a boot print / `state()` readout carries.
function FtueModel.describe(state: State, slabId: string?, studs: number?): string
	local parts = { `step={state.step}`, `timed={tostring(state.timed)}` }
	if slabId ~= nil then
		table.insert(parts, `slab={slabId}`)
	end
	if studs ~= nil and studs > 0 then
		table.insert(parts, `walk={roundHalfUp(studs)} studs`)
	end
	return table.concat(parts, " ")
end

-- ── Levers (§9 step 4) ────────────────────────────────────────────────────────────────────────

--- How many people the hire lever wants: two, capped by the counters the archetype has.
function FtueModel.staffTarget(staffSlots: number?): number
	local slots = math.max(0, math.floor(finite(staffSlots, 0)))
	return math.min(STAFF_TARGET, slots)
end

--- The staff count a starter business opens with: zero (the player is the first shopkeeper, which is
--- what makes §9's "hire 2 staff" a real lever — see the module header).
function FtueModel.starterStaff(_staffSlots: number?): number
	return 0
end

--- Which of the three levers the record already satisfies. The price lever is "the suggested price
--- is accepted", i.e. multiplier 1 (the record's own default, and what one tap re-asserts).
function FtueModel.leversSatisfied(record: {
	priceMult: number?,
	staff: number?,
	stockAuto: boolean?,
	staffSlots: number?,
}): Levers
	local mult = finite(record.priceMult, 1)
	local staff = math.max(0, math.floor(finite(record.staff, 0)))
	return {
		price = math.abs(mult - 1) <= 1e-6,
		staff = staff >= FtueModel.staffTarget(record.staffSlots),
		stock = record.stockAuto == true,
	}
end

--- True when all three levers are in place (the fact that lets the ledger step be acknowledged).
function FtueModel.leversDone(levers: Levers?): boolean
	if levers == nil then
		return false
	end
	return levers.price and levers.staff and levers.stock
end

--- The three lever lines the card renders, in the order §9 walks them.
--- `id` is also the name the client uses to report progress; the text never carries markup.
function FtueModel.leverLines(levers: Levers, staffTarget: number?): { LeverLine }
	local target = math.max(1, math.floor(finite(staffTarget, STAFF_TARGET)))
	return {
		{ id = "price", text = "Accept the suggested price", done = levers.price },
		{ id = "staff", text = `Hire {target} staff`, done = levers.staff },
		{ id = "stock", text = "Turn auto stock-order ON", done = levers.stock },
	}
end

-- ── Starter cards (§9 step 3) ────────────────────────────────────────────────────────────────

--- True when `archetypeId` is one of the two cards §9 offers (the server refuses anything else).
function FtueModel.isStarterCard(archetypeId: unknown): boolean
	if type(archetypeId) ~= "string" then
		return false
	end
	for _, card in STARTER_CARDS do
		if card.id == archetypeId then
			return true
		end
	end
	return false
end

--- The card for an archetype id, or nil.
function FtueModel.starterCard(archetypeId: string): StarterCard?
	for _, card in STARTER_CARDS do
		if card.id == archetypeId then
			return card
		end
	end
	return nil
end

--- Wallet after the starter placement: the §9 acceptance number (500 → 700).
function FtueModel.cashAfterStarter(cash: number?): number
	return math.max(0, roundHalfUp(finite(cash, 0) + SIGNING_BONUS))
end

--- True when a district's star rating is inside the free entitlement (★1–★2).
function FtueModel.isStarterStars(stars: number?): boolean
	local value = finite(stars, 0)
	return value >= 1 and value <= STARTER_STARS_MAX
end

-- ── Starter slab choice (§9 step 2) ──────────────────────────────────────────────────────────

--- Planar distance in studs (the walk the player actually makes, at ground level).
function FtueModel.distance(ax: number, az: number, bx: number, bz: number): number
	local dx = finite(bx, 0) - finite(ax, 0)
	local dz = finite(bz, 0) - finite(az, 0)
	return math.sqrt(dx * dx + dz * dz)
end

--- The nearest FREE ★1–★2, non-park, business-free slab to `origin` ("city-assigned" in §9).
--- Deterministic: distance first, slab id second, so two servers (and two spec runs) agree — the
--- player is never told to walk to a plot the city will hand to someone else.
--- Returns (slabId, studs, stars) or three nils when the entitlement cannot be met.
function FtueModel.chooseStarterSlab(
	candidates: { Candidate },
	origin: Origin
): (string?, number?, number?)
	local bestId: string? = nil
	local bestStuds = math.huge
	local bestStars = 0
	for _, candidate in candidates do
		local id = candidate.slabId
		if type(id) ~= "string" or #id == 0 then
			continue
		end
		if candidate.owned == true or candidate.business == true or candidate.park == true then
			continue
		end
		if not FtueModel.isStarterStars(candidate.stars) then
			continue
		end
		local studs = FtueModel.distance(origin.x, origin.z, candidate.x, candidate.z)
		if studs ~= studs then
			continue
		end
		if studs < bestStuds or (studs == bestStuds and (bestId == nil or id < bestId)) then
			bestId = id
			bestStuds = studs
			bestStars = finite(candidate.stars, 0)
		end
	end
	if bestId == nil then
		return nil, nil, nil
	end
	return bestId, bestStuds, bestStars
end

--- The §9 step-2 line the advisor card shows while the beacon is up.
function FtueModel.walkLine(studs: number?): string
	local distance = math.max(0, roundHalfUp(finite(studs, 0)))
	if distance <= 0 then
		return `Follow the teal beacon {EM_DASH} your starter plot is right here`
	end
	return `Follow the teal beacon {EM_DASH} your starter plot is {FtueModel.money(distance)} studs out`
end

-- ── The ledger explainer (§9 step 5) ────────────────────────────────────────────────────────

--- The §9 facts the ledger card states: real-clock settlement, the permit rule, the return prompt.
--- `settlementHour`/`permitDays` are parameters so the card cannot drift from the clock or from
--- BusinessLogic's permit rule without the spec noticing.
function FtueModel.ledgerCard(settlementHour: number?, permitDays: number?): LedgerCard
	local hour = math.clamp(math.floor(finite(settlementHour, SETTLEMENT_HOUR)), 0, 23)
	local days = math.max(1, math.floor(finite(permitDays, PERMIT_DAYS)))
	return {
		title = `Your first settlement runs at {string.format("%02d", hour)}:00 tomorrow`,
		line1 = "The books close on real time: come back after that and your ledger line is waiting",
		line2 = `{days} profitable days in a row unlock your next permit`,
		cta = "Got it",
	}
end

-- ── HUD-edge arrow (the engine half supplies the viewport delta) ────────────────────────────

--- Where the HUD-edge arrow sits and how far it is turned, from the vector between the screen
--- centre and the target's projected position.
--- `angle` is clockwise degrees for Frame.Rotation with 0 = up, so a target to the player's right
--- turns the chevron to the right. The position is the intersection of that direction with the
--- viewport edge inset by `inset` pixels, so the arrow can never sit under the notch or off screen.
function FtueModel.edgeArrow(
	dx: number?,
	dy: number?,
	halfWidth: number,
	halfHeight: number,
	inset: number?
): EdgeArrow
	local rx = math.max(1, finite(halfWidth, 1) - finite(inset, 0))
	local ry = math.max(1, finite(halfHeight, 1) - finite(inset, 0))
	local ax = finite(dx, 0)
	local ay = finite(dy, 0)
	-- Degenerate direction (target exactly behind the centre, or no target yet): point up, on the top
	-- edge, so the arrow is always somewhere the player can see instead of at the origin.
	if math.abs(ax) < 1e-6 and math.abs(ay) < 1e-6 then
		return { x = 0, y = -ry, angle = 0 }
	end
	local angle = math.deg(math.atan2(ax, -ay))
	local scaleX = if math.abs(ax) > 1e-6 then rx / math.abs(ax) else math.huge
	local scaleY = if math.abs(ay) > 1e-6 then ry / math.abs(ay) else math.huge
	local scale = math.min(scaleX, scaleY)
	return { x = ax * scale, y = ay * scale, angle = angle }
end

-- ── The wire contract ───────────────────────────────────────────────────────────────────────

--- Everything a caller may leave out of a payload; the builder fills the §9 defaults.
export type SyncFields = {
	step: Step,
	reason: string?,
	slabId: string?,
	archetype: string?,
	x: number?,
	z: number?,
	cash: number?,
	walkStuds: number?,
	staffTarget: number?,
	tutorialDone: boolean?,
	levers: Levers?,
}

--- Build the payload FTUESystem fires (the ONE sync the client renders from).
function FtueModel.syncPayload(fields: SyncFields): SyncPayload
	local levers = fields.levers or { price = false, staff = false, stock = false }
	return {
		step = fields.step,
		reason = if fields.reason ~= nil then fields.reason else "",
		slabId = fields.slabId,
		archetype = fields.archetype,
		x = fields.x,
		z = fields.z,
		cash = roundHalfUp(finite(fields.cash, 0)),
		bonus = SIGNING_BONUS,
		walkStuds = math.max(0, roundHalfUp(finite(fields.walkStuds, 0))),
		staffTarget = math.max(1, math.floor(finite(fields.staffTarget, STAFF_TARGET))),
		tutorialDone = fields.tutorialDone == true,
		levers = {
			price = levers.price == true,
			staff = levers.staff == true,
			stock = levers.stock == true,
		},
		settlementHour = SETTLEMENT_HOUR,
		permitDays = PERMIT_DAYS,
	}
end

local function readNumber(source: { [string]: unknown }, key: string): number?
	local value = source[key]
	if type(value) == "number" then
		local number = value :: number
		if number == number and number ~= math.huge and number ~= -math.huge then
			return number
		end
	end
	return nil
end

local function readString(source: { [string]: unknown }, key: string): string?
	local value = source[key]
	if type(value) == "string" and #(value :: string) > 0 then
		return value :: string
	end
	return nil
end

--- Heal a sync payload the client received. A payload that is not a table, names an unknown step or
--- carries a malformed field degrades to the SAFE end of the timeline (nothing to show) instead of
--- throwing inside the render path: the FTUE must never be able to break the HUD.
function FtueModel.decodeSync(raw: unknown): SyncPayload
	if type(raw) ~= "table" then
		return FtueModel.syncPayload({ step = "done", reason = "malformed", cash = 0 })
	end
	local source = raw :: { [string]: unknown }
	local step: Step = "done"
	local rawStep = source.step
	if FtueModel.isStep(rawStep) then
		step = rawStep :: Step
	end
	local rawLevers = source.levers
	local levers: Levers = { price = false, staff = false, stock = false }
	if type(rawLevers) == "table" then
		local body = rawLevers :: { [string]: unknown }
		levers = {
			price = body.price == true,
			staff = body.staff == true,
			stock = body.stock == true,
		}
	end
	return FtueModel.syncPayload({
		step = step,
		reason = readString(source, "reason"),
		slabId = readString(source, "slabId"),
		archetype = readString(source, "archetype"),
		x = readNumber(source, "x"),
		z = readNumber(source, "z"),
		cash = readNumber(source, "cash"),
		walkStuds = readNumber(source, "walkStuds"),
		staffTarget = readNumber(source, "staffTarget"),
		tutorialDone = source.tutorialDone == true,
		levers = levers,
	})
end

--- The request name, or nil when the client sent something the server does not implement.
function FtueModel.validRequest(action: unknown): string?
	if type(action) ~= "string" then
		return nil
	end
	if action == REQUEST.place or action == REQUEST.step then
		return action :: string
	end
	return nil
end

--- The flags table the server merges into the profile when the ledger card is acknowledged (§5
--- `flags`). Returned as a COPY so a caller cannot mutate the module constant by accident.
function FtueModel.doneFlags(): { tutorialDone: boolean, advisorDone: boolean }
	return { tutorialDone = FLAGS_DONE.tutorialDone, advisorDone = FLAGS_DONE.advisorDone }
end

--- True when a persisted flags table already says the tutorial is over (heals a missing table).
function FtueModel.tutorialDone(flags: unknown): boolean
	if type(flags) ~= "table" then
		return false
	end
	local body = flags :: { [string]: unknown }
	return body.tutorialDone == true
end

return FtueModel
