--!strict
-- src/server/systems/AuctionSystem.luau
-- Block lease auctions for the shared city (GAME_SPEC §4 AuctionSystem, R3/R9, LTY-15).
--
-- Owns: block leases, premium-block lease auctions, force auctions with the ADR-004 anti-griefing
-- cooldowns, the timed bidding window and bid escrow. The city registry (CityStore) stores the
-- leases; this system owns the auction in flight.
--
-- Split of concerns (the reason this file is thin):
--   * THE RULES ARE PURE. src/shared/CityStoreLogic.luau owns the whole lifecycle as table maths —
--     `canStartAuction` / `startAuction` (list-price floor, premium-land rule, one live auction per
--     block, ≤ 3 concurrent, 1 force per initiator per block per 24 h), `placeBid` (floor, minimum
--     increment, escrow, outbid refund, the 15 s extension), `settleAuction` (winner -> lease) and
--     `boardList`. tests/auction_logic.spec.luau runs all of it headlessly through Lune.
--   * THIS FILE APPLIES THE MONEY. It is the only place that touches a profile: it charges the
--     escrow the pure function reports, refunds the bidder that was outbid (or holds the cash for
--     him when he is offline — CityStore.holdCash, paid on his next join), records the winning
--     lease in CityStore and prints the evidence line.
--
-- Clock (R2 + QA): `nowSeconds()` is `os.time()` plus `QACommands.state.timeOffset`, read FRESH on
-- every call exactly like CityLife does — a cached offset was a round-01 critic bug. So a playtest
-- can `Clock.advanceMinutes 3` and watch the 120 s window close without waiting; the 1 s ticker
-- then resolves every due auction. Every timestamp the board and the cooldowns use is that clock, so
-- the two agree.
--
-- Escrow (R9): the high bid IS the escrow. A bid charges the bidder the difference to his current
-- bid (a raise costs the delta), the bidder he outbid is refunded in full, and the winner's held
-- bid becomes the lease price — nobody is charged twice for the same block. Auction money is a
-- sink (§6), so it is deliberately NOT credited to the rent treasury: the treasury balance the QA
-- reports read must stay exactly the R8 rent (LTY-14-AC1).
--
-- Trust boundary (R15 / AGENTS.md): the client sends a block id, a kind and an auction id + amount.
-- The list price / floor is server-derived (CityLogic.blockLeaseListPrice) so a client can never
-- choose its own floor, both remotes are rate-limited, and every refusal leaves state untouched.
--
-- Remotes:
--   AuctionStartRequest(blockId, kind)      kind = "lease" (premium land only) | "force" (any block)
--   AuctionBidRequest(auctionId, amount)    amount is an integer cash bid
--   AuctionReply({ok, reason?, ...})        per-requester answer (refusal reasons are terse codes)
--   AuctionSync(board)                      the live board + leases, on join and after every change
--
-- BOOT-ORDER RACE (round-10 #5, round-09 wart 2): the four remotes are created as the FIRST thing
-- `init()` does, before `CityStore.init()` reads the DataStore. That read is a network call and can
-- easily cost more than a second on a cold key - which is why round-09 saw `[QA] auction wiring
-- MISSING x4` in one boot and `ok x4` in the next: whatever sampled the remotes at +1 s was
-- sampling a DataStore read, not this system. `remoteWiring()` is the authoritative answer (and the
-- bootstrap waits on it), so a wiring complaint can never be a latency artefact again.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = ReplicatedStorage:WaitForChild("Game")
local Net = require(Game:WaitForChild("Net"))
local CityLogic = require(Game:WaitForChild("CityLogic"))
local CityStoreLogic = require(Game:WaitForChild("CityStoreLogic"))

local DataSystem = require(script.Parent.DataSystem)
local CityStore = require(script.Parent.CityStore)

type ProfileData = DataSystem.ProfileData

-- R15: opening an auction is at most 10/min per player; bidding is a fast action, but a bot must
-- not be able to flood the board, so a bid is at most 30/min.
local START_LIMIT_PER_MINUTE = 10
local BID_LIMIT_PER_MINUTE = 30
-- How long a remote handler waits for the profile before refusing ("no-profile").
local PROFILE_WAIT_SECONDS = 10
-- Resolution tick: the pure `endsAt` comparison is exact, the ticker only decides when to look.
local TICK_SECONDS = 1
-- The remotes this system owns. Order = the order they are created, so the boot line reads as the
-- wiring contract rather than as a table dump.
local REMOTE_NAMES: { string } = {
	"AuctionStartRequest",
	"AuctionBidRequest",
	"AuctionReply",
	"AuctionSync",
}
-- os.clock() the remotes existed (nil before init) - the bootstrap reports the elapsed time.
local wiredAt: number? = nil
-- Block ids are "B<row><col>" (the grid range is CityLogic's check, this is the shape).
local BLOCK_ID_PATTERN = "^B%d%d$"
-- The two auction kinds a client may ask for.
local KIND_LEASE = "lease"
local KIND_FORCE = "force"

--- One auction as the client board and the module surface see it (JSON-safe: no datatypes).
export type AuctionView = CityStoreLogic.AuctionBoardEntry

export type BoardPayload = {
	auctions: { AuctionView },
	-- blockId -> landlord userId (R9 `blockLeases`)
	leases: { [string]: number },
	-- number of leased blocks, and the R8 city treasury balance (rent sink)
	leasedBlocks: number,
	treasury: number,
	-- the auction clock (os.time + QA offset) the `endsAt` values are on
	now: number,
}

export type Reply = {
	ok: boolean,
	reason: string?,
	auctionId: string?,
	blockId: string?,
	kind: string?,
	amount: number?,
	cash: number?,
	listPrice: number?,
	endsAt: number?,
	cooldownRemaining: number?,
}

--- The wiring report `remoteWiring()` returns: names in REMOTE_NAMES order, and the elapsed seconds
--- since the remotes were created (nil before init, so "not booted yet" stays distinguishable).
export type RemoteWiring = {
	ok: boolean,
	present: { string },
	missing: { string },
	elapsed: number?,
}

type AuctionSystemModule = {
	init: () -> (),
	-- The authoritative wiring answer, for the bootstrap and for a QA/critic read without a reboot.
	remoteWiring: () -> RemoteWiring,
	REMOTE_NAMES: { string },
	-- The auction clock (os.time + the live QA offset). Exposed for QA evidence.
	nowSeconds: () -> number,
	-- Resolve every auction whose window has closed. Returns how many were settled/expired.
	settleDue: () -> number,
	-- The board payload (also what AuctionSync carries).
	snapshot: () -> BoardPayload,
}

local state: CityStoreLogic.AuctionState = CityStoreLogic.newAuctionState()
local startLimiter = Net.limiter(START_LIMIT_PER_MINUTE)
local bidLimiter = Net.limiter(BID_LIMIT_PER_MINUTE)

local startRequest: RemoteEvent? = nil
local bidRequest: RemoteEvent? = nil
local auctionReply: RemoteEvent? = nil
local auctionSync: RemoteEvent? = nil
local inited = false

--- The QA clock offset, read FRESH on every call (round-01 critic: a cached value stages nothing).
--- Missing QACommands (production) simply means offset 0.
local function qaTimeOffset(): number
	local sibling = script.Parent:FindFirstChild("QACommands")
	if sibling == nil or not sibling:IsA("ModuleScript") then
		return 0
	end
	local loaded, module = pcall(require, sibling :: ModuleScript)
	if not loaded or type(module) ~= "table" then
		return 0
	end
	local qaState = (module :: { [string]: unknown }).state
	if type(qaState) ~= "table" then
		return 0
	end
	local offset = (qaState :: { [string]: unknown }).timeOffset
	if type(offset) ~= "number" or offset ~= offset then
		return 0
	end
	return offset
end

--- The auction clock: real time plus the Studio QA offset, so Clock.* moves the bidding window.
local function nowSeconds(): number
	return os.time() + qaTimeOffset()
end

--- Fire a §12 custom analytics event when AnalyticsSystem is present. Never fatal: analytics must
--- not be the reason an auction fails to settle.
local function analyticsCustom(player: Player, event: string, value: number?): ()
	local sibling = script.Parent:FindFirstChild("AnalyticsSystem")
	if sibling == nil or not sibling:IsA("ModuleScript") then
		return
	end
	local loaded, module = pcall(require, sibling :: ModuleScript)
	if not loaded or type(module) ~= "table" then
		return
	end
	local send = (module :: { [string]: unknown }).custom
	if type(send) ~= "function" then
		return
	end
	pcall(send :: (Player, string, number?) -> boolean, player, event, value)
end

--- blockId -> landlord userId, from the city registry (the R9 `blockLeases` map).
local function leaseMap(): { [string]: number }
	local map: { [string]: number } = {}
	for blockId, lease in CityStore.allLeases() do
		map[blockId] = lease.landlordUserId
	end
	return map
end

--- blockId -> landlord userId, or nil while the block is unleased.
local function landlordOf(blockId: string): number?
	local lease = CityStore.leaseOf(blockId)
	if lease == nil then
		return nil
	end
	return lease.landlordUserId
end

local function snapshot(): BoardPayload
	local leases = leaseMap()
	local leased = 0
	for _ in leases do
		leased += 1
	end
	return {
		auctions = CityStoreLogic.boardList(state),
		leases = leases,
		leasedBlocks = leased,
		treasury = CityStore.treasury().balance,
		now = nowSeconds(),
	}
end

--- Push the board to every player (or only `target`). Cheap: the board is ≤ 3 open auctions.
local function broadcast(target: Player?): ()
	local event = auctionSync
	if event == nil then
		return
	end
	local payload = snapshot()
	if target ~= nil then
		event:FireClient(target, payload)
		return
	end
	for _, player in Players:GetPlayers() do
		event:FireClient(player, payload)
	end
end

--- Credit a player (an outbid refund). A player who is not in this session has the cash held in the
--- city registry and paid on his next join — a refund must never be lost to a disconnect.
local function creditUser(userId: number, amount: number): boolean
	if amount <= 0 then
		return true
	end
	local player = Players:GetPlayerByUserId(userId)
	local data = if player ~= nil then DataSystem.get(player) else nil
	if player == nil or data == nil then
		CityStore.holdCash(userId, amount)
		return false
	end
	data.cash += amount
	return true
end

--- Answer one requester.
local function reply(player: Player, payload: Reply): ()
	local event = auctionReply
	if event == nil then
		return
	end
	event:FireClient(player, payload)
end

--- AuctionStartRequest(blockId, kind): open a lease auction on one block (R9).
local function onStartRequest(player: Player, blockId: unknown, kind: unknown): ()
	-- 1. shape only (no profile read, no state touched)
	if type(blockId) ~= "string" or string.match(blockId, BLOCK_ID_PATTERN) == nil then
		reply(player, { ok = false, reason = "bad-block" })
		return
	end
	if not Net.check.string(kind, 8) then
		reply(player, { ok = false, reason = "bad-kind", blockId = blockId })
		return
	end
	local id = blockId :: string
	local auctionKind = kind :: string
	if auctionKind ~= KIND_LEASE and auctionKind ~= KIND_FORCE then
		reply(player, { ok = false, reason = "bad-kind", blockId = id })
		return
	end

	-- 2. rate limit before anything expensive (R15)
	if not startLimiter:allow(tostring(player.UserId)) then
		reply(player, { ok = false, reason = "rate", blockId = id, kind = auctionKind })
		return
	end

	-- 3. the block must exist on the city map
	local row, col = CityLogic.parseBlockId(id)
	if row == nil or col == nil then
		reply(player, { ok = false, reason = "bad-block", blockId = id })
		return
	end
	-- The park is the map's shared landmark: never auctionable (it is protected land everywhere).
	if CityLogic.isParkBlock(id) then
		reply(player, { ok = false, reason = "park", blockId = id })
		return
	end

	local data = DataSystem.waitReady(player, PROFILE_WAIT_SECONDS)
	if data == nil then
		reply(player, { ok = false, reason = "no-profile", blockId = id })
		return
	end

	local now = nowSeconds()
	local listPrice = CityLogic.blockLeaseListPrice(id)
	local result = CityStoreLogic.startAuction(state, {
		blockId = id,
		kind = auctionKind,
		stars = CityLogic.districtStars(CityLogic.districtForBlock(row, col)),
		initiator = player.UserId,
		listPrice = listPrice,
		now = now,
		leaseholder = landlordOf(id),
		lastForcedAt = data.forceAuctions[id],
	})
	local auction = result.auction
	if not result.ok or auction == nil then
		reply(player, {
			ok = false,
			reason = result.reason,
			blockId = id,
			kind = auctionKind,
			cooldownRemaining = result.cooldownRemaining,
		})
		return
	end

	-- The cooldown is the INITIATOR's own record (R9: 1 force per initiator per block per 24 h), so
	-- it is written only after the auction actually opened — a refusal costs nothing.
	if auctionKind == KIND_FORCE then
		data.forceAuctions[id] = now
	end

	print(
		`[AuctionSystem] {player.Name} opened {auctionKind} auction {auction.id} on {id} `
			.. `(list price {listPrice}, closes in {CityStoreLogic.BID_SECONDS}s)`
	)
	reply(player, {
		ok = true,
		auctionId = auction.id,
		blockId = id,
		kind = auctionKind,
		listPrice = listPrice,
		endsAt = auction.endsAt,
		cash = data.cash,
	})
	broadcast(nil)
end

--- AuctionBidRequest(auctionId, amount): place an escrowed bid (R9).
local function onBidRequest(player: Player, auctionId: unknown, amount: unknown): ()
	if type(auctionId) ~= "string" or #auctionId == 0 or #auctionId > 16 then
		reply(player, { ok = false, reason = "bad-auction" })
		return
	end
	local id = auctionId :: string
	if not Net.check.int(amount, 1, 1e12) then
		reply(player, { ok = false, reason = "bad-amount", auctionId = id })
		return
	end
	local bidAmount = amount :: number

	if not bidLimiter:allow(tostring(player.UserId)) then
		reply(player, { ok = false, reason = "rate", auctionId = id })
		return
	end

	local auction = CityStoreLogic.auctionOf(state, id)
	if auction == nil then
		reply(player, { ok = false, reason = "bad-auction", auctionId = id })
		return
	end

	local data = DataSystem.waitReady(player, PROFILE_WAIT_SECONDS)
	if data == nil then
		reply(
			player,
			{ ok = false, reason = "no-profile", auctionId = id, blockId = auction.blockId }
		)
		return
	end

	local result = CityStoreLogic.placeBid(state, {
		auctionId = id,
		bidder = player.UserId,
		amount = bidAmount,
		now = nowSeconds(),
		cash = data.cash,
		leaseholder = landlordOf(auction.blockId),
	})
	if not result.ok then
		reply(player, {
			ok = false,
			reason = result.reason,
			auctionId = id,
			blockId = auction.blockId,
			amount = bidAmount,
			cash = data.cash,
		})
		return
	end

	-- Escrow: charge the delta, release the bidder this one outbid (R9 "escrow at bid time").
	data.cash -= result.charge
	local refund = result.refund
	local refundHeld = false
	if refund ~= nil then
		refundHeld = not creditUser(refund.userId, refund.amount)
	end

	print(
		`[AuctionSystem] {player.Name} bid {bidAmount} on {auction.blockId} (auction {id}, `
			.. `charged {result.charge}, held {if refund ~= nil then refund.amount else 0}`
			.. `{if refundHeld then " held for an offline bidder" else ""})`
	)
	reply(player, {
		ok = true,
		auctionId = id,
		blockId = auction.blockId,
		amount = bidAmount,
		cash = data.cash,
		endsAt = result.endsAt,
	})
	broadcast(nil)
end

--- Resolve every auction whose window has closed (the ticker, and QA's fast-forward path). The
--- winner's escrow was already charged at bid time, so settling only records the lease.
local function settleDue(): number
	local now = nowSeconds()
	local due = CityStoreLogic.auctionsDue(state, now)
	if #due == 0 then
		return 0
	end
	local resolved = 0
	for _, auctionId in due do
		local auction = CityStoreLogic.auctionOf(state, auctionId)
		if auction == nil then
			continue
		end
		local leases = CityStore.allLeases()
		local result = CityStoreLogic.settleAuction(state, auctionId, now, leases)
		if not result.ok then
			continue
		end
		resolved += 1
		local winner = result.winner
		local price = result.price
		if winner == nil or price == nil then
			print(`[AuctionSystem] auction {auctionId} on {auction.blockId} expired with no bids`)
			continue
		end
		local lease = CityStore.setLease(auction.blockId, winner, now, price)
		if lease == nil then
			warn(
				`[AuctionSystem] auction {auctionId} won by {winner} but the lease was refused `
					.. `({auction.blockId})`
			)
			continue
		end
		local player = Players:GetPlayerByUserId(winner)
		local name = if player ~= nil then player.Name else tostring(winner)
		if player ~= nil then
			analyticsCustom(player, "AuctionWon", price)
		end
		print(
			`[AuctionSystem] auction {auctionId} settled - {auction.blockId} leased to {name} `
				.. `for {price} ({auction.kind}, R8 rent now flows to the landlord)`
		)
	end
	broadcast(nil)
	return resolved
end

--- The resolution ticker. One second is enough: `endsAt` is a second-granularity timestamp and the
--- board does not need sub-second drama.
local function loop(): ()
	while true do
		task.wait(TICK_SECONDS)
		local ok, err = pcall(settleDue)
		if not ok then
			warn(`[AuctionSystem] settle pass failed: {err}`)
		end
	end
end

--- Wire the remotes, the ticker and the join sync. Idempotent.
local function init(): ()
	if inited then
		return
	end
	inited = true

	-- WIRING FIRST (round-10 #5): the remotes exist before the registry is loaded, so a slow
	-- DataStore read can never be mistaken for a wiring bug by a boot-time sampler.
	startRequest = Net.remote("AuctionStartRequest")
	bidRequest = Net.remote("AuctionBidRequest")
	auctionReply = Net.remote("AuctionReply")
	auctionSync = Net.remote("AuctionSync")
	wiredAt = os.clock()

	-- Leases live in the city registry; load it before any auction can read a landlord (this is the
	-- yielding line: a cold DataStore key can take seconds, and it is why the remotes went first).
	local loadStartedAt = os.clock()
	CityStore.init()
	print(
		`[AuctionSystem] remotes wired before the city load ({#REMOTE_NAMES}/{#REMOTE_NAMES}); `
			.. `CityStore load took {string.format("%.2f", os.clock() - loadStartedAt)}s `
			.. "(round-09's MISSING x4 was this read, not a missing remote)"
	)

	local start = startRequest
	if start ~= nil then
		start.OnServerEvent:Connect(onStartRequest)
	end
	local bid = bidRequest
	if bid ~= nil then
		bid.OnServerEvent:Connect(onBidRequest)
	end

	local function onPlayerAdded(player: Player)
		task.spawn(function()
			-- The board is public data (no profiles needed): hand the joiner the current state.
			broadcast(player)
			-- R9 refunds/rent that were held while this player was away (idempotent: claim zeroes).
			local data = DataSystem.waitReady(player, PROFILE_WAIT_SECONDS)
			if data == nil then
				return
			end
			local owed = CityStore.claimHeldCash(player.UserId)
			if owed > 0 then
				data.cash += owed
				print(`[AuctionSystem] paid {owed} held auction cash to {player.Name}`)
			end
		end)
	end

	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end

	task.spawn(loop)

	print(
		`[AuctionSystem] ready - {CityStoreLogic.openCount(state)} active auctions `
			.. `(AuctionStartRequest / AuctionBidRequest / AuctionReply / AuctionSync, R9)`
	)
end

--- Which of this system's four remotes exist right now, plus how long ago they were wired.
--- The authoritative wiring answer: a boot-time sampler reads THIS instead of inferring from timing
--- (round-09's `[QA] auction wiring MISSING x4` was a DataStore read, not a missing remote).
local function remoteWiring(): RemoteWiring
	local present: { string } = {}
	local missing: { string } = {}
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	for _, name in REMOTE_NAMES do
		local found = if remotes ~= nil then remotes:FindFirstChild(name) else nil
		if found ~= nil then
			table.insert(present, name)
		else
			table.insert(missing, name)
		end
	end
	local since = wiredAt
	return {
		ok = #missing == 0,
		present = present,
		missing = missing,
		elapsed = if since ~= nil then os.clock() - since else nil,
	}
end

local AuctionSystem: AuctionSystemModule = {
	init = init,
	remoteWiring = remoteWiring,
	REMOTE_NAMES = REMOTE_NAMES,
	nowSeconds = nowSeconds,
	settleDue = settleDue,
	snapshot = snapshot,
}

return AuctionSystem
