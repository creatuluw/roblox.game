--!strict
-- tests/catalog.spec.luau
-- Data contract for src/shared/Catalog.luau: 12 archetypes, quality tiers, districts and the
-- permit unlock ladder. Runs headless via `lune run tools/test.luau leon-tycoon`.

return function(t, m)
	local Catalog = m["game/Catalog"]

	local function contains(ids: { string }, wanted: string): boolean
		for _, id in ids do
			if id == wanted then
				return true
			end
		end
		return false
	end

	local function countKeys(map: { [string]: any }): number
		local n = 0
		for _ in map do
			n += 1
		end
		return n
	end

	t:test("catalog has exactly the 12 expected archetypes", function()
		local expected = {
			"Bakery",
			"Grocer",
			"Cafe",
			"Butcher",
			"Newsstand",
			"Diner",
			"ClothesStore",
			"BookStore",
			"Bar",
			"Cinema",
			"Theatre",
			"Hotel",
		}
		assert(
			countKeys(Catalog.archetypes) == 12,
			`expected 12 archetypes, got {countKeys(Catalog.archetypes)}`
		)
		for _, id in expected do
			local archetype = Catalog.get(id)
			assert(archetype ~= nil, `missing archetype {id}`)
			assert(archetype.id == id, `archetype {id} carries id {archetype.id}`)
		end
		assert(Catalog.get("Nope") == nil, "unknown id must return nil")
	end)

	t:test("Bakery matches the catalog data field for field", function()
		local bakery = Catalog.get("Bakery")
		assert(bakery ~= nil, "Bakery missing")
		assert(bakery.name == "Bakery", bakery.name)
		assert(bakery.commodity == "food", bakery.commodity)
		assert(bakery.window == "day", bakery.window)
		assert(bakery.wholesale == 2, `wholesale {bakery.wholesale}`)
		assert(bakery.suggestedPrice == 5, `suggestedPrice {bakery.suggestedPrice}`)
		assert(bakery.stockCap == 60, `stockCap {bakery.stockCap}`)
		assert(bakery.staffSlots == 2, `staffSlots {bakery.staffSlots}`)
		assert(bakery.wagePerStaff == 20, `wagePerStaff {bakery.wagePerStaff}`)
		assert(bakery.utilityPerDay == 10, `utilityPerDay {bakery.utilityPerDay}`)
		assert(bakery.buildCost == 800, `buildCost {bakery.buildCost}`)
		assert(bakery.unlockPermit == 1, `unlockPermit {bakery.unlockPermit}`)
	end)

	t:test("Hotel trades all day at permit 8, Diner only at night", function()
		local hotel = Catalog.get("Hotel")
		assert(hotel ~= nil, "Hotel missing")
		assert(hotel.window == "all", hotel.window)
		assert(hotel.unlockPermit == 8, `Hotel unlockPermit {hotel.unlockPermit}`)

		local diner = Catalog.get("Diner")
		assert(diner ~= nil, "Diner missing")
		assert(diner.window == "night", diner.window)
		assert(diner.unlockPermit == 2, `Diner unlockPermit {diner.unlockPermit}`)
	end)

	t:test("quality tiers cost 0 / 2500 / 10000", function()
		assert(#Catalog.qualityTiers == 3, `expected 3 quality tiers, got {#Catalog.qualityTiers}`)
		assert(Catalog.qualityCost(1) == 0, `tier 1 costs {Catalog.qualityCost(1)}`)
		assert(Catalog.qualityCost(2) == 2500, `tier 2 costs {Catalog.qualityCost(2)}`)
		assert(Catalog.qualityCost(3) == 10000, `tier 3 costs {Catalog.qualityCost(3)}`)
	end)

	t:test("permit 1 unlocks the day-one starter set only", function()
		local unlocked = Catalog.unlockedAt(1)
		assert(contains(unlocked, "Bakery"), "Bakery must be unlocked at permit 1")
		assert(contains(unlocked, "Grocer"), "Grocer must be unlocked at permit 1")
		assert(contains(unlocked, "Cafe"), "Cafe must be unlocked at permit 1")
		assert(not contains(unlocked, "Diner"), "Diner must NOT be unlocked at permit 1")
		assert(#unlocked == 3, `permit 1 should unlock 3 archetypes, got {#unlocked}`)
	end)

	t:test("permit 2 adds Diner, Butcher and Newsstand", function()
		local unlocked = Catalog.unlockedAt(2)
		for _, id in { "Bakery", "Grocer", "Cafe", "Diner", "Butcher", "Newsstand" } do
			assert(contains(unlocked, id), `{id} must be unlocked at permit 2`)
		end
		assert(not contains(unlocked, "Cinema"), "Cinema must NOT be unlocked at permit 2")
		assert(#unlocked == 6, `permit 2 should unlock 6 archetypes, got {#unlocked}`)
	end)

	t:test("permit 8 unlocks every archetype including Hotel", function()
		local unlocked = Catalog.unlockedAt(8)
		assert(contains(unlocked, "Hotel"), "Hotel must be unlocked at permit 8")
		assert(#unlocked == 12, `permit 8 should unlock all 12, got {#unlocked}`)
	end)

	t:test("districts expose their stars and slab price", function()
		local docks = Catalog.district("Docks")
		assert(docks ~= nil, "Docks missing")
		assert(docks.stars == 1, `Docks stars {docks.stars}`)
		assert(docks.slabPrice == 500, `Docks slabPrice {docks.slabPrice}`)

		local parkside = Catalog.district("Parkside")
		assert(parkside ~= nil, "Parkside missing")
		assert(parkside.stars == 5, `Parkside stars {parkside.stars}`)
		assert(parkside.slabPrice == 25000, `Parkside slabPrice {parkside.slabPrice}`)

		assert(Catalog.district("Nowhere") == nil, "unknown district must return nil")
	end)

	t:test("all five districts exist and their band mixes sum to 1", function()
		local ids = { "Docks", "OldTown", "Midtown", "Uptown", "Parkside" }
		assert(
			countKeys(Catalog.districts) == 5,
			`expected 5 districts, got {countKeys(Catalog.districts)}`
		)
		for _, id in ids do
			local district = Catalog.district(id)
			assert(district ~= nil, `district {id} missing`)
			local mix = district.bandMix
			local sum = mix.low + mix.mid + mix.high
			assert(math.abs(sum - 1) < 0.001, `district {id} bandMix sums to {sum}`)
		end
	end)
end
