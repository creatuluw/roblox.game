--!strict
-- src/shared/JuicePlan.luau
-- LTY-28 pure half of the juice layer: every duration, cap, colour and number the settlement toast,
-- the sale cash pops and the build-up moment draw, decided WITHOUT an engine so Lune can pin it
-- (tests/juice_plan.spec.luau). The engine halves are src/client/juice/Juice.luau (render) and the
-- two server systems that fire the events (BusinessSystem -> SalePop, SettlementSystem ->
-- SettlementToast).
--
-- WHAT "JUICE" IS HERE, AND WHAT IT IS NOT
-- The economy is analytic: money is written by ONE place (SettlementSystem at 06:00). Juice is a
-- presentation layer over that truth and never mutates anything:
--   * a SALE POP claims one customer bought one basket at the shop's own current price. The amount
--     is real (GAME_SPEC §3 suggested price x the record's priceMult x the spot's charm); the
--     CADENCE is a capped display sample of the shop's trade rate - a shop is not literally selling
--     one unit every 2 s. That is why pops are cosmetic and the ledger stays the only money.
--   * a SETTLEMENT TOAST repeats a persisted ledger line, with the same numbers ManageViewModel and
--     the §11 digest render: "Day N settled - net +$X" plus one row per business.
--   * a BUILD-UP moment is a client-side offset animation on a model the server already drew.
--
-- HOSTILE-PAYLOAD RULE (AGENTS.md: never trust the wire). Both decoders below heal instead of
-- throwing: a non-table payload, a NaN amount, a 400-line toast or a 9 999-pop batch becomes an
-- empty/thinned result. Nothing here can throw on junk input, so an event handler can never drop
-- the client queue (the round-02 console flood).
--
-- ZERO REQUIRES on purpose: JuicePlan is loaded by the headless runner through the module map
-- (`m["game/JuicePlan"]`) AND by the server systems AND by the client. A require would break one of
-- those three.

export type Hex = {
	brick: string,
	cream: string,
	slate: string,
	canal: string,
	park: string,
	brass: string,
	asphalt: string,
	ink: string,
}

--- Every tunable the juice layer draws with, in one table. Colours stay hex strings so the module
--- loads headless (the same reason Theme.Hex is hex); the client turns them into Color3.
export type Tokens = {
	-- settlement toast
	toastSeconds: number,
	toastFadeSeconds: number,
	toastSlideSeconds: number,
	toastQueueMax: number,
	toastLineMax: number,
	toastWidth: number,
	-- sale cash pops
	popSeconds: number,
	popRiseStuds: number,
	popCap: number,
	popMaxDistance: number,
	popTextSize: number,
	-- build-up moment
	buildUpSeconds: number,
	buildUpDropStuds: number,
	dustParts: number,
	dustSeconds: number,
	dustRadiusStuds: number,
	dustSizeStuds: number,
	dustStartTransparency: number,
	-- server-side sale tick
	saleTickSeconds: number,
	popsPerTickMax: number,
	minIntervalSeconds: number,
	maxIntervalSeconds: number,
	basketMax: number,
	-- a shop with no settlement history yet trades at this share of its own ceiling
	freshShare: number,
	-- Sound slots for the three moments. ALL EMPTY TODAY: this repo ships no audio assets (assets/ is
	-- empty), so the wiring exists and stays silent. Filling one id with a licensed
	-- `rbxassetid://...` (and crediting it in assets/CREDITS.md) is the entire change later.
	sounds: Sounds,
	soundVolume: number,
	hex: Hex,
}

export type Sounds = {
	pop: string,
	buildUp: string,
	toast: string,
}

local TOKENS: Tokens = {
	toastSeconds = 8,
	toastFadeSeconds = 0.35,
	toastSlideSeconds = 0.22,
	toastQueueMax = 3,
	toastLineMax = 4,
	toastWidth = 340,
	popSeconds = 1.2,
	popRiseStuds = 3.5,
	popCap = 12,
	popMaxDistance = 220,
	popTextSize = 22,
	buildUpSeconds = 0.6,
	buildUpDropStuds = 4,
	dustParts = 6,
	dustSeconds = 0.7,
	dustRadiusStuds = 3.2,
	dustSizeStuds = 0.55,
	dustStartTransparency = 0.65,
	saleTickSeconds = 0.5,
	popsPerTickMax = 6,
	minIntervalSeconds = 2,
	maxIntervalSeconds = 8,
	basketMax = 3,
	freshShare = 0.5,
	sounds = {
		pop = "",
		buildUp = "",
		toast = "",
	},
	soundVolume = 0.45,
	hex = {
		brick = "#B5482F",
		cream = "#F2E8D5",
		slate = "#4A5568",
		canal = "#2E8B8B",
		park = "#5A8F4C",
		brass = "#D9A441",
		asphalt = "#3A3F46",
		ink = "#2B2118",
	},
}

local JuicePlan = {}

JuicePlan.Tokens = TOKENS

-- ── small pure helpers ─────────────────────────────────────────────────────────────────────────

--- Finite number or nil (NaN and both infinities are the classic forged payload values).
local function finite(value: unknown): number?
	if type(value) ~= "number" then
		return nil
	end
	local number = value :: number
	if number ~= number then
		return nil
	end
	if number == math.huge or number == -math.huge then
		return nil
	end
	return number
end

local function clamp(value: number, low: number, high: number): number
	if value < low then
		return low
	end
	if value > high then
		return high
	end
	return value
end

--- Money quantized the way the economy quantizes it (whole cents), so a pop never reads $4.999.
--- Same expression as ManageViewModel.money (`floor(100v + 0.5) / 100`), negative values included:
--- -40 must stay -40, and `floor(-4000.5)` is -4001, which is why the +0.5 is unconditional.
local function money(value: number): number
	return math.floor(value * 100 + 0.5) / 100
end

--- Whole dollars grouped: 1250 -> "1,250". Duplicated from ManageViewModel because the server
--- systems and the client both require THIS module and neither should drag a view model in; the
--- spec cross-checks the two formatters so they cannot drift.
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

--- "$1,250" / "$6.25" - the same text ManageViewModel.moneyText produces (spec cross-check).
function JuicePlan.moneyText(value: number): string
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

--- "+$100" / "-$40" / "0" - a signed net, the same text ManageViewModel.amount produces.
function JuicePlan.amountText(value: number): string
	local safe = finite(value)
	if safe == nil then
		return "$-"
	end
	local rounded = money(safe)
	if rounded == 0 then
		return "0"
	end
	local sign = if rounded > 0 then "+" else "-"
	return sign .. JuicePlan.moneyText(math.abs(rounded))
end

--- The floating sale label: "+$5". Always signed, always whole dollars (§3 prices are whole, and a
--- six-glyph pop stays readable at BillboardGui size).
function JuicePlan.popText(amount: number): string
	local safe = finite(amount) or 0
	local rounded = math.floor(math.abs(safe) + 0.5)
	if rounded <= 0 then
		return "+$0"
	end
	local sign = if safe < 0 then "-" else "+"
	return `{sign}${groupInteger(rounded)}`
end

--- A sound slot's id, or nil when it is unset/blank. The layer then plays nothing: an empty or
--- malformed SoundId is the one audio mistake that would put an error in every playtest log.
function JuicePlan.soundId(slot: string): string?
	if type(slot) ~= "string" then
		return nil
	end
	if string.match(slot, "^rbxassetid://%d+$") == nil then
		return nil
	end
	return slot
end

--- "ClothesStore" -> "Clothes Store". Catalog names carry the space already; this is the fallback
--- for an archetype id with no Catalog row (spec cross-checks it against Catalog for all 12).
function JuicePlan.spacedName(id: string): string
	local out = ""
	for index = 1, #id do
		local char = string.sub(id, index, index)
		local isUpper = char ~= string.lower(char)
		if isUpper and index > 1 then
			out = out .. " "
		end
		out = out .. char
	end
	return out
end

-- ── sale pops: the server's plan ──────────────────────────────────────────────────────────────

export type SalePlanParams = {
	-- what ONE unit sells for right now: §3 suggestedPrice x record.priceMult x the spot's charm
	unitPrice: number,
	-- units per day the archetype may stock (§3 stock cap) - the shop's own sales ceiling
	stockCap: number,
	-- last settled day's gross revenue for this business; nil before its first settlement
	lastRevenue: number?,
	-- the archetype's trading window ("day" / "night" / "all") and the clock phase right now
	window: string,
	phase: string,
}

export type SalePlan = {
	-- cash one pop claims (one basket: basketUnits x unitPrice, whole dollars, at least 1)
	amount: number,
	-- the unit price the basket was priced at (kept for the QA read, not sent to the client)
	unitPrice: number,
	basketUnits: number,
	-- seconds between two pops while the shop stays this busy
	intervalSeconds: number,
	-- revenue / (unitPrice x stockCap) clamped to 0..1 - how full the shop traded last day
	sellThrough: number,
}

--- Whether a business with this trading window is open in this phase (mirrors ClockLogic).
--- An unknown window is refused rather than guessed: a content bug must not spawn a pop.
function JuicePlan.isOpen(window: string, phase: string): boolean
	if window == "all" then
		return true
	end
	if window ~= "day" and window ~= "night" then
		return false
	end
	return window == phase
end

--- How full of its own ceiling a shop traded on its last settled day, in 0..1.
--- No history (a shop placed minutes ago) is NOT zero: it trades at `freshShare`, because the
--- settlement that would tell us has not happened yet and §9 step 6 wants pops on day one.
function JuicePlan.sellThrough(lastRevenue: number?, unitPrice: number, stockCap: number): number
	local price = finite(unitPrice)
	local cap = finite(stockCap)
	if price == nil or cap == nil or price <= 0 or cap <= 0 then
		return 0
	end
	local revenue = finite(lastRevenue)
	if revenue == nil then
		return TOKENS.freshShare
	end
	if revenue <= 0 then
		return 0
	end
	return clamp(revenue / (price * cap), 0, 1)
end

--- The pop schedule for one business, or nil when it should not pop right now:
---   * the shop is not trading in this phase (closed, or the wrong window),
---   * the unit price is unusable (a sale we cannot price is not a sale we can claim),
---   * its last settled day took $0 - a shop that sold nothing shows no sale pops. That is the one
---     case where silence is the honest answer, and it is what makes the pops believable.
function JuicePlan.salePlan(params: SalePlanParams): SalePlan?
	local price = finite(params.unitPrice)
	local cap = finite(params.stockCap)
	if price == nil or cap == nil or price <= 0 or cap <= 0 then
		return nil
	end
	if not JuicePlan.isOpen(params.window, params.phase) then
		return nil
	end
	local settled = finite(params.lastRevenue)
	if settled ~= nil and settled <= 0 then
		return nil
	end
	local share = JuicePlan.sellThrough(params.lastRevenue, price, cap)
	local basket = clamp(math.ceil(share * TOKENS.basketMax), 1, TOKENS.basketMax)
	local amount = math.max(1, math.floor(basket * price + 0.5))
	local span = TOKENS.maxIntervalSeconds - TOKENS.minIntervalSeconds
	local interval = math.floor((TOKENS.maxIntervalSeconds - span * share) * 10 + 0.5) / 10
	interval = clamp(interval, TOKENS.minIntervalSeconds, TOKENS.maxIntervalSeconds)
	return {
		amount = amount,
		unitPrice = price,
		basketUnits = basket,
		intervalSeconds = interval,
		sellThrough = share,
	}
end

--- Deterministic [0, 1) offset for a slab id.
--- Staggering every shop's FIRST pop by a slice of its own interval is what stops forty bakeries
--- from popping in perfect lockstep - and because it is a pure function of the id, the same city
--- always pops the same way (ADR-002: no RNG in state).
function JuicePlan.stagger(slabId: string): number
	local hash = 7
	for index = 1, #slabId do
		hash = (hash * 31 + string.byte(slabId, index)) % 1000003
	end
	return hash / 1000003
end

-- ── sale pops: the wire ──────────────────────────────────────────────────────────────────────

export type PopMark = {
	slabId: string,
	amount: number,
}

export type SalePopBatch = {
	-- the profile's master juice toggle (§5 settings.juice, default TRUE)
	juice: boolean,
	pops: { PopMark },
}

local SLAB_ID_PATTERN = "^B%d%d?:S%d%d?$"
-- Sanity ceiling on one pop: §3's dearest unit is $35 and a basket is at most 3, so $105 is the
-- arithmetic maximum; 1,000,000 only exists to keep a forged payload out of the tween maths.
local POP_AMOUNT_MAX = 1000000

--- The `SalePop` payload, healed: unknown fields ignored, junk pops dropped, the batch capped.
--- `juice` is true unless the server explicitly says false, so a payload that predates the toggle
--- (or one with the flag missing) never silently mutes the layer.
function JuicePlan.decodeSalePop(payload: unknown): SalePopBatch
	if type(payload) ~= "table" then
		return { juice = true, pops = {} }
	end
	local body = payload :: { [string]: unknown }
	local juice = body.juice ~= false
	local pops: { PopMark } = {}
	local raw = body.pops
	if type(raw) ~= "table" then
		return { juice = juice, pops = pops }
	end
	for _, entry in raw :: { unknown } do
		if #pops >= TOKENS.popsPerTickMax then
			break
		end
		if type(entry) == "table" then
			local row = entry :: { [string]: unknown }
			local slabId = row.slabId
			local amount = finite(row.amount)
			if
				type(slabId) == "string"
				and string.match(slabId :: string, SLAB_ID_PATTERN) ~= nil
				and amount ~= nil
				and amount > 0
				and amount <= POP_AMOUNT_MAX
			then
				table.insert(pops, { slabId = slabId :: string, amount = amount :: number })
			end
		end
	end
	return { juice = juice, pops = pops }
end

-- ── settlement toast ─────────────────────────────────────────────────────────────────────────

export type ToastLine = {
	slabId: string,
	archetype: string,
	name: string,
	net: number,
	text: string,
	-- ASCII three-state verdict (round-06: no exotic glyph, colour is never the only cue)
	glyph: string,
	streak: number,
}

export type Toast = {
	day: number,
	net: number,
	netText: string,
	headline: string,
	lines: { ToastLine },
	-- businesses the payload settled (may exceed #lines: the card lists at most toastLineMax)
	lineCount: number,
	-- the toast's own verdict glyph: "OK" (net > 0), "X" (net < 0), "-" (even)
	glyph: string,
	juice: boolean,
}

--- The one-row verdict the HUD chips already use: a profit day is OK, a loss day is a cross, a flat
--- day is a dash. ASCII only, so no bundled font can fall back to a tofu box.
function JuicePlan.verdict(net: number, streakOk: boolean): string
	if net > 0 or streakOk then
		return "OK"
	end
	if net < 0 then
		return "X"
	end
	return "-"
end

--- One card row: "Bakery  +$100  3d OK". The streak is omitted until there is one (a shop that has
--- not settled yet would otherwise read "0d"), and the verdict glyph is always last so the rows line
--- up under one another.
function JuicePlan.rowText(line: ToastLine): string
	if line.streak > 0 then
		return `{line.name}  {line.text}  {line.streak}d {line.glyph}`
	end
	return `{line.name}  {line.text}  {line.glyph}`
end

--- The settlement toast headline: "Day 12 settled - net +$340".
function JuicePlan.toastHeadline(day: number, net: number): string
	return `Day {day} settled - net {JuicePlan.amountText(net)}`
end

--- The `SettlementToast` payload, healed. Refused entirely (nil) when the payload is not a table or
--- the day index is not a whole number >= 0: a toast about "Day NaN" is worse than no toast.
function JuicePlan.describeSettlement(payload: unknown): Toast?
	if type(payload) ~= "table" then
		return nil
	end
	local body = payload :: { [string]: unknown }
	local day = finite(body.day)
	if day == nil or day < 0 or day % 1 ~= 0 then
		return nil
	end
	local net = finite(body.net) or 0
	local juice = body.juice ~= false
	local lines: { ToastLine } = {}
	local lineCount = 0
	local raw = body.lines
	if type(raw) == "table" then
		for _, entry in raw :: { unknown } do
			if type(entry) == "table" then
				local row = entry :: { [string]: unknown }
				local slabId = row.slabId
				local archetype = row.archetype
				local lineNet = finite(row.net)
				if
					type(slabId) == "string"
					and type(archetype) == "string"
					and #(archetype :: string) > 0
					and lineNet ~= nil
				then
					local signed = lineNet :: number
					local streak = finite(row.streak) or 0
					lineCount += 1
					if #lines >= TOKENS.toastLineMax then
						continue
					end
					table.insert(lines, {
						slabId = slabId :: string,
						archetype = archetype :: string,
						name = JuicePlan.spacedName(archetype :: string),
						net = signed,
						text = JuicePlan.amountText(signed),
						glyph = JuicePlan.verdict(signed, row.streakOk == true),
						streak = math.max(0, math.floor(streak)),
					})
				end
			end
		end
	end
	table.sort(lines, function(a: ToastLine, b: ToastLine): boolean
		return a.slabId < b.slabId
	end)
	return {
		day = day,
		net = net,
		netText = JuicePlan.amountText(net),
		headline = JuicePlan.toastHeadline(day, net),
		lines = lines,
		lineCount = lineCount,
		glyph = JuicePlan.verdict(net, net > 0),
		juice = juice,
	}
end

-- ── build-up moment ──────────────────────────────────────────────────────────────────────────

--- The dust ring for the build-up puff: `count` unit offsets on a circle, each (x, z) in -1..1.
--- Pure so the ring can be pinned: 6 parts evenly spaced, starting at 12 o'clock.
function JuicePlan.dustRing(count: number): { { x: number, z: number } }
	local total = math.max(1, math.floor(count))
	local ring: { { x: number, z: number } } = {}
	for index = 1, total do
		local angle = (index - 1) / total * math.pi * 2
		table.insert(ring, { x = math.sin(angle), z = math.cos(angle) })
	end
	return ring
end

-- ── nearest-first selection (the client's 12-pop cap) ───────────────────────────────────────

--- Indices of `points`, nearest-first to (cameraX, cameraZ) by planar distance.
--- Stable on ties (index order) so two equidistant pops cannot flicker between frames.
function JuicePlan.nearestFirst(
	points: { { x: number, z: number } },
	cameraX: number,
	cameraZ: number
): { number }
	local rows: { { index: number, distance: number } } = {}
	for index, point in points do
		local dx = point.x - cameraX
		local dz = point.z - cameraZ
		table.insert(rows, { index = index, distance = dx * dx + dz * dz })
	end
	table.sort(rows, function(a, b): boolean
		if a.distance == b.distance then
			return a.index < b.index
		end
		return a.distance < b.distance
	end)
	local order: { number } = {}
	for _, row in rows do
		table.insert(order, row.index)
	end
	return order
end

--- Master toggle read: §5 `settings.juice`, default TRUE, from an untyped settings table so this
--- module never has to know DataSystem's profile type. Absence is default-on, junk heals to on.
function JuicePlan.juiceEnabled(settings: unknown): boolean
	if type(settings) ~= "table" then
		return true
	end
	local flag = (settings :: { [string]: unknown }).juice
	if type(flag) == "boolean" then
		return flag :: boolean
	end
	return true
end

return JuicePlan
