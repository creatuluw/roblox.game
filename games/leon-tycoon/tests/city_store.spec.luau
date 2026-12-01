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
end
