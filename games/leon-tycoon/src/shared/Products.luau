--!strict
-- src/shared/Products.luau
-- The §10 monetization table in one place: item id -> the Roblox pass/product id that sells it.
--
-- >>> THE IDS ARE PLACEHOLDERS (0) ON PURPOSE. <<<
-- They are created by the USER later — in the Creator Dashboard by hand, or through the Open Cloud
-- economy API with an explicit go-ahead — and then pasted into THIS FILE, one number per row. Nothing
-- else in the codebase names a pass id or a product id, so wiring the real ones is a 7-number edit:
--   * 6 Passes   -> fill `passId`  (Game pass; a purchase means "grant this cosmetic forever")
--   * 1 Product  -> fill `productId` for the balloon (Developer product; repeatable purchase, but the
--                    grant is idempotent, so a second receipt only re-confirms ownership)
--
-- WHY IDS AND ITEM IDS ARE SEPARATE: a saved profile stores the item id ("brick-timber"), never the
-- pass id. Re-creating a pass in the Dashboard (a deleted pass, a price change, a new universe) or
-- re-pricing it changes ONE number here and never invalidates a player's ownership.
--
-- ADR-013: this table sells LOOKS. There is no cash, demand, permit or speed row, and there must
-- never be one — a reviewer can read this file top to bottom to check that claim in ten seconds.
--
-- Pure at load time (no engine, no require): `tests/cosmetics_logic.spec.luau` asserts the seven
-- rows agree with the §10 table and with CosmeticsLogic's catalog (name / kind / price), so the two
-- files cannot drift apart silently.

export type Kind = "pass" | "product"

export type ProductRow = {
	-- The catalog id (CosmeticsLogic.get(id)): what a saved profile stores.
	itemId: string,
	-- §10 "Item" column, for the shop UI and for a receipt log line.
	name: string,
	kind: Kind,
	-- §10 "Price R$" column: the DEFAULT price. Managed Pricing may adjust regionally.
	priceRobux: number,
	-- Game pass id (0 = not created yet).
	passId: number,
	-- Developer product id (0 = not created yet).
	productId: number,
}

--- The one value that means "this id does not exist yet". A lookup NEVER resolves a placeholder:
--- a purchase can never carry id 0, so treating 0 as a real id would let a held/bogus receipt map
--- onto whichever row happened to be first.
local PLACEHOLDER_ID = 0

--- §10, verbatim order (same order as CosmeticsLogic.ITEMS).
local ROWS: { ProductRow } = {
	{
		itemId = "brick-timber",
		name = "Brick & timber skin family",
		kind = "pass",
		priceRobux = 149,
		passId = 0,
		productId = 0,
	},
	{
		itemId = "art-deco",
		name = "Art-deco skin family",
		kind = "pass",
		priceRobux = 149,
		passId = 0,
		productId = 0,
	},
	{
		itemId = "rooftop-deco",
		name = "Rooftop deco pack",
		kind = "pass",
		priceRobux = 99,
		passId = 0,
		productId = 0,
	},
	{
		itemId = "name-plate",
		name = "Name plate styles",
		kind = "pass",
		priceRobux = 79,
		passId = 0,
		productId = 0,
	},
	{
		itemId = "fence-planter",
		name = "Fence & planter styles",
		kind = "pass",
		priceRobux = 99,
		passId = 0,
		productId = 0,
	},
	{
		itemId = "balloon",
		name = "Balloon follower",
		kind = "product",
		priceRobux = 199,
		passId = 0,
		productId = 0,
	},
	{
		itemId = "neon-sign",
		name = "Neon sign editor",
		kind = "pass",
		priceRobux = 299,
		passId = 0,
		productId = 0,
	},
}

local byItem: { [string]: ProductRow } = {}
for _, row in ROWS do
	byItem[row.itemId] = row
end

local Products = {}

Products.PLACEHOLDER_ID = PLACEHOLDER_ID
Products.ROWS = ROWS
-- Kept for symmetry with CosmeticsLogic.ITEMS: read-only, §10 order.
Products.items = ROWS

--- The §10 row for a catalog item; nil for anything not in the table.
function Products.forItem(itemId: unknown): ProductRow?
	if type(itemId) ~= "string" then
		return nil
	end
	return byItem[itemId :: string]
end

--- Ids that are still 0. Zero means "fully wired"; QA prints this count at boot so a launch build
--- cannot ship with a dead shop silently.
function Products.pendingIds(): number
	local pending = 0
	for _, row in ROWS do
		if row.kind == "product" then
			if row.productId == PLACEHOLDER_ID then
				pending += 1
			end
		elseif row.passId == PLACEHOLDER_ID then
			pending += 1
		end
	end
	return pending
end

--- True once at least one real id exists — the signal that receipt wiring may be switched on.
function Products.hasLiveIds(): boolean
	return Products.pendingIds() < #ROWS
end

--- Pass id -> row. A placeholder id never resolves (see PLACEHOLDER_ID).
function Products.forPassId(passId: unknown): ProductRow?
	if type(passId) ~= "number" or passId == PLACEHOLDER_ID then
		return nil
	end
	for _, row in ROWS do
		if row.passId == passId then
			return row
		end
	end
	return nil
end

--- Developer product id -> row. A placeholder id never resolves.
function Products.forProductId(productId: unknown): ProductRow?
	if type(productId) ~= "number" or productId == PLACEHOLDER_ID then
		return nil
	end
	for _, row in ROWS do
		if row.productId == productId then
			return row
		end
	end
	return nil
end

--- The item id to grant for a receipt's ProductId, or nil when the id is unknown/placeholder.
function Products.itemForProductId(productId: unknown): string?
	local row = Products.forProductId(productId)
	if row == nil then
		return nil
	end
	return row.itemId
end

return Products
