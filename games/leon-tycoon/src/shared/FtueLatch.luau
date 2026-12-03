--!strict
-- src/shared/FtueLatch.luau
-- The §9 "walked" latch that makes `Data.reset` safe MID-SESSION (round-10 #5, round-09 wart 3).
--
-- The two rules that disagreed, in one sentence each:
--   * the JOIN rule (FtueModel.stepForFacts) derives a step from the PROFILE, so a profile whose
--     `flags.tutorialDone` went false asks for the greeting / starter card again;
--   * `Data.reset` puts the profile back to the template AND releases the starter slab, so after a
--     reset during a playtest the card could re-arm inside the session that had already finished it.
--
-- The latch is the smallest thing that fixes it: once a player has been observed with the tutorial
-- done, `observe` keeps answering true for the rest of the session, and it reports the true -> false
-- flip exactly once so the server can say "reset absorbed" instead of re-teaching §9. It forgets on
-- PlayerRemoving, which is what makes the NEXT JOIN a fresh session that legitimately replays §9
-- (that half of the fix must keep working).
--
-- Plain functions over a table (no metatables, no engine types, no clock), so
-- tests/ftue_latch.spec.luau covers every branch.

export type Marks = {
	-- this player has been observed with the tutorial done at least once this session
	walked: boolean,
	-- their profile flag dropped back to false after that (a reset), and that has been reported
	resetSeen: boolean,
}

export type Latch = {
	marks: { [number]: Marks },
}

local FtueLatch = {}

--- A new, empty latch. One per FTUESystem instance (a server session), never global state.
function FtueLatch.new(): Latch
	return { marks = {} }
end

--- What "tutorial done" means for this player right now.
--- @param flagged `FtueModel.tutorialDone(data.flags)` - the profile's own answer
--- @return done - what the session must use (the latch wins over a false flag)
--- @return flipped - true on the SINGLE call where a walked tutorial's flag is first seen as false
function FtueLatch.observe(latch: Latch, userId: number, flagged: boolean): (boolean, boolean)
	local marks = latch.marks[userId]
	if flagged then
		if marks == nil then
			latch.marks[userId] = { walked = true, resetSeen = false }
		else
			marks.walked = true
		end
		return true, false
	end
	if marks == nil or not marks.walked then
		return false, false
	end
	if marks.resetSeen then
		return true, false
	end
	marks.resetSeen = true
	return true, true
end

--- The ledger ack landed: this session witnessed the end of §9, whatever the flags say next tick.
function FtueLatch.markWalked(latch: Latch, userId: number): ()
	local marks = latch.marks[userId]
	if marks == nil then
		latch.marks[userId] = { walked = true, resetSeen = false }
	else
		marks.walked = true
	end
end

--- Forget one player (PlayerRemoving): a rejoin is a fresh session and may replay §9.
function FtueLatch.forget(latch: Latch, userId: number): ()
	latch.marks[userId] = nil
end

--- A COPY of one player's marks, so a caller cannot add a mark by reading one.
function FtueLatch.peek(latch: Latch, userId: number): Marks
	local marks = latch.marks[userId]
	if marks == nil then
		return { walked = false, resetSeen = false }
	end
	return { walked = marks.walked, resetSeen = marks.resetSeen }
end

return FtueLatch
