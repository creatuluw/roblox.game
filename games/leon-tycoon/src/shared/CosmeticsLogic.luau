--!strict
-- src/shared/CosmeticsLogic.luau
-- LTY-29 (GAME_SPEC §10, ADR-013): the PURE half of cosmetics — the §10 catalog, the ownership +
-- equip rules, the attribute tags the server stamps onto a player's models, and the healing
-- decoder for the wire. No engine at load time and no require() of another shared module (the repo
-- convention: pure modules take their inputs as arguments), so `tests/cosmetics_logic.spec.luau`
-- can drive every rule headless.
--
-- ADR-013 IN ONE LINE: nothing here can touch cash. No function in this file takes, returns or
-- writes a cash value, a demand weight, a permit or a speed; the only two tables that change are
-- the profile's `ownedCosmetics` and `equipped` sets. The spec asserts it structurally (a profile
-- shaped fixture is snapshotted before and after a grant + equip, and only those two keys may
-- differ) rather than by trust.
--
-- EQUIP MODEL (§10 "Rule" column + the one-equip-per-category surface):
--   * one item equipped per CATEGORY at a time (skin / rooftop / plate / fence / follower / neon),
--   * equipping the item that is already equipped UNEQUIPS it — that toggle is what makes the
--     balloon's "repeatable equip, one-time buy" line true: the GRANT is idempotent (buying it twice
--     is the same as once) while the EQUIP can be flipped forever,
--   * equipping a different item in an occupied category REPLACES the old one and reports it in
--     `replaced`, so the client can say what happened instead of silently dropping a look.
--
-- OWNERSHIP IS THE ONLY GATE. Cosmetics never gate gameplay (ADR-013: no paid demand/cash/permit),
-- so `equip` refuses `not-owned` and nothing else: a locked item is a *shop* state, not a gameplay
-- wall. Products/pass ids live in src/shared/Products.luau (placeholders = 0 until the user creates
-- them in the Creator Dashboard); this file only needs the item ID, which is why the purchase path
-- and the equip path cannot drift apart.

-- ── Types ──────────────────────────────────────────────────────────────────────────────────────

--- §10 "Type" column: a Pass (game pass) or a Product (developer product).
export type Kind = "pass" | "product"

--- The equip slot. One item per category may be equipped at a time.
export type Category = "skin" | "rooftop" | "plate" | "fence" | "follower" | "neon"

--- What a category stamps: the player's business MODELS, or the player themselves (a follower).
export type Target = "model" | "player"

--- Which trading window a skin family dresses (Catalog archetype windows are day / night / all).
export type Window = "day" | "night" | "all"

export type Item = {
	id: string,
	name: string,
	-- §10 Type column.
	kind: Kind,
	-- §10 Price R$ column. Managed Pricing may adjust regionally; this is the default.
	price: number,
	category: Category,
	target: Target,
	-- The instance attribute the server writes when this category is equipped, e.g. "skinFamily".
	attribute: string,
	-- Which archetype windows the item dresses ("all" for everything that is not a skin family).
	appliesTo: Window,
	-- The §7 palette hex a skin family re-paints its shops' accent parts with (nil for non-skins).
	accentHex: string?,
	-- One glance-able line for the panel.
	blurb: string,
}

export type Owned = { [string]: true }
export type Equipped = { [string]: string }

export type EquipResult = {
	ok: boolean,
	-- "unknown-item" | "not-owned"
	reason: string?,
	-- "equip" | "unequip"
	action: string?,
	itemId: string?,
	category: string?,
	-- The item this one displaced in the same category (nil when the slot was empty).
	replaced: string?,
}

export type GrantResult = {
	ok: boolean,
	-- False when the player already owned it: the receipt handler stays idempotent.
	granted: boolean,
	itemId: string?,
	-- "unknown-item" | "already-owned"
	reason: string?,
}

--- "equipped" | "owned" | "locked" — everything the panel's status chip needs.
export type Status = "equipped" | "owned" | "locked"

--- A healed CosmeticSync payload (see decodeSync).
export type SyncState = {
	ok: boolean,
	reason: string?,
	itemId: string?,
	action: string?,
	-- The item this one displaced in the same category (the panel says so out loud).
	replaced: string?,
	owned: Owned,
	equipped: Equipped,
}

-- ── Catalog (§10, verbatim order) ─────────────────────────────────────────────────────────────

--- Every id is a stable kebab-case slug, never the product/pass id. A pass id lives in
--- Products.luau and can be re-created in the Dashboard without touching a saved profile.
local ITEMS: { Item } = {
	{
		id = "brick-timber",
		name = "Brick & timber skin family",
		kind = "pass",
		price = 149,
		category = "skin",
		target = "model",
		attribute = "skinFamily",
		appliesTo = "day",
		accentHex = "#B5482F",
		blurb = "Brick fascia and timber rails on your food and retail shops.",
	},
	{
		id = "art-deco",
		name = "Art-deco skin family",
		kind = "pass",
		price = 149,
		category = "skin",
		target = "model",
		attribute = "skinFamily",
		appliesTo = "night",
		accentHex = "#D9A441",
		blurb = "Brass trim and deco fans on your night venues.",
	},
	{
		id = "rooftop-deco",
		name = "Rooftop deco pack",
		kind = "pass",
		price = 99,
		category = "rooftop",
		target = "model",
		attribute = "rooftopPack",
		appliesTo = "all",
		blurb = "Six rooftop props for every shop you own.",
	},
	{
		id = "name-plate",
		name = "Name plate styles",
		kind = "pass",
		price = 79,
		category = "plate",
		target = "model",
		attribute = "namePlateStyle",
		appliesTo = "all",
		blurb = "Five plate styles for the board above your door.",
	},
	{
		id = "fence-planter",
		name = "Fence & planter styles",
		kind = "pass",
		price = 99,
		category = "fence",
		target = "model",
		attribute = "fenceStyle",
		appliesTo = "all",
		blurb = "Five plot-edge styles around your slabs.",
	},
	{
		id = "balloon",
		name = "Balloon follower",
		kind = "product",
		price = 199,
		category = "follower",
		target = "player",
		attribute = "followerBalloon",
		appliesTo = "all",
		blurb = "A balloon that follows you through the city.",
	},
	{
		id = "neon-sign",
		name = "Neon sign editor",
		kind = "pass",
		price = 299,
		category = "neon",
		target = "model",
		attribute = "neonSignUnlocked",
		appliesTo = "all",
		blurb = "Custom shop sign text (filtered).",
	},
}

--- §10 order, so the panel and the Products table read the same way.
local CATEGORIES: { Category } = { "skin", "rooftop", "plate", "fence", "follower", "neon" }

--- Category headings for the panel. Words only, no numbers (§8 typography).
local CATEGORY_LABEL: { [string]: string } = {
	skin = "SKIN FAMILIES",
	rooftop = "ROOFTOP",
	plate = "NAME PLATES",
	fence = "FENCES & PLANTERS",
	follower = "FOLLOWER",
	neon = "NEON SIGN",
}

--- The one category whose equip is meant to be flipped on and off forever (§10 "repeatable equip").
local REPEATABLE_EQUIP: { [string]: boolean } = { follower = true }

--- The §7 palette is the only source of cosmetic colour; a skin family names one of its hexes.
local PALETTE_HEX: { [string]: string } = {
	brick = "#B5482F",
	cream = "#F2E8D5",
	slate = "#4A5568",
	canal = "#2E8B8B",
	park = "#5A8F4C",
	brass = "#D9A441",
	asphalt = "#3A3F46",
}

local byId: { [string]: Item } = {}
for _, item in ITEMS do
	byId[item.id] = item
end

local CosmeticsLogic = {}

CosmeticsLogic.ITEMS = ITEMS
CosmeticsLogic.CATEGORIES = CATEGORIES
CosmeticsLogic.CATEGORY_LABEL = CATEGORY_LABEL
CosmeticsLogic.REPEATABLE_EQUIP = REPEATABLE_EQUIP
CosmeticsLogic.PALETTE_HEX = PALETTE_HEX

--- The model attribute a skin family paints its accent parts with (a Color3 attribute, §7 hex).
CosmeticsLogic.SKIN_ACCENT_ATTRIBUTE = "skinAccent"
--- Where the server parks an accent part's pre-cosmetic colour, so unequipping restores exactly.
CosmeticsLogic.SKIN_BASE_ATTRIBUTE = "skinBaseColor"

-- ── Lookup ────────────────────────────────────────────────────────────────────────────────────

--- Every item, in §10 order. Read-only: the item tables are shared with `get`.
function CosmeticsLogic.items(): { Item }
	return ITEMS
end

--- One item by id; nil for anything that is not a known string (junk payloads, retired ids).
function CosmeticsLogic.get(itemId: unknown): Item?
	if type(itemId) ~= "string" then
		return nil
	end
	return byId[itemId :: string]
end

function CosmeticsLogic.itemsIn(category: string): { Item }
	local out: { Item } = {}
	for _, item in ITEMS do
		if item.category == category then
			table.insert(out, item)
		end
	end
	return out
end

function CosmeticsLogic.categoryLabel(category: string): string
	local label = CATEGORY_LABEL[category]
	if label ~= nil then
		return label
	end
	return string.upper(category)
end

--- True for the balloon (§10: "repeatable equip, one-time buy").
function CosmeticsLogic.isRepeatable(itemId: unknown): boolean
	local item = CosmeticsLogic.get(itemId)
	if item == nil then
		return false
	end
	return REPEATABLE_EQUIP[item.category] == true
end

--- True for a §7 palette hex (the only colours a cosmetic may name).
function CosmeticsLogic.isPaletteHex(hex: unknown): boolean
	if type(hex) ~= "string" then
		return false
	end
	for _, paletteHex in PALETTE_HEX do
		if paletteHex == hex then
			return true
		end
	end
	return false
end

-- ── Ownership ────────────────────────────────────────────────────────────────────────────────

--- Owned = the profile's `ownedCosmetics` set (§5). An id that is not in the catalog is NOT owned
--- even if the saved set says so: content drift heals to "not owned", never to a crash.
function CosmeticsLogic.isOwned(owned: Owned, itemId: unknown): boolean
	local item = CosmeticsLogic.get(itemId)
	if item == nil then
		return false
	end
	return owned[item.id] == true
end

function CosmeticsLogic.countOwned(owned: Owned): number
	local count = 0
	for _, item in ITEMS do
		if owned[item.id] == true then
			count += 1
		end
	end
	return count
end

--- What the panel's status chip says for one item.
function CosmeticsLogic.status(itemId: unknown, owned: Owned, equipped: Equipped): Status
	local item = CosmeticsLogic.get(itemId)
	if item == nil then
		return "locked"
	end
	if equipped[item.category] == item.id then
		return "equipped"
	end
	if owned[item.id] == true then
		return "owned"
	end
	return "locked"
end

function CosmeticsLogic.statusLabel(status: Status): string
	if status == "equipped" then
		return "EQUIPPED"
	elseif status == "owned" then
		return "OWNED"
	end
	return "LOCKED"
end

--- The row's second line: price first (a number a player compares), then the state in words.
function CosmeticsLogic.noteText(item: Item, status: Status): string
	local price = `R$ {item.price}`
	if status == "equipped" then
		return `{price} - equipped`
	end
	if status == "owned" then
		if REPEATABLE_EQUIP[item.category] == true then
			return `{price} - one-time buy, equip any time`
		end
		return `{price} - owned, not equipped`
	end
	return `{price} - not owned yet`
end

--- The row's button label. Locked rows still show a (disabled) button, so the panel's hit targets
--- never move when a state changes.
function CosmeticsLogic.buttonText(status: Status): string
	if status == "equipped" then
		return "Unequip"
	elseif status == "owned" then
		return "Equip"
	end
	return "Locked"
end

-- ── Equip rules ──────────────────────────────────────────────────────────────────────────────

--- Can this id be equipped at all? Ownership is the only gate (ADR-013: no gameplay walls).
function CosmeticsLogic.canEquip(owned: Owned, itemId: unknown): (boolean, string?)
	local item = CosmeticsLogic.get(itemId)
	if item == nil then
		return false, "unknown-item"
	end
	if owned[item.id] ~= true then
		return false, "not-owned"
	end
	return true, nil
end

--- Flip one item in the `equipped` table (mutated in place — it is the profile's own table, the way
--- every other system writes §5 state). Already-equipped => unequip; another item in the same
--- category => replace it and report it. Callers that must enforce ownership use `equip`.
function CosmeticsLogic.apply(equipped: Equipped, itemId: unknown): EquipResult
	local item = CosmeticsLogic.get(itemId)
	if item == nil then
		return { ok = false, reason = "unknown-item" }
	end
	local current = equipped[item.category]
	if current == item.id then
		equipped[item.category] = nil
		return { ok = true, action = "unequip", itemId = item.id, category = item.category }
	end
	equipped[item.category] = item.id
	return {
		ok = true,
		action = "equip",
		itemId = item.id,
		category = item.category,
		replaced = current,
	}
end

--- The server-validated equip: ownership check, then `apply`. This is the ONE function the remote
--- handler calls, which is what makes "equipping an unowned cosmetic is rejected with no visual
--- change" a property of the model instead of a property of the handler.
function CosmeticsLogic.equip(owned: Owned, equipped: Equipped, itemId: unknown): EquipResult
	local allowed, reason = CosmeticsLogic.canEquip(owned, itemId)
	if not allowed then
		local item = CosmeticsLogic.get(itemId)
		return {
			ok = false,
			reason = reason,
			itemId = if item ~= nil then item.id else nil,
			category = if item ~= nil then item.category else nil,
		}
	end
	return CosmeticsLogic.apply(equipped, itemId)
end

--- What is equipped in one category (nil when the slot is empty).
function CosmeticsLogic.equippedIn(equipped: Equipped, category: string): string?
	return equipped[category]
end

-- ── Grant (receipts) ─────────────────────────────────────────────────────────────────────────

--- Add one cosmetic to the `owned` set. IDEMPOTENT: a second receipt for the same item changes
--- nothing and reports `granted = false`, which is the whole idempotency story §10 asks for from the
--- shared receipt handler — the owned SET is the idempotency key, so no purchase-id ledger is needed.
function CosmeticsLogic.grant(owned: Owned, itemId: unknown): GrantResult
	local item = CosmeticsLogic.get(itemId)
	if item == nil then
		return { ok = false, granted = false, reason = "unknown-item" }
	end
	if owned[item.id] == true then
		return { ok = true, granted = false, itemId = item.id, reason = "already-owned" }
	end
	owned[item.id] = true
	return { ok = true, granted = true, itemId = item.id }
end

--- The receipt-handler shape (M4/LAUNCH fills Products' ids; the shared `ReceiptHandler` wraps this).
--- product/pass-id resolution belongs to Products.luau — this function only takes the item id, so a
--- re-created pass id can never invalidate a saved profile.
function CosmeticsLogic.grantReceipt(owned: Owned, itemId: unknown): GrantResult
	return CosmeticsLogic.grant(owned, itemId)
end

-- ── Healing ──────────────────────────────────────────────────────────────────────────────────

--- Drop unknown saved ids and any equipped entry whose item is unknown, unowned or in the wrong
--- category. Returns the number of repairs, so QA can print "0 repairs" on a healthy profile.
function CosmeticsLogic.sanitise(owned: Owned, equipped: Equipped): number
	local repairs = 0
	for id in owned do
		if CosmeticsLogic.get(id) == nil then
			owned[id] = nil
			repairs += 1
		end
	end
	for category, id in equipped do
		local item = CosmeticsLogic.get(id)
		if item == nil or item.category ~= category or owned[id] ~= true then
			equipped[category] = nil
			repairs += 1
		end
	end
	return repairs
end

--- Heal one CosmeticSync payload off the wire. Anything that is not the documented shape becomes an
--- empty, `ok = false` state — the panel then paints "nothing equipped" instead of erroring.
function CosmeticsLogic.decodeSync(payload: unknown): SyncState
	local state: SyncState = { ok = false, owned = {}, equipped = {} }
	if type(payload) ~= "table" then
		state.reason = "bad-payload"
		return state
	end
	local source = payload :: { [string]: unknown }
	if type(source.ok) == "boolean" then
		state.ok = source.ok
	end
	if type(source.reason) == "string" then
		state.reason = source.reason
	end
	if type(source.itemId) == "string" then
		state.itemId = source.itemId
	end
	if type(source.action) == "string" then
		state.action = source.action
	end
	if type(source.replaced) == "string" and CosmeticsLogic.get(source.replaced) ~= nil then
		state.replaced = source.replaced
	end
	local owned = source.owned
	if type(owned) == "table" then
		for id, flag in owned :: { [string]: unknown } do
			if flag == true and CosmeticsLogic.get(id) ~= nil then
				state.owned[id] = true
			end
		end
	end
	local equipped = source.equipped
	if type(equipped) == "table" then
		for category, id in equipped :: { [string]: unknown } do
			if type(category) == "string" and type(id) == "string" then
				state.equipped[category] = id
			end
		end
	end
	-- Cross-field healing: an equipped item that is not owned (or not in the catalog) is dropped,
	-- exactly like the server's sanitise pass, so a forged payload can never show a locked look.
	CosmeticsLogic.sanitise(state.owned, state.equipped)
	return state
end

-- ── Tags (what the server stamps) ────────────────────────────────────────────────────────────

--- Model attributes for the equipped set: one per model-target category. The redraw consumer
--- (BuildingsSystem / a later skin pass) reads these instead of parsing part names.
---
--- `window` narrows the SKIN FAMILY only (the one category §10 limits to some shops): a model
--- stamped from `modelTags(equipped, "night")` therefore always means "this shop wears this", never
--- "the player owns it but it does not apply here". Pass nil for the whole equipped set.
function CosmeticsLogic.modelTags(equipped: Equipped, window: string?): { [string]: string }
	local tags: { [string]: string } = {}
	for _, item in ITEMS do
		if item.target == "model" and equipped[item.category] == item.id then
			if window == nil or CosmeticsLogic.windowMatches(item.id, window) then
				tags[item.attribute] = item.id
			end
		end
	end
	return tags
end

--- Player attributes for the equipped set (the follower is the only one today).
function CosmeticsLogic.playerTags(equipped: Equipped): { [string]: string }
	local tags: { [string]: string } = {}
	for _, item in ITEMS do
		if item.target == "player" and equipped[item.category] == item.id then
			tags[item.attribute] = item.id
		end
	end
	return tags
end

--- The model attribute NAME for a category (used to clear a slot back to nil).
function CosmeticsLogic.attributeFor(category: string): string?
	for _, item in ITEMS do
		if item.category == category then
			return item.attribute
		end
	end
	return nil
end

--- Does this item dress an archetype trading in `window`? A shop that trades all day wears either
--- family: the §10 split is food/retail vs night venues, and an all-day venue is both.
function CosmeticsLogic.windowMatches(itemId: unknown, window: string): boolean
	local item = CosmeticsLogic.get(itemId)
	if item == nil then
		return false
	end
	if item.appliesTo == "all" or window == "all" then
		return true
	end
	return item.appliesTo == window
end

--- The §7 hex a skin family paints with (nil for every non-skin).
function CosmeticsLogic.accentHex(itemId: unknown): string?
	local item = CosmeticsLogic.get(itemId)
	if item == nil then
		return nil
	end
	return item.accentHex
end

-- ── Text ────────────────────────────────────────────────────────────────────────────────────

--- "skin brick-timber, follower balloon" — the one-line QA readout (never empty).
function CosmeticsLogic.describe(equipped: Equipped): string
	local parts: { string } = {}
	for _, category in CATEGORIES do
		local id = equipped[category]
		if id ~= nil then
			table.insert(parts, `{category} {id}`)
		end
	end
	if #parts == 0 then
		return "nothing equipped"
	end
	return table.concat(parts, ", ")
end

--- Human line for a refusal reason. Unknown reasons stay generic on purpose: the client never
--- invents a message the server did not mean.
function CosmeticsLogic.reasonText(reason: string?): string
	if reason == "not-owned" then
		return "You do not own that cosmetic."
	elseif reason == "unknown-item" then
		return "That cosmetic does not exist."
	elseif reason == "already-owned" then
		return "You already own that."
	elseif reason == "rate" then
		return "Slow down a moment."
	elseif reason == "no-profile" then
		return "Your save is still loading."
	end
	return "Could not change that cosmetic."
end

return CosmeticsLogic
