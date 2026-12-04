--!strict
-- tests/panel_stack.spec.luau
-- ROUND-12 #5: the §8 Back route's LIFO order (round-11 critic: "back pops the top-most panel
-- first — this round cosmetics stayed open UNDER a map", and it took FOUR backs to clear two
-- panels). src/client/input/InputMap.luau cannot run under Lune (ContextActionService at module
-- scope), so the assertion is made where the order is pure: src/shared/PanelStack.luau.
--
-- ROUND-13 #4 adds the two halves the round-12 critic asked to see pinned:
--   * SYNC ON READ — the top must never be one 0.25 s poll behind a HUD tap. The contract is that
--     every read reconciles first, so a panel opened since the last tick is already on top when Back
--     arrives (InputMap calls `refreshStack()` at the head of closeTopPanel/openPanel/stack);
--   * ACTION BOUNDARIES — a mapped action reconciles right after its handler, so two opens inside one
--     poll interval keep the player's order instead of falling back to the caller's listing.
-- It also carries ONE composition regression for the FTUE starter chain bypass (below, at the end):
-- after an R7 surrender the profile is back to permit slot 1, and the free starter card must still
-- clear BusinessLogic.validatePlace's R4 chain gate. That test lives here because this spec owns the
-- "back/panel contract" file for round-13; the two halves it composes are already pinned in
-- tests/business_logic.spec.luau (slot 1 placeable) and tests/settlement_logic.spec.luau (surrender
-- restores permits = 1).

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

	t:test("ROUND-13 #4: `back` sees a HUD tap the 0.25 s watcher never ticked", function()
		-- The round-12 critic's polish note: "verify the top is never one poll behind a HUD tap".
		-- A HUD button (or a QA relay) can open a panel and Back can arrive in the same frame, before
		-- the watcher's next tick. InputMap's answer is reconcile-on-read, so this test reads the stack
		-- exactly the way `back` does: reconcile, then top.
		local openState = { map = true }
		local listed, isOpen = world(openState)
		local stack = PanelStack.new()
		PanelStack.reconcile(stack, listed, isOpen)
		assert(PanelStack.top(stack) == "map", "the map is the only open panel")

		-- The HUD tap: the panel now reports itself open, and NOBODY has polled since.
		openState.cosmetics = true
		-- Falsifiable: a cached top (what relying on the watcher would leave behind) still says `map`,
		-- so a back that trusted it would close the wrong screen. This is the bug the polish removes.
		assert(
			PanelStack.top(stack) == "map",
			"a stale (unreconciled) read is what makes Back one poll behind"
		)

		-- Reconcile-on-read, then act: the new panel is already the top, so ONE Back closes it.
		PanelStack.reconcile(stack, listed, isOpen)
		assert(PanelStack.top(stack) == "cosmetics", PanelStack.top(stack) or "nil")
		openState[PanelStack.top(stack) :: string] = false
		PanelStack.reconcile(stack, listed, isOpen)
		assert(
			PanelStack.describe(stack) == "map",
			`one back must leave the map up: {PanelStack.describe(stack)}`
		)
	end)

	t:test("ROUND-13 #4: an action-boundary reconcile beats the listing tie-break", function()
		-- Two panels open inside ONE poll interval cannot be ordered by observation, so reconcile falls
		-- back to the caller's listing (the documented tie-break). InputMap narrows that window to
		-- nothing for actions it handles: it reconciles right after each handler, so each open is on the
		-- stack before the next one happens. This listing is deliberately REVERSED, so a single
		-- reconcile would get the player's order wrong — the per-boundary reconcile is what fixes it.
		local listed = { "cosmetics", "map" }

		-- (a) the naive path: both opens discovered by one reconcile -> listing order decides.
		local oneShotState = { map = true, cosmetics = true }
		local oneShot = PanelStack.new()
		PanelStack.reconcile(oneShot, listed, function(id: string): boolean
			return oneShotState[id] == true
		end)
		assert(
			PanelStack.describe(oneShot) == "cosmetics > map",
			`the one-poll path must expose the tie-break: {PanelStack.describe(oneShot)}`
		)
		assert(PanelStack.top(oneShot) == "map", "the reversed listing puts the map on top")

		-- (b) the polished path: map opened (action boundary), then cosmetics opened (HUD tap), each
		-- reconciled as it happened -> the player's real order wins, listing notwithstanding.
		local openState = {}
		local stack = PanelStack.new()
		local function isOpen(id: string): boolean
			return openState[id] == true
		end
		openState.map = true
		PanelStack.reconcile(stack, listed, isOpen)
		openState.cosmetics = true
		PanelStack.reconcile(stack, listed, isOpen)
		assert(
			PanelStack.describe(stack) == "map > cosmetics",
			`the player's order must survive the reversed listing: {PanelStack.describe(stack)}`
		)
		assert(PanelStack.backOrder(stack)[1] == "cosmetics", "Back still closes the newest screen")
	end)

	t:test(
		"FTUE regression: after a surrender the free starter card clears the R4 chain gate",
		function()
			-- Round-12 critic note #2: confirm the starter card's permit-chain bypass still holds after all
			-- the round-11/12 changes. The bypass is not a flag inside validatePlace — it is the profile
			-- SHAPE: an R7 surrender restores the starter package (permit slot 1, no businesses), and slot 1
			-- is granted rather than claimed, so `permit >= businessesCount + 1` holds for the first build.
			local BusinessLogic = m["game/BusinessLogic"]
			local SettlementLogic = m["game/SettlementLogic"]
			local Catalog = m["game/Catalog"]

			-- What the surrender restores (SettlementLogic.surrenderValue is the pure marker the server
			-- writes back into the profile: permits 1, businesses cleared).
			local outcome = SettlementLogic.surrenderValue({ slabs = 2, businesses = 1 })
			assert(
				outcome.permits == 1,
				`surrender must restore permit slot 1, got {outcome.permits}`
			)
			assert(outcome.starterRestored == true, "the starter package was not restored")

			-- The free starter card's own gate, field-for-field what FTUESystem.placeStarter feeds
			-- validatePlace: buildCost 0 (ADR-012 free entitlement), zero permits claimed but zero
			-- businesses standing, a Bakery (unlockPermit 1).
			local bakery = Catalog.get("Bakery")
			assert(bakery ~= nil, "the starter card Bakery is missing from the catalog")
			local ok, reason = BusinessLogic.validatePlace({
				permit = outcome.permits,
				cash = outcome.cash,
				slabOwned = true,
				slabEmpty = true,
				archetypeUnlocked = bakery.unlockPermit <= outcome.permits,
				buildCost = 0,
				businessesCount = 0,
				parkBlock = false,
			})
			assert(
				ok == true,
				`the post-surrender starter placement was refused: {tostring(reason)}`
			)

			-- The guard is not simply off: with ONE business already standing the same request is refused,
			-- i.e. the bypass is exactly "slot 1 is granted", not "the chain never applies".
			local second, secondReason = BusinessLogic.validatePlace({
				permit = outcome.permits,
				cash = outcome.cash,
				slabOwned = true,
				slabEmpty = true,
				archetypeUnlocked = true,
				buildCost = 0,
				businessesCount = 1,
				parkBlock = false,
			})
			assert(
				second == false,
				"a second post-surrender business was placeable without a claim"
			)
			assert(secondReason == "chain", `expected "chain", got {tostring(secondReason)}`)
		end
	)
end
