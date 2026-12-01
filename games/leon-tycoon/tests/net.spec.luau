--!strict
-- tests/net.spec.luau
-- Contract for the pure half of src/shared/Net.luau: the sliding-window limiter and the argument
-- validators every remote handler uses before touching state (AGENTS.md trust rule).
-- The RemoteEvent/RemoteFunction helpers need a live DataModel, so they belong to Studio
-- playtests, not to Lune. Headless: `lune run tools/test.luau leon-tycoon`.

return function(t, m)
	local Net = m["game/Net"]

	local SLAB_OK = { "B12:S34", "B2:S3", "B99:S99", "B0:S0" }
	local SLAB_BAD = { "garbage", "b12:s34", "B12S34", "B123:S1", "B12:S", ":S34", "", "B12:S34 " }
	local ARCHETYPE_OK = { "Bakery", "Cinema7", "Bar" }
	local ARCHETYPE_BAD = { "", "Ba kery", "Ba-kery", "Bakery!", string.rep("a", 25) }

	t:test("limiter allows capacity then denies the next call", function()
		local limiter = Net.limiter(3)
		assert(limiter.allow(limiter, "player-1") == true, "call 1 of 3 must pass")
		assert(limiter.allow(limiter, "player-1") == true, "call 2 of 3 must pass")
		assert(limiter.allow(limiter, "player-1") == true, "call 3 of 3 must pass")
		assert(
			limiter.allow(limiter, "player-1") == false,
			"call 4 inside the window must be denied"
		)
		assert(limiter.allow(limiter, "player-1") == false, "the limiter must keep denying")
	end)

	t:test("limiter budgets are per key", function()
		local limiter = Net.limiter(1)
		assert(limiter.allow(limiter, "a") == true, "first call for a must pass")
		assert(limiter.allow(limiter, "a") == false, "second call for a must be denied")
		assert(limiter.allow(limiter, "b") == true, "b must have its own budget")
		assert(limiter.allow(limiter, "b") == false, "second call for b must be denied")
	end)

	t:test("limiter clamps a nonsense capacity to at least one call", function()
		local limiter = Net.limiter(0)
		assert(limiter.allow(limiter, "k") == true, "capacity 0 must still allow one call")
		assert(limiter.allow(limiter, "k") == false, "and only one")
	end)

	t:test("check.number enforces bounds and type", function()
		local check = Net.check
		assert(check.number(5, 1, 10) == true, "5 is inside 1..10")
		assert(check.number(1, 1, 10) == true, "the minimum is inclusive")
		assert(check.number(10, 1, 10) == true, "the maximum is inclusive")
		assert(check.number(0.9, 1, 10) == false, "below the minimum")
		assert(check.number(10.1, 1, 10) == false, "above the maximum")
		assert(check.number("-3", -5, 5) == false, "a numeric string is not a number")
		assert(check.number(nil, -5, 5) == false, "nil is not a number")
		assert(check.number(0 / 0, -5, 5) == false, "NaN is not a valid number")
		assert(check.number(math.huge, -5, 5) == false, "infinity is out of range")
	end)

	t:test("check.int rejects fractions inside the range", function()
		local check = Net.check
		assert(check.int(3, 1, 5) == true, "3 is a whole number in range")
		assert(check.int(1.5, 1, 5) == false, "1.5 is not an int even though it is in range")
		assert(check.int(-2, -5, 5) == true, "-2 is a whole number in range")
		assert(check.int(6, 1, 5) == false, "6 is out of range")
	end)

	t:test("check.string enforces length and type", function()
		local check = Net.check
		assert(check.string("abc", 3) == true, "3 characters fit in 3")
		assert(check.string("abcd", 3) == false, "4 characters do not fit in 3")
		assert(check.string("", 3) == false, "remote strings are never empty")
		assert(check.string(42, 3) == false, "a number is not a string")
		assert(check.string(nil, 3) == false, "nil is not a string")
	end)

	t:test("check.boolean accepts only real booleans", function()
		local check = Net.check
		assert(check.boolean(true) == true, "true is a boolean")
		assert(check.boolean(false) == true, "false is a boolean")
		assert(check.boolean(1) == false, "1 is not a boolean")
		assert(check.boolean("true") == false, "the string 'true' is not a boolean")
		assert(check.boolean(nil) == false, "nil is not a boolean")
	end)

	t:test("check.slabId validates the block:slab shape only", function()
		local check = Net.check
		for _, id in SLAB_OK do
			assert(check.slabId(id) == true, `{id} must be accepted as a slab id shape`)
		end
		for _, id in SLAB_BAD do
			assert(check.slabId(id) == false, `{id} must be rejected as a slab id shape`)
		end
		assert(check.slabId(12) == false, "a number is not a slab id")
	end)

	t:test("check.archetypeId is a non-empty alphanumeric key of at most 24 chars", function()
		local check = Net.check
		for _, id in ARCHETYPE_OK do
			assert(check.archetypeId(id) == true, `{id} must be accepted as an archetype id`)
		end
		for _, id in ARCHETYPE_BAD do
			assert(check.archetypeId(id) == false, `{id} must be rejected as an archetype id`)
		end
		assert(check.archetypeId(string.rep("a", 24)) == true, "24 characters is the limit")
	end)
end
