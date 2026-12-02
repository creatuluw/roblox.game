--!strict
-- src/client/input/InputMap.luau
-- CORE-09: the §8 input map for every platform, in one table.
--
-- GAME_SPEC §8: "panels = tap/click (touch targets ≥ 56 px, ≥ 44 px logical), gamepad: left-stick
-- navigate + ButtonA select; walk: default thumbstick/keyboard" and "all screens closable with a
-- single Back".
--
-- What this module owns:
--   * the PANEL ACTIONS as data (keyboard key + gamepad button per action, §8's input map),
--   * one ContextActionService binding each, at a priority above the defaults so M/P/O/O/Esc reach
--     the panels instead of the world; every fired action prints one console line
--     (`[input] action=map device=keyboard`) — CORE-09-AC1's "its handler logs a console line",
--   * the SINGLE BACK route: `back` closes whichever panel is open (first open panel in the
--     caller's priority order), sinks the input when it did something and passes it through when
--     nothing was open so Escape still opens the Roblox menu, as players expect,
--   * GAMEPAD NAVIGATION: Roblox's native GuiService navigation already moves left-stick/DPad focus
--     and ButtonA activates the focused GuiButton (that is §8's "left-stick navigate + ButtonA
--     select" — no re-implementation, no sinking of ButtonA). What it cannot do alone is stay
--     inside a panel, so while a panel is open this module keeps GuiService.SelectedObject inside
--     that panel's container and clears it when the panel closes (which also hands the thumbstick
--     back to walking),
--   * the §8 TOUCH TARGET RULE: `checkTouchTargets(root)` walks a UI tree and reports every
--     Selectable GuiObject smaller than `Theme.Touch` (56 px) in either axis. It REPORTS instead of
--     resizing: the panels are built with Theme.Touch already, and silently inflating a control
--     would overlap its neighbours. init.client.luau prints the one-line result at boot.
--
-- Keyboard WALKING IS UNTOUCHED: no WASD/Space/Shift binding exists here (or anywhere on the
-- client), so the default controls keep driving the character. The camera is CameraRig's job; this
-- file only maps panel actions.
--
-- Death/respawn: CharacterRemoving clears the gamepad selection and re-binds the ContextActions, so
-- a respawn can never inherit a selection pointing into a panel the player no longer has open.
--
-- Bindings are data, so a reader can check them against §8 at a glance — and the touch half of the
-- map is the HUD/panel buttons themselves, which are ≥ 56 px and Selectable (verified by
-- checkTouchTargets below, not by a comment).

local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

export type ThemeModule = {
	[string]: any, -- full Theme module is passed; consumers use the fields they need
	-- §8 minimum touch target in pixels (Theme.Touch = 56).
	Touch: number,
}

export type ActionSpec = {
	-- Console label, e.g. "map".
	label: string,
	-- Human-readable binding line, printed at boot and used by the settings screen's help line.
	help: string,
	keys: { Enum.KeyCode },
	pad: { Enum.KeyCode },
}

export type PanelBinding = {
	id: string,
	isOpen: () -> boolean,
	close: () -> (),
	-- Container whose first Selectable child gets the gamepad focus while the panel is open.
	container: Instance?,
}

export type Deps = {
	-- Usually the ScreenGui: the root the §8 touch-target audit measures.
	root: Instance,
	theme: ThemeModule,
	-- action name -> what it does. `back` is handled inside this module (see closeTopPanel).
	handlers: { [string]: (device: string) -> () },
	-- Checked in order: the FIRST open panel is the one `back` closes.
	panels: { PanelBinding },
}

export type TouchReport = {
	total: number,
	ok: number,
	undersized: { string },
}

export type Api = {
	actions: { [string]: ActionSpec },
	-- Fire an action programmatically (QA, a HUD button that wants the same log line). Returns true
	-- when something handled it.
	fire: (name: string, device: string?) -> boolean,
	-- §8 single Back: close the topmost open panel. Returns true when a panel was closed.
	back: () -> boolean,
	-- The id of the first open panel, or nil.
	openPanel: () -> string?,
	-- The Selectable the gamepad is on inside the open panel (nil when no panel is open).
	focusSelection: () -> GuiObject?,
	checkTouchTargets: (root: Instance) -> TouchReport,
	helpText: () -> string,
	-- Re-register the ContextActions (called after a respawn).
	rebind: () -> (),
	destroy: () -> (),
}

-- Keyboard and gamepad binding table (§8 input map). Adding an action here is the whole change:
-- the ContextAction, the console line and the help text all come from this row.
local ACTIONS: { [string]: ActionSpec } = {
	map = {
		label = "map",
		help = "M / pad Y - city map",
		keys = { Enum.KeyCode.M },
		pad = { Enum.KeyCode.ButtonY },
	},
	manage = {
		label = "manage",
		help = "P / pad X - my business",
		keys = { Enum.KeyCode.P },
		pad = { Enum.KeyCode.ButtonX },
	},
	settings = {
		label = "settings",
		help = "O - settings",
		keys = { Enum.KeyCode.O },
		pad = {},
	},
	back = {
		label = "back",
		help = "Esc / pad B - back",
		keys = { Enum.KeyCode.Escape },
		pad = { Enum.KeyCode.ButtonB },
	},
}

-- Fixed order for the help line (pairs over a dictionary give no order guarantee).
local HELP_ORDER: { string } = { "map", "manage", "settings", "back" }

-- ContextAction names are namespaced so a core action can never be clobbered by accident.
local ACTION_PREFIX = "LeonTycoon."
-- Lower number = higher priority in ContextActionService. Default/casual bindings sit at 2000;
-- 1000 lets our panel keys win over a world binding while still losing to nothing we care about.
local PRIORITY = 1000
-- How often the open-panel -> gamepad selection sync runs. Cheap (one table read) and only touches
-- GuiService when the open panel actually changed.
local SELECTION_POLL_SECONDS = 0.25

local function isGamepad(kind: Enum.UserInputType): boolean
	return string.sub(kind.Name, 1, 7) == "Gamepad"
end

--- True once the player is actually on a gamepad. Roblox draws the selection box for whatever
--- GuiService.SelectedObject is, so we only force a selection on gamepad — a mouse/keyboard or
--- touch player never sees a stray blue box over a slider.
local function gamepadActive(): boolean
	return UserInputService.PreferredInput == Enum.PreferredInput.Gamepad
end

local function deviceOf(input: InputObject): string
	local kind = input.UserInputType
	if kind == Enum.UserInputType.Keyboard then
		return "keyboard"
	end
	if isGamepad(kind) then
		return "gamepad"
	end
	if kind == Enum.UserInputType.Touch then
		return "touch"
	end
	return kind.Name
end

--- First Selectable, Visible GuiObject under `root` (depth-first, so the visual order wins).
local function firstSelectable(root: Instance): GuiObject?
	for _, descendant in root:GetDescendants() do
		if descendant:IsA("GuiObject") and descendant.Selectable and descendant.Visible then
			return descendant
		end
	end
	return nil
end

--- True when every GuiObject on the way to the ScreenGui is visible: a control inside a closed
--- panel is not a touch target yet, so the §8 audit must not count it.
local function onScreen(gui: GuiObject): boolean
	local node: Instance? = gui
	while node ~= nil do
		local guiNode = node
		if guiNode:IsA("GuiObject") and not guiNode.Visible then
			return false
		end
		node = guiNode.Parent
	end
	return true
end

local InputMap = {}

InputMap.ACTIONS = ACTIONS

--- The §8 help line, e.g. "M / pad Y - city map | P / pad X - my business | ...".
function InputMap.helpText(): string
	local parts: { string } = {}
	for _, name in HELP_ORDER do
		local spec = ACTIONS[name]
		if spec ~= nil then
			table.insert(parts, spec.help)
		end
	end
	return table.concat(parts, " | ")
end

--- Build the input map. Returns its API; the caller keeps it for the session.
function InputMap.build(deps: Deps): Api
	local api = {} :: Api
	local bound: { [string]: boolean } = {}
	local connections: { RBXScriptConnection } = {}
	local destroyed = false
	local lastPanelId: string? = nil

	--- The panel `back` closes: the first one the caller listed that reports itself open.
	local function openPanel(): PanelBinding?
		for _, panel in deps.panels do
			if panel.isOpen() then
				return panel
			end
		end
		return nil
	end

	--- Keep the gamepad focus inside the open panel (and nowhere at all when none is open).
	local function syncSelection(): GuiObject?
		local panel = openPanel()
		if panel == nil then
			if GuiService.SelectedObject ~= nil then
				GuiService.SelectedObject = nil
			end
			return nil
		end
		local container = panel.container
		if container == nil then
			return nil
		end
		if not gamepadActive() then
			return nil
		end
		local selected = GuiService.SelectedObject
		if selected ~= nil and selected:IsDescendantOf(container) then
			return selected
		end
		local first = firstSelectable(container)
		GuiService.SelectedObject = first
		return first
	end

	local function closeTopPanel(): string?
		local panel = openPanel()
		if panel == nil then
			return nil
		end
		panel.close()
		-- The panel is gone: hand the thumbstick back to the character.
		GuiService.SelectedObject = nil
		lastPanelId = nil
		return panel.id
	end

	local function logAction(name: string, device: string, handled: boolean): ()
		local spec = ACTIONS[name]
		local label = if spec ~= nil then spec.label else name
		print(`[input] action={label} device={device} handled={tostring(handled)}`)
	end

	function api.fire(name: string, device: string?): boolean
		if ACTIONS[name] == nil then
			print(`[input] action={name} is not in the map`)
			return false
		end
		local from = device or "api"
		if name == "back" then
			local closed = closeTopPanel()
			logAction(name, from, closed ~= nil)
			return closed ~= nil
		end
		local handler = deps.handlers[name]
		if handler == nil then
			logAction(name, from, false)
			return false
		end
		handler(from)
		logAction(name, from, true)
		return true
	end

	function api.back(): boolean
		return api.fire("back")
	end

	function api.openPanel(): string?
		local panel = openPanel()
		return if panel ~= nil then panel.id else nil
	end

	function api.focusSelection(): GuiObject?
		return syncSelection()
	end

	--- §8 touch-target audit: every SELECTABLE control that is actually on screen right now, and
	--- whether both of its axes reach Theme.Touch (56 px). Hidden panels are skipped — they become
	--- touch targets when they open, and the open-panel watcher audits them then.
	function api.checkTouchTargets(root: Instance): TouchReport
		local total = 0
		local ok = 0
		local undersized: { string } = {}
		local minimum = deps.theme.Touch
		for _, descendant in root:GetDescendants() do
			if descendant:IsA("GuiObject") and descendant.Selectable and onScreen(descendant) then
				local size = descendant.AbsoluteSize
				if size.X > 0 or size.Y > 0 then
					total += 1
					-- Half a pixel of slack: AbsoluteSize is float and a 56 px button can report 55.99.
					if size.X + 0.5 < minimum or size.Y + 0.5 < minimum then
						table.insert(
							undersized,
							`{descendant.Name} ({math.floor(size.X)}x{math.floor(size.Y)})`
						)
					else
						ok += 1
					end
				end
			end
		end
		return { total = total, ok = ok, undersized = undersized }
	end

	function api.helpText(): string
		return InputMap.helpText()
	end

	--- One line per panel open: §8's touch-target rule, measured on what is on screen.
	local function reportTargets(id: string): ()
		local report = api.checkTouchTargets(deps.root)
		print(
			`[input] {id} touch targets: {report.ok}/{report.total} at least {deps.theme.Touch} px`
		)
		if #report.undersized > 0 then
			local shown: { string } = {}
			for index, entry in report.undersized do
				if index > 3 then
					break
				end
				table.insert(shown, entry)
			end
			local extra = #report.undersized - #shown
			local suffix = if extra > 0 then ` (+{extra} more)` else ""
			print(`[input] {id} smaller controls: {table.concat(shown, ", ")}{suffix}`)
		end
	end

	local function onAction(
		name: string,
		state: Enum.UserInputState,
		input: InputObject
	): Enum.ContextActionResult
		-- Typing in a TextBox must never be eaten by a panel hotkey.
		if UserInputService:GetFocusedTextBox() ~= nil then
			return Enum.ContextActionResult.Pass
		end
		if state ~= Enum.UserInputState.Begin then
			return Enum.ContextActionResult.Pass
		end
		local device = deviceOf(input)
		local handled = api.fire(name, device)
		if handled then
			return Enum.ContextActionResult.Sink
		end
		-- Nothing was open: let Escape reach the Roblox menu exactly as the default build does.
		return Enum.ContextActionResult.Pass
	end

	local function unbindAll(): ()
		for name in ACTIONS do
			if bound[name] == true then
				bound[name] = nil
				ContextActionService:UnbindAction(ACTION_PREFIX .. name)
			end
		end
	end

	local function bindAll(): ()
		for name, spec in ACTIONS do
			if bound[name] ~= true then
				local keys: { Enum.KeyCode } = {}
				for _, key in spec.keys do
					table.insert(keys, key)
				end
				for _, key in spec.pad do
					table.insert(keys, key)
				end
				if #keys > 0 then
					bound[name] = true
					ContextActionService:BindActionAtPriority(
						ACTION_PREFIX .. name,
						function(
							_actionName: string,
							state: Enum.UserInputState,
							input: InputObject
						): Enum.ContextActionResult
							return onAction(name, state, input)
						end,
						-- No ContextActionService touch button: the touch map is the ≥ 56 px HUD and
						-- panel buttons (§8), and a second floating button would duplicate them.
						false,
						PRIORITY,
						table.unpack(keys)
					)
				end
			end
		end
	end

	function api.rebind(): ()
		if destroyed then
			return
		end
		unbindAll()
		-- Roblox's own gamepad navigation: with auto-select on, the first stick/DPad press puts the
		-- selection on the first Selectable control and ButtonA activates it — that IS §8's
		-- "left-stick navigate + ButtonA select". Asserted here (it is the default) so a place setting
		-- can never silently disable gamepad UI.
		GuiService.AutoSelectGuiEnabled = true

		bindAll()
	end

	function api.destroy(): ()
		if destroyed then
			return
		end
		destroyed = true
		unbindAll()
		for _, connection in connections do
			connection:Disconnect()
		end
		table.clear(connections)
		GuiService.SelectedObject = nil
	end

	bindAll()

	-- Gamepad nav input arrives -> make sure it is navigating the open panel and not the HUD
	-- behind it. (Roblox does the moving itself; this only decides WHERE it may move.)
	table.insert(
		connections,
		UserInputService.InputChanged:Connect(function(input: InputObject)
			if destroyed then
				return
			end
			if not isGamepad(input.UserInputType) then
				return
			end
			local key = input.KeyCode
			if
				key == Enum.KeyCode.Thumbstick1
				or key == Enum.KeyCode.DPadUp
				or key == Enum.KeyCode.DPadDown
				or key == Enum.KeyCode.DPadLeft
				or key == Enum.KeyCode.DPadRight
			then
				syncSelection()
			end
		end)
	)

	-- Open/close watcher: panels can be opened by a HUD tap, a hotkey or a server prompt, so the
	-- selection follows the STATE instead of trying to intercept every open path.
	task.spawn(function()
		while not destroyed do
			local id = api.openPanel()
			if id ~= lastPanelId then
				lastPanelId = id
				if id == nil then
					GuiService.SelectedObject = nil
				else
					syncSelection()
					reportTargets(id)
				end
			end
			task.wait(SELECTION_POLL_SECONDS)
		end
	end)

	-- Death/respawn cleanup: never carry a selection (or a stale ContextAction) across a respawn.
	local player = Players.LocalPlayer
	if player ~= nil then
		table.insert(
			connections,
			player.CharacterRemoving:Connect(function()
				GuiService.SelectedObject = nil
				lastPanelId = nil
				api.rebind()
			end)
		)
		table.insert(
			connections,
			player.CharacterAdded:Connect(function()
				GuiService.SelectedObject = nil
				api.rebind()
			end)
		)
	end

	return api
end

return InputMap
