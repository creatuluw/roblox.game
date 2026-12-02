--!strict
-- src/shared/CityStoreLogic.luau
-- Pure, engine-free state maths for LeonTycoon's shared-city registry (GAME_SPEC §5 "City
-- world-state"): which slab belongs to which player, plus the deterministic string the server
-- persists that ownership map as.
--
-- Why this module exists: `src/server/systems/CityStore.luau` is engine code (DataStoreService,
-- task.delay) so Lune cannot load it. Everything that can be decided from plain tables lives
-- here instead, which makes the persistence format and the ownership rules headlessly testable
-- (tests/city_store.spec.luau). No `game:GetService`, no `os`, no `require`.
--
-- Encoding: `slabId:userId` entries sorted by slab id, joined by `;`, e.g.
--   "B11:S11:1001;B12:S34:1002"
-- Sorting makes the string a pure function of the ownership SET, not of insertion order, so two
-- servers that reached the same state write byte-identical documents (and an unchanged city is
-- a no-op diff in the DataStore). `decodeCity` is deliberately forgiving: a single corrupt entry
-- is dropped rather than failing the whole document — the city must still load.
--
-- The rest of GAME_SPEC §5's city world-state lives here too, because it is all pure table maths:
--
--   * leases (R3/R9, LTY-15) — `blockLeases`: one landlord per block, won at auction. Persisted as
--     `blockId:userId` pairs (the §5 shape), decoded into `Lease` records.
--   * rent routing (R8, LTY-14) — 10% of a business's daily GROSS revenue goes to the block's
--     landlord when the block is leased, else into the city treasury (a sink, never a player's
--     cash). The rent AMOUNT is the settlement ledger's own number: this module routes money, it
--     never re-derives what a business should have paid.
--   * the treasury ledger — running balance + a bounded ring of entries (the §12 "Rent" sink).
--   * auctions (R9, LTY-15) — the whole bidding lifecycle as pure functions over an `AuctionState`
--     table: floor, min increment, 120 s window + 15 s extension per bid, ≤ 3 concurrent, force
--     cooldown (1/initiator/block/24 h), escrow at bid time and the outbid refund. The server
--     (AuctionSystem) only applies the cash deltas these functions report.
--
-- Money is quantized to 1e-3 with the same half-up rule as SettlementLogic, so a rent routed here
-- is bit-identical to the rent the ledger charged.

export type CityState = {
	-- slabId -> owning UserId; an absent key means the slab is free.
	slabOwner: { [string]: number },
}

--- One block lease (R3/R9): the landlord collects R8 rent from every business on the block.
--- `since` / `price` are session metadata (when and for how much the lease was won); the persisted
--- document keeps the §5 shape `{[blockId]: userId}` only, so a loaded lease carries 0 for both.
export type Lease = {
	blockId: string,
	landlordUserId: number,
	since: number,
	price: number,
}

export type Leases = { [string]: Lease }

--- One line of the city treasury ledger (§12 sink: unleased block rent).
export type TreasuryEntry = {
	day: number,
	blockId: string,
	amount: number,
	-- "rent" (or a later sink); kept a string so §12 analytics can tag the source.
	source: string,
}

export type Treasury = {
	-- running total the city has taken in (never a player's cash)
	balance: number,
	-- most recent entries, oldest first, capped at TREASURY_LEDGER_SIZE
	entries: { TreasuryEntry },
}

--- One business's rent bill for a settled day: the ledger's own rent line (R8).
export type RentBill = {
	slabId: string,
	blockId: string,
	-- userId of the business owner (the payer)
	payerUserId: number,
	amount: number,
}

--- Where one rent bill goes (R8): the block's landlord, or the city treasury as a sink.
export type RentRoute = {
	slabId: string,
	blockId: string,
	payerUserId: number,
	amount: number,
	-- nil while the block is unleased
	leaseholder: number?,
	-- "leaseholder" | "treasury"
	destination: string,
	-- true when the landlord IS the payer: the rent is charged (R8 says every business pays) but
	-- it goes to the city instead of round-tripping into the landlord's own pocket (ADR-004).
	exempt: boolean,
}

export type RentRouting = {
	routes: { RentRoute },
	-- leaseholder userId -> rent credited to his cash
	credits: { [number]: number },
	-- rent that goes to the city treasury (unleased blocks + landlord-own-business exemptions)
	treasury: number,
	-- every routed amount (== treasury + the sum of credits)
	total: number,
	toLeaseholders: number,
}

--- One accepted bid. The high bid IS the escrow: the bidder was charged `amount` when the bid
--- landed, and is refunded in full when someone outbids him (a bid never stacks).
export type AuctionBid = {
	bidder: number,
	amount: number,
	at: number,
}

export type Auction = {
	-- "A1", "A2", ... (the id the client sends back in AuctionBidRequest)
	id: string,
	blockId: string,
	-- "lease" (premium land, R9) | "force" (any block, someone forced it)
	kind: string,
	initiator: number,
	-- bid floor, server-derived from CityLogic.blockLeaseListPrice (a client never sends it)
	listPrice: number,
	openedAt: number,
	-- QA-offset-aware clock second the auction closes; a bid inside the window pushes it out
	endsAt: number,
	bids: { AuctionBid },
	highBid: number?,
	highBidder: number?,
	-- "open" | "settled" | "expired"
	status: string,
	winner: number?,
	price: number?,
	settledAt: number?,
}

export type AuctionState = {
	auctions: { [string]: Auction },
	-- ids in creation order (a keyed table has no order, the board needs one)
	order: { string },
	nextId: number,
}

--- One live auction as the client board (and AuctionSystem's AuctionSync) reads it: a flat,
--- JSON-safe record — no datatypes, no internal tables.
export type AuctionBoardEntry = {
	id: string,
	blockId: string,
	kind: string,
	initiator: number,
	listPrice: number,
	-- smallest legal next bid (the board's "bid" buttons start here)
	minBid: number,
	highBid: number?,
	highBidder: number?,
	endsAt: number,
	-- how many bids the auction has taken
	bids: number,
}

export type StartAuctionParams = {
	blockId: string,
	kind: string,
	-- district stars of the block (CityLogic.blockStars); premium land is lease-auction-only (R9)
	stars: number,
	initiator: number,
	-- the bid floor (CityLogic.blockLeaseListPrice)
	listPrice: number,
	now: number,
	-- the block's current landlord, if any
	leaseholder: number?,
	-- profile.forceAuctions[blockId]: the last os.time() this player forced THIS block
	lastForcedAt: number?,
}

export type StartAuctionResult = {
	ok: boolean,
	-- "bad-block" | "bad-kind" | "premium" | "active" | "concurrent" | "cooldown" | "landlord"
	reason: string?,
	auction: Auction?,
	-- seconds before this player may force THIS block again (force auctions only)
	cooldownRemaining: number?,
}

export type BidParams = {
	auctionId: string,
	bidder: number,
	amount: number,
	now: number,
	-- the bidder's spendable cash BEFORE this bid (any escrow he already holds is added back by
	-- the rule: only the DIFFERENCE to his current bid is charged)
	cash: number,
	-- the current landlord of the auctioned block (a landlord cannot bid on his own block)
	leaseholder: number?,
}

export type BidResult = {
	ok: boolean,
	-- "bad-auction" | "closed" | "expired" | "low" | "cash" | "owner" | "bad-amount"
	reason: string?,
	-- cash to take from the bidder right now
	charge: number,
	-- cash to give back to the bidder that was outbid by this one
	refund: { userId: number, amount: number }?,
	-- the auction's new closing second (the 15 s extension)
	endsAt: number?,
	highBid: number?,
}

export type SettleResult = {
	ok: boolean,
	-- "bad-auction" | "live" | already-resolved status
	reason: string?,
	status: string?,
	winner: number?,
	price: number?,
	blockId: string?,
}

local ENTRY_SEPARATOR = ";"
-- Greedy-free lazy prefix: slab ids contain a colon themselves ("B12:S34"), so the owner is
-- whatever follows the LAST colon, which is what an anchored trailing-digits match finds.
local ENTRY_PATTERN = "^(.-):(%d+)$"

local CityStoreLogic = {}

--- A fresh, empty city state (no slabs claimed).
function CityStoreLogic.newState(): CityState
	return { slabOwner = {} }
end

--- Claimed slab ids in ascending string order: the deterministic iteration order for encoding
--- and for every "list the city" view (a keyed table has no order of its own).
function CityStoreLogic.slabIds(state: CityState): { string }
	local ids: { string } = {}
	for slabId in state.slabOwner do
		table.insert(ids, slabId)
	end
	table.sort(ids)
	return ids
end

--- How many slabs are claimed. Cheap sanity check for load diagnostics.
function CityStoreLogic.ownerCount(state: CityState): number
	local count = 0
	for _ in state.slabOwner do
		count += 1
	end
	return count
end

--- Encode the ownership map as one deterministic string (see the header for the format).
--- An empty city encodes as "" so "nothing claimed" is a single well-defined value.
function CityStoreLogic.encodeCity(state: CityState): string
	local entries: { string } = {}
	for _, slabId in CityStoreLogic.slabIds(state) do
		local owner = state.slabOwner[slabId]
		table.insert(entries, `{slabId}:{owner}`)
	end
	return table.concat(entries, ENTRY_SEPARATOR)
end

--- Decode an encoded ownership map. Malformed entries (empty slab id, non-numeric or
--- non-positive owner) are skipped, never fatal: a half-corrupt document still yields the
--- slabs it can prove. A last-wins duplicate keeps decode/encode idempotent.
function CityStoreLogic.decodeCity(encoded: string): CityState
	local state = CityStoreLogic.newState()
	if encoded == "" then
		return state
	end
	for entry in string.gmatch(encoded, `[^{ENTRY_SEPARATOR}]+`) do
		local slabId, ownerText = string.match(entry, ENTRY_PATTERN)
		if slabId == nil or ownerText == nil or slabId == "" then
			continue
		end
		local owner = tonumber(ownerText)
		if owner == nil or owner < 1 or owner % 1 ~= 0 then
			continue
		end
		state.slabOwner[slabId] = owner
	end
	return state
end

--- Owner of a slab, or nil when it is free.
function CityStoreLogic.ownerInState(state: CityState, slabId: string): number?
	return state.slabOwner[slabId]
end

--- Claim a free slab for `userId`. Returns true when the claim happened, false when the slab is
--- already owned or the arguments are nonsense (empty id, non-positive or fractional user).
--- The single-authority rule from R1 lives here: a claim can only succeed against a free slab,
--- so two racing buyers cannot both write the same slab.
function CityStoreLogic.claimInState(state: CityState, slabId: string, userId: number): boolean
	if slabId == "" or userId < 1 or userId % 1 ~= 0 then
		return false
	end
	if state.slabOwner[slabId] ~= nil then
		return false
	end
	state.slabOwner[slabId] = userId
	return true
end

--- Release a slab, but only for its actual owner (R7 insolvency surrender). Returns true when
--- the slab was released, false when it was free or owned by someone else.
function CityStoreLogic.releaseInState(state: CityState, slabId: string, userId: number): boolean
	if state.slabOwner[slabId] ~= userId then
		return false
	end
	state.slabOwner[slabId] = nil
	return true
end

--- Every slab owned by `userId`, ascending — the input `clearPlayer` expects on surrender.
function CityStoreLogic.slabsOf(state: CityState, userId: number): { string }
	local ids: { string } = {}
	for _, slabId in CityStoreLogic.slabIds(state) do
		if state.slabOwner[slabId] == userId then
			table.insert(ids, slabId)
		end
	end
	return ids
end

-- ── Block leases (R3/R9, LTY-15) ────────────────────────────────────────────────────────────────

-- A block id looks like "B34" (row, col). Range checking is CityLogic's job; this module only
-- needs the shape so a corrupt persisted entry cannot invent a lease on garbage.
local BLOCK_ID_PATTERN = "^B%d%d$"

--- Shallow copy of a lease map (values are shared records — treat them as read-only).
function CityStoreLogic.copyLeases(leases: Leases): Leases
	return table.clone(leases)
end

--- The lease on a block, or nil while it has no landlord.
function CityStoreLogic.leaseOf(leases: Leases, blockId: string): Lease?
	return leases[blockId]
end

--- How many blocks are leased (city diagnostics / the landlord leaderboard).
function CityStoreLogic.leaseCount(leases: Leases): number
	local count = 0
	for _ in leases do
		count += 1
	end
	return count
end

--- Record `landlordUserId` as the landlord of `blockId`. Returns the stored lease, or nil when the
--- arguments are nonsense (bad block id, non-positive/fractional user). A lease is replaced, never
--- stacked: the city's `blockLeases` is one landlord per block (§5).
function CityStoreLogic.setLease(
	leases: Leases,
	blockId: string,
	landlordUserId: number,
	now: number,
	price: number
): Lease?
	if string.match(blockId, BLOCK_ID_PATTERN) == nil then
		return nil
	end
	if landlordUserId < 1 or landlordUserId % 1 ~= 0 then
		return nil
	end
	local lease: Lease = {
		blockId = blockId,
		landlordUserId = landlordUserId,
		since = now,
		price = price,
	}
	leases[blockId] = lease
	return lease
end

--- Drop a block's lease. With `landlordUserId` set, only that landlord may be cleared (a stale
--- release can never evict the landlord who won the next auction). Returns true when the lease was
--- actually removed.
function CityStoreLogic.clearLease(
	leases: Leases,
	blockId: string,
	landlordUserId: number?
): boolean
	local lease = leases[blockId]
	if lease == nil then
		return false
	end
	if landlordUserId ~= nil and lease.landlordUserId ~= landlordUserId then
		return false
	end
	leases[blockId] = nil
	return true
end

--- Encode the lease map as the §5 shape `blockId:userId` pairs, sorted by block id — the same
--- determinism rule as the ownership map, so an unchanged city writes byte-identical text.
function CityStoreLogic.encodeLeases(leases: Leases): string
	local blocks: { string } = {}
	for blockId in leases do
		table.insert(blocks, blockId)
	end
	table.sort(blocks)
	local entries: { string } = {}
	for _, blockId in blocks do
		local lease = leases[blockId]
		if lease ~= nil then
			table.insert(entries, `{blockId}:{lease.landlordUserId}`)
		end
	end
	return table.concat(entries, ENTRY_SEPARATOR)
end

--- Decode an encoded lease map. Junk entries are dropped, never fatal (`decodeCity`'s rule). The
--- session metadata (`since`, `price`) is not part of the §5 shape, so a loaded lease carries 0s.
function CityStoreLogic.decodeLeases(encoded: string): Leases
	local leases: Leases = {}
	if encoded == "" then
		return leases
	end
	for entry in string.gmatch(encoded, `[^{ENTRY_SEPARATOR}]+`) do
		local blockId, landlordText = string.match(entry, ENTRY_PATTERN)
		if blockId == nil or landlordText == nil then
			continue
		end
		if string.match(blockId, BLOCK_ID_PATTERN) == nil then
			continue
		end
		local landlord = tonumber(landlordText)
		if landlord == nil or landlord < 1 or landlord % 1 ~= 0 then
			continue
		end
		leases[blockId] = { blockId = blockId, landlordUserId = landlord, since = 0, price = 0 }
	end
	return leases
end

-- ── Money + rent routing (R8, LTY-14) ───────────────────────────────────────────────────────────

-- R8: rent is 10% of daily GROSS revenue. Mirrors SettlementLogic.RENT_RATE — the settlement owns
-- the CHARGE (it is a line in the business ledger), this module owns where the money GOES.
local RENT_RATE = 0.10
-- How many treasury entries are kept in memory for diagnostics (the balance is persisted).
local TREASURY_LEDGER_SIZE = 200

CityStoreLogic.RENT_RATE = RENT_RATE
CityStoreLogic.TREASURY_LEDGER_SIZE = TREASURY_LEDGER_SIZE

--- Money quantization to 1e-3, half-up (SettlementLogic's rule), so a routed rent is bit-identical
--- to the ledger line it came from.
local function money(value: number): number
	return math.floor(value * 1000 + 0.5) / 1000
end

--- The R8 rent on a revenue line: 10%, quantized. Exposed so a spec can prove this module and
--- SettlementLogic.settleBusiness agree (they must — one charges, one routes).
function CityStoreLogic.rentFor(revenue: number): number
	if revenue <= 0 then
		return 0
	end
	return money(RENT_RATE * revenue)
end

--- A fresh, empty treasury ledger.
function CityStoreLogic.newTreasury(): Treasury
	return { balance = 0, entries = {} }
end

--- Credit the city treasury with one entry and return the new balance. The ledger ring is capped
--- (oldest entries roll off), the balance is the running total and is what the city persists.
function CityStoreLogic.treasuryCredit(treasury: Treasury, entry: TreasuryEntry): number
	local amount = money(entry.amount)
	if amount > 0 then
		table.insert(treasury.entries, {
			day = entry.day,
			blockId = entry.blockId,
			amount = amount,
			source = entry.source,
		})
		while #treasury.entries > TREASURY_LEDGER_SIZE do
			table.remove(treasury.entries, 1)
		end
		treasury.balance = money(treasury.balance + amount)
	end
	return treasury.balance
end

--- Route one rent bill (R8): to the block's landlord when it is leased, else to the city treasury.
--- A landlord's own business is charged (R8: every business pays) but the money goes to the city,
--- never back into the payer's own pocket (ADR-004's exemption, expressed as a destination).
function CityStoreLogic.rentRoute(bill: RentBill, leaseholder: number?): RentRoute
	local amount = money(bill.amount)
	local exempt = leaseholder ~= nil and leaseholder == bill.payerUserId
	local paid = leaseholder ~= nil and not exempt
	return {
		slabId = bill.slabId,
		blockId = bill.blockId,
		payerUserId = bill.payerUserId,
		amount = amount,
		leaseholder = leaseholder,
		destination = if paid then "leaseholder" else "treasury",
		exempt = exempt,
	}
end

--- Route every rent bill of one settled day against the city's leases. Pure: the caller (CitySystem)
--- applies `credits` to landlord cash and `treasury` to the treasury ledger, so a spec can assert
--- the exact AC numbers without an engine.
function CityStoreLogic.routeRent(bills: { RentBill }, leases: Leases): RentRouting
	local routes: { RentRoute } = {}
	local credits: { [number]: number } = {}
	local treasury = 0
	local total = 0
	local toLeaseholders = 0
	for _, bill in bills do
		local amount = money(bill.amount)
		if amount > 0 then
			local lease = leases[bill.blockId]
			local leaseholder = if lease ~= nil then lease.landlordUserId else nil
			local route = CityStoreLogic.rentRoute(bill, leaseholder)
			table.insert(routes, route)
			total = money(total + amount)
			if route.destination == "leaseholder" and leaseholder ~= nil then
				credits[leaseholder] = money((credits[leaseholder] or 0) + amount)
				toLeaseholders = money(toLeaseholders + amount)
			else
				treasury = money(treasury + amount)
			end
		end
	end
	return {
		routes = routes,
		credits = credits,
		treasury = treasury,
		total = total,
		toLeaseholders = toLeaseholders,
	}
end

-- GAME_SPEC §4 AuctionSystem / R9: premium land (★4/★5) is lease-auction-only. Mirrors
-- CityLogic.PREMIUM_MIN_STARS; kept local so this module stays require-free.
local PREMIUM_MIN_STARS = 4

--- Encode a userId -> amount map (held cash / deferred rent) as `userId:amount` pairs, sorted by
--- user id — the same determinism rule as the ownership map.
function CityStoreLogic.encodeAmounts(amounts: { [number]: number }): string
	local ids: { number } = {}
	for userId in amounts do
		table.insert(ids, userId)
	end
	table.sort(ids)
	local entries: { string } = {}
	for _, userId in ids do
		local amount = amounts[userId]
		if amount ~= nil and amount > 0 then
			table.insert(entries, `{userId}:{money(amount)}`)
		end
	end
	return table.concat(entries, ENTRY_SEPARATOR)
end

--- Decode an encoded amount map. Junk entries are dropped, never fatal (the registry must load).
function CityStoreLogic.decodeAmounts(encoded: string): { [number]: number }
	local amounts: { [number]: number } = {}
	if encoded == "" then
		return amounts
	end
	for entry in string.gmatch(encoded, `[^{ENTRY_SEPARATOR}]+`) do
		local userText, amountText = string.match(entry, "^(%d+):([%d%.%-]+)$")
		if userText == nil or amountText == nil then
			continue
		end
		local userId = tonumber(userText)
		local amount = tonumber(amountText)
		if userId == nil or amount == nil then
			continue
		end
		if userId < 1 or userId % 1 ~= 0 or amount <= 0 then
			continue
		end
		amounts[userId] = money((amounts[userId] or 0) + amount)
	end
	return amounts
end

--- Route one rent bill (R8): to the block's landlord when it is leased, else to the city treasury.

-- ── Block lease auctions (R3/R9, LTY-15) ────────────────────────────────────────────────────────

-- R9 values, verbatim from GAME_SPEC §2: 120 s bidding with a 15 s extension per bid, at most 3
-- concurrent auctions city-wide, and 1 force per initiator per block per 24 h.
local BID_SECONDS = 120
local BID_EXTENSION_SECONDS = 15
local MAX_CONCURRENT_AUCTIONS = 3
local FORCE_COOLDOWN_SECONDS = 24 * 3600
-- GAME_SPEC §4 AuctionSystem: bid buttons step by 50/100/500, so a bid must beat the high bid by
-- at least 50 — otherwise a bid war is a 1-cash slap fight that stalls the board.
local MIN_BID_INCREMENT = 50

CityStoreLogic.BID_SECONDS = BID_SECONDS
CityStoreLogic.BID_EXTENSION_SECONDS = BID_EXTENSION_SECONDS
CityStoreLogic.MAX_CONCURRENT_AUCTIONS = MAX_CONCURRENT_AUCTIONS
CityStoreLogic.FORCE_COOLDOWN_SECONDS = FORCE_COOLDOWN_SECONDS
CityStoreLogic.MIN_BID_INCREMENT = MIN_BID_INCREMENT

--- A fresh, empty auction registry.
function CityStoreLogic.newAuctionState(): AuctionState
	return { auctions = {}, order = {}, nextId = 1 }
end

--- The auction with that id, or nil.
function CityStoreLogic.auctionOf(state: AuctionState, auctionId: string): Auction?
	return state.auctions[auctionId]
end

--- Auctions whose bidding is still open (the concurrency budget of R9).
function CityStoreLogic.openAuctions(state: AuctionState): { Auction }
	local open: { Auction } = {}
	for _, auctionId in state.order do
		local auction = state.auctions[auctionId]
		if auction ~= nil and auction.status == "open" then
			table.insert(open, auction)
		end
	end
	return open
end

--- How many auctions are open right now (≤ MAX_CONCURRENT_AUCTIONS).
function CityStoreLogic.openCount(state: AuctionState): number
	return #CityStoreLogic.openAuctions(state)
end

--- The open auction on a block, or nil (one auction per block at a time).
function CityStoreLogic.openAuctionOn(state: AuctionState, blockId: string): Auction?
	for _, auction in CityStoreLogic.openAuctions(state) do
		if auction.blockId == blockId then
			return auction
		end
	end
	return nil
end

--- Seconds left on the force-auction cooldown for one (initiator, block) pair, 0 when free.
function CityStoreLogic.forceCooldownRemaining(lastForcedAt: number?, now: number): number
	if lastForcedAt == nil then
		return 0
	end
	local elapsed = now - lastForcedAt
	if elapsed >= FORCE_COOLDOWN_SECONDS then
		return 0
	end
	return FORCE_COOLDOWN_SECONDS - math.max(0, elapsed)
end

--- Dry-run of `startAuction` (the same rules, no state change): R9's cooldowns, the concurrency cap
--- and the premium-land rule, each with its own refusal reason.
function CityStoreLogic.canStartAuction(
	state: AuctionState,
	params: StartAuctionParams
): StartAuctionResult
	if string.match(params.blockId, BLOCK_ID_PATTERN) == nil then
		return { ok = false, reason = "bad-block" }
	end
	if params.kind ~= "lease" and params.kind ~= "force" then
		return { ok = false, reason = "bad-kind" }
	end
	if params.initiator < 1 or params.initiator % 1 ~= 0 then
		return { ok = false, reason = "bad-block" }
	end
	-- R9: only premium land may be leased voluntarily; the player cannot open a lease auction on
	-- cheap ★1 land to lock a district down.
	if params.kind == "lease" and params.stars < PREMIUM_MIN_STARS then
		return { ok = false, reason = "premium" }
	end
	-- A landlord cannot force his own block to auction (nothing to win), and one block has at most
	-- one live auction.
	if params.leaseholder ~= nil and params.leaseholder == params.initiator then
		return { ok = false, reason = "landlord" }
	end
	if CityStoreLogic.openAuctionOn(state, params.blockId) ~= nil then
		return { ok = false, reason = "active" }
	end
	local remaining = CityStoreLogic.forceCooldownRemaining(params.lastForcedAt, params.now)
	if params.kind == "force" and remaining > 0 then
		return { ok = false, reason = "cooldown", cooldownRemaining = remaining }
	end
	if CityStoreLogic.openCount(state) >= MAX_CONCURRENT_AUCTIONS then
		return { ok = false, reason = "concurrent" }
	end
	if params.listPrice <= 0 then
		return { ok = false, reason = "bad-block" }
	end
	return { ok = true, cooldownRemaining = remaining }
end

--- Open an auction on a block (R9). The caller applies the force cooldown to the profile only when
--- this returns ok, so a refused start leaves the city and the player untouched.
function CityStoreLogic.startAuction(
	state: AuctionState,
	params: StartAuctionParams
): StartAuctionResult
	local allowed = CityStoreLogic.canStartAuction(state, params)
	if not allowed.ok then
		return allowed
	end
	local id = `A{state.nextId}`
	state.nextId += 1
	local auction: Auction = {
		id = id,
		blockId = params.blockId,
		kind = params.kind,
		initiator = params.initiator,
		listPrice = params.listPrice,
		openedAt = params.now,
		endsAt = params.now + BID_SECONDS,
		bids = {},
		status = "open",
	}
	state.auctions[id] = auction
	table.insert(state.order, id)
	return { ok = true, auction = auction, cooldownRemaining = allowed.cooldownRemaining }
end

--- The smallest legal bid on an auction: the list price for the first bid, then the high bid plus
--- MIN_BID_INCREMENT.
function CityStoreLogic.minimumBid(auction: Auction): number
	local high = auction.highBid
	if high == nil then
		return auction.listPrice
	end
	return high + MIN_BID_INCREMENT
end

--- Place a bid with escrow (R9 / LTY-15). Nothing is applied by the caller until `ok` is true, so
--- every refusal leaves cash, escrow and the auction untouched.
---
--- Escrow rule: the high bid itself is the money held. A bidder who raises his own bid is charged
--- only the difference, and a bidder who is outbid is refunded in full (reported in `refund`).
function CityStoreLogic.placeBid(state: AuctionState, params: BidParams): BidResult
	local auction = state.auctions[params.auctionId]
	if auction == nil then
		return { ok = false, reason = "bad-auction", charge = 0 }
	end
	if auction.status ~= "open" then
		return { ok = false, reason = "closed", charge = 0 }
	end
	if params.now >= auction.endsAt then
		return { ok = false, reason = "expired", charge = 0 }
	end
	if params.amount % 1 ~= 0 or params.amount ~= params.amount then
		return { ok = false, reason = "bad-amount", charge = 0 }
	end
	-- A landlord may not bid for his own block: it is not a way to lower his rent back to himself.
	if params.leaseholder ~= nil and params.leaseholder == params.bidder then
		return { ok = false, reason = "owner", charge = 0 }
	end
	if params.amount < CityStoreLogic.minimumBid(auction) then
		return { ok = false, reason = "low", charge = 0 }
	end

	-- Escrow accounting: the bidder's current escrow (only set while he holds the high bid).
	local held = 0
	if auction.highBidder == params.bidder and auction.highBid ~= nil then
		held = auction.highBid
	end
	local charge = params.amount - held
	if params.cash < charge then
		return { ok = false, reason = "cash", charge = 0 }
	end

	local refund: { userId: number, amount: number }? = nil
	local previousBidder = auction.highBidder
	local previousHigh = auction.highBid
	if previousBidder ~= nil and previousHigh ~= nil and previousBidder ~= params.bidder then
		refund = { userId = previousBidder, amount = previousHigh }
	end

	table.insert(auction.bids, { bidder = params.bidder, amount = params.amount, at = params.now })
	auction.highBid = params.amount
	auction.highBidder = params.bidder
	-- Anti-snipe (R9): a bid pushes the close out so the final 15 s are never a reflex contest.
	auction.endsAt = math.max(auction.endsAt, params.now + BID_EXTENSION_SECONDS)

	return {
		ok = true,
		charge = charge,
		refund = refund,
		endsAt = auction.endsAt,
		highBid = auction.highBid,
	}
end

--- Ids of the auctions that are due for resolution at `now` (the server's tick list).
function CityStoreLogic.auctionsDue(state: AuctionState, now: number): { string }
	local ids: { string } = {}
	for _, auctionId in state.order do
		local auction = state.auctions[auctionId]
		if auction ~= nil and auction.status == "open" and now >= auction.endsAt then
			table.insert(ids, auctionId)
		end
	end
	return ids
end

--- Close an auction whose bidding window has run out. The winner's escrow IS the payment (it was
--- charged when the bid landed), so the lease is recorded for free here — no second charge. An
--- auction that nobody bid on expires and leaves the block untouched.
function CityStoreLogic.settleAuction(
	state: AuctionState,
	auctionId: string,
	now: number,
	leases: Leases
): SettleResult
	local auction = state.auctions[auctionId]
	if auction == nil then
		return { ok = false, reason = "bad-auction" }
	end
	if auction.status ~= "open" then
		return { ok = false, reason = auction.status, status = auction.status }
	end
	if now < auction.endsAt then
		return { ok = false, reason = "live", status = auction.status }
	end

	auction.settledAt = now
	local winner = auction.highBidder
	local price = auction.highBid
	if winner == nil or price == nil then
		auction.status = "expired"
		return { ok = true, status = "expired", blockId = auction.blockId }
	end

	auction.status = "settled"
	auction.winner = winner
	auction.price = price
	CityStoreLogic.setLease(leases, auction.blockId, winner, now, price)
	return {
		ok = true,
		status = "settled",
		winner = winner,
		price = price,
		blockId = auction.blockId,
	}
end

--- Encode the auction board for the client (the §4 "auction board UI"): a flat, JSON-safe list of
--- the live auctions, newest first is the client's business — this is oldest-first like `order`.
function CityStoreLogic.boardList(state: AuctionState): { AuctionBoardEntry }
	local board: { AuctionBoardEntry } = {}
	for _, auctionId in state.order do
		local auction = state.auctions[auctionId]
		if auction ~= nil and auction.status == "open" then
			table.insert(board, {
				id = auction.id,
				blockId = auction.blockId,
				kind = auction.kind,
				initiator = auction.initiator,
				listPrice = auction.listPrice,
				minBid = CityStoreLogic.minimumBid(auction),
				highBid = auction.highBid,
				highBidder = auction.highBidder,
				endsAt = auction.endsAt,
				bids = #auction.bids,
			})
		end
	end
	return board
end

return CityStoreLogic
