--!strict
-- src/client/ui/SettingsPanel.luau
-- CORE-11 client half: the Settings screen (GAME_SPEC §8 "Screens: ... Settings").
--
-- Four mix sliders — Master / Music / SFX / UI — bound to the SoundGroups AudioSystem creates
-- server-side (src/server/systems/AudioSystem.luau: Master 0.9 with Music 0.55, SFX 0.8 and UI 0.7
-- nested under it, so Master scales the whole mix and the other three stay independent), plus the
-- camera readout CORE-09's orbit rig exposes.
--
-- WHY THE GROUPS ARE READ, NOT ASSUMED: SoundGroup instances under SoundService replicate like any
-- other instance under a service, so by the time the player's UI exists the four groups are already
-- there. This file still resolves them lazily and idempotently:
--   * findGroup(name) walks Master -> Music/SFX/UI (and tolerates all four sitting directly under
--     SoundService, which is the shape a hand-made Studio mix has),
--   * after GROUPS_WAIT_SECONDS without a group it creates a CLIENT MIRROR with the same name,
--     volume and nesting, warning once — so a slider always has something to move even if the
--     server's mix has not replicated (a Studio hot reload, a stripped-down test place).
-- A mirror is client-only, which is exactly what a volume change is: SoundGroup.Volume multiplies
-- locally, so the player hears their own mix and nobody else's.
--
-- PERSISTENCE — DOCUMENTED GAP, NOT FAKED: §5 has `settings = { music, sfx }` in the profile and
-- AudioSystem.applySettings turns it into group volumes, but NO settings remote exists yet
-- (grep of src/server + src/shared/Net.luau: CitySync / CityBuySlab* / BusinessPlace* / BusinessConfig*
-- / StaffRequest* / StaffReply / ManageOpen / CityLife / QACommand — nothing else). So today a mix
-- change lives for the session only and the panel says so in one 18 px line ("Applies instantly.
-- Saved per session."). The `onApply` dep is the one-line hook: when the server ships
-- `SettingsRequest(name, volume)` / `SettingsSync(settings)`, init.client.luau forwards onApply to
-- that remote and calls `refresh()` on the reply — nothing in this file changes.
--
-- VIEW ONLY: this panel never mutates game state and never talks to the server by itself. It writes
-- SoundGroup.Volume (a local mix property) and forwards the value through onApply.
--
-- STYLE / COSMETICS (LTY-29): the bottom section is a single "Cosmetics" row that opens the Cosmetics
-- screen (src/client/ui/CosmeticsPanel.luau, GAME_SPEC §10). This panel BUILDS that screen itself and
-- closes itself when the row is tapped, so the entry works with no bootstrap change: a cosmetics panel
-- is a MODE of the settings screen, not a second HUD button competing for the right-hand strip.
--
-- Mobile-first (§8 accessibility): 94% x 90% card (clamped 300x360 .. 520x720), every button and
-- slider hit area >= Theme.Touch (56 px), no text below Theme.Text.min (18 px), closed by one tap on
-- the scrim, the 56 px X, Escape or gamepad B. The entry point is its own 56 px HUD button in the
-- right-hand strip under the City Map minimap (CityMap owns y 208..390 there), so this file needs no
-- edit to Hud.luau to be reachable by touch.

local SoundService = game:GetService("SoundService")
local UserInputService = game:GetService("UserInputService")

local Theme = require(script.Parent.Theme)
-- LTY-29: the Cosmetics screen (see STYLE / COSMETICS above). Static require: it is a sibling
-- ModuleScript, so Rojo guarantees it exists and the types resolve without a dynamic require.
local CosmeticsPanel = require(script.Parent.CosmeticsPanel)

local colours = Theme.palette()
local text = Theme.Text
local space = Theme.Space
local radius = Theme.Radius
local TAP = Theme.Touch

-- ── TYPOGRAPHY (round-04) ────────────────────────────────────────────────────────────────────────
-- BuilderSans for every word, RobotoMono for every readout (the mix percentages and the camera's
-- stud/pitch figures), so a value swapping 55% -> 56% does not shift the whole row sideways.
local fonts = Theme.fonts
local FONT_LABEL = fonts.sans(Enum.FontWeight.Medium)
local FONT_HEADING = fonts.sans(Enum.FontWeight.SemiBold)
local FONT_STRONG = fonts.sans(Enum.FontWeight.Bold)
local FONT_NUMBER = fonts.mono(Enum.FontWeight.SemiBold)

local SCREEN_PADDING = 16
local HEADER_H = 88
local LABEL_H = 22
local ROW_H = LABEL_H + space.xs + TAP
local BAR_H = 22
local THUMB_SIZE = 28

-- LTY-30: the HUD entry button no longer hard-codes its slot. `Theme.hudLayout` owns the right-hand
-- column (Hud's clock chip -> CityMap's Map button + minimap -> this entry), so the three cannot
-- drift apart, the button sits inside the device safe area, and on a landscape phone — where the
-- minimap is dropped — it moves BESIDE the Map button instead of off the bottom of the screen.

-- Mirrors AudioSystem.NAMES / VOLUMES / nesting (server module, not requireable from a client).
local MIX: { string } = { "Master", "Music", "SFX", "UI" }
local DEFAULT_VOLUME: { [string]: number } = { Master = 0.9, Music = 0.55, SFX = 0.8, UI = 0.7 }
local PARENT_NAME: { [string]: string } = { Music = "Master", SFX = "Master", UI = "Master" }
-- How long the panel waits for the replicated groups before mirroring them locally.
local GROUPS_WAIT_SECONDS = 3
-- Button / arrow-key step for one slider nudge (10%).
local STEP = 0.1
-- Camera readout refresh while the panel is open (the rig only moves on input, so this is cheap).
local CAMERA_POLL_SECONDS = 0.4

export type CameraState = {
	distance: number,
	pitch: number,
	yaw: number,
}

export type Deps = {
	parent: Instance,
	-- Optional: the live orbit camera, for the readout + reset button (CORE-09).
	getCameraState: (() -> CameraState?)?,
	onResetCamera: (() -> ())?,
	-- Optional: forward a committed slider value somewhere durable (see PERSISTENCE above).
	onApply: ((name: string, volume: number) -> ())?,
}

export type PanelApi = {
	-- The 56 px HUD entry button (right strip, under the minimap).
	button: TextButton,
	-- The full-screen scrim (a TextButton: a tap on the backdrop closes the panel).
	frame: TextButton,
	open: () -> (),
	close: () -> (),
	toggle: () -> (),
	isOpen: () -> boolean,
	-- Re-read the live group volumes and repaint (call when a settings payload arrives).
	refresh: () -> (),
	-- LTY-29: the cosmetics screen built beside this one (its own scrim, opened by the STYLE row).
	cosmetics: CosmeticsPanel.PanelApi,
	getVolume: (name: string) -> number,
	setVolume: (name: string, value: number) -> number,
	-- "Master 0.90, Music 0.55, SFX 0.80, UI 0.70" — the one-line evidence a playtest can print.
	describe: () -> string,
}

-- ── Mix plumbing ─────────────────────────────────────────────────────────────────────────────

-- Volumes we asked for, so a mirror-less client (or a group that vanishes) still shows a value.
local requested: { [string]: number } = {}
local mirrored: { [string]: boolean } = {}
local waitUntil = os.clock() + GROUPS_WAIT_SECONDS

local function clampVolume(value: number): number
	if value ~= value then
		return 0
	end
	return math.clamp(value, 0, 1)
end

local function findGroup(name: string): SoundGroup?
	local parentName = PARENT_NAME[name]
	if parentName ~= nil then
		local parent = SoundService:FindFirstChild(parentName)
		if parent ~= nil and parent:IsA("SoundGroup") then
			local nested = parent:FindFirstChild(name)
			if nested ~= nil and nested:IsA("SoundGroup") then
				return nested
			end
		end
	end
	-- Also accept the flat shape (all four groups directly under SoundService).
	local top = SoundService:FindFirstChild(name)
	if top ~= nil and top:IsA("SoundGroup") then
		return top
	end
	return nil
end

--- Resolve the group for `name`, creating a client mirror once the replicated mix has had its
--- GROUPS_WAIT_SECONDS to arrive. Returns nil only when the engine refuses the instance.
local function ensureGroup(name: string): SoundGroup?
	local existing = findGroup(name)
	if existing ~= nil then
		return existing
	end
	if os.clock() < waitUntil then
		return nil
	end
	local parentName = PARENT_NAME[name]
	local container: Instance = SoundService
	if parentName ~= nil then
		local parent = ensureGroup(parentName)
		if parent == nil then
			return nil
		end
		container = parent
	end
	local ok, result = pcall(function(): SoundGroup
		local group = Instance.new("SoundGroup")
		group.Name = name
		group.Volume = requested[name] or DEFAULT_VOLUME[name] or 1
		group.Parent = container
		return group
	end)
	if not ok then
		return nil
	end
	if not mirrored[name] then
		mirrored[name] = true
		warn(`[settings] SoundGroup "{name}" did not replicate - using a client mirror`)
	end
	return result
end

local function readVolume(name: string): number
	local group = ensureGroup(name)
	if group ~= nil then
		return clampVolume(group.Volume)
	end
	local remembered = requested[name]
	if remembered ~= nil then
		return remembered
	end
	return DEFAULT_VOLUME[name] or 1
end

--- Write one group's volume and answer what the engine reports back (proves the write landed).
local function writeVolume(name: string, value: number): number
	local clamped = clampVolume(value)
	requested[name] = clamped
	local group = ensureGroup(name)
	if group ~= nil then
		group.Volume = clamped
		return clampVolume(group.Volume)
	end
	return clamped
end

--- "90%" — integer percent, no rounding surprises for 0.55 (it prints 55%).
local function percent(value: number): string
	return `{math.floor(clampVolume(value) * 100 + 0.5)}%`
end

--- "0.90" — the exact number a console log or a QA probe compares against.
local function hundredths(value: number): string
	return string.format("%.2f", clampVolume(value))
end

-- ── Instance helpers (same shapes ManagePanel/CityMap paint with) ────────────────────────────

local function round(parent: Instance, corner: number): UICorner
	local uiCorner = Instance.new("UICorner")
	uiCorner.CornerRadius = UDim.new(0, corner)
	uiCorner.Parent = parent
	return uiCorner
end

local function outline(
	parent: Instance,
	colour: Color3,
	thickness: number,
	transparency: number?
): ()
	local stroke = Instance.new("UIStroke")
	stroke.Color = colour
	stroke.Thickness = thickness
	stroke.Transparency = transparency or 0
	stroke.Parent = parent
end

local function pad(parent: Instance, amount: number): ()
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, amount)
	padding.PaddingBottom = UDim.new(0, amount)
	padding.PaddingLeft = UDim.new(0, amount)
	padding.PaddingRight = UDim.new(0, amount)
	padding.Parent = parent
end

local function stack(parent: Instance, name: string, gap: number): UIListLayout
	local layout = Instance.new("UIListLayout")
	layout.Name = name
	layout.FillDirection = Enum.FillDirection.Vertical
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Left
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, gap)
	layout.Parent = parent
	return layout
end

local function makeLabel(
	parent: Instance,
	name: string,
	value: string,
	textSize: number,
	colour: Color3,
	order: number,
	height: number
): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.Text = value
	label.TextSize = textSize
	label.TextColor3 = colour
	label.FontFace = FONT_LABEL
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.Size = UDim2.new(1, 0, 0, height)
	label.LayoutOrder = order
	label.Parent = parent
	return label
end

local function makeButton(
	parent: Instance,
	name: string,
	value: string,
	background: Color3,
	order: number,
	height: number,
	textColour: Color3?
): TextButton
	local button = Instance.new("TextButton")
	button.Name = name
	button.Text = value
	button.TextSize = text.body
	button.FontFace = FONT_STRONG
	button.TextColor3 = textColour or colours.ink
	button.BackgroundColor3 = background
	button.BorderSizePixel = 0
	button.AutoButtonColor = true
	button.Selectable = true
	button.Size = UDim2.new(1, 0, 0, height)
	button.LayoutOrder = order
	button.Parent = parent
	round(button, radius.card)
	return button
end

--- One grouped section card with a heading row; children stack vertically inside it.
local function makeSection(parent: Instance, name: string, order: number, heading: string): Frame
	local section = Instance.new("Frame")
	section.Name = name
	section.BackgroundColor3 = colours.cream:Lerp(colours.slate, 0.07)
	section.BorderSizePixel = 0
	section.Size = UDim2.fromScale(1, 0)
	section.AutomaticSize = Enum.AutomaticSize.Y
	section.LayoutOrder = order
	section.Parent = parent
	round(section, radius.card)
	outline(section, colours.slate, 1, 0.65)
	pad(section, space.md)
	stack(section, "Rows", space.sm)

	local title = makeLabel(section, "Heading", heading, text.chip, colours.slate, 0, 20)
	title.FontFace = FONT_HEADING
	return section
end

--- One mix slider row: label + live percentage, then [-] [bar] [+], all Theme.Touch tall.
type SliderRow = {
	root: Frame,
	label: TextLabel,
	value: TextLabel,
	fill: Frame,
	thumb: Frame,
	hit: TextButton,
	bar: Frame,
	minus: TextButton,
	plus: TextButton,
}

local SettingsPanel = {}

--- Build the (hidden) panel plus its HUD entry button into `deps.parent`.
function SettingsPanel.build(deps: Deps): PanelApi
	local api = {} :: PanelApi
	local viewport = Theme.viewportSize()
	local layout = Theme.hudLayout(viewport)
	-- LTY-29: build the cosmetics screen FIRST (it starts its own remote listener and the balloon
	-- follower immediately), so a player who never opens Settings still wears an owned balloon.
	-- ROUND-09: the built instance is handed straight back to the module registry, so the table this
	-- panel owns (`api.cosmetics`), the table the InputMap back-close binding watches and the table
	-- the QA relay opens are ONE screen. (build() claims it too; the explicit claim here makes the
	-- hand-off a line a reader can find at the owner's call site, and re-asserts the invariant if some
	-- future bootstrap builds another panel first.)
	local cosmetics = CosmeticsPanel.claim(CosmeticsPanel.build({ parent = deps.parent }))
	print(`[cosmetics] panel registered with the module registry (id={cosmetics.frame.Name})`)
	local rows: { [string]: SliderRow } = {}
	local dragging: string? = nil
	-- Volume a drag started from, so the release commits ONE settings change (and one log line).
	local pendingBefore: number? = nil

	-- ── HUD entry button (§8: >= 56 px, in the right strip under the minimap) ────────────────
	local entry = Instance.new("TextButton")
	entry.Name = "SettingsButton"
	entry.Text = "Settings"
	entry.TextSize = text.chip
	entry.FontFace = FONT_HEADING
	entry.TextColor3 = colours.cream
	entry.BackgroundColor3 = colours.slate
	entry.BorderSizePixel = 0
	entry.AutoButtonColor = true
	entry.Selectable = true
	entry.AnchorPoint = Vector2.new(1, 0)
	entry.Position = UDim2.new(1, -layout.entryFromRight, 0, layout.entryTop)
	entry.Size = UDim2.fromOffset(layout.entryWidth, TAP)
	-- The label scales inside its (viewport-sized) button and never drops under the 18 px floor.
	entry.TextScaled = true
	local entryTextLimit = Instance.new("UITextSizeConstraint")
	entryTextLimit.MinTextSize = text.min
	entryTextLimit.MaxTextSize = text.chip
	entryTextLimit.Parent = entry
	-- 7 = the same strip level as Hud's manage button and CityMap's Map button (Hud root is 5).
	entry.ZIndex = 7
	entry.Parent = deps.parent
	round(entry, radius.card)

	-- ── Scrim + card ────────────────────────────────────────────────────────────────────────
	local scrim = Instance.new("TextButton")
	scrim.Name = "SettingsScrim"
	scrim.Text = ""
	scrim.AutoButtonColor = false
	scrim.BackgroundColor3 = colours.ink
	scrim.BackgroundTransparency = 0.45
	scrim.BorderSizePixel = 0
	scrim.Size = UDim2.fromScale(1, 1)
	scrim.Visible = false
	scrim.ZIndex = 30
	scrim.Parent = deps.parent

	local card = Instance.new("Frame")
	card.Name = "SettingsCard"
	card.BackgroundColor3 = colours.cream
	card.BorderSizePixel = 0
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.5)
	-- LTY-30: explicit pixels from Theme.cardSize (94% x 90%, capped for a desktop and for this
	-- viewport). The MinSize floor is clamped to the computed card so it can never re-inflate the
	-- card off a short screen.
	local cardSize = Theme.cardSize(viewport, 520, 720)
	card.Size = UDim2.fromOffset(cardSize.width, cardSize.height)
	card.ZIndex = 31
	card.Parent = scrim
	round(card, radius.panel)
	outline(card, colours.slate, 2)

	local sizeLimit = Instance.new("UISizeConstraint")
	sizeLimit.MaxSize = Vector2.new(520, 720)
	sizeLimit.MinSize = Vector2.new(math.min(300, cardSize.width), math.min(360, cardSize.height))
	sizeLimit.Parent = card

	local header = Instance.new("Frame")
	header.Name = "Header"
	header.BackgroundTransparency = 1
	header.Size = UDim2.new(1, 0, 0, HEADER_H)
	header.ZIndex = 31
	header.Parent = card

	local titleLabel = Instance.new("TextLabel")
	titleLabel.Name = "Title"
	titleLabel.BackgroundTransparency = 1
	titleLabel.Text = "Settings"
	titleLabel.TextSize = text.heading
	titleLabel.FontFace = FONT_STRONG
	titleLabel.TextColor3 = colours.ink
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.Position = UDim2.fromOffset(SCREEN_PADDING, 8)
	titleLabel.Size = UDim2.new(1, -(TAP + SCREEN_PADDING * 2), 0, 32)
	titleLabel.ZIndex = 32
	titleLabel.Parent = header

	local subtitleLabel = Instance.new("TextLabel")
	subtitleLabel.Name = "Subtitle"
	subtitleLabel.BackgroundTransparency = 1
	subtitleLabel.Text = "Sound mix and camera"
	subtitleLabel.TextSize = text.chip
	subtitleLabel.FontFace = FONT_LABEL
	subtitleLabel.TextColor3 = colours.slate
	subtitleLabel.TextXAlignment = Enum.TextXAlignment.Left
	subtitleLabel.Position = UDim2.fromOffset(SCREEN_PADDING, 42)
	subtitleLabel.Size = UDim2.new(1, -(TAP + SCREEN_PADDING * 2), 0, 24)
	subtitleLabel.ZIndex = 32
	subtitleLabel.Parent = header

	local closeButton = Instance.new("TextButton")
	closeButton.Name = "Close"
	closeButton.Text = "X"
	closeButton.TextSize = text.body
	closeButton.FontFace = FONT_STRONG
	closeButton.TextColor3 = colours.cream
	closeButton.BackgroundColor3 = colours.brick
	closeButton.BorderSizePixel = 0
	closeButton.AutoButtonColor = true
	closeButton.Selectable = true
	closeButton.AnchorPoint = Vector2.new(1, 0)
	closeButton.Position = UDim2.new(1, -SCREEN_PADDING, 0, 8)
	closeButton.Size = UDim2.fromOffset(TAP, TAP)
	closeButton.ZIndex = 32
	closeButton.Parent = header
	round(closeButton, radius.card)

	local body = Instance.new("ScrollingFrame")
	body.Name = "Body"
	body.BackgroundTransparency = 1
	body.BorderSizePixel = 0
	body.Position = UDim2.fromOffset(0, HEADER_H)
	body.Size = UDim2.new(1, 0, 1, -HEADER_H)
	body.CanvasSize = UDim2.new(0, 0, 0, 0)
	body.AutomaticCanvasSize = Enum.AutomaticSize.Y
	body.ScrollBarThickness = 6
	body.ScrollBarImageColor3 = colours.brass
	body.ScrollingDirection = Enum.ScrollingDirection.Y
	body.ZIndex = 31
	body.Parent = card

	local bodyPadding = Instance.new("UIPadding")
	bodyPadding.PaddingTop = UDim.new(0, space.sm)
	bodyPadding.PaddingBottom = UDim.new(0, space.md)
	bodyPadding.PaddingLeft = UDim.new(0, space.lg)
	bodyPadding.PaddingRight = UDim.new(0, space.lg)
	bodyPadding.Parent = body
	stack(body, "Sections", space.sm)

	-- ── MIX ─────────────────────────────────────────────────────────────────────────────────
	local mixSection = makeSection(body, "MixSection", 1, "SOUND MIX")

	for index, name in MIX do
		local row = Instance.new("Frame")
		row.Name = `{name}Row`
		row.BackgroundTransparency = 1
		row.BorderSizePixel = 0
		row.Size = UDim2.new(1, 0, 0, ROW_H)
		row.LayoutOrder = index
		row.Parent = mixSection

		local label = makeLabel(row, "Name", name, text.body, colours.ink, 0, LABEL_H)
		label.FontFace = FONT_HEADING
		label.Size = UDim2.new(0.5, 0, 0, LABEL_H)
		label.Position = UDim2.fromOffset(0, 0)

		local valueLabel = makeLabel(row, "Value", "0%", text.body, colours.ink, 0, LABEL_H)
		valueLabel.FontFace = FONT_NUMBER
		valueLabel.TextXAlignment = Enum.TextXAlignment.Right
		valueLabel.AnchorPoint = Vector2.new(1, 0)
		valueLabel.Position = UDim2.fromScale(1, 0)
		valueLabel.Size = UDim2.fromOffset(96, LABEL_H)

		-- Track: [-] [bar] [+], one Theme.Touch tall row so a thumb can hit any part of it.
		local track = Instance.new("Frame")
		track.Name = "Track"
		track.BackgroundTransparency = 1
		track.BorderSizePixel = 0
		track.Position = UDim2.fromOffset(0, LABEL_H + space.sm)
		track.Size = UDim2.new(1, 0, 0, TAP)
		track.Parent = row

		local minus = makeButton(track, "Down", "-", colours.slate, 0, TAP, colours.cream)
		minus.Size = UDim2.fromOffset(TAP, TAP)

		local plus = makeButton(track, "Up", "+", colours.brass, 0, TAP)
		plus.AnchorPoint = Vector2.new(1, 0)
		plus.Position = UDim2.fromScale(1, 0)
		plus.Size = UDim2.fromOffset(TAP, TAP)

		local bar = Instance.new("Frame")
		bar.Name = "Bar"
		bar.BackgroundColor3 = colours.slate
		bar.BackgroundTransparency = 0.25
		bar.BorderSizePixel = 0
		bar.AnchorPoint = Vector2.new(0, 0.5)
		bar.Position = UDim2.new(0, TAP + space.sm, 0.5, 0)
		bar.Size = UDim2.new(1, -((TAP + space.sm) * 2), 0, BAR_H)
		bar.Parent = track
		round(bar, radius.pill)

		-- Rail: the bar inset by half a thumb on each side, so the fill and the thumb can never
		-- spill past the track ends (a thumb at 100% would otherwise stick out by 14 px).
		local rail = Instance.new("Frame")
		rail.Name = "Rail"
		rail.BackgroundTransparency = 1
		rail.BorderSizePixel = 0
		rail.Position = UDim2.fromOffset(THUMB_SIZE / 2, 0)
		rail.Size = UDim2.new(1, -THUMB_SIZE, 1, 0)
		rail.Parent = bar

		local fill = Instance.new("Frame")
		fill.Name = "Fill"
		fill.BackgroundColor3 = colours.brass
		fill.BorderSizePixel = 0
		fill.Size = UDim2.fromScale(0.5, 1)
		fill.Parent = rail
		round(fill, radius.pill)

		local thumb = Instance.new("Frame")
		thumb.Name = "Thumb"
		thumb.BackgroundColor3 = colours.cream
		thumb.BorderSizePixel = 0
		thumb.AnchorPoint = Vector2.new(0.5, 0.5)
		thumb.Position = UDim2.fromScale(0.5, 0.5)
		thumb.Size = UDim2.fromOffset(THUMB_SIZE, THUMB_SIZE)
		thumb.Parent = rail
		round(thumb, radius.pill)
		outline(thumb, colours.ink, 2)

		-- The selectable surface: 56 px tall over the bar, so touch, mouse and the gamepad
		-- selection box all land on the same control.
		local hit = Instance.new("TextButton")
		hit.Name = "SliderHit"
		hit.Text = ""
		hit.AutoButtonColor = false
		hit.BackgroundTransparency = 1
		hit.Selectable = true
		hit.Position = UDim2.fromOffset(TAP + space.sm, 0)
		hit.Size = UDim2.new(1, -((TAP + space.sm) * 2), 0, TAP)
		hit.Parent = track

		rows[name] = {
			root = row,
			label = label,
			value = valueLabel,
			fill = fill,
			thumb = thumb,
			hit = hit,
			bar = bar,
			minus = minus,
			plus = plus,
		}
	end

	-- Footer row: the honest persistence note (§5 settings exist server-side, but no settings remote
	-- does yet — see the header) beside the 56 px reset.
	local mixFooter = Instance.new("Frame")
	mixFooter.Name = "Footer"
	mixFooter.BackgroundTransparency = 1
	mixFooter.BorderSizePixel = 0
	mixFooter.Size = UDim2.new(1, 0, 0, TAP)
	mixFooter.LayoutOrder = 99
	mixFooter.Parent = mixSection

	local mixNote = makeLabel(
		mixFooter,
		"Note",
		"Applies instantly. Saved per session.",
		text.chip,
		colours.slate,
		0,
		TAP
	)
	mixNote.Size = UDim2.new(1, -108, 1, 0)
	mixNote.TextWrapped = true

	local resetMixButton = makeButton(mixFooter, "ResetMix", "Reset", colours.cream, 0, TAP)
	resetMixButton.FontFace = FONT_STRONG
	resetMixButton.AnchorPoint = Vector2.new(1, 0)
	resetMixButton.Position = UDim2.fromScale(1, 0)
	resetMixButton.Size = UDim2.fromOffset(100, TAP)
	outline(resetMixButton, colours.slate, 2)

	-- ── CAMERA (CORE-09 readout) ────────────────────────────────────────────────────────────
	local cameraSection = makeSection(body, "CameraSection", 2, "CAMERA")

	local cameraRow = Instance.new("Frame")
	cameraRow.Name = "CameraRow"
	cameraRow.BackgroundTransparency = 1
	cameraRow.BorderSizePixel = 0
	cameraRow.Size = UDim2.new(1, 0, 0, TAP)
	cameraRow.LayoutOrder = 1
	cameraRow.Parent = cameraSection

	local cameraLabel =
		makeLabel(cameraRow, "Camera", "orbit camera", text.body, colours.ink, 0, TAP)
	cameraLabel.FontFace = FONT_NUMBER
	cameraLabel.Size = UDim2.new(1, -108, 1, 0)

	local cameraDetail = makeLabel(
		cameraSection,
		"CameraDetail",
		"Drag to orbit. Wheel/pinch zooms 15-160, pitch 20-75.",
		text.chip,
		colours.slate,
		2,
		44
	)
	cameraDetail.TextWrapped = true
	cameraDetail.TextYAlignment = Enum.TextYAlignment.Top

	local resetCameraButton: TextButton? = nil
	if deps.onResetCamera ~= nil then
		local button = makeButton(cameraRow, "ResetCamera", "Reset", colours.cream, 0, TAP)
		button.FontFace = FONT_STRONG
		button.AnchorPoint = Vector2.new(1, 0)
		button.Position = UDim2.fromScale(1, 0)
		button.Size = UDim2.fromOffset(100, TAP)
		outline(button, colours.slate, 2)
		resetCameraButton = button
	end

	-- ── STYLE (LTY-29: the cosmetics entry) ─────────────────────────────────────────────────
	-- A SECTION with one 56 px row: the catalog itself lives on the Cosmetics screen (seven items
	-- across two skin families, rooftop, plates, fences, follower and the neon editor); settings only
	-- owns the door to it.
	local styleSection = makeSection(body, "StyleSection", 3, "STYLE")

	local cosmeticsRow = makeButton(styleSection, "Cosmetics", "Cosmetics", colours.brass, 1, TAP)
	cosmeticsRow.FontFace = FONT_STRONG

	local cosmeticsDetail = makeLabel(
		styleSection,
		"CosmeticsDetail",
		"Skin families, rooftop props, name plates, fences, your balloon.",
		text.chip,
		colours.slate,
		2,
		40
	)
	cosmeticsDetail.TextWrapped = true
	cosmeticsDetail.TextYAlignment = Enum.TextYAlignment.Top

	-- ── Paint ───────────────────────────────────────────────────────────────────────────────
	local function paintRow(name: string): ()
		local row = rows[name]
		if row == nil then
			return
		end
		local volume = readVolume(name)
		row.value.Text = percent(volume)
		row.fill.Size = UDim2.fromScale(math.max(volume, 0.02), 1)
		row.thumb.Position = UDim2.fromScale(volume, 0.5)
		-- Below 1% reads as off: say so instead of a bare 0% that looks broken.
		if volume <= 0.005 then
			row.value.TextColor3 = colours.slate
		else
			row.value.TextColor3 = colours.ink
		end
	end

	local function paintCamera(): ()
		local getState = deps.getCameraState
		if getState == nil then
			return
		end
		local state = getState()
		if state == nil then
			return
		end
		cameraLabel.Text =
			`{math.floor(state.distance)} studs - pitch {math.floor(state.pitch)} deg`
	end

	local function paintAll(): ()
		for _, name in MIX do
			paintRow(name)
		end
		paintCamera()
	end

	-- ── Interaction ─────────────────────────────────────────────────────────────────────────
	--- Bar geometry -> 0..1 value. The fill and the thumb live on the rail (the bar inset by half a
	--- thumb), so the mapping uses the rail too: 0% lands on the thumb's left edge, 100% on its right.
	local function valueFromX(screenX: number, bar: Frame): number
		local half = THUMB_SIZE / 2
		local origin = bar.AbsolutePosition.X + half
		local width = math.max(bar.AbsoluteSize.X - THUMB_SIZE, 1)
		return clampVolume((screenX - origin) / width)
	end

	local function commit(name: string, before: number): ()
		local after = readVolume(name)
		if math.abs(after - before) < 1e-4 then
			return
		end
		-- One line per committed change: `after` is read back off the SoundGroup, so the line proves
		-- the write landed instead of echoing the number we asked for.
		print(`[settings] {name} {hundredths(before)} -> {hundredths(after)} (group readback)`)
		local onApply = deps.onApply
		if onApply ~= nil then
			onApply(name, after)
		end
	end

	local function nudge(name: string, delta: number): ()
		local before = readVolume(name)
		writeVolume(name, before + delta)
		paintRow(name)
		commit(name, before)
	end

	for name, row in rows do
		row.minus.Activated:Connect(function()
			nudge(name, -STEP)
		end)
		row.plus.Activated:Connect(function()
			nudge(name, STEP)
		end)

		-- Press anywhere on the bar to jump there (and start a drag).
		row.hit.InputBegan:Connect(function(input: InputObject)
			local kind = input.UserInputType
			if kind ~= Enum.UserInputType.Touch and kind ~= Enum.UserInputType.MouseButton1 then
				return
			end
			dragging = name
			local before = readVolume(name)
			writeVolume(name, valueFromX(input.Position.X, row.bar))
			paintRow(name)
			pendingBefore = before
		end)

		-- Keyboard / gamepad: arrows on the focused slider, 10% a press.
		row.hit.InputBegan:Connect(function(input: InputObject)
			if
				input.UserInputType ~= Enum.UserInputType.Keyboard
				and string.sub(input.UserInputType.Name, 1, 7) ~= "Gamepad"
			then
				return
			end
			local key = input.KeyCode
			if key == Enum.KeyCode.Left or key == Enum.KeyCode.DPadLeft then
				nudge(name, -STEP)
			elseif key == Enum.KeyCode.Right or key == Enum.KeyCode.DPadRight then
				nudge(name, STEP)
			end
		end)
	end

	-- Drag preview: the thumb follows the finger, the commit (and the log line) happens on release,
	-- so a drag is one settings change, not sixty.
	local function onDragChanged(input: InputObject)
		local name = dragging
		if name == nil then
			return
		end
		local row = rows[name]
		if row == nil then
			return
		end
		local kind = input.UserInputType
		if kind ~= Enum.UserInputType.Touch and kind ~= Enum.UserInputType.MouseMovement then
			return
		end
		writeVolume(name, valueFromX(input.Position.X, row.bar))
		paintRow(name)
	end

	local function onDragEnded(input: InputObject)
		local name = dragging
		if name == nil then
			return
		end
		local kind = input.UserInputType
		if kind ~= Enum.UserInputType.Touch and kind ~= Enum.UserInputType.MouseButton1 then
			return
		end
		dragging = nil
		local before = pendingBefore
		pendingBefore = nil
		if before == nil then
			return
		end
		commit(name, before)
	end

	UserInputService.InputChanged:Connect(onDragChanged)
	UserInputService.InputEnded:Connect(onDragEnded)

	resetMixButton.Activated:Connect(function()
		for _, name in MIX do
			local before = readVolume(name)
			writeVolume(name, DEFAULT_VOLUME[name] or 1)
			paintRow(name)
			commit(name, before)
		end
	end)

	if resetCameraButton ~= nil then
		resetCameraButton.Activated:Connect(function()
			local resetCamera = deps.onResetCamera
			if resetCamera ~= nil then
				resetCamera()
				paintCamera()
			end
		end)
	end

	-- ── Open / close (§8: one Back gesture) ─────────────────────────────────────────────────
	local function closePanel(): ()
		-- A drag in flight is still a decision the player made: log the change before hiding.
		local name = dragging
		local before = pendingBefore
		if name ~= nil and before ~= nil then
			commit(name, before)
		end
		dragging = nil
		pendingBefore = nil
		scrim.Visible = false
		paintCamera()
	end

	entry.Activated:Connect(function()
		api.toggle()
	end)
	closeButton.Activated:Connect(closePanel)
	scrim.Activated:Connect(closePanel)
	cosmeticsRow.Activated:Connect(function()
		closePanel()
		cosmetics.open()
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed or not scrim.Visible then
			return
		end
		local back = (input.UserInputType == Enum.UserInputType.Keyboard)
			and input.KeyCode == Enum.KeyCode.Escape
		local padBack = string.sub(input.UserInputType.Name, 1, 7) == "Gamepad"
			and input.KeyCode == Enum.KeyCode.ButtonB
		if back or padBack then
			closePanel()
		end
	end)

	-- The camera readout only moves when the player moves it: refresh it while the panel is open.
	task.spawn(function()
		while scrim.Parent ~= nil do
			if scrim.Visible then
				paintCamera()
			end
			task.wait(CAMERA_POLL_SECONDS)
		end
	end)

	function api.open(): ()
		dragging = nil
		pendingBefore = nil
		paintAll()
		scrim.Visible = true
		-- Capture aid (round-07): geometry + a fits assertion, same contract as the manage panel.
		task.defer(function()
			if not scrim.Visible then
				return
			end
			local size = card.AbsoluteSize
			local cam = workspace.CurrentCamera
			local vp = cam and cam.ViewportSize
			-- ROUND-07: the fits verdict is the ONE shared rule (Theme.cardFits), same as the manage
			-- panel's capture line. An unmeasured viewport prints fits=false on purpose.
			local viewportNow = if vp ~= nil then { width = vp.X, height = vp.Y } else nil
			local fits = Theme.cardFits(size.X, size.Y, viewportNow)
			print(
				`[settings] capture-ready - card {math.floor(size.X)}x{math.floor(size.Y)} px, `
					.. `fits={tostring(fits)} (viewport {vp and math.floor(vp.X) or 0}x{vp and math.floor(
						vp.Y
					) or 0})`
			)
		end)
	end

	function api.close(): ()
		closePanel()
	end

	function api.toggle(): ()
		if scrim.Visible then
			closePanel()
		else
			api.open()
		end
	end

	function api.isOpen(): boolean
		return scrim.Visible
	end

	function api.refresh(): ()
		paintAll()
	end

	function api.getVolume(name: string): number
		return readVolume(name)
	end

	function api.setVolume(name: string, value: number): number
		local before = readVolume(name)
		local after = writeVolume(name, value)
		paintRow(name)
		commit(name, before)
		return after
	end

	function api.describe(): string
		local parts: { string } = {}
		for _, name in MIX do
			table.insert(parts, `{name} {hundredths(readVolume(name))}`)
		end
		return table.concat(parts, ", ")
	end

	api.button = entry
	api.frame = scrim
	api.cosmetics = cosmetics

	paintAll()

	return api
end

SettingsPanel.DEFAULTS = DEFAULT_VOLUME
SettingsPanel.MIX = MIX
SettingsPanel.STEP = STEP

return SettingsPanel
