--!strict
-- tests/city_store.spec.luau
-- Contract for the pure half of the shared-city registry (src/shared/CityStoreLogic.luau): the
-- ownership rules (one owner per slab, claim only when free, release only by the owner) and the
-- deterministic DataStore encoding the server persists.
--
-- The engine half (src/server/systems/CityStore.luau: DataStoreService, coalesced UpdateAsync
-- flush) cannot run under Lune, so it is verified in Studio instead — nothing here requires it.
-- Headless: `lune run tools/test.luau leon-tycoon`.

return function(t, m)
	local CityStoreLogic = m["game/CityStoreLogic"]

	local function newState()
		return CityStoreLogic.newState()
	end

	t:test("an empty city encodes to the empty string", function()
		local state = newState()
		assert(CityStoreLogic.encodeCity(state) == "", "empty ownership must encode as ''")
		assert(CityStoreLogic.ownerCount(state) == 0, "empty ownership has no owners")
		assert(
			CityStoreLogic.decodeCity("").slabOwner ~= nil,
			"decoding '' must still return a state table"
		)
	end)

	t:test("encode / decode round-trip preserves every owner", function()
		local state = newState()
		assert(CityStoreLogic.claimInState(state, "B11:S11", 1001) == true, "claim A")
		assert(CityStoreLogic.claimInState(state, "B12:S34", 1002) == true, "claim B")
		assert(CityStoreLogic.claimInState(state, "B58:S77", 1003) == true, "claim C")

		local encoded = CityStoreLogic.encodeCity(state)
		local decoded = CityStoreLogic.decodeCity(encoded)

		assert(CityStoreLogic.ownerInState(decoded, "B11:S11") == 1001, "owner A survives")
		assert(CityStoreLogic.ownerInState(decoded, "B12:S34") == 1002, "owner B survives")
		assert(CityStoreLogic.ownerInState(decoded, "B58:S77") == 1003, "owner C survives")
		assert(CityStoreLogic.ownerCount(decoded) == 3, "all three owners survive")
		assert(
			CityStoreLogic.encodeCity(decoded) == encoded,
			"re-encoding a decode is a fixed point"
		)
	end)

	t:test("claiming a free slab succeeds and records the owner", function()
		local state = newState()
		assert(CityStoreLogic.ownerInState(state, "B21:S12") == nil, "slab starts free")
		assert(
			CityStoreLogic.claimInState(state, "B21:S12", 42) == true,
			"a free slab is claimable"
		)
		assert(CityStoreLogic.ownerInState(state, "B21:S12") == 42, "the claimant owns it")
		assert(CityStoreLogic.ownerCount(state) == 1, "exactly one slab is claimed")
	end)

	t:test("a second claim on the same slab is refused and keeps the first owner", function()
		local state = newState()
		assert(CityStoreLogic.claimInState(state, "B21:S12", 42) == true, "first claim wins")
		assert(CityStoreLogic.claimInState(state, "B21:S12", 7) == false, "second claim is refused")
		assert(CityStoreLogic.ownerInState(state, "B21:S12") == 42, "the first owner is unchanged")
		assert(CityStoreLogic.ownerCount(state) == 1, "no extra slab appears")
	end)

	t:test("claiming with nonsense arguments is refused", function()
		local state = newState()
		assert(CityStoreLogic.claimInState(state, "", 42) == false, "empty slab id is refused")
		assert(CityStoreLogic.claimInState(state, "B11:S11", 0) == false, "userId 0 is refused")
		assert(CityStoreLogic.claimInState(state, "B11:S11", -5) == false, "negative userId")
		assert(CityStoreLogic.claimInState(state, "B11:S11", 1.5) == false, "fractional userId")
		assert(CityStoreLogic.ownerCount(state) == 0, "nothing was claimed")
	end)

	t:test("ownerInState is nil for a free slab and the userId otherwise", function()
		local state = newState()
		assert(CityStoreLogic.ownerInState(state, "B41:S21") == nil, "free slab has no owner")
		CityStoreLogic.claimInState(state, "B41:S21", 99)
		assert(CityStoreLogic.ownerInState(state, "B41:S21") == 99, "owned slab reports its owner")
		assert(CityStoreLogic.ownerInState(state, "B41:S22") == nil, "its neighbour stays free")
	end)

	t:test("encoding is deterministic regardless of claim order", function()
		local first = newState()
		CityStoreLogic.claimInState(first, "B13:S77", 3)
		CityStoreLogic.claimInState(first, "B11:S11", 1)
		CityStoreLogic.claimInState(first, "B12:S22", 2)

		local second = newState()
		CityStoreLogic.claimInState(second, "B12:S22", 2)
		CityStoreLogic.claimInState(first, "B11:S11", 1) -- re-claim refused, state unchanged
		CityStoreLogic.claimInState(second, "B11:S11", 1)
		CityStoreLogic.claimInState(second, "B13:S77", 3)

		local expected = "B11:S11:1;B12:S22:2;B13:S77:3"
		assert(CityStoreLogic.encodeCity(first) == expected, CityStoreLogic.encodeCity(first))
		assert(CityStoreLogic.encodeCity(second) == expected, CityStoreLogic.encodeCity(second))
	end)

	t:test("decode drops junk entries instead of failing the whole city", function()
		local decoded = CityStoreLogic.decodeCity("garbage;;B11:S11:7;:5;B12:S12:0;B13:S13:abc")
		assert(CityStoreLogic.ownerInState(decoded, "B11:S11") == 7, "the one good entry survives")
		assert(CityStoreLogic.ownerCount(decoded) == 1, "junk is dropped, not counted")
	end)

	t:test("release only works for the actual owner", function()
		local state = newState()
		CityStoreLogic.claimInState(state, "B31:S11", 5)
		assert(CityStoreLogic.releaseInState(state, "B31:S11", 6) == false, "not the owner")
		assert(CityStoreLogic.ownerInState(state, "B31:S11") == 5, "still owned after refusal")
		assert(CityStoreLogic.releaseInState(state, "B31:S11", 5) == true, "the owner may release")
		assert(CityStoreLogic.ownerInState(state, "B31:S11") == nil, "released slab is free again")
		assert(
			CityStoreLogic.releaseInState(state, "B31:S11", 5) == false,
			"double release is a no"
		)
	end)

	t:test("slabsOf lists exactly one player's slabs in ascending order", function()
		local state = newState()
		CityStoreLogic.claimInState(state, "B22:S11", 10)
		CityStoreLogic.claimInState(state, "B11:S11", 11)
		CityStoreLogic.claimInState(state, "B12:S11", 10)

		local mine = CityStoreLogic.slabsOf(state, 10)
		assert(#mine == 2, `expected 2 slabs, got {#mine}`)
		assert(mine[1] == "B12:S11", `first slab is {mine[1]}`)
		assert(mine[2] == "B22:S11", `second slab is {mine[2]}`)

		local others = CityStoreLogic.slabsOf(state, 11)
		assert(#others == 1 and others[1] == "B11:S11", "the other owner keeps his slab")
		assert(#CityStoreLogic.slabsOf(state, 12) == 0, "an owner with no slabs gets an empty list")
	end)

	-- ── LTY-14: block rent routing (R8) + the city treasury ledger ─────────────────────────────────

	t:test("R8: rent is 10% of gross revenue and matches the settlement's own rent line", function()
		local SettlementLogic = m["game/SettlementLogic"]
		assert(CityStoreLogic.RENT_RATE == 0.10, `rent rate is {CityStoreLogic.RENT_RATE}`)
		assert(CityStoreLogic.rentFor(300) == 30, `rentFor(300) = {CityStoreLogic.rentFor(300)}`)
		assert(CityStoreLogic.rentFor(0) == 0, "no revenue is no rent")
		assert(CityStoreLogic.rentFor(-50) == 0, "a negative revenue line must not pay rent")

		-- One number, charged once: the settlement's ledger rent and this module's rent agree.
		local settled = SettlementLogic.settleBusiness({
			day = 7,
			revenue = 300,
			effectivePrice = 5,
			unitsSold = 60,
			stockUnits = 60,
			wholesale = 2,
			staff = 2,
			wagePerStaff = 20,
			utilityPerDay = 10,
			upgrades = { supplier = 0, utilities = 0, training = 0 },
			manager = false,
			districtStars = 1,
			streak = 0,
			decliningDays = 0,
		})
		assert(settled.rent == 30, `the ledger charged {settled.rent}, expected 30`)
		local line = settled.ledger[#settled.ledger]
		assert(
			CityStoreLogic.rentFor(line.revenue) == settled.rent,
			"rentFor disagrees with the settlement's rent line"
		)
		-- Odd revenue keeps the two quantized the same way (10% of 333 = 33.3).
		assert(CityStoreLogic.rentFor(333) == 33.3, `rentFor(333) = {CityStoreLogic.rentFor(333)}`)
	end)

	t:test("LTY-14-AC1: rent on an unleased block goes to the city treasury", function()
		local bills = {
			{ slabId = "B11:S11", blockId = "B11", payerUserId = 1001, amount = 30 },
		}
		local routing = CityStoreLogic.routeRent(bills, {})
		assert(#routing.routes == 1, `{#routing.routes} routes, expected 1`)
		assert(routing.total == 30, `total {routing.total}, expected 30`)
		assert(routing.treasury == 30, `treasury {routing.treasury}, expected 30`)
		assert(routing.toLeaseholders == 0, "unleased rent pays no landlord")
		assert(next(routing.credits) == nil, "an unleased block credits nobody")
		local route = routing.routes[1]
		assert(route.destination == "treasury", `destination is {route.destination}`)
		assert(route.leaseholder == nil, "an unleased block has no leaseholder")
		assert(route.exempt == false, "the payer is not a landlord here")

		-- The treasury ledger gains exactly that 30 and keeps a running balance.
		local treasury = CityStoreLogic.newTreasury()
		assert(treasury.balance == 0 and #treasury.entries == 0, "a fresh treasury is empty")
		local balance = CityStoreLogic.treasuryCredit(treasury, {
			day = 4,
			blockId = "B11",
			amount = routing.treasury,
			source = "rent",
		})
		assert(balance == 30, `treasury balance {balance}, expected 30`)
		assert(#treasury.entries == 1, "one ledger entry for one day")
		assert(treasury.entries[1].day == 4 and treasury.entries[1].amount == 30, "entry content")
		assert(CityStoreLogic.treasuryCredit(treasury, {
			day = 5,
			blockId = "B12",
			amount = 12.5,
			source = "rent",
		}) == 42.5, "rent accumulates across days")
		assert(CityStoreLogic.treasuryCredit(treasury, {
			day = 6,
			blockId = "B12",
			amount = 0,
			source = "rent",
		}) == 42.5, "a zero entry changes nothing")
		assert(#treasury.entries == 2, "a zero entry is not recorded")
	end)

	t:test("LTY-14-AC2: rent on a leased block is credited to the leaseholder", function()
		local leases = {}
		local lease = CityStoreLogic.setLease(leases, "B34", 2002, 100, 50000)
		assert(lease ~= nil, "the lease was refused")

		local bills = {
			{ slabId = "B34:S11", blockId = "B34", payerUserId = 1001, amount = 30 },
		}
		local routing = CityStoreLogic.routeRent(bills, leases)
		assert(routing.total == 30, `total {routing.total}`)
		assert(routing.treasury == 0, `treasury {routing.treasury}, expected 0 on a leased block`)
		assert(routing.toLeaseholders == 30, `toLeaseholders {routing.toLeaseholders}`)
		assert(routing.credits[2002] == 30, `landlord credited {tostring(routing.credits[2002])}`)
		assert(routing.credits[1001] == nil, "the tenant is not credited")
		assert(routing.routes[1].destination == "leaseholder", "destination is the landlord")

		-- Two businesses on the same leased block add up on the landlord side.
		local two = CityStoreLogic.routeRent({
			{ slabId = "B34:S11", blockId = "B34", payerUserId = 1001, amount = 30 },
			{ slabId = "B34:S12", blockId = "B34", payerUserId = 1003, amount = 45 },
		}, leases)
		assert(
			two.credits[2002] == 75,
			`landlord credited {tostring(two.credits[2002])}, expected 75`
		)
		assert(two.treasury == 0, "leased blocks pay no treasury rent")
	end)

	t:test(
		"a landlord's own business pays the city, not the landlord (ADR-004 exemption)",
		function()
			local leases = {}
			CityStoreLogic.setLease(leases, "B21", 3003, 0, 3000)
			local routing = CityStoreLogic.routeRent({
				{ slabId = "B21:S11", blockId = "B21", payerUserId = 3003, amount = 30 },
			}, leases)
			local route = routing.routes[1]
			assert(route.exempt == true, "the payer is the landlord: the rent is exempt")
			assert(route.destination == "treasury", `destination is {route.destination}`)
			assert(routing.credits[3003] == nil, "a landlord is not paid rent for his own business")
			assert(routing.treasury == 30, "the rent still enters the city ledger (R8 charges it)")
			assert(
				routing.treasury + routing.toLeaseholders == routing.total,
				"the routing must account for every cent of rent"
			)
		end
	)

	t:test("the treasury ledger ring is bounded (oldest entries roll off)", function()
		local treasury = CityStoreLogic.newTreasury()
		local cap = CityStoreLogic.TREASURY_LEDGER_SIZE
		for day = 1, cap + 5 do
			CityStoreLogic.treasuryCredit(treasury, {
				day = day,
				blockId = "B11",
				amount = 1,
				source = "rent",
			})
		end
		assert(#treasury.entries == cap, `ring holds {#treasury.entries}, expected {cap}`)
		assert(treasury.balance == cap + 5, `balance {treasury.balance}, expected {cap + 5}`)
		assert(treasury.entries[#treasury.entries].day == cap + 5, "the newest entry is kept")
		assert(treasury.entries[1].day == 6, "the oldest entries rolled off")
	end)

	-- ── LTY-15: block leases + held cash (the persisted halves of the city) ────────────────────────

	t:test("leases: set / read / clear only for the actual landlord", function()
		local leases = {}
		assert(CityStoreLogic.leaseOf(leases, "B34") == nil, "a free block has no lease")

		local lease = CityStoreLogic.setLease(leases, "B34", 8001, 1234, 50000)
		assert(lease ~= nil, "a valid lease was refused")
		assert(lease.landlordUserId == 8001, `landlord {lease.landlordUserId}`)
		assert(lease.since == 1234 and lease.price == 50000, "the auction metadata is kept")
		assert(CityStoreLogic.leaseOf(leases, "B34").landlordUserId == 8001, "leaseOf agrees")
		assert(CityStoreLogic.leaseCount(leases) == 1, "one leased block")

		-- Nonsense arguments are refused and change nothing.
		assert(CityStoreLogic.setLease(leases, "garbage", 8001, 0, 1) == nil, "bad block id")
		assert(CityStoreLogic.setLease(leases, "B35", 0, 0, 1) == nil, "bad landlord id")
		assert(CityStoreLogic.setLease(leases, "B35", 1.5, 0, 1) == nil, "fractional landlord")
		assert(CityStoreLogic.leaseCount(leases) == 1, "refusals added no lease")

		-- A losing landlord cannot clear the winner's lease.
		assert(CityStoreLogic.clearLease(leases, "B34", 8002) == false, "not the landlord")
		assert(CityStoreLogic.leaseOf(leases, "B34") ~= nil, "the lease survived the bad clear")
		assert(CityStoreLogic.clearLease(leases, "B34", 8001) == true, "the landlord may clear")
		assert(CityStoreLogic.leaseOf(leases, "B34") == nil, "the block is unleased again")
		assert(CityStoreLogic.clearLease(leases, "B34") == false, "double clear is a no")

		-- A replacement lease wins (one landlord per block, §5).
		CityStoreLogic.setLease(leases, "B34", 8001, 0, 50000)
		CityStoreLogic.setLease(leases, "B34", 8002, 999, 60000)
		assert(CityStoreLogic.leaseOf(leases, "B34").landlordUserId == 8002, "new winner owns it")
		assert(CityStoreLogic.leaseCount(leases) == 1, "a block has exactly one lease")
	end)

	t:test("lease encoding is deterministic and drops junk on decode", function()
		assert(CityStoreLogic.decodeLeases("") ~= nil, "an empty document still decodes")
		assert(next(CityStoreLogic.decodeLeases("")) == nil, "'' has no leases")

		local first = {}
		CityStoreLogic.setLease(first, "B66", 5, 0, 1)
		CityStoreLogic.setLease(first, "B11", 3, 0, 1)
		local second = {}
		CityStoreLogic.setLease(second, "B11", 3, 0, 1)
		CityStoreLogic.setLease(second, "B66", 5, 0, 1)
		local encoded = CityStoreLogic.encodeLeases(first)
		assert(encoded == "B11:3;B66:5", encoded)
		assert(CityStoreLogic.encodeLeases(second) == encoded, "insertion order must not matter")

		local decoded = CityStoreLogic.decodeLeases("junk;;B34:8001;B99:1;B12:0;B13:1.5")
		assert(decoded.B34 ~= nil and decoded.B34.landlordUserId == 8001, "the good lease survives")
		assert(
			decoded.B99 ~= nil,
			"the block-id shape is the only check here (CityLogic owns range)"
		)
		assert(decoded.B12 == nil, "a landlord id of 0 is junk")
		assert(decoded.B13 == nil, "a fractional landlord id is junk")
		assert(
			CityStoreLogic.leaseCount(decoded) == 2,
			`{CityStoreLogic.leaseCount(decoded)} leases`
		)
		assert(CityStoreLogic.encodeLeases(decoded) == "B34:8001;B99:1", "re-encode is stable")
	end)

	t:test("held cash round-trips through the city document (paid on the next join)", function()
		local held: { [number]: number } = {}
		assert(CityStoreLogic.encodeAmounts(held) == "", "nothing held encodes as ''")
		held[7002] = 30
		held[7001] = 12.5
		local encoded = CityStoreLogic.encodeAmounts(held)
		assert(encoded == "7001:12.5;7002:30", encoded)

		local decoded = CityStoreLogic.decodeAmounts(encoded)
		assert(decoded[7001] == 12.5 and decoded[7002] == 30, "both balances survive")
		assert(CityStoreLogic.encodeAmounts(decoded) == encoded, "re-encode is a fixed point")

		local junk = CityStoreLogic.decodeAmounts("nonsense;x:5;0:10;7003:0;7004:7")
		assert(junk[7003] == nil, "a zero balance is not stored")
		assert(junk[7004] == 7, "the good entry survives")
		assert(next(CityStoreLogic.decodeAmounts("")) == nil, "'' decodes to nothing")
	end)
end
