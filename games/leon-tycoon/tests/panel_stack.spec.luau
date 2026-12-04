--!strict
-- tests/panel_stack.spec.luau
-- ROUND-12 #5: the §8 Back route's LIFO order (round-11 critic: "back pops the top-most panel
-- first — this round cosmetics stayed open UNDER a map", and it took FOUR backs to clear two
-- panels). src/client/input/InputMap.luau cannot run under Lune (ContextActionService at module
-- scope), so the assertion is made where the order is pure: src/shared/PanelStack.luau.

return function(t, m)
	local PanelStack = m["game/PanelStack"]

	if not t then
		return
	end

	--- A panel universe + its open flags, the way InputMap hands them over.
	local function world(openState: { [string]: boolean }, listed: { string }?)
		local universe = listed or { "settings", "manage", "map", "cosmetics" }
		return universe, function(id: string): boolean
			return openState[id] == true
		end
	end

	t:test("a fresh stack is empty and `back` has nothing to close", function()
		local stack = PanelStack.new()
		assert(PanelStack.depth(stack) == 0, "a new stack starts empty")
		assert(PanelStack.top(stack) == nil, "no top on an empty stack")
		assert(PanelStack.describe(stack) == "empty", PanelStack.describe(stack))
		assert(#PanelStack.backOrder(stack) == 0, "no close order on an empty stack")
		assert(
			PanelStack.summary(stack) == "stack=[empty] depth=0 top=nil",
			PanelStack.summary(stack)
		)
	end)

	t:test("ROUND-11 BUG: the top is the LAST panel opened, not the first one listed", function()
		-- The round-11 bindings listed settings, manage, map, cosmetics — a priority order. With the
		-- map opened and cosmetics opened on top of it, the old code closed `map` (first listed, open)
		-- and left the cosmetics scrim up. The stack answers with the open history instead.
		local openState = {}
		local listed, isOpen = world(openState)
		local stack = PanelStack.new()

		openState.map = true
		PanelStack.reconcile(stack, listed, isOpen)
		assert(PanelStack.top(stack) == "map", "the map is the only open panel")

		openState.cosmetics = true -- opened AFTER the map (from the settings STYLE row / QA relay)
		PanelStack.reconcile(stack, listed, isOpen)
		assert(PanelStack.top(stack) == "cosmetics", "cosmetics opened on top of the map")
		assert(PanelStack.describe(stack) == "map > cosmetics", PanelStack.describe(stack))

		-- ONE back: close the top, exactly what the player's most recent screen was.
		local order = PanelStack.backOrder(stack)
		assert(order[1] == "cosmetics", `first back closes {order[1]}, expected cosmetics`)
		assert(order[2] == "map", "second back closes the map underneath")

		-- Simulate the two backs. After the first, the map is the top again (not empty, not stale).
		openState.cosmetics = false
		PanelStack.reconcile(stack, listed, isOpen)
		assert(PanelStack.top(stack) == "map", "after one back the map is on top")
		openState.map = false
		PanelStack.reconcile(stack, listed, isOpen)
		assert(PanelStack.top(stack) == nil and PanelStack.depth(stack) == 0, "two backs empty it")
	end)

	t:test("N backs empty an N-deep stack (the round-11 four-back wart)", function()
		local openState = {}
		local listed, isOpen = world(openState)
		local stack = PanelStack.new()
		-- Every panel open at once, opened in this order: map -> manage -> settings -> cosmetics.
		local openOrder = { "map", "manage", "settings", "cosmetics" }
		for _, id in openOrder do
			openState[id] = true
			PanelStack.reconcile(stack, listed, isOpen)
		end
		assert(PanelStack.depth(stack) == 4, `depth {PanelStack.depth(stack)}, expected 4`)

		local presses = 0
		while PanelStack.depth(stack) > 0 do
			local top = PanelStack.top(stack)
			assert(top ~= nil, "a non-empty stack always has a top")
			presses += 1
			openState[top :: string] = false
			PanelStack.reconcile(stack, listed, isOpen)
			assert(presses <= 8, "the stack is not shrinking - back would loop forever")
		end
		assert(presses == 4, `took {presses} backs to clear 4 panels`)
	end)

	t:test("a panel that re-reports open does not steal the top slot", function()
		local openState = { map = true, cosmetics = true }
		local listed, isOpen = world(openState)
		local stack = PanelStack.new()
		PanelStack.reconcile(stack, listed, isOpen)
		assert(PanelStack.describe(stack) == "map > cosmetics", PanelStack.describe(stack))

		-- The map repaints / refreshes and reports itself open again. That must NOT promote it.
		local changes = PanelStack.reconcile(stack, listed, isOpen)
		assert(#changes.pushed == 0 and #changes.popped == 0, "a repeat reconcile is a no-op")
		assert(PanelStack.describe(stack) == "map > cosmetics", PanelStack.describe(stack))
		assert(PanelStack.push(stack, "map") == false, "push of a present id is refused")
		assert(PanelStack.describe(stack) == "map > cosmetics", PanelStack.describe(stack))
	end)

	t:test("reconcile drops the closed panel and keeps the RELATIVE order of the rest", function()
		local openState = {}
		local listed, isOpen = world(openState)
		local stack = PanelStack.new()
		-- Opened one at a time, the way a player does it (a single reconcile of three simultaneous
		-- opens would fall back to the listing tie-break, which the next test covers).
		for _, id in { "map", "manage", "settings" } do
			openState[id] = true
			PanelStack.reconcile(stack, listed, isOpen)
		end
		assert(PanelStack.describe(stack) == "map > manage > settings", PanelStack.describe(stack))

		-- The panel in the MIDDLE closes (a QA relay, a ProximityPrompt, a respawn).
		openState.manage = false
		local changes = PanelStack.reconcile(stack, listed, isOpen)
		assert(#changes.popped == 1 and changes.popped[1] == "manage", "the middle id was popped")
		assert(
			PanelStack.describe(stack) == "map > settings",
			"map stays below settings: " .. PanelStack.describe(stack)
		)
		assert(PanelStack.top(stack) == "settings", "the top did not change")

		-- An id that is no longer a known binding is dropped too (the binding table was rebuilt).
		openState.settings = true
		local shrunk = { "map" }
		PanelStack.reconcile(stack, shrunk, isOpen)
		assert(PanelStack.describe(stack) == "map", PanelStack.describe(stack))
	end)

	t:test("two panels opening between reconciles are ordered by the caller's listing", function()
		-- The poll cannot observe the real order of two opens inside one interval, so the listing is
		-- the documented tie-break — and it must be the SAME decision every time (idempotent).
		local openState = { map = true, manage = true }
		local listed, isOpen = world(openState)
		local stack = PanelStack.new()
		local changes = PanelStack.reconcile(stack, listed, isOpen)
		assert(#changes.pushed == 2, `pushed {#changes.pushed}, expected 2`)
		assert(PanelStack.describe(stack) == "manage > map", PanelStack.describe(stack))
		PanelStack.reconcile(stack, listed, isOpen)
		assert(PanelStack.describe(stack) == "manage > map", "the tie-break is stable")
	end)

	t:test("push / remove / clear behave like a stack, and ids() is a copy", function()
		local stack = PanelStack.new()
		assert(PanelStack.push(stack, "map"), "push a new id")
		assert(PanelStack.push(stack, "manage"), "push a second id")
		assert(PanelStack.top(stack) == "manage", "last pushed is the top")
		assert(PanelStack.index(stack, "map") == 1, "map sits at the bottom")
		assert(PanelStack.index(stack, "nope") == nil, "an absent id has no index")

		local copy = PanelStack.ids(stack)
		table.insert(copy, "corrupt")
		assert(PanelStack.depth(stack) == 2, "ids() must not be the stack itself")

		assert(PanelStack.remove(stack, "map"), "remove the bottom")
		assert(PanelStack.describe(stack) == "manage", PanelStack.describe(stack))
		assert(not PanelStack.remove(stack, "map"), "removing it twice is a no-op")

		PanelStack.clear(stack)
		assert(PanelStack.depth(stack) == 0, "clear empties the stack")
		assert(PanelStack.describe(stack) == "empty", PanelStack.describe(stack))
	end)

	t:test("summary names the panel `back` would close (the falsifiable capture line)", function()
		local openState = { map = true, cosmetics = true }
		local listed, isOpen = world(openState)
		local stack = PanelStack.new()
		PanelStack.reconcile(stack, listed, isOpen)
		local line = PanelStack.summary(stack)
		assert(string.find(line, "stack=[map > cosmetics]", 1, true) ~= nil, line)
		assert(string.find(line, "depth=2", 1, true) ~= nil, line)
		assert(string.find(line, "top=cosmetics", 1, true) ~= nil, line)
	end)
end
