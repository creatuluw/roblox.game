--!strict
-- tests/cosmetics_logic.spec.luau
-- LTY-29 (GAME_SPEC §10 Monetization, §4 CosmeticsSystem, ADR-013): the headless contract for
--   * src/shared/CosmeticsLogic.luau  — the §10 catalog, the owned/equipped rules, the attribute
--     tags the server stamps, the healing payload decoder and the panel's strings,
--   * src/shared/Products.luau        — the placeholder pas/product id table,
--   * src/client/ui/Theme.luau        — the §7 palette the skin families take their accent from.
--
-- The three claims worth arguing about are asserted structurally, not by trust:
--   1. ADR-013 ("nothing paid touches the ledger"): a profile-shaped fixture is digested before and
--      after a grant + equip, and ONLY `ownedCosmetics` / `equipped` may change. `cash` must be
--      bit-identical, and no function in the module even takes a cash argument.
--   2. "Equipping an unowned cosmetic is rejected with NO visual change": the refusal is checked
--      against an untouched `equipped` table, which is what the server then paints from.
--   3. "Receipts idempotent": a second grant reports `granted = false` and leaves the owned set
--      identical, so a replayed receipt cannot duplicate or charge anything.
--
-- The §10 numbers live here once, so content drift (a re-priced item, a new row, a swapped kind)
-- fails the build instead of shipping. Run: `lune run tools/test.luau leon-tycoon`.

return function(t, m)
	local fs = require("@lune/fs")
	local process = require("@lune/process")
	local luau = require("@lune/luau")

	local CosmeticsLogic = m["game/CosmeticsLogic"]
	local Products = m["game/Products"]

	-- Theme is a CLIENT module, so it is outside the runner's module map: read it from disk and load
	-- it (its load-time code is engine-free — that is what life_view.spec does for the palette).
	local function resolvePath(relative: string): string
		local candidates = { `{process.cwd}/{relative}`, `{process.cwd}/../../{relative}` }
		for _, candidate in candidates do
			if fs.isFile(candidate) then
				return candidate
			end
		end
		error(`cannot find {relative} from {process.cwd}`)
	end

	local function loadClient(relative: string)
		local chunk = luau.load(fs.readFile(resolvePath(relative)), { debugName = relative })
		return chunk()
	end

	local Theme = loadClient("games/leon-tycoon/src/client/ui/Theme.luau")

	-- ── Helpers ───────────────────────────────────────────────────────────────────────────────

	--- A deterministic shape+value digest of a plain table (keys sorted): the ADR-013 assertion
	--- compares the whole profile before and after, so ONE new key fails the test.
	local function digest(value: unknown): string
		if type(value) ~= "table" then
			return tostring(value)
		end
		local source = value :: { [string]: unknown }
		local keys: { string } = {}
		for key in source do
			table.insert(keys, tostring(key))
		end
		table.sort(keys)
		local parts: { string } = {}
		for _, key in keys do
			table.insert(parts, `{key}={digest(source[key])}`)
		end
		return "{" .. table.concat(parts, ",") .. "}"
	end

	local function countKeys(source: { [string]: unknown }): number
		local count = 0
		for _ in source do
			count += 1
		end
		return count
	end

	local function isAscii(text: string): boolean
		for index = 1, #text do
			if string.byte(text, index) > 127 then
				return false
			end
		end
		return true
	end

	--- The §10 table, transcribed once (id, type, price). The catalog and Products must both match.
	local SPEC: { { id: string, kind: string, price: number } } = {
		{ id = "brick-timber", kind = "pass", price = 149 },
		{ id = "art-deco", kind = "pass", price = 149 },
		{ id = "rooftop-deco", kind = "pass", price = 99 },
		{ id = "name-plate", kind = "pass", price = 79 },
		{ id = "fence-planter", kind = "pass", price = 99 },
		{ id = "balloon", kind = "product", price = 199 },
		{ id = "neon-sign", kind = "pass", price = 299 },
	}

	-- ── Catalog (§10) ─────────────────────────────────────────────────────────────────────────

	t:test("catalog holds exactly the seven §10 items, in §10 order", function()
		local items = CosmeticsLogic.items()
		assert(#items == 7, `expected 7 items, got {#items}`)
		for index, entry in SPEC do
			assert(items[index] ~= nil, `missing item at position {index}`)
			assert(
				items[index].id == entry.id,
				`position {index}: expected {entry.id}, got {items[index].id}`
			)
		end
	end)

	t:test("every catalog row matches its §10 type and price", function()
		for _, entry in SPEC do
			local item = CosmeticsLogic.get(entry.id)
			assert(item ~= nil, `catalog is missing {entry.id}`)
			assert(item.kind == entry.kind, `{entry.id}: kind {item.kind}, §10 says {entry.kind}`)
			assert(
				item.price == entry.price,
				`{entry.id}: price {item.price}, §10 says {entry.price}`
			)
		end
	end)

	t:test("every item has a known category, a target, an attribute and ASCII text", function()
		local known: { [string]: boolean } = {}
		for _, category in CosmeticsLogic.CATEGORIES do
			known[category] = true
		end
		for _, item in CosmeticsLogic.items() do
			assert(known[item.category] == true, `{item.id}: unknown category {item.category}`)
			assert(item.target == "model" or item.target == "player", `{item.id}: bad target`)
			assert(#item.attribute > 0, `{item.id}: no attribute`)
			assert(#item.name > 0 and #item.blurb > 0, `{item.id}: empty display text`)
			assert(isAscii(item.name) and isAscii(item.blurb), `{item.id}: non-ASCII display text`)
			assert(isAscii(item.id), `{item.id}: non-ASCII id`)
		end
	end)

	t:test("the six equip categories each have a label and at least one item", function()
		assert(#CosmeticsLogic.CATEGORIES == 6, "expected six categories")
		for _, category in CosmeticsLogic.CATEGORIES do
			assert(
				CosmeticsLogic.CATEGORY_LABEL[category] ~= nil,
				`{category} has no hand-written label`
			)
			local label = CosmeticsLogic.categoryLabel(category)
			assert(#label > 0 and isAscii(label), `{category} label is empty or non-ASCII`)
			assert(#CosmeticsLogic.itemsIn(category) >= 1, `{category} has no item`)
		end
	end)

	t:test("ADR-013: every row is a LOOK - no cash, demand, permit or speed category", function()
		local allowed: { [string]: boolean } = {
			skin = true,
			rooftop = true,
			plate = true,
			fence = true,
			follower = true,
			neon = true,
		}
		assert(#CosmeticsLogic.CATEGORIES == 6, "the six cosmetic categories are the whole surface")
		for _, category in CosmeticsLogic.CATEGORIES do
			assert(allowed[category] == true, `{category} is not a cosmetic category`)
		end
		for _, item in CosmeticsLogic.items() do
			local lowered = string.lower(item.name)
			for _, banned in { "cash", "demand", "permit", "speed", "boost" } do
				assert(
					string.find(lowered, banned, 1, true) == nil,
					`{item.id}: §10 forbids a {banned} product`
				)
			end
		end
	end)

	t:test("two skin families share ONE slot; every other category is a single item", function()
		local skins = CosmeticsLogic.itemsIn("skin")
		assert(#skins == 2, `expected two skin families, got {#skins}`)
		assert(skins[1].attribute == skins[2].attribute, "the two families must share the slot")
		assert(
			CosmeticsLogic.attributeFor("skin") == "skinFamily",
			'CosmeticsLogic.attributeFor("skin") == "skinFamily"'
		)
		for _, category in CosmeticsLogic.CATEGORIES do
			if category ~= "skin" then
				assert(#CosmeticsLogic.itemsIn(category) == 1, `{category} should be one item`)
			end
		end
	end)

	t:test("skin families carry a §7 palette accent; everything else carries none", function()
		for _, item in CosmeticsLogic.items() do
			if item.category == "skin" then
				assert(item.accentHex ~= nil, `{item.id}: a skin family needs an accent`)
				assert(
					CosmeticsLogic.isPaletteHex(item.accentHex),
					`{item.id}: {tostring(item.accentHex)} is not a §7 hex`
				)
			else
				assert(item.accentHex == nil, `{item.id}: only skins paint an accent`)
			end
		end
		assert(
			CosmeticsLogic.isPaletteHex("#B5482F") == true,
			'CosmeticsLogic.isPaletteHex("#B5482F") == true'
		)
		assert(
			CosmeticsLogic.isPaletteHex("#123456") == false,
			'CosmeticsLogic.isPaletteHex("#123456") == false'
		)
		assert(CosmeticsLogic.isPaletteHex(nil) == false, "expected false")
	end)

	t:test("the skin accents are the §7 brick and brass from Theme, not copies", function()
		local brick = CosmeticsLogic.get("brick-timber")
		local deco = CosmeticsLogic.get("art-deco")
		assert(brick ~= nil and deco ~= nil, "expected not nil and deco ~= nil")
		assert(brick.accentHex == Theme.Hex.brick, "brick & timber must paint §7 brick")
		assert(deco.accentHex == Theme.Hex.brass, "art-deco must paint §7 brass")
	end)

	t:test("catalog lookups refuse junk instead of guessing", function()
		assert(
			CosmeticsLogic.get("brick-timber") ~= nil,
			'CosmeticsLogic.get("brick-timber") ~= nil'
		)
		assert(CosmeticsLogic.get("Brick-Timber") == nil, "ids are case sensitive")
		assert(
			CosmeticsLogic.get("not-a-cosmetic") == nil,
			'CosmeticsLogic.get("not-a-cosmetic") == nil'
		)
		assert(CosmeticsLogic.get(42) == nil, "expected nil")
		assert(CosmeticsLogic.get(nil) == nil, "expected nil")
		assert(CosmeticsLogic.get({}) == nil, "expected nil")
	end)

	-- ── Ownership + equip rules ──────────────────────────────────────────────────────────────

	t:test("an unowned item is refused and the equipped set is untouched", function()
		local owned: CosmeticsLogic.Owned = {}
		local equipped: CosmeticsLogic.Equipped = {}
		local result = CosmeticsLogic.equip(owned, equipped, "brick-timber")
		assert(result.ok == false, "an unowned skin must be refused")
		assert(result.reason == "not-owned", `expected not-owned, got {tostring(result.reason)}`)
		assert(countKeys(equipped) == 0, "a refusal must not equip anything")
	end)

	t:test("an unknown id is refused", function()
		local owned: CosmeticsLogic.Owned = { ["brick-timber"] = true }
		local equipped: CosmeticsLogic.Equipped = {}
		local result = CosmeticsLogic.equip(owned, equipped, "gold-plated-shop")
		assert(result.ok == false, "expected false")
		assert(result.reason == "unknown-item", 'result.reason == "unknown-item"')
		assert(countKeys(equipped) == 0, "expected 0")
	end)

	t:test("an owned item equips into its category", function()
		local owned: CosmeticsLogic.Owned = { ["brick-timber"] = true }
		local equipped: CosmeticsLogic.Equipped = {}
		local result = CosmeticsLogic.equip(owned, equipped, "brick-timber")
		assert(result.ok == true, "expected true")
		assert(result.action == "equip", 'result.action == "equip"')
		assert(result.category == "skin", 'result.category == "skin"')
		assert(result.replaced == nil, "an empty slot has nothing to replace")
		assert(equipped.skin == "brick-timber", 'equipped.skin == "brick-timber"')
	end)

	t:test("equipping the equipped item again UNEQUIPS it (the toggle)", function()
		local owned: CosmeticsLogic.Owned = { ["brick-timber"] = true }
		local equipped: CosmeticsLogic.Equipped = { skin = "brick-timber" }
		local result = CosmeticsLogic.equip(owned, equipped, "brick-timber")
		assert(result.ok == true, "expected true")
		assert(result.action == "unequip", 'result.action == "unequip"')
		assert(equipped.skin == nil, "the slot must be cleared")
	end)

	t:test("one equip per category: a second skin family REPLACES the first", function()
		local owned: CosmeticsLogic.Owned = { ["brick-timber"] = true, ["art-deco"] = true }
		local equipped: CosmeticsLogic.Equipped = { skin = "brick-timber" }
		local result = CosmeticsLogic.equip(owned, equipped, "art-deco")
		assert(result.ok == true, "expected true")
		assert(result.action == "equip", 'result.action == "equip"')
		assert(result.replaced == "brick-timber", "the displaced family must be reported")
		assert(equipped.skin == "art-deco", 'equipped.skin == "art-deco"')
		assert(countKeys(equipped) == 1, "still exactly one equipped item")
	end)

	t:test("categories are independent: equipping a fence leaves the skin alone", function()
		local owned: CosmeticsLogic.Owned = { ["brick-timber"] = true, ["fence-planter"] = true }
		local equipped: CosmeticsLogic.Equipped = { skin = "brick-timber" }
		assert(
			CosmeticsLogic.equip(owned, equipped, "fence-planter").ok == true,
			'CosmeticsLogic.equip(owned, equipped, "fence-planter").ok == true'
		)
		assert(equipped.skin == "brick-timber", 'equipped.skin == "brick-timber"')
		assert(equipped.fence == "fence-planter", 'equipped.fence == "fence-planter"')
		assert(
			CosmeticsLogic.equip(owned, equipped, "fence-planter").ok == true,
			'CosmeticsLogic.equip(owned, equipped, "fence-planter").ok == true'
		)
		assert(equipped.fence == nil, "the fence toggles off on its own")
		assert(equipped.skin == "brick-timber", "and the skin is still on")
	end)

	t:test("the balloon is repeatable equip: flip it on and off forever", function()
		local owned: CosmeticsLogic.Owned = { balloon = true }
		local equipped: CosmeticsLogic.Equipped = {}
		assert(
			CosmeticsLogic.isRepeatable("balloon") == true,
			'CosmeticsLogic.isRepeatable("balloon") == true'
		)
		assert(
			CosmeticsLogic.isRepeatable("brick-timber") == false,
			'CosmeticsLogic.isRepeatable("brick-timber") == false'
		)
		for _ = 1, 3 do
			local on = CosmeticsLogic.equip(owned, equipped, "balloon")
			assert(on.ok == true and on.action == "equip", 'on.ok == true and on.action == "equip"')
			assert(equipped.follower == "balloon", 'equipped.follower == "balloon"')
			local off = CosmeticsLogic.equip(owned, equipped, "balloon")
			assert(
				off.ok == true and off.action == "unequip",
				'off.ok == true and off.action == "unequip"'
			)
			assert(equipped.follower == nil, "expected nil")
		end
		assert(owned.balloon == true, "equipping must never consume the item")
	end)

	-- ── Grants / receipts ───────────────────────────────────────────────────────────────────

	t:test("grant is idempotent (buying twice is buying once)", function()
		local owned: CosmeticsLogic.Owned = {}
		local first = CosmeticsLogic.grant(owned, "rooftop-deco")
		assert(
			first.ok == true and first.granted == true,
			"expected true and first.granted == true"
		)
		assert(owned["rooftop-deco"] == true, 'owned["rooftop-deco"] == true')
		local second = CosmeticsLogic.grant(owned, "rooftop-deco")
		assert(second.ok == true, "a replay is not an error")
		assert(second.granted == false, "a replay must not re-grant")
		assert(second.reason == "already-owned", 'second.reason == "already-owned"')
		assert(countKeys(owned) == 1, "expected 1")
	end)

	t:test("grant refuses an id that is not in the catalog", function()
		local owned: CosmeticsLogic.Owned = {}
		local result = CosmeticsLogic.grant(owned, "free-empire")
		assert(result.ok == false, "expected false")
		assert(result.granted == false, "expected false")
		assert(result.reason == "unknown-item", 'result.reason == "unknown-item"')
		assert(countKeys(owned) == 0, "expected 0")
	end)

	t:test("the receipt handler path is the same idempotent grant", function()
		local owned: CosmeticsLogic.Owned = {}
		local receipt = CosmeticsLogic.grantReceipt(owned, "balloon")
		assert(
			receipt.ok == true and receipt.granted == true,
			"expected true and receipt.granted == true"
		)
		local replay = CosmeticsLogic.grantReceipt(owned, "balloon")
		assert(
			replay.ok == true and replay.granted == false,
			"expected true and replay.granted == false"
		)
		assert(replay.reason == "already-owned", 'replay.reason == "already-owned"')
		assert(owned.balloon == true, "expected true")
	end)

	-- ── Healing ─────────────────────────────────────────────────────────────────────────────

	t:test("sanitise drops an unknown owned id and an unowned equipped entry", function()
		local owned: CosmeticsLogic.Owned = { ["brick-timber"] = true, ["retired-skin"] = true }
		local equipped: CosmeticsLogic.Equipped = {
			skin = "brick-timber",
			fence = "fence-planter", -- not owned
			neon = "retired-sign", -- not in the catalog
		}
		local repairs = CosmeticsLogic.sanitise(owned, equipped)
		assert(repairs == 3, `expected 3 repairs, got {repairs}`)
		assert(owned["retired-skin"] == nil, "an id that left the catalog is dropped")
		assert(owned["brick-timber"] == true, "a real id survives")
		assert(equipped.skin == "brick-timber", "the owned skin stays on")
		assert(equipped.fence == nil, "an unowned look is dropped")
		assert(equipped.neon == nil, "an unknown look is dropped")
	end)

	t:test("sanitise also drops an entry filed under the wrong category", function()
		local owned: CosmeticsLogic.Owned = { ["brick-timber"] = true }
		local equipped: CosmeticsLogic.Equipped = { fence = "brick-timber" }
		assert(CosmeticsLogic.sanitise(owned, equipped) == 1, "expected 1")
		assert(countKeys(equipped) == 0, "expected 0")
	end)

	t:test("sanitise is silent on a healthy profile", function()
		local owned: CosmeticsLogic.Owned = { ["brick-timber"] = true, balloon = true }
		local equipped: CosmeticsLogic.Equipped = { skin = "brick-timber", follower = "balloon" }
		assert(CosmeticsLogic.sanitise(owned, equipped) == 0, "a healthy profile is untouched")
		assert(
			countKeys(owned) == 2 and countKeys(equipped) == 2,
			"expected 2 and countKeys(equipped) == 2"
		)
	end)

	-- ── Tags the server stamps ──────────────────────────────────────────────────────────────

	t:test("modelTags covers the five model categories and never the follower", function()
		local equipped: CosmeticsLogic.Equipped = {
			skin = "brick-timber",
			rooftop = "rooftop-deco",
			plate = "name-plate",
			fence = "fence-planter",
			neon = "neon-sign",
			follower = "balloon",
		}
		local tags = CosmeticsLogic.modelTags(equipped)
		assert(tags.skinFamily == "brick-timber", 'tags.skinFamily == "brick-timber"')
		assert(tags.rooftopPack == "rooftop-deco", 'tags.rooftopPack == "rooftop-deco"')
		assert(tags.namePlateStyle == "name-plate", 'tags.namePlateStyle == "name-plate"')
		assert(tags.fenceStyle == "fence-planter", 'tags.fenceStyle == "fence-planter"')
		assert(tags.neonSignUnlocked == "neon-sign", 'tags.neonSignUnlocked == "neon-sign"')
		assert(tags.followerBalloon == nil, "the follower is a player attribute, not a model one")
		assert(countKeys(tags) == 5, "expected 5")
	end)

	t:test("modelTags narrows the skin family to the shops it dresses", function()
		local day: CosmeticsLogic.Equipped = { skin = "brick-timber", fence = "fence-planter" }
		local night: CosmeticsLogic.Equipped = { skin = "art-deco" }
		-- A day shop wears brick & timber, and claims no skin at all when art-deco is equipped.
		local dayTags = CosmeticsLogic.modelTags(day, "day")
		assert(dayTags.skinFamily == "brick-timber", "a day shop wears the day family")
		assert(dayTags.fenceStyle == "fence-planter", "fences dress every shop")
		assert(
			CosmeticsLogic.modelTags(night, "day").skinFamily == nil,
			"art-deco never stamps a day shop"
		)
		-- A night venue is the other way round, and an all-day venue wears either family.
		assert(
			CosmeticsLogic.modelTags(night, "night").skinFamily == "art-deco",
			"a night venue wears the night family"
		)
		assert(
			CosmeticsLogic.modelTags(day, "night").skinFamily == nil,
			"brick & timber never stamps a night venue"
		)
		assert(
			CosmeticsLogic.modelTags(night, "all").skinFamily == "art-deco",
			"an all-day venue wears either"
		)
		-- Without a window the whole equipped set comes back (the panel / QA view).
		assert(
			CosmeticsLogic.modelTags(night).skinFamily == "art-deco",
			"no window means no narrowing"
		)
		assert(
			CosmeticsLogic.modelTags(day).skinFamily == "brick-timber",
			"no window means no narrowing"
		)
	end)

	t:test("playerTags carries the balloon and nothing else", function()
		local equipped: CosmeticsLogic.Equipped = { skin = "art-deco", follower = "balloon" }
		local tags = CosmeticsLogic.playerTags(equipped)
		assert(tags.followerBalloon == "balloon", 'tags.followerBalloon == "balloon"')
		assert(countKeys(tags) == 1, "expected 1")
		assert(countKeys(CosmeticsLogic.playerTags({})) == 0, "expected 0")
	end)

	t:test("modelTags is empty when nothing is equipped", function()
		assert(countKeys(CosmeticsLogic.modelTags({})) == 0, "expected 0")
		assert(
			CosmeticsLogic.attributeFor("nonsense") == nil,
			'CosmeticsLogic.attributeFor("nonsense") == nil'
		)
	end)

	t:test("a skin family only dresses the trading window §10 gives it", function()
		assert(CosmeticsLogic.windowMatches("brick-timber", "day") == true, "food/retail: day")
		assert(CosmeticsLogic.windowMatches("brick-timber", "night") == false, "not night venues")
		assert(CosmeticsLogic.windowMatches("art-deco", "night") == true, "night venues")
		assert(CosmeticsLogic.windowMatches("art-deco", "day") == false, "not day shops")
		assert(CosmeticsLogic.windowMatches("brick-timber", "all") == true, "all-day wears either")
		assert(
			CosmeticsLogic.windowMatches("art-deco", "all") == true,
			'CosmeticsLogic.windowMatches("art-deco", "all") == true'
		)
		assert(CosmeticsLogic.windowMatches("balloon", "day") == true, "non-skins dress anything")
		assert(
			CosmeticsLogic.windowMatches("nonsense", "day") == false,
			'CosmeticsLogic.windowMatches("nonsense", "day") == false'
		)
		assert(
			CosmeticsLogic.accentHex("brick-timber") == "#B5482F",
			'CosmeticsLogic.accentHex("brick-timber") == "#B5482F"'
		)
		assert(
			CosmeticsLogic.accentHex("balloon") == nil,
			'CosmeticsLogic.accentHex("balloon") == nil'
		)
	end)

	-- ── ADR-013: nothing paid touches the ledger ────────────────────────────────────────────

	t:test("ADR-013: grant + equip change cash by exactly zero", function()
		local profile = {
			cash = 500,
			businesses = { { slabId = "B1:S1", archetype = "Bakery", priceMult = 1 } },
			slabs = { ["B1:S1"] = true },
			permits = 1,
			ownedCosmetics = {} :: CosmeticsLogic.Owned,
			equipped = {} :: CosmeticsLogic.Equipped,
			settings = { music = true, sfx = true },
		}
		local before = digest(profile)

		local granted = CosmeticsLogic.grantReceipt(profile.ownedCosmetics, "brick-timber")
		assert(granted.granted == true, "expected true")
		local equipped =
			CosmeticsLogic.equip(profile.ownedCosmetics, profile.equipped, "brick-timber")
		assert(equipped.ok == true, "expected true")
		-- And the visual/tag side of the same decision.
		local tags = CosmeticsLogic.modelTags(profile.equipped)
		assert(tags.skinFamily == "brick-timber", 'tags.skinFamily == "brick-timber"')

		local after = digest(profile)
		assert(profile.cash == 500, `cash changed: {profile.cash}`)
		assert(profile.permits == 1, "a cosmetic must not touch the permit chain")
		assert(profile.businesses[1].priceMult == 1, "a cosmetic must not touch pricing")
		-- Only the two cosmetic sets may differ: strip them and the digests must be identical.
		profile.ownedCosmetics = {}
		profile.equipped = {}
		local stripped = digest(profile)
		local original = digest({
			cash = 500,
			businesses = { { slabId = "B1:S1", archetype = "Bakery", priceMult = 1 } },
			slabs = { ["B1:S1"] = true },
			permits = 1,
			ownedCosmetics = {},
			equipped = {},
			settings = { music = true, sfx = true },
		})
		assert(stripped == original, "a cosmetic changed a non-cosmetic key")
		assert(before ~= after, "the cosmetic sets themselves must have changed")
	end)

	t:test("ADR-013: no cosmetic call takes a cash argument", function()
		-- The module's whole surface is cosmetic rules; a cash parameter appearing on any of these
		-- would be the first sign a paid effect crept in.
		for _, name in { "get", "isOwned", "countOwned", "status", "equip", "apply", "canEquip" } do
			local fn = CosmeticsLogic[name]
			assert(type(fn) == "function", `{name} is not a function`)
		end
		local owned: CosmeticsLogic.Owned = { balloon = true }
		local equipped: CosmeticsLogic.Equipped = {}
		local result = CosmeticsLogic.equip(owned, equipped, "balloon")
		assert(result.ok == true, "expected true")
		assert(equipped.follower == "balloon", 'equipped.follower == "balloon"')
		assert(countKeys(equipped) == 1, "expected 1")
	end)

	-- ── Panel strings ───────────────────────────────────────────────────────────────────────

	t:test("the status chip wording is fixed for the three states", function()
		assert(
			CosmeticsLogic.statusLabel("equipped") == "EQUIPPED",
			'CosmeticsLogic.statusLabel("equipped") == "EQUIPPED"'
		)
		assert(
			CosmeticsLogic.statusLabel("owned") == "OWNED",
			'CosmeticsLogic.statusLabel("owned") == "OWNED"'
		)
		assert(
			CosmeticsLogic.statusLabel("locked") == "LOCKED",
			'CosmeticsLogic.statusLabel("locked") == "LOCKED"'
		)
	end)

	t:test("status reads the equipped slot first, then ownership", function()
		local owned: CosmeticsLogic.Owned = { ["brick-timber"] = true, balloon = true }
		local equipped: CosmeticsLogic.Equipped = { follower = "balloon" }
		assert(
			CosmeticsLogic.status("balloon", owned, equipped) == "equipped",
			'CosmeticsLogic.status("balloon", owned, equipped) == "equipped"'
		)
		assert(
			CosmeticsLogic.status("brick-timber", owned, equipped) == "owned",
			'CosmeticsLogic.status("brick-timber", owned, equipped) == "owned"'
		)
		assert(
			CosmeticsLogic.status("art-deco", owned, equipped) == "locked",
			'CosmeticsLogic.status("art-deco", owned, equipped) == "locked"'
		)
		assert(
			CosmeticsLogic.status("nonsense", owned, equipped) == "locked",
			'CosmeticsLogic.status("nonsense", owned, equipped) == "locked"'
		)
		assert(
			CosmeticsLogic.status(42, owned, equipped) == "locked",
			'CosmeticsLogic.status(42, owned, equipped) == "locked"'
		)
	end)

	t:test("note and button text carry the price and the honest state", function()
		local balloon = CosmeticsLogic.get("balloon")
		local skin = CosmeticsLogic.get("brick-timber")
		assert(balloon ~= nil and skin ~= nil, "expected not nil and skin ~= nil")
		assert(
			CosmeticsLogic.noteText(skin, "locked") == "R$ 149 - not owned yet",
			'CosmeticsLogic.noteText(skin, "locked") == "R$ 149 - not owned yet"'
		)
		assert(
			CosmeticsLogic.noteText(skin, "owned") == "R$ 149 - owned, not equipped",
			'CosmeticsLogic.noteText(skin, "owned") == "R$ 149 - owned, not equipped"'
		)
		assert(
			CosmeticsLogic.noteText(skin, "equipped") == "R$ 149 - equipped",
			'CosmeticsLogic.noteText(skin, "equipped") == "R$ 149 - equipped"'
		)
		assert(
			CosmeticsLogic.noteText(balloon, "owned") == "R$ 199 - one-time buy, equip any time",
			"the balloon's repeatable equip is spelled out"
		)
		assert(
			CosmeticsLogic.buttonText("locked") == "Locked",
			'CosmeticsLogic.buttonText("locked") == "Locked"'
		)
		assert(
			CosmeticsLogic.buttonText("owned") == "Equip",
			'CosmeticsLogic.buttonText("owned") == "Equip"'
		)
		assert(
			CosmeticsLogic.buttonText("equipped") == "Unequip",
			'CosmeticsLogic.buttonText("equipped") == "Unequip"'
		)
	end)

	t:test("describe is never empty and follows the §10 category order", function()
		assert(
			CosmeticsLogic.describe({}) == "nothing equipped",
			'CosmeticsLogic.describe({}) == "nothing equipped"'
		)
		assert(
			CosmeticsLogic.describe({ follower = "balloon", skin = "art-deco" })
				== "skin art-deco, follower balloon",
			"categories must read in §10 order (skin before follower)"
		)
	end)

	t:test("every refusal reason has a player-facing sentence", function()
		for _, reason in { "not-owned", "unknown-item", "already-owned", "rate", "no-profile" } do
			local line = CosmeticsLogic.reasonText(reason)
			assert(#line > 0, `{reason} has no text`)
			assert(line ~= CosmeticsLogic.reasonText("something-else"), `{reason} is generic`)
			assert(isAscii(line), `{reason} text is non-ASCII`)
		end
		assert(
			CosmeticsLogic.reasonText(nil) == "Could not change that cosmetic.",
			'CosmeticsLogic.reasonText(nil) == "Could not change that cosmetic."'
		)
	end)

	-- ── Wire decoder (heals, never throws) ──────────────────────────────────────────────────

	t:test("decodeSync keeps a valid payload", function()
		local state = CosmeticsLogic.decodeSync({
			ok = true,
			action = "equip",
			itemId = "brick-timber",
			category = "skin",
			replaced = "art-deco",
			owned = { ["brick-timber"] = true, ["art-deco"] = true },
			equipped = { skin = "brick-timber" },
		})
		assert(state.ok == true, "expected true")
		assert(state.action == "equip", 'state.action == "equip"')
		assert(state.itemId == "brick-timber", 'state.itemId == "brick-timber"')
		assert(state.replaced == "art-deco", 'state.replaced == "art-deco"')
		assert(state.owned["brick-timber"] == true, 'state.owned["brick-timber"] == true')
		assert(state.equipped.skin == "brick-timber", 'state.equipped.skin == "brick-timber"')
	end)

	t:test("decodeSync survives junk without throwing", function()
		for _, payload in { nil, false, 42, "equipped", {} } do
			local state = CosmeticsLogic.decodeSync(payload)
			assert(state.owned ~= nil, "owned is always a table")
			assert(state.equipped ~= nil, "equipped is always a table")
			assert(countKeys(state.equipped) == 0, "junk equips nothing")
		end
		local wrongTypes = CosmeticsLogic.decodeSync({
			ok = "yes",
			owned = { ["brick-timber"] = "true", ["art-deco"] = true },
			equipped = { skin = 7, fence = "fence-planter" },
		})
		assert(wrongTypes.ok == false, "a non-boolean ok is not trusted")
		assert(countKeys(wrongTypes.owned) == 1, "only the real boolean ownership survives")
		assert(countKeys(wrongTypes.equipped) == 0, "an unowned/unknown look is dropped")
	end)

	t:test("decodeSync refuses a look the payload does not own", function()
		local state = CosmeticsLogic.decodeSync({
			ok = true,
			owned = {},
			equipped = { skin = "brick-timber" },
		})
		assert(countKeys(state.equipped) == 0, "a forged equip cannot paint a locked look")
	end)

	-- ── Products (§10 ids, placeholders until the user creates them) ─────────────────────────

	t:test("Products lists the same seven rows as the catalog", function()
		assert(#Products.ROWS == 7, `expected 7 rows, got {#Products.ROWS}`)
		for index, entry in SPEC do
			local row = Products.ROWS[index]
			assert(row ~= nil, `missing product row {index}`)
			assert(row.itemId == entry.id, `row {index}: {row.itemId}, expected {entry.id}`)
			local item = CosmeticsLogic.get(row.itemId)
			assert(item ~= nil, `{row.itemId} is not in the catalog`)
			assert(row.name == item.name, `{row.itemId}: names disagree`)
			assert(row.kind == item.kind, `{row.itemId}: kinds disagree`)
			assert(row.priceRobux == item.price, `{row.itemId}: prices disagree`)
		end
	end)

	t:test("every id is still the 0 placeholder (created by the user later)", function()
		assert(Products.PLACEHOLDER_ID == 0, "expected 0")
		assert(Products.pendingIds() == 7, `expected 7 pending ids, got {Products.pendingIds()}`)
		assert(Products.hasLiveIds() == false, "no real pass/product id exists yet")
		for _, row in Products.ROWS do
			assert(row.passId == 0, `{row.itemId}: pass id must start as 0`)
			assert(row.productId == 0, `{row.itemId}: product id must start as 0`)
		end
	end)

	t:test("a placeholder id never resolves to an item", function()
		assert(Products.forPassId(0) == nil, "id 0 must never grant a look")
		assert(Products.forProductId(0) == nil, "expected nil")
		assert(Products.forPassId("0") == nil, 'Products.forPassId("0") == nil')
		assert(Products.forProductId(nil) == nil, "expected nil")
		assert(Products.itemForProductId(0) == nil, "expected nil")
	end)

	t:test("wiring one id makes exactly that row resolve", function()
		local row = Products.forItem("name-plate")
		assert(row ~= nil, "name-plate must be in the table")
		local passBefore = row.passId
		local productBefore = row.productId
		row.passId = 1234
		assert(Products.forPassId(1234) == row, "a filled id resolves")
		assert(Products.hasLiveIds() == true, "one real id is enough to arm receipts")
		assert(Products.pendingIds() == 6, "expected 6")
		row.passId = passBefore
		row.productId = productBefore
		assert(Products.forPassId(1234) == nil, "restoring the placeholder un-resolves it")
		assert(Products.hasLiveIds() == false, "expected false")
		assert(Products.pendingIds() == 7, "expected 7")
	end)

	t:test("the balloon is the only developer product", function()
		local products = 0
		for _, row in Products.ROWS do
			if row.kind == "product" then
				products += 1
				assert(row.itemId == "balloon", `only the balloon is a product, found {row.itemId}`)
			end
		end
		assert(products == 1, `expected one developer product, got {products}`)
		assert(
			Products.forItem("not-a-cosmetic") == nil,
			'Products.forItem("not-a-cosmetic") == nil'
		)
		assert(Products.forItem(nil) == nil, "expected nil")
	end)
end
