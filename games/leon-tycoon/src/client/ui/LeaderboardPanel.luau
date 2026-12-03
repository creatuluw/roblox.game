--!strict
-- src/client/ui/LeaderboardPanel.luau
-- The read-only LEADERBOARDS section of the City Map screen (GAME_SPEC §8, §11; ADR-015, LTY-20).
--
-- Two boards, both descending, both fed by the SERVER's snapshot of the OrderedDataStore boards
-- (ReplicatedStorage.Remotes.LeaderboardSync, protocol in src/server/systems/LeaderboardSystem.luau):
--   * BUSINESS COUNT      — businesses owned;
--   * PORTFOLIO AVG (7d)  — trailing-7-settlement net per business, x100 integers, minimum two
--                           businesses (a single-business player is absent by design).
--
-- There is nothing to do on the client but paint: every rank, label, total and highlight flag is
-- decided in src/shared/LeaderboardLogic.luau (headless-tested) and shipped in the payload. Values
-- are re-validated here anyway, so a malformed or truncated payload degrades to fewer rows instead
-- of a Lua error in the middle of a screen.
--
-- Traffic: the remote fires on join and on every settlement write — never per frame. `apply` is also
-- the seam a spec/QA harness can call with a hand-built snapshot to repaint without a server.
--
-- Placement: the panel overlays the map board (its parent is the map's body slot) and is opened by
-- the "Boards" chip the caller puts in the screen header, so one screen owns two read-only views
-- without a second navigation layer. The local player's row is banded in brass AND tagged "YOU",
-- never colour alone (§8). Mobile-first: 2 columns, 18 px text floor, the list scrolls.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = ReplicatedStorage:WaitForChild("Game")
local LeaderboardLogic = require(Game:WaitForChild("LeaderboardLogic"))
local Net = require(Game:WaitForChild("Net"))
local Theme = require(script.Parent.Theme)

local colours = Theme.palette()
local text = Theme.Text
local space = Theme.Space
local radius = Theme.Radius
local TAP = Theme.Touch

-- Round-05 typography: the same one-swap font tokens every other panel reads (Theme.fonts, BuilderSans
-- for words / RobotoMono for numbers). The round-04 build left this panel on the legacy `Enum.Font`
-- families (GothamMedium/GothamBold), so the boards rendered in a different typeface than the map,
-- the manage panel and the HUD around them. Names/headings/captions are words -> sans; ranks, values
-- and the "YOU #n OF m" footer are numbers -> mono.
local fonts = Theme.fonts
local FONT_LABEL = fonts.sans(Enum.FontWeight.Medium)
local FONT_STRONG = fonts.sans(Enum.FontWeight.Bold)
local FONT_NUMBER = fonts.mono(Enum.FontWeight.SemiBold)
local FONT_NUMBER_STRONG = fonts.mono(Enum.FontWeight.Bold)

-- ── Layout ──────────────────────────────────────────────────────────────────────────────────────

local PANEL_Z = 30
local HEADER_H = 44
local FOOTER_H = 30
local COLUMN_GAP = 8
local ROW_H = 26
local ROW_RANK_W = 30
local ROW_VALUE_W = 58

export type Deps = {
	-- Where the overlay goes (the map card's board slot).
	parent: Instance,
	-- Where the "Boards" chip goes (the map card's header).
	chipParent: Instance,
	-- Set when the caller already holds the remote (defaults to LeaderboardSync).
	remote: RemoteEvent?,
}

export type PanelApi = {
	frame: Frame,
	chip: TextButton,
	open: () -> (),
	close: () -> (),
	toggle: () -> (),
	isOpen: () -> boolean,
	-- Repaint from the last applied snapshot.
	refresh: () -> (),
	-- Decode + store + repaint one payload (the remote handler, callable by QA).
	apply: (payload: unknown) -> boolean,
	-- The snapshot currently rendered (nil before the first payload).
	snapshot: () -> LeaderboardLogic.Snapshot?,
	--- QA hook (round-08): open through the Boards chip's own toggle and return the evidence line the
	--- `Leaderboards.open` client relay prints (which board, how many rows, which day).
	qaOpen: () -> string,
}

-- ── Payload decoding ───────────────────────────────────────────────────────────────────────────

local function asNumber(value: unknown, fallback: number): number
	if type(value) ~= "number" then
		return fallback
	end
	local number = value :: number
	if number ~= number or number == math.huge or number == -math.huge then
		return fallback
	end
	return number
end

local function asInt(value: unknown, fallback: number): number
	return math.floor(asNumber(value, fallback))
end

local function decodeRow(value: unknown): LeaderboardLogic.Row?
	if type(value) ~= "table" then
		return nil
	end
	local raw = value :: { [string]: unknown }
	local rank = asInt(raw.rank, 0)
	local userId = asInt(raw.userId, 0)
	local name = raw.name
	local label = raw.label
	if rank < 1 or userId == 0 or type(name) ~= "string" or type(label) ~= "string" then
		return nil
	end
	return {
		rank = rank,
		userId = userId,
		name = name :: string,
		businesses = asInt(raw.businesses, 0),
		value = asNumber(raw.value, 0),
		label = label :: string,
		isLocal = raw.isLocal == true,
	}
end

local function decodeBoard(
	value: unknown,
	kind: LeaderboardLogic.BoardKind
): LeaderboardLogic.Board?
	if type(value) ~= "table" then
		return nil
	end
	local raw = value :: { [string]: unknown }
	local rows: { LeaderboardLogic.Row } = {}
	local source = raw.rows
	if type(source) == "table" then
		for _, item in source :: { unknown } do
			local row = decodeRow(item)
			if row ~= nil and #rows < LeaderboardLogic.TOP_N then
				table.insert(rows, row)
			end
		end
	end
	local localRank = raw.localRank
	local localValue = raw.localValue
	return {
		kind = kind,
		header = if type(raw.header) == "string"
			then raw.header :: string
			else LeaderboardLogic.header(kind),
		rows = rows,
		total = asInt(raw.total, #rows),
		localRank = if type(localRank) == "number" then asInt(localRank, 0) else nil,
		localValue = if type(localValue) == "number" then asNumber(localValue, 0) else nil,
		sample = raw.sample == true,
	}
end

--- Validate one replicated snapshot. Unknown/garbage fields are dropped, never trusted.
function decodeSnapshot(payload: unknown): LeaderboardLogic.Snapshot?
	if type(payload) ~= "table" then
		return nil
	end
	local raw = payload :: { [string]: unknown }
	local count = decodeBoard(raw.count, "count")
	local avg = decodeBoard(raw.avg, "avg")
	if count == nil or avg == nil then
		return nil
	end
	return {
		revision = asInt(raw.revision, 0),
		day = asInt(raw.day, 0),
		studioPreview = raw.studioPreview == true,
		count = count,
		avg = avg,
	}
end

-- ── Instance helpers ──────────────────────────────────────────────────────────────────────────

local function label(
	parent: Instance,
	name: string,
	contents: string,
	size: number,
	colour: Color3
): TextLabel
	local element = Instance.new("TextLabel")
	element.Name = name
	element.BackgroundTransparency = 1
	element.BorderSizePixel = 0
	element.Text = contents
	element.TextSize = size
	element.TextColor3 = colour
	element.FontFace = FONT_LABEL
	element.TextXAlignment = Enum.TextXAlignment.Left
	element.TextYAlignment = Enum.TextYAlignment.Center
	element.Parent = parent
	return element
end

local function round(parent: Instance, corner: number): UICorner
	local corner01 = Instance.new("UICorner")
	corner01.CornerRadius = UDim.new(0, corner)
	corner01.Parent = parent
	return corner01
end

local function outline(parent: Instance, colour: Color3, thickness: number): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.Color = colour
	stroke.Thickness = thickness
	stroke.Parent = parent
	return stroke
end

-- ── Build ─────────────────────────────────────────────────────────────────────────────────────

type Column = {
	root: Frame,
	title: TextLabel,
	list: ScrollingFrame,
	footer: TextLabel,
	rows: { TextButton },
}

local LeaderboardPanel = {}

--- The panel currently built in this client, set by build(). The QA relay (src/client/init.client.luau)
--- resolves it here because CityMap owns the only instance and the relay has no other handle.
LeaderboardPanel.current = nil :: PanelApi?

--- Build the overlay + its toggle chip. The overlay starts hidden.
function LeaderboardPanel.build(deps: Deps): PanelApi
	local current: LeaderboardLogic.Snapshot? = nil

	-- ── Toggle chip ("Boards") in the caller's header ──────────────────────────────────────────
	local chip = Instance.new("TextButton")
	chip.Name = "BoardsChip"
	chip.Text = "Boards"
	chip.TextSize = text.chip
	chip.FontFace = FONT_STRONG
	chip.TextColor3 = colours.ink
	chip.BackgroundColor3 = colours.brass
	chip.BorderSizePixel = 0
	chip.AutoButtonColor = true
	chip.Selectable = true
	chip.Size = UDim2.fromOffset(96, TAP - 8)
	chip.ZIndex = 31
	chip.Parent = deps.chipParent
	round(chip, radius.chip)

	-- ── Overlay ────────────────────────────────────────────────────────────────────────────────
	local frame = Instance.new("Frame")
	frame.Name = "LeaderboardPanel"
	frame.BackgroundColor3 = colours.cream:Lerp(colours.slate, 0.08)
	frame.BorderSizePixel = 0
	frame.Size = UDim2.fromScale(1, 1)
	frame.Active = true -- the overlay swallows taps meant for the map tiles underneath
	frame.Visible = false
	frame.ZIndex = PANEL_Z
	frame.Parent = deps.parent
	round(frame, radius.card)
	outline(frame, colours.slate, 2)

	local heading = label(frame, "Title", "LEADERBOARDS", text.heading, colours.ink)
	heading.FontFace = FONT_STRONG
	heading.Position = UDim2.fromOffset(space.md, 0)
	heading.Size = UDim2.new(1, -space.md * 2 - 70, 0, HEADER_H)

	local studioTag = label(frame, "StudioTag", "", text.chip, colours.brass)
	studioTag.FontFace = FONT_STRONG
	studioTag.TextXAlignment = Enum.TextXAlignment.Right
	studioTag.AnchorPoint = Vector2.new(1, 0)
	studioTag.Position = UDim2.new(1, -space.md, 0, 0)
	studioTag.Size = UDim2.fromOffset(200, HEADER_H)
	studioTag.Visible = false

	local function buildColumn(index: number, kind: LeaderboardLogic.BoardKind): Column
		local root = Instance.new("Frame")
		root.Name = if kind == "count" then "CountColumn" else "AvgColumn"
		root.BackgroundColor3 = colours.slate:Lerp(colours.cream, 0.86)
		root.BorderSizePixel = 0
		root.Position = UDim2.new(
			0.5 * (index - 1),
			if index == 1 then space.md else COLUMN_GAP / 2,
			0,
			HEADER_H
		)
		root.Size =
			UDim2.new(0.5, -(space.md + COLUMN_GAP / 2), 1, -(HEADER_H + FOOTER_H + space.md))
		root.ZIndex = PANEL_Z + 1
		root.Parent = frame
		round(root, radius.chip)
		outline(root, colours.slate, 1)

		local title = label(root, "Header", LeaderboardLogic.header(kind), text.chip, colours.ink)
		title.FontFace = FONT_STRONG
		title.Position = UDim2.fromOffset(space.sm, 2)
		title.Size = UDim2.new(1, -space.sm * 2, 0, 22)
		title.ZIndex = PANEL_Z + 2

		local list = Instance.new("ScrollingFrame")
		list.Name = "Rows"
		list.BackgroundTransparency = 1
		list.BorderSizePixel = 0
		list.Position = UDim2.fromOffset(space.sm, 26)
		list.Size = UDim2.new(1, -space.sm * 2, 1, -(26 + 24))
		list.CanvasSize = UDim2.new()
		list.AutomaticCanvasSize = Enum.AutomaticSize.Y
		list.ScrollBarThickness = 4
		list.ScrollBarImageColor3 = colours.brass
		list.ZIndex = PANEL_Z + 2
		list.Parent = root

		local listLayout = Instance.new("UIListLayout")
		listLayout.FillDirection = Enum.FillDirection.Vertical
		listLayout.SortOrder = Enum.SortOrder.LayoutOrder
		listLayout.Padding = UDim.new(0, 1)
		listLayout.Parent = list

		local footer = label(root, "Footer", "", text.chip - 0, colours.slate)
		footer.FontFace = FONT_NUMBER
		footer.AnchorPoint = Vector2.new(0, 1)
		footer.Position = UDim2.new(0, space.sm, 1, -2)
		footer.Size = UDim2.new(1, -space.sm * 2, 0, 22)
		-- Round-04: the caption must never TRAILING-TRUNCATE. "YOU #1 OF 12" at 18 px was cut to
		-- "YOU #1 OF 1" in the round-03b screenshot and read as a wrong denominator; shrink to fit
		-- instead of clipping (the divisor is the last glyph, so it is the first thing lost).
		footer.TextTruncate = Enum.TextTruncate.None
		footer.TextScaled = true
		local footerLimit = Instance.new("UITextSizeConstraint")
		footerLimit.MaxTextSize = text.chip
		footerLimit.MinTextSize = 12
		footerLimit.Parent = footer
		footer.ZIndex = PANEL_Z + 2

		return { root = root, title = title, list = list, footer = footer, rows = {} }
	end

	local countColumn = buildColumn(1, "count")
	local avgColumn = buildColumn(2, "avg")

	local hint = label(
		frame,
		"Hint",
		"Read-only - boards are rewritten by the server at every 06:00 settlement",
		text.chip,
		colours.slate
	)
	hint.AnchorPoint = Vector2.new(0, 1)
	hint.Position = UDim2.new(0, space.md, 1, -4)
	hint.Size = UDim2.new(1, -space.md * 2, 0, FOOTER_H - 6)
	hint.TextTruncate = Enum.TextTruncate.AtEnd
	hint.ZIndex = PANEL_Z + 1

	-- ── Row painting ──────────────────────────────────────────────────────────────────────────

	local function rowButton(column: Column, index: number): TextButton
		local existing: TextButton? = column.rows[index]
		if existing ~= nil then
			return existing
		end
		local row = Instance.new("TextButton")
		row.Name = `Row{index}`
		row.Text = ""
		row.AutoButtonColor = false
		row.Selectable = false
		row.BorderSizePixel = 0
		row.BackgroundColor3 = colours.cream
		row.LayoutOrder = index
		row.Size = UDim2.new(1, 0, 0, ROW_H)
		row.ZIndex = PANEL_Z + 2
		row.Parent = column.list
		round(row, 4)

		local rank = label(row, "Rank", "", text.chip, colours.slate)
		rank.FontFace = FONT_NUMBER_STRONG
		rank.Position = UDim2.fromOffset(space.xs, 0)
		rank.Size = UDim2.fromOffset(ROW_RANK_W, ROW_H)
		rank.ZIndex = PANEL_Z + 3

		local name = label(row, "Name", "", text.chip, colours.ink)
		name.Position = UDim2.fromOffset(space.xs + ROW_RANK_W, 0)
		name.Size = UDim2.new(1, -(space.xs * 2 + ROW_RANK_W + ROW_VALUE_W), 0, ROW_H)
		name.TextTruncate = Enum.TextTruncate.AtEnd
		name.ZIndex = PANEL_Z + 3

		local value = label(row, "Value", "", text.chip, colours.ink)
		value.FontFace = FONT_NUMBER_STRONG
		value.TextXAlignment = Enum.TextXAlignment.Right
		value.AnchorPoint = Vector2.new(1, 0)
		value.Position = UDim2.new(1, -space.xs, 0, 0)
		value.Size = UDim2.fromOffset(ROW_VALUE_W, ROW_H)
		value.ZIndex = PANEL_Z + 3

		column.rows[index] = row
		return row
	end

	local function paintColumn(column: Column, board: LeaderboardLogic.Board): ()
		column.title.Text = board.header
		for index, row in board.rows do
			local button = rowButton(column, index)
			button.Visible = true
			-- Local row: brass band + a "YOU" tag, so the highlight is never colour-only.
			button.BackgroundColor3 = if row.isLocal then colours.brass else colours.cream
			local rank = button:FindFirstChild("Rank")
			local name = button:FindFirstChild("Name")
			local value = button:FindFirstChild("Value")
			if rank ~= nil and rank:IsA("TextLabel") then
				rank.Text = string.format("%d", row.rank)
				rank.TextColor3 = if row.isLocal then colours.ink else colours.slate
			end
			if name ~= nil and name:IsA("TextLabel") then
				name.Text = if row.isLocal then `YOU  {row.name}` else row.name
				name.TextColor3 = colours.ink
			end
			if value ~= nil and value:IsA("TextLabel") then
				value.Text = row.label
				value.TextColor3 = colours.ink
			end
		end
		for index = #board.rows + 1, #column.rows do
			column.rows[index].Visible = false
		end

		local caption: string
		-- The denominator is a FLOOR of the true total and the rows on screen, never a number smaller
		-- than what a reader can count ("YOU #1 OF 1" over a 12-row board). A stale/short total can
		-- no longer contradict the list; the server's `board.total` is still the honest upper bound.
		local shown = math.max(board.total, #board.rows)
		if board.sample then
			caption = "SAMPLE ROWS - STUDIO PREVIEW"
		elseif shown == 0 then
			caption = "NO ENTRIES YET - SETTLE A DAY"
		elseif board.localRank ~= nil then
			local rank = board.localRank :: number
			caption = `YOU #{rank} OF {shown}`
		else
			caption = `TOP {LeaderboardLogic.TOP_N} OF {shown}`
		end
		column.footer.Text = caption
		column.footer.TextColor3 = if board.sample then colours.brass else colours.slate
	end

	local function repaint(): ()
		local snapshot = current
		if snapshot == nil then
			-- Before the first snapshot: two honestly empty boards. Sample rows only ever come from
			-- the server (Studio), where they arrive tagged as such.
			paintColumn(countColumn, LeaderboardLogic.board({}, "count"))
			paintColumn(avgColumn, LeaderboardLogic.board({}, "avg"))
			studioTag.Visible = false
			return
		end
		paintColumn(countColumn, snapshot.count)
		paintColumn(avgColumn, snapshot.avg)
		studioTag.Text = if snapshot.studioPreview
			then `STUDIO PREVIEW - DAY {snapshot.day}`
			else ""
		studioTag.Visible = snapshot.studioPreview
	end

	local api = {} :: PanelApi
	api.frame = frame
	api.chip = chip

	function api.apply(payload: unknown): boolean
		local decoded = decodeSnapshot(payload)
		if decoded == nil then
			return false
		end
		current = decoded
		repaint()
		return true
	end

	function api.refresh(): ()
		repaint()
	end

	function api.snapshot(): LeaderboardLogic.Snapshot?
		return current
	end

	function api.open(): ()
		repaint()
		frame.Visible = true
	end

	function api.close(): ()
		frame.Visible = false
	end

	function api.toggle(): ()
		if frame.Visible then
			api.close()
		else
			api.open()
		end
	end

	function api.isOpen(): boolean
		return frame.Visible
	end

	function api.qaOpen(): string
		if not frame.Visible then
			api.toggle()
		end
		local live = current
		if live == nil then
			return `leaderboards open={tostring(frame.Visible)} snapshot=none yet `
				.. `(waiting for LeaderboardSync)`
		end
		return `leaderboards open={tostring(frame.Visible)} board="{live.count.header}" `
			.. `rows={live.count.total} avg_rows={live.avg.total} day={live.day}`
	end

	chip.Activated:Connect(function()
		api.toggle()
	end)

	-- The board remote: fire-on-write only, so this costs nothing between settlements. Bound in a
	-- task + pcall because a client that joins before the server created it must still get the UI.
	task.spawn(function()
		local remote = deps.remote
		if remote == nil then
			local ok, resolved = pcall(function(): RemoteEvent
				return Net.remote("LeaderboardSync")
			end)
			if not ok then
				warn(`[leaderboard] remote unavailable: {resolved}`)
				return
			end
			remote = resolved :: RemoteEvent
		end
		local event = remote :: RemoteEvent
		event.OnClientEvent:Connect(function(payload: unknown)
			if not api.apply(payload) then
				warn("[leaderboard] malformed LeaderboardSync payload ignored")
			end
		end)
	end)

	repaint()
	LeaderboardPanel.current = api
	return api
end

return LeaderboardPanel
