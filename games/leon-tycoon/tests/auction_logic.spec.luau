--!strict
-- tests/auction_logic.spec.luau
-- Auction contract for the pure half of src/server/systems/AuctionSystem.luau, which lives in
-- src/shared/CityStoreLogic.luau (R3/R9, LTY-15): the list-price floor, the minimum increment, the
-- 120 s window with its 15 s per-bid extension, bid escrow + outbid refund, the premium-land rule,
-- the force-auction cooldowns (1 per initiator per block per 24 h, ≤ 3 concurrent) and the settle
-- step that turns a winner into a block lease.
--
-- The engine shell (remotes, profiles, the 1 s ticker) cannot run under Lune: it is verified in
-- Studio instead. Everything decided from tables is decided here, so these tests are the auction's
-- real acceptance evidence. Headless: `lune run tools/test.luau leon-tycoon`.

return function(t, m)
	local CityStoreLogic = m["game/CityStoreLogic"]

	-- R9 values the spec sheet pins down.
	local BID_SECONDS = CityStoreLogic.BID_SECONDS
	local EXTENSION = CityStoreLogic.BID_EXTENSION_SECONDS
	local MAX_CONCURRENT = CityStoreLogic.MAX_CONCURRENT_AUCTIONS
	local FORCE_COOLDOWN = CityStoreLogic.FORCE_COOLDOWN_SECONDS
	local INCREMENT = CityStoreLogic.MIN_BID_INCREMENT

	-- A cash ledger the test drives by hand, exactly the way AuctionSystem applies the pure result.
	local function newCash(initial: { [number]: number })
		return table.clone(initial)
	end

	-- Open one auction on `blockId` (★5 Parkside by default: premium land, so a "lease" auction is
	-- legal) and return the state + the auction.
	local function openOnce(overrides: { [string]: any }?)
		local state = CityStoreLogic.newAuctionState()
		local params = {
			blockId = "B34",
			kind = "lease",
			stars = 5,
			initiator = 5001,
			listPrice = 50000,
			now = 1000,
			leaseholder = nil,
			lastForcedAt = nil,
		}
		if overrides ~= nil then
			for key, value in overrides do
				params[key] = value
			end
		end
		local result = CityStoreLogic.startAuction(state, params)
		return state, result
	end

	-- Apply a successful bid to the test ledger (charge the delta, refund the outbid bidder).
	local function applyBid(cash: { [number]: number }, result)
		cash[result.bidder] = (cash[result.bidder] or 0) - result.charge
		local refund = result.refund
		if refund ~= nil then
			cash[refund.userId] = (cash[refund.userId] or 0) + refund.amount
		end
	end

	t:test("R9 constants match the spec sheet", function()
		assert(BID_SECONDS == 120, `bidding window is {BID_SECONDS}s, expected 120`)
		assert(EXTENSION == 15, `extension is {EXTENSION}s, expected 15`)
		assert(MAX_CONCURRENT == 3, `concurrency cap is {MAX_CONCURRENT}, expected 3`)
		assert(FORCE_COOLDOWN == 24 * 3600, `force cooldown is {FORCE_COOLDOWN}s, expected 24h`)
		assert(INCREMENT == 50, `minimum increment is {INCREMENT}, expected 50`)
		assert(CityStoreLogic.RENT_RATE == 0.10, "rent rate drifted (R8)")
	end)

	t:test("an auction opens on the list-price floor and closes 120 s later", function()
		local state, result = openOnce()
		assert(result.ok, `refused: {tostring(result.reason)}`)
		local auction = result.auction
		assert(auction ~= nil, "no auction was returned")
		assert(auction.blockId == "B34", "wrong block")
		assert(auction.status == "open", `status is {auction.status}`)
		assert(auction.listPrice == 50000, `floor {auction.listPrice}`)
		assert(auction.endsAt == 1000 + BID_SECONDS, `endsAt {auction.endsAt}`)
		assert(#auction.bids == 0 and auction.highBid == nil, "a fresh auction has no bids")
		assert(CityStoreLogic.openCount(state) == 1, "one open auction")
		assert(CityStoreLogic.minimumBid(auction) == 50000, "first bid must reach the floor")
		local board = CityStoreLogic.boardList(state)
		assert(#board == 1, `board lists {#board}`)
		assert(board[1].id == auction.id and board[1].minBid == 50000, "board entry")
	end)

	t:test("LTY-15-AC1: two bidders, the second wins at 1000 with exactly one charge", function()
		local state, opened = openOnce({ listPrice = 500, stars = 5 })
		assert(opened.ok, "the auction did not open")
		local auction = opened.auction
		local cash = newCash({ [6001] = 2000, [6002] = 2000 })
		local leases = {}

		-- First bid: 500, escrowed in full.
		local first = CityStoreLogic.placeBid(state, {
			auctionId = auction.id,
			bidder = 6001,
			amount = 500,
			now = 1010,
			cash = cash[6001],
			leaseholder = nil,
		})
		assert(first.ok, `first bid refused: {tostring(first.reason)}`)
		assert(first.charge == 500, `first charge {first.charge}, expected 500`)
		assert(first.refund == nil, "nobody is refunded on the first bid")
		applyBid(cash, { bidder = 6001, charge = first.charge, refund = first.refund })
		assert(cash[6001] == 1500, `bidder A holds {cash[6001]}, expected 1500`)

		-- Second bid: 1000. A is outbid and refunded in full, B pays exactly 1000.
		local second = CityStoreLogic.placeBid(state, {
			auctionId = auction.id,
			bidder = 6002,
			amount = 1000,
			now = 1020,
			cash = cash[6002],
			leaseholder = nil,
		})
		assert(second.ok, `second bid refused: {tostring(second.reason)}`)
		assert(second.charge == 1000, `second charge {second.charge}, expected 1000`)
		assert(second.refund ~= nil, "the outbid bidder must be refunded")
		assert(second.refund.userId == 6001 and second.refund.amount == 500, "wrong refund")
		applyBid(cash, { bidder = 6002, charge = second.charge, refund = second.refund })
		assert(cash[6001] == 2000, `bidder A holds {cash[6001]}, expected 2000 (released)`)
		assert(cash[6002] == 1000, `bidder B holds {cash[6002]}, expected 1000`)
		assert(auction.highBid == 1000 and auction.highBidder == 6002, "the high bid moved")
		assert(#auction.bids == 2, `{auction.bids} bids recorded`)

		-- Settle after the (extended) window: B wins, the lease records the winner.
		local settled = CityStoreLogic.settleAuction(state, auction.id, auction.endsAt, leases)
		assert(settled.ok, `settle refused: {tostring(settled.reason)}`)
		assert(settled.winner == 6002, `winner {tostring(settled.winner)}, expected 6002`)
		assert(settled.price == 1000, `price {tostring(settled.price)}, expected 1000`)
		assert(leases.B34 ~= nil and leases.B34.landlordUserId == 6002, "blockLeases missed")
		assert(leases.B34.price == 1000, "the lease records the winning price")
		-- Exactly one charge each: A is whole again, B paid his bid once.
		assert(cash[6001] == 2000, "the loser's escrow was not released")
		assert(cash[6002] == 1000, "the winner paid more than his bid")
		assert(CityStoreLogic.openCount(state) == 0, "a settled auction is not open")
		assert(auction.status == "settled", `status is {auction.status}`)

		-- Settling twice changes nothing (the ticker and a QA call can race).
		local again = CityStoreLogic.settleAuction(state, auction.id, auction.endsAt + 10, leases)
		assert(again.ok == false, "a resolved auction must not settle twice")
		assert(leases.B34.landlordUserId == 6002, "the lease was rewritten")
	end)

	t:test("a bid inside the window extends it by 15 s and never shrinks it", function()
		local state, opened = openOnce({ listPrice = 500 })
		local auction = opened.auction
		local originalEnd = auction.endsAt
		local bidTime = originalEnd - 5
		local bid = CityStoreLogic.placeBid(state, {
			auctionId = auction.id,
			bidder = 7001,
			amount = 500,
			now = bidTime,
			cash = 10000,
			leaseholder = nil,
		})
		assert(bid.ok, `bid refused: {tostring(bid.reason)}`)
		-- The window is pushed out so the last seconds are never a reflex contest: bidding 5 s before
		-- the close reopens the auction to bidTime + 15.
		assert(
			auction.endsAt == bidTime + EXTENSION,
			`endsAt {auction.endsAt}, expected {bidTime + EXTENSION} (bid at {bidTime})`
		)
		assert(auction.endsAt > originalEnd, "the bid did not extend the window at all")
		assert(bid.endsAt == auction.endsAt, "the bid result must report the new closing time")
		-- A very early bid is not allowed to SHORTEN the auction.
		local closedEarly = auction.endsAt
		local early = CityStoreLogic.placeBid(state, {
			auctionId = auction.id,
			bidder = 7002,
			amount = 600,
			now = auction.openedAt + 1,
			cash = 10000,
			leaseholder = nil,
		})
		assert(early.ok, "the second bid was refused")
		assert(auction.endsAt >= closedEarly, "an early bid shortened the window")
	end)

	t:test("invalid bids are rejected with a reason and nothing changes", function()
		local state, opened = openOnce({ listPrice = 500 })
		local auction = opened.auction
		local before = {
			bids = #auction.bids,
			high = auction.highBid,
			endsAt = auction.endsAt,
		}

		-- Too low: the floor is 500.
		local low = CityStoreLogic.placeBid(state, {
			auctionId = auction.id,
			bidder = 8001,
			amount = 499,
			now = 1010,
			cash = 10000,
			leaseholder = nil,
		})
		assert(low.ok == false and low.reason == "low", `reason {tostring(low.reason)}`)
		assert(low.charge == 0, "a refused bid must not charge")

		-- Expired: the window closed.
		local late = CityStoreLogic.placeBid(state, {
			auctionId = auction.id,
			bidder = 8001,
			amount = 500,
			now = auction.endsAt,
			cash = 10000,
			leaseholder = nil,
		})
		assert(late.ok == false and late.reason == "expired", `reason {tostring(late.reason)}`)

		-- Not enough cash for the escrow.
		local broke = CityStoreLogic.placeBid(state, {
			auctionId = auction.id,
			bidder = 8001,
			amount = 500,
			now = 1010,
			cash = 499,
			leaseholder = nil,
		})
		assert(broke.ok == false and broke.reason == "cash", `reason {tostring(broke.reason)}`)

		-- The block's own landlord cannot bid on his block.
		local owner = CityStoreLogic.placeBid(state, {
			auctionId = auction.id,
			bidder = 8002,
			amount = 500,
			now = 1010,
			cash = 10000,
			leaseholder = 8002,
		})
		assert(owner.ok == false and owner.reason == "owner", `reason {tostring(owner.reason)}`)

		-- Unknown auction.
		local ghost = CityStoreLogic.placeBid(state, {
			auctionId = "A99",
			bidder = 8001,
			amount = 500,
			now = 1010,
			cash = 10000,
			leaseholder = nil,
		})
		assert(
			ghost.ok == false and ghost.reason == "bad-auction",
			`reason {tostring(ghost.reason)}`
		)

		assert(#auction.bids == before.bids, "a refused bid appended a bid")
		assert(auction.highBid == before.high and auction.highBidder == nil, "the high bid moved")
		assert(auction.endsAt == before.endsAt, "a refused bid moved the window")

		-- Below the minimum increment once there IS a high bid (500 -> needs 550).
		local first = CityStoreLogic.placeBid(state, {
			auctionId = auction.id,
			bidder = 8001,
			amount = 500,
			now = 1010,
			cash = 10000,
			leaseholder = nil,
		})
		assert(first.ok, "the legal bid was refused")
		assert(CityStoreLogic.minimumBid(auction) == 550, "increment rule")
		local cheap = CityStoreLogic.placeBid(state, {
			auctionId = auction.id,
			bidder = 8002,
			amount = 549,
			now = 1011,
			cash = 10000,
			leaseholder = nil,
		})
		assert(cheap.ok == false and cheap.reason == "low", "a 1-cash raise must be refused")
	end)

	t:test("raising your own bid charges only the difference", function()
		local state, opened = openOnce({ listPrice = 500 })
		local auction = opened.auction
		CityStoreLogic.placeBid(state, {
			auctionId = auction.id,
			bidder = 9001,
			amount = 500,
			now = 1005,
			cash = 2000,
			leaseholder = nil,
		})
		-- The bidder's spendable cash is now 1500, and his 500 is held: raising to 800 costs 300.
		local raise = CityStoreLogic.placeBid(state, {
			auctionId = auction.id,
			bidder = 9001,
			amount = 800,
			now = 1006,
			cash = 1500,
			leaseholder = nil,
		})
		assert(raise.ok, `raise refused: {tostring(raise.reason)}`)
		assert(raise.charge == 300, `raise charged {raise.charge}, expected 300`)
		assert(raise.refund == nil, "raising your own bid refunds nobody")
		assert(auction.highBid == 800, "the high bid did not move")
	end)

	t:test(
		"premium land (★4/★5) is the only land that can be leased; force works anywhere",
		function()
			local state, leaseOnCheap = openOnce({ stars = 2 })
			assert(leaseOnCheap.ok == false, "a ★2 lease auction must be refused")
			assert(leaseOnCheap.reason == "premium", `reason {tostring(leaseOnCheap.reason)}`)
			assert(CityStoreLogic.openCount(state) == 0, "a refusal opened an auction")

			-- A force auction is the way any block reaches the market (R9).
			local forced = CityStoreLogic.startAuction(state, {
				blockId = "B11",
				kind = "force",
				stars = 1,
				initiator = 5002,
				listPrice = 1000,
				now = 2000,
				leaseholder = nil,
				lastForcedAt = nil,
			})
			assert(forced.ok, `force auction refused: {tostring(forced.reason)}`)

			local badKind = CityStoreLogic.startAuction(state, {
				blockId = "B34",
				kind = "free",
				stars = 5,
				initiator = 5001,
				listPrice = 50000,
				now = 2001,
				leaseholder = nil,
				lastForcedAt = nil,
			})
			assert(
				badKind.ok == false and badKind.reason == "bad-kind",
				"an invented kind must fail"
			)
		end
	)

	t:test("LTY-15-AC2: force cooldown — 1 force per initiator per block per 24 h", function()
		local state = CityStoreLogic.newAuctionState()
		local firstAt = 5000
		local opened = CityStoreLogic.startAuction(state, {
			blockId = "B11",
			kind = "force",
			stars = 1,
			initiator = 6001,
			listPrice = 1000,
			now = firstAt,
			leaseholder = nil,
			lastForcedAt = nil,
		})
		assert(opened.ok, "the first force was refused")
		local auction = opened.auction
		assert(auction ~= nil, "no auction")

		-- Close it so the next attempt is not blocked by "active" but by the cooldown itself.
		local leases = {}
		local settled = CityStoreLogic.settleAuction(state, auction.id, auction.endsAt, leases)
		assert(settled.ok, "the auction did not close")

		local again = CityStoreLogic.startAuction(state, {
			blockId = "B11",
			kind = "force",
			stars = 1,
			initiator = 6001,
			listPrice = 1000,
			now = firstAt + 3600,
			leaseholder = nil,
			lastForcedAt = firstAt,
		})
		assert(again.ok == false, "a second force inside 24 h must be refused")
		assert(again.reason == "cooldown", `reason {tostring(again.reason)}`)
		assert(
			again.cooldownRemaining == FORCE_COOLDOWN - 3600,
			`remaining {tostring(again.cooldownRemaining)}`
		)
		assert(CityStoreLogic.openCount(state) == 0, "the refused force opened an auction")

		-- The cooldown is per INITIATOR: another player may still force this block.
		local other = CityStoreLogic.startAuction(state, {
			blockId = "B11",
			kind = "force",
			stars = 1,
			initiator = 6002,
			listPrice = 1000,
			now = firstAt + 3600,
			leaseholder = nil,
			lastForcedAt = nil,
		})
		assert(other.ok, `another player's force was refused: {tostring(other.reason)}`)

		-- After the 24 h window the first initiator may force again.
		assert(
			CityStoreLogic.forceCooldownRemaining(firstAt, firstAt + FORCE_COOLDOWN) == 0,
			"expired"
		)
		assert(
			CityStoreLogic.forceCooldownRemaining(nil, firstAt) == 0,
			"a player who never forced has no cooldown"
		)
	end)

	t:test("LTY-15-AC2: at most 3 concurrent auctions, and one per block", function()
		local state = CityStoreLogic.newAuctionState()
		local blocks = { "B11", "B12", "B13", "B14" }
		for index = 1, MAX_CONCURRENT do
			local result = CityStoreLogic.startAuction(state, {
				blockId = blocks[index],
				kind = "force",
				stars = 1,
				initiator = 7000 + index,
				listPrice = 1000,
				now = 9000 + index,
				leaseholder = nil,
				lastForcedAt = nil,
			})
			assert(result.ok, `auction {index} refused: {tostring(result.reason)}`)
		end
		assert(CityStoreLogic.openCount(state) == MAX_CONCURRENT, "the cap was not reached")

		-- A 4th concurrent auction is refused, with its own reason and no state change.
		local fourth = CityStoreLogic.startAuction(state, {
			blockId = blocks[4],
			kind = "force",
			stars = 1,
			initiator = 7100,
			listPrice = 1000,
			now = 9100,
			leaseholder = nil,
			lastForcedAt = nil,
		})
		assert(fourth.ok == false, "a 4th concurrent auction must be refused")
		assert(fourth.reason == "concurrent", `reason {tostring(fourth.reason)}`)
		assert(fourth.auction == nil, "a refusal returned an auction")
		assert(CityStoreLogic.openCount(state) == MAX_CONCURRENT, "the concurrency cap moved")
		assert(CityStoreLogic.openAuctionOn(state, blocks[4]) == nil, "B14 got an auction")

		-- A second auction on an already-auctioned block is "active", not "concurrent".
		local dup = CityStoreLogic.startAuction(state, {
			blockId = blocks[1],
			kind = "force",
			stars = 1,
			initiator = 7200,
			listPrice = 1000,
			now = 9200,
			leaseholder = nil,
			lastForcedAt = nil,
		})
		assert(dup.ok == false and dup.reason == "active", `reason {tostring(dup.reason)}`)
	end)

	t:test("a landlord cannot force his own block to auction", function()
		local state = CityStoreLogic.newAuctionState()
		local result = CityStoreLogic.startAuction(state, {
			blockId = "B21",
			kind = "force",
			stars = 2,
			initiator = 4004,
			listPrice = 3000,
			now = 100,
			leaseholder = 4004,
			lastForcedAt = nil,
		})
		assert(
			result.ok == false and result.reason == "landlord",
			`reason {tostring(result.reason)}`
		)
		assert(CityStoreLogic.openCount(state) == 0, "the refusal opened an auction")
	end)

	t:test("an auction nobody bid on expires and leaves the block unleased", function()
		local state, opened = openOnce()
		local auction = opened.auction
		local leases = {}
		local early = CityStoreLogic.settleAuction(state, auction.id, auction.openedAt + 1, leases)
		assert(early.ok == false and early.reason == "live", `reason {tostring(early.reason)}`)

		local settled = CityStoreLogic.settleAuction(state, auction.id, auction.endsAt, leases)
		assert(settled.ok, "the empty auction did not close")
		assert(settled.status == "expired", `status {tostring(settled.status)}`)
		assert(settled.winner == nil and settled.price == nil, "an empty auction has no winner")
		assert(next(leases) == nil, "an expired auction must not create a lease")
		assert(auction.status == "expired", `auction status {auction.status}`)
	end)

	t:test("auctionsDue lists exactly the auctions whose window closed", function()
		local state = CityStoreLogic.newAuctionState()
		local short = CityStoreLogic.startAuction(state, {
			blockId = "B11",
			kind = "force",
			stars = 1,
			initiator = 8001,
			listPrice = 1000,
			now = 100,
			leaseholder = nil,
			lastForcedAt = nil,
		})
		assert(short.ok, "the first auction did not open")
		assert(#CityStoreLogic.auctionsDue(state, 100) == 0, "a fresh auction is not due")
		assert(#CityStoreLogic.auctionsDue(state, 100 + BID_SECONDS) == 1, "the closed one is due")
		assert(
			CityStoreLogic.auctionsDue(state, 100 + BID_SECONDS)[1] == short.auction.id,
			"wrong id is due"
		)
	end)
end
