--!strict
-- src/client/ui/ManagePanel.luau
-- LeonTycoon v1 "Manage Business" panel (GAME_SPEC §8 Screens), built from Instance code.
--
-- The panel is a pure view over ONE business record the client already holds: it renders state,
-- mutates nothing and never talks to the server. Every action is forwarded through the injected
-- callbacks (onConfig / onStaff), which the client wires to the existing remotes:
--   * price   -> BusinessConfigRequest(slabId, "priceMult", 0.5..1.5)
--   * stock   -> BusinessConfigRequest(slabId, "stockAuto", boolean)
--   * quality -> BusinessConfigRequest(slabId, "quality", nextTier)   (upgrade only, costs cash)
--   * staff   -> StaffRequest(slabId, "hire" | "fire", 1)
--   * manager -> StaffRequest(slabId, "manager", 0 | 1)
-- Server replies are authoritative: applyConfig / applyStaff snap the view onto the payload.
--
-- SYNC GAP (documented for the caller): the server does not replicate business records or the
-- 7-day ledger in v1. The panel only ever shows what the client learned from BusinessPlaceReply /
-- BusinessConfigReply / StaffReply, so after a rejoin (no business list is synced) it opens with
-- "no business synced yet" until the player places or re-configures one. The ledger block is a
-- placeholder for the same reason: there is no SettlementDigest remote to fill it.
--
-- Mobile-first: card is 92% x 86% of the screen, every tap target is 56 px or larger and no text
-- is below 18 px (§8). Closed by one tap anywhere on the scrim, or the 56 px close button.

local CREAM = Color3.fromHex("#F2E8D5")
local SLATE = Color3.fromHex("#4A5568")
local CANAL = Color3.fromHex("#2E8B8B")
local BRASS = Color3.fromHex("#D9A441")
local BRICK = Color3.fromHex("#B5482F")
local INK = Color3.fromHex("#2B2118")
local PARCHMENT = Color3.fromHex("#FBF5EA")

local TITLE_TEXT = 24
local BODY_TEXT = 18
local SMALL_TEXT = 18

local TAP_SIZE = 56
local MIN_MULT = 0.5
local MAX_MULT = 1.5
local MULT_STEP = 0.05
local MAX_QUALITY = 3

-- Catalogue row shape this panel needs; Catalog.Archetype is a superset (width subtyping).
export type ArchetypeView = {
	id: string,
	name: string,
	window: string,
	suggestedPrice: number,
	staffSlots: number,
}

export type CatalogModule = {
	get: (id: string) -> ArchetypeView?,
	qualityCost: (tier: number) -> number,
}

type FormatModule = {
	compact: (value: number) -> string,
}

--- The slice of DataSystem.BusinessRecord the client can know about in v1.
export type BusinessView = {
	slabId: string,
	archetype: string,
	priceMult: number,
	stockAuto: boolean,
	quality: number,
	staff: number,
	manager: boolean,
	streak: number?,
	decliningDays: number?,
}

export type Deps = {
	parent: Instance,
	catalog: CatalogModule,
	format: FormatModule,
	onConfig: (slabId: string, field: string, value: unknown) -> (),
	onStaff: (slabId: string, action: string, count: number) -> (),
	onClose: (() -> ())?,
}

export type PanelApi = {
	-- The full-screen scrim container (a TextButton so a tap anywhere closes the panel).
	frame: TextButton,
	open: (record: BusinessView) -> (),
	close: () -> (),
	isOpen: () -> boolean,
	-- Server-reply applicators: only the fields present in the payload are applied.
	applyConfig: (slabId: string, priceMult: number?, quality: number?, stockAuto: boolean?) -> (),
	applyStaff: (slabId: string, staff: number?, manager: boolean?) -> (),
}

local function round(parent: Instance, radius: number): ()
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = parent
end

local function outline(parent: Instance, colour: Color3, thickness: number): ()
	local stroke = Instance.new("UIStroke")
	stroke.Color = colour
	stroke.Thickness = thickness
	stroke.Parent = parent
end

local function label(
	parent: Instance,
	name: string,
	text: string,
	textSize: number,
	colour: Color3
): TextLabel
	local textLabel = Instance.new("TextLabel")
	textLabel.Name = name
	textLabel.BackgroundTransparency = 1
	textLabel.Text = text
	textLabel.TextSize = textSize
	textLabel.TextColor3 = colour
	textLabel.Font = Enum.Font.GothamMedium
	textLabel.TextXAlignment = Enum.TextXAlignment.Left
	textLabel.TextYAlignment = Enum.TextYAlignment.Center
	textLabel.Parent = parent
	return textLabel
end

local function row(parent: Instance, name: string, height: number): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Size = UDim2.new(1, 0, 0, height)
	frame.Parent = parent
	return frame
end

local function button(
	parent: Instance,
	name: string,
	text: string,
	colour: Color3,
	width: number
): TextButton
	local tap = Instance.new("TextButton")
	tap.Name = name
	tap.Text = text
	tap.TextSize = 20
	tap.Font = Enum.Font.GothamBold
	tap.TextColor3 = INK
	tap.BackgroundColor3 = colour
	tap.BorderSizePixel = 0
	tap.AutoButtonColor = true
	tap.Selectable = true
	tap.Size = UDim2.fromOffset(width, TAP_SIZE)
	tap.Parent = parent
	round(tap, 12)
	return tap
end

local ManagePanel = {}

--- Build the (hidden) panel into `deps.parent`.
function ManagePanel.build(deps: Deps): PanelApi
	local catalog = deps.catalog
	local format = deps.format
	local current: BusinessView? = nil

	-- Scrim: full-screen, semi-opaque, tap-to-close (single Back gesture, §8).
	local scrim = Instance.new("TextButton")
	scrim.Name = "ManageScrim"
	scrim.Text = ""
	scrim.AutoButtonColor = false
	scrim.BackgroundColor3 = INK
	scrim.BackgroundTransparency = 0.45
	scrim.BorderSizePixel = 0
	scrim.Size = UDim2.fromScale(1, 1)
	scrim.Visible = false
	scrim.ZIndex = 20
	scrim.Parent = deps.parent

	local card = Instance.new("Frame")
	card.Name = "ManageCard"
	card.BackgroundColor3 = CREAM
	card.BorderSizePixel = 0
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.5)
	card.Size = UDim2.fromScale(0.92, 0.86)
	card.ZIndex = 21
	card.Parent = scrim
	round(card, 18)
	outline(card, SLATE, 2)

	local header = row(card, "Header", 68)
	header.Position = UDim2.new(0, 0, 0, 0)

	local title = label(header, "Title", "Business", TITLE_TEXT, INK)
	title.Position = UDim2.fromOffset(16, 6)
	title.Size = UDim2.new(1, -96, 0, 34)
	title.Font = Enum.Font.GothamBold

	local subtitle = label(header, "Subtitle", "not synced yet", SMALL_TEXT, SLATE)
	subtitle.Position = UDim2.fromOffset(16, 36)
	subtitle.Size = UDim2.new(1, -96, 0, 24)
	subtitle.TextTruncate = Enum.TextTruncate.AtEnd

	local closeButton = button(header, "Close", "X", BRICK, TAP_SIZE)
	closeButton.TextColor3 = CREAM
	closeButton.AnchorPoint = Vector2.new(1, 0)
	closeButton.Position = UDim2.new(1, -8, 0, 6)

	-- Scrolling body: rows stack with a UIListLayout so a tall phone never clips a control.
	local body = Instance.new("ScrollingFrame")
	body.Name = "Body"
	body.BackgroundTransparency = 1
	body.BorderSizePixel = 0
	body.Position = UDim2.fromOffset(0, 68)
	body.Size = UDim2.new(1, 0, 1, -68)
	body.CanvasSize = UDim2.new(0, 0, 0, 0)
	body.AutomaticCanvasSize = Enum.AutomaticSize.Y
	body.ScrollBarThickness = 6
	body.ScrollBarImageColor3 = BRASS
	body.ZIndex = 21
	body.Parent = card

	local bodyPadding = Instance.new("UIPadding")
	bodyPadding.PaddingTop = UDim.new(0, 8)
	bodyPadding.PaddingBottom = UDim.new(0, 16)
	bodyPadding.PaddingLeft = UDim.new(0, 16)
	bodyPadding.PaddingRight = UDim.new(0, 16)
	bodyPadding.Parent = body

	local bodyLayout = Instance.new("UIListLayout")
	bodyLayout.Name = "Rows"
	bodyLayout.FillDirection = Enum.FillDirection.Vertical
	bodyLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
	bodyLayout.SortOrder = Enum.SortOrder.LayoutOrder
	bodyLayout.Padding = UDim.new(0, 8)
	bodyLayout.Parent = body

	-- Price row: status line + [-] [+] stepper (±0.05 of the suggested price, 0.5..1.5).
	local priceRow = row(body, "PriceRow", 92)
	priceRow.LayoutOrder = 1

	local priceLabel = label(priceRow, "Price", "Price --", 20, INK)
	priceLabel.Size = UDim2.new(1, 0, 0, 26)
	priceLabel.Font = Enum.Font.GothamBold

	local priceHint = label(priceRow, "Hint", "50-150% of suggested", BODY_TEXT, SLATE)
	priceHint.Position = UDim2.fromOffset(0, 26)
	priceHint.Size = UDim2.new(1, -(TAP_SIZE * 2 + 16), 0, 22)

	local priceMinus = button(priceRow, "PriceDown", "-", PARCHMENT, TAP_SIZE)
	priceMinus.AnchorPoint = Vector2.new(1, 1)
	priceMinus.Position = UDim2.new(1, -(TAP_SIZE * 2 + 8), 1, 0)
	outline(priceMinus, SLATE, 2)

	local pricePlus = button(priceRow, "PriceUp", "+", BRASS, TAP_SIZE)
	pricePlus.AnchorPoint = Vector2.new(1, 1)
	pricePlus.Position = UDim2.fromScale(1, 1)

	-- Stock auto toggle.
	local stockRow = row(body, "StockRow", TAP_SIZE)
	stockRow.LayoutOrder = 2

	local stockButton = button(stockRow, "StockToggle", "Auto-stock: --", CANAL, 260)
	stockButton.TextColor3 = CREAM
	stockButton.Size = UDim2.new(1, 0, 0, TAP_SIZE)

	-- Staff row: count / slots + [-] [+].
	local staffRow = row(body, "StaffRow", 92)
	staffRow.LayoutOrder = 3

	local staffLabel = label(staffRow, "Staff", "Staff -- / --", 20, INK)
	staffLabel.Size = UDim2.new(1, 0, 0, 26)
	staffLabel.Font = Enum.Font.GothamBold

	local staffHint = label(staffRow, "Hint", "staff serve more citizens", BODY_TEXT, SLATE)
	staffHint.Position = UDim2.fromOffset(0, 26)
	staffHint.Size = UDim2.new(1, -(TAP_SIZE * 2 + 16), 0, 22)

	local staffMinus = button(staffRow, "StaffDown", "-", PARCHMENT, TAP_SIZE)
	staffMinus.AnchorPoint = Vector2.new(1, 1)
	staffMinus.Position = UDim2.new(1, -(TAP_SIZE * 2 + 8), 1, 0)
	outline(staffMinus, SLATE, 2)

	local staffPlus = button(staffRow, "StaffUp", "+", BRASS, TAP_SIZE)
	staffPlus.AnchorPoint = Vector2.new(1, 1)
	staffPlus.Position = UDim2.fromScale(1, 1)

	-- Manager toggle (flat daily wage, keeps the permit chain alive offline — R14 / ADR-002).
	local managerRow = row(body, "ManagerRow", TAP_SIZE)
	managerRow.LayoutOrder = 4

	local managerButton = button(managerRow, "ManagerToggle", "Manager: --", PARCHMENT, 260)
	managerButton.Size = UDim2.new(1, 0, 0, TAP_SIZE)
	outline(managerButton, SLATE, 2)

	-- Quality row: current tier + one-way upgrade with the catalogue price.
	local qualityRow = row(body, "QualityRow", TAP_SIZE)
	qualityRow.LayoutOrder = 5

	local qualityLabel = label(qualityRow, "Quality", "Quality Q--", BODY_TEXT, SLATE)
	qualityLabel.Size = UDim2.fromScale(0.4, 1)

	local qualityButton = button(qualityRow, "QualityBuy", "Upgrade --", BRASS, 170)
	qualityButton.AnchorPoint = Vector2.new(1, 0.5)
	qualityButton.Position = UDim2.fromScale(1, 0.5)
	qualityButton.TextSize = BODY_TEXT

	-- Ledger placeholder: the 7-day ledger is not replicated in v1 (see the header gap note).
	local ledgerRow = row(body, "LedgerRow", 76)
	ledgerRow.LayoutOrder = 6

	--- The 7-day ledger table is a placeholder in v1 (see the header gap note).
	local ledgerTitle =
		label(ledgerRow, "Ledger", "7-day ledger syncs at settlement", BODY_TEXT, SLATE)
	ledgerTitle.Size = UDim2.new(1, 0, 0, 24)
	ledgerTitle.TextWrapped = true

	local ledgerHint = label(ledgerRow, "LedgerHint", "no ledger remote in v1", SMALL_TEXT, SLATE)
	ledgerHint.Position = UDim2.fromOffset(0, 26)
	ledgerHint.Size = UDim2.new(1, 0, 0, 22)
	ledgerHint.TextTransparency = 0.35
	ledgerHint.TextWrapped = true

	local api = {} :: PanelApi
	api.frame = scrim

	--- Enable/disable a tap target: dimmed, unselectable and non-hovering when it can't fire.
	local function setEnabled(tap: TextButton, enabled: boolean): ()
		tap.Active = enabled
		tap.Selectable = enabled
		tap.AutoButtonColor = enabled
		tap.TextTransparency = if enabled then 0 else 0.45
	end

	local function archetypeOf(record: BusinessView): ArchetypeView?
		return catalog.get(record.archetype)
	end

	local function render(): ()
		local record = current
		if record == nil then
			title.Text = "Business"
			subtitle.Text = "no business synced yet"
			priceLabel.Text = "Price --"
			priceHint.Text = "place a business first"
			staffLabel.Text = "Staff -- / --"
			staffHint.Text = "no business synced yet"
			stockButton.Text = "Auto-stock: --"
			managerButton.Text = "Manager: --"
			qualityLabel.Text = "Quality Q--"
			qualityButton.Text = "Upgrade --"
			setEnabled(qualityButton, false)
			setEnabled(priceMinus, false)
			setEnabled(pricePlus, false)
			setEnabled(staffMinus, false)
			setEnabled(staffPlus, false)
			setEnabled(stockButton, false)
			setEnabled(managerButton, false)
			return
		end

		local archetype = archetypeOf(record)
		title.Text = if archetype ~= nil then archetype.name else record.archetype
		local windowText = if archetype ~= nil then archetype.window else "?"
		subtitle.Text = `{record.slabId} · trades {windowText} · streak {record.streak or 0}`

		if archetype ~= nil then
			local price = archetype.suggestedPrice * record.priceMult
			priceLabel.Text = `Price ${string.format("%.2f", price)}`
			priceHint.Text =
				`mult {string.format("%.2f", record.priceMult)} of suggested ${archetype.suggestedPrice}`
			staffLabel.Text = `Staff {record.staff} / {archetype.staffSlots}`
			setEnabled(staffPlus, record.staff < archetype.staffSlots)
		else
			priceLabel.Text = "Price --"
			priceHint.Text = "unknown archetype"
			staffLabel.Text = `Staff {record.staff}`
			setEnabled(staffPlus, false)
		end

		setEnabled(priceMinus, record.priceMult > MIN_MULT)
		setEnabled(pricePlus, record.priceMult < MAX_MULT)
		setEnabled(staffMinus, record.staff > 0)
		setEnabled(stockButton, true)
		setEnabled(managerButton, true)

		stockButton.Text = `Auto-stock: {if record.stockAuto then "ON" else "OFF"}`
		stockButton.BackgroundColor3 = if record.stockAuto then CANAL else SLATE

		managerButton.Text = `Manager: {if record.manager then "ON (+60/day)" else "OFF"}`
		managerButton.BackgroundColor3 = if record.manager then BRASS else PARCHMENT

		qualityLabel.Text = `Quality Q{record.quality}`
		if record.quality >= MAX_QUALITY then
			qualityButton.Text = "Max tier"
			setEnabled(qualityButton, false)
		else
			local nextTier = record.quality + 1
			qualityButton.Text =
				`Upgrade Q{nextTier} — ${format.compact(catalog.qualityCost(nextTier))}`
			setEnabled(qualityButton, true)
		end
	end

	local function setRecord(record: BusinessView): ()
		current = record
		render()
	end

	local function stepPrice(delta: number): ()
		local record = current
		if record == nil then
			return
		end
		local stepped = math.clamp(record.priceMult + delta, MIN_MULT, MAX_MULT)
		-- Snap to the 0.05 grid the server validates, so optimistic and authoritative agree.
		stepped = math.floor(stepped * 100 + 0.5) / 100
		if stepped == record.priceMult then
			return
		end
		setRecord({
			slabId = record.slabId,
			archetype = record.archetype,
			priceMult = stepped,
			stockAuto = record.stockAuto,
			quality = record.quality,
			staff = record.staff,
			manager = record.manager,
			streak = record.streak,
			decliningDays = record.decliningDays,
		})
		deps.onConfig(record.slabId, "priceMult", stepped)
	end

	local function toggleStock(): ()
		local record = current
		if record == nil then
			return
		end
		local desired = not record.stockAuto
		setRecord({
			slabId = record.slabId,
			archetype = record.archetype,
			priceMult = record.priceMult,
			stockAuto = desired,
			quality = record.quality,
			staff = record.staff,
			manager = record.manager,
			streak = record.streak,
			decliningDays = record.decliningDays,
		})
		deps.onConfig(record.slabId, "stockAuto", desired)
	end

	local function stepStaff(delta: number): ()
		local record = current
		if record == nil then
			return
		end
		local archetype = archetypeOf(record)
		local slots = if archetype ~= nil then archetype.staffSlots else record.staff
		local target = math.clamp(record.staff + delta, 0, slots)
		if target == record.staff then
			return
		end
		local action = if delta > 0 then "hire" else "fire"
		setRecord({
			slabId = record.slabId,
			archetype = record.archetype,
			priceMult = record.priceMult,
			stockAuto = record.stockAuto,
			quality = record.quality,
			staff = target,
			manager = record.manager,
			streak = record.streak,
			decliningDays = record.decliningDays,
		})
		deps.onStaff(record.slabId, action, 1)
	end

	local function toggleManager(): ()
		local record = current
		if record == nil then
			return
		end
		local desired = not record.manager
		setRecord({
			slabId = record.slabId,
			archetype = record.archetype,
			priceMult = record.priceMult,
			stockAuto = record.stockAuto,
			quality = record.quality,
			staff = record.staff,
			manager = desired,
			streak = record.streak,
			decliningDays = record.decliningDays,
		})
		deps.onStaff(record.slabId, "manager", if desired then 1 else 0)
	end

	local function buyQuality(): ()
		local record = current
		if record == nil or record.quality >= MAX_QUALITY then
			return
		end
		deps.onConfig(record.slabId, "quality", record.quality + 1)
	end

	priceMinus.Activated:Connect(function()
		stepPrice(-MULT_STEP)
	end)
	pricePlus.Activated:Connect(function()
		stepPrice(MULT_STEP)
	end)
	staffMinus.Activated:Connect(function()
		stepStaff(-1)
	end)
	staffPlus.Activated:Connect(function()
		stepStaff(1)
	end)
	stockButton.Activated:Connect(toggleStock)
	managerButton.Activated:Connect(toggleManager)
	qualityButton.Activated:Connect(buyQuality)

	local function closePanel(): ()
		scrim.Visible = false
		local onClose = deps.onClose
		if onClose ~= nil then
			onClose()
		end
	end

	closeButton.Activated:Connect(closePanel)
	scrim.Activated:Connect(closePanel)

	function api.open(record: BusinessView): ()
		setRecord(record)
		scrim.Visible = true
	end

	function api.close(): ()
		closePanel()
	end

	function api.isOpen(): boolean
		return scrim.Visible
	end

	function api.applyConfig(
		slabId: string,
		priceMult: number?,
		quality: number?,
		stockAuto: boolean?
	): ()
		local record = current
		if record == nil or record.slabId ~= slabId then
			return
		end
		setRecord({
			slabId = record.slabId,
			archetype = record.archetype,
			priceMult = priceMult or record.priceMult,
			stockAuto = if stockAuto == nil then record.stockAuto else stockAuto,
			quality = quality or record.quality,
			staff = record.staff,
			manager = record.manager,
			streak = record.streak,
			decliningDays = record.decliningDays,
		})
	end

	function api.applyStaff(slabId: string, staff: number?, manager: boolean?): ()
		local record = current
		if record == nil or record.slabId ~= slabId then
			return
		end
		setRecord({
			slabId = record.slabId,
			archetype = record.archetype,
			priceMult = record.priceMult,
			stockAuto = record.stockAuto,
			quality = record.quality,
			staff = staff or record.staff,
			manager = if manager == nil then record.manager else manager,
			streak = record.streak,
			decliningDays = record.decliningDays,
		})
	end

	render()

	return api
end

return ManagePanel
