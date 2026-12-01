--!strict
-- tests/format.spec.luau
-- Example spec. Headless specs run via `lune run tools/test.luau` (no Studio needed).
-- Specs receive (t, m): t:test(name, fn), and m = pre-resolved src/shared modules keyed
-- by repo path without extension (m["shared/format"]). Do NOT call require in specs.

return function(t, m)
	local Format = m["shared/format"]

	t:test("compact formats small numbers as-is", function()
		assert(Format.compact(0) == "0", Format.compact(0))
		assert(Format.compact(950) == "950", Format.compact(950))
	end)

	t:test("compact scales thousands and millions", function()
		assert(Format.compact(45500) == "45.5K", Format.compact(45500))
		assert(Format.compact(1200000) == "1.20M", Format.compact(1200000))
		assert(Format.compact(7250000000) == "7.25B", Format.compact(7250000000))
	end)

	t:test("compact keeps the sign", function()
		assert(Format.compact(-1500) == "-1.50K", Format.compact(-1500))
	end)

	t:test("clock formats mm:ss", function()
		assert(Format.clock(95) == "01:35", Format.clock(95))
		assert(Format.clock(-5) == "00:00", Format.clock(-5))
	end)
end
