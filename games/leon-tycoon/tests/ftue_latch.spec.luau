--!strict
-- tests/ftue_latch.spec.luau
-- The §9 "walked" latch (round-10 #5 / round-09 wart 3): a mid-session `Data.reset` must not re-arm
-- the starter card for a player who already finished the tutorial. The latch is pure, so the whole
-- rule is asserted here instead of being inferred from a Studio session.

return function(t, m)
	local FtueLatch = m["game/FtueLatch"]

	if not t then
		return
	end

	t:test("a fresh player is not done, and never reports a reset", function()
		local latch = FtueLatch.new()
		local done, flipped = FtueLatch.observe(latch, 7, false)
		assert(done == false, "an un-walked tutorial reported done")
		assert(flipped == false, "a first-time false flag was reported as a reset")
		local marks = FtueLatch.peek(latch, 7)
		assert(marks.walked == false and marks.resetSeen == false, "a false flag created marks")
	end)

	t:test("the flag alone is enough: done stays done while the profile agrees", function()
		local latch = FtueLatch.new()
		local done = FtueLatch.observe(latch, 7, true)
		assert(done == true, "a flagged profile was not read as done")
		local again, flipped = FtueLatch.observe(latch, 7, true)
		assert(again == true and flipped == false, "a repeated true flag was reported as a reset")
	end)

	t:test("Data.reset: the true -> false flip keeps the session done and reports ONCE", function()
		local latch = FtueLatch.new()
		FtueLatch.observe(latch, 7, true)
		local done, flipped = FtueLatch.observe(latch, 7, false)
		assert(
			done == true,
			"the session fell back to not-done after a reset (the round-09 re-arm)"
		)
		assert(flipped == true, "the reset was not reported on the first observation")
		local stillDone, flippedAgain = FtueLatch.observe(latch, 7, false)
		assert(stillDone == true, "the latch was forgotten on the second observation")
		assert(flippedAgain == false, "the reset line would print on every tick")
		assert(FtueLatch.peek(latch, 7).resetSeen == true, "the reset mark was not recorded")
	end)

	t:test("a ledger ack marks the walk without waiting for a poll", function()
		local latch = FtueLatch.new()
		FtueLatch.markWalked(latch, 11)
		local done, flipped = FtueLatch.observe(latch, 11, false)
		assert(done == true, "a session that acknowledged the ledger lost its walk")
		assert(flipped == true, "the reset after an ack was not reported")
	end)

	t:test("players do not share marks (two profiles, one session)", function()
		local latch = FtueLatch.new()
		FtueLatch.observe(latch, 1, true)
		local other, flipped = FtueLatch.observe(latch, 2, false)
		assert(other == false, "player 2 inherited player 1's completion")
		assert(flipped == false, "player 2 got player 1's reset report")
	end)

	t:test(
		"forget() makes the next join a fresh session (the half that must keep re-arming)",
		function()
			local latch = FtueLatch.new()
			FtueLatch.observe(latch, 7, true)
			FtueLatch.observe(latch, 7, false)
			FtueLatch.forget(latch, 7)
			local marks = FtueLatch.peek(latch, 7)
			assert(marks.walked == false and marks.resetSeen == false, "forget() left marks behind")
			local done, flipped = FtueLatch.observe(latch, 7, false)
			assert(done == false, "a rejoined player with a reset profile stayed done")
			assert(flipped == false, "a rejoined player was reported as a mid-session reset")
		end
	)

	t:test("peek returns a copy, so reading cannot grant a completion", function()
		local latch = FtueLatch.new()
		local marks = FtueLatch.peek(latch, 5)
		marks.walked = true
		local done = FtueLatch.observe(latch, 5, false)
		assert(done == false, "mutating the peeked marks changed the latch")
	end)
end
