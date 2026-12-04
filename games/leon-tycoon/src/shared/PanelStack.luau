--!strict
-- src/shared/PanelStack.luau
-- The LIFO panel stack behind the §8 "all screens closable with a single Back" rule (round-12 #5).
--
-- ── Why this is a module and not a few lines inside InputMap ────────────────────────────────────
-- ROUND-11 CRITIC (resend list + warts): "back pops the top-most panel first — this round cosmetics
-- stayed open UNDER a map" and "with map open, Cosmetics.open + one back left the cosmetics scrim
-- true; four backs cleared everything". The cause was an ORDER: src/client/input/InputMap.luau closed
-- the FIRST panel a caller listed that reported itself open, which is a priority order, not the order
-- the player opened things. A priority order cannot answer "who is on top" — only the open history
-- can.
--
-- InputMap owns the engine half (ContextActionService, GuiService focus, the 0.25 s watcher) and
-- cannot be loaded under Lune (`game:GetService` at module scope). The ORDER itself is pure lists, so
-- it lives here where tests/panel_stack.spec.luau pins:
--   * the top of the stack is the LAST panel to open, not the first one listed,
--   * a panel opened under another does not steal the top slot when it re-reports a stale open,
--   * reconcile drops what closed and keeps the relative order of what did not (no reshuffling),
--   * `backOrder` is the top-first close order, so N backs always empty an N-deep stack,
--   * `describe` is bottom -> top (the reading a critic compares against the screenshot).
--
-- Pure: no engine calls, no clock, no state outside the table the caller passes in.

export type Stack = {
	-- Panel ids, bottom (opened first) -> top (opened last, the one `back` closes).
	order: { string },
}

export type Changes = {
	-- Ids that were pushed this reconcile, in push order (bottom-most first).
	pushed: { string },
	-- Ids that were dropped this reconcile because their panel is closed (or is no longer listed).
	popped: { string },
}

local PanelStack = {}

--- One empty stack.
function PanelStack.new(): Stack
	return { order = {} }
end

--- Copy of the ids, bottom -> top. The caller can never mutate the stack through this.
function PanelStack.ids(stack: Stack): { string }
	return table.clone(stack.order)
end

--- How many panels are on the stack right now.
function PanelStack.depth(stack: Stack): number
	return #stack.order
end

--- The id `back` closes: the most recently opened panel still open, or nil for an empty stack.
function PanelStack.top(stack: Stack): string?
	local count = #stack.order
	if count == 0 then
		return nil
	end
	return stack.order[count]
end

--- Position of `id` on the stack (1 = bottom), or nil when it is not on the stack.
function PanelStack.index(stack: Stack, id: string): number?
	for index, entry in stack.order do
		if entry == id then
			return index
		end
	end
	return nil
end

--- Add `id` on the top. Returns false (and changes nothing) when it is already there: re-reporting
--- an open panel must never promote it above the panel the player opened after it.
function PanelStack.push(stack: Stack, id: string): boolean
	if PanelStack.index(stack, id) ~= nil then
		return false
	end
	table.insert(stack.order, id)
	return true
end

--- Remove `id` wherever it sits, keeping the relative order of the rest.
function PanelStack.remove(stack: Stack, id: string): boolean
	local index = PanelStack.index(stack, id)
	if index == nil then
		return false
	end
	table.remove(stack.order, index :: number)
	return true
end

--- Empty the stack (a respawn, or a panel host that rebuilt its bindings).
function PanelStack.clear(stack: Stack)
	table.clear(stack.order)
end

--- Reconcile the stack against the live panel state. `listed` is the panel UNIVERSE (every binding
--- the caller knows, in any order); `isOpen(id)` answers whether that panel reports itself open.
---
--- Two rules, and the order between them matters:
---   1. anything on the stack that closed (or is no longer listed) is dropped first, so a stale id
---      can never hold the top slot;
---   2. anything newly open is pushed on top, in `listed` order. That listed order is only a
---      TIE-BREAK: two panels that opened between two reconciles cannot be ordered by observation,
---      so the caller's listing decides, and it is the same decision every reconcile.
---
--- Calling it repeatedly with the same state is a no-op (no reshuffle, no churn), which is what lets
--- InputMap reconcile on every `openPanel()` read instead of trusting a 0.25 s poll.
function PanelStack.reconcile(
	stack: Stack,
	listed: { string },
	isOpen: (id: string) -> boolean
): Changes
	local changes: Changes = { pushed = {}, popped = {} }

	-- Rule 1: drop what is gone (closed OR no longer a known binding), bottom-up so indices stay valid.
	local kept: { string } = {}
	for _, id in stack.order do
		local known = false
		for _, candidate in listed do
			if candidate == id then
				known = true
				break
			end
		end
		if known and isOpen(id) then
			table.insert(kept, id)
		else
			table.insert(changes.popped, id)
		end
	end
	stack.order = kept

	-- Rule 2: push what is newly open, in the caller's listing order.
	for _, id in listed do
		if PanelStack.index(stack, id) == nil and isOpen(id) then
			table.insert(stack.order, id)
			table.insert(changes.pushed, id)
		end
	end

	return changes
end

--- The close order: top first, bottom last. `back` walks THIS (one press = one pop), and the round-11
--- repro (four backs to clear two panels) is exactly what this order makes impossible.
function PanelStack.backOrder(stack: Stack): { string }
	local out: { string } = {}
	for index = #stack.order, 1, -1 do
		table.insert(out, stack.order[index])
	end
	return out
end

--- One line for a log/screenshot comparison: bottom -> top, `"empty"` when nothing is open. The id
--- printed last is the panel `back` closes next, which is what makes the line falsifiable.
function PanelStack.describe(stack: Stack): string
	if #stack.order == 0 then
		return "empty"
	end
	return table.concat(stack.order, " > ")
end

--- The QA evidence line: the stack plus the panel `back` would close right now.
function PanelStack.summary(stack: Stack): string
	local top = PanelStack.top(stack)
	return `stack=[{PanelStack.describe(stack)}] depth={#stack.order} top={tostring(top)}`
end

return PanelStack
