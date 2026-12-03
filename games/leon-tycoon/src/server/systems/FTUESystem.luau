--!strict
-- src/server/systems/FTUESystem.luau
-- LTY-27: the FTUE's authoritative half (GAME_SPEC §9, ADR-012 starter economics).
--
-- What this system owns, per §9 beat:
--   1. 0–5 s   the greeting line is the CLIENT's Hud.showAdvisor (spec: "no popups"); the server only
--              starts the clock and prints the step, so nothing can block a spawn.
--   2. 5–20 s  the reserved starter slab: the nearest FREE ★1–★2, non-park, business-free plot to the
--              Central Plaza spawn (FtueModel.chooseStarterSlab). It is claimed through CityStore and
--              written into `profile.slabs` on join, so a QA grant, a rival purchase or a second
--              session can never take it — and it survives a disconnect, so a rejoin resumes instead
--              of re-reserving a second plot. The teal 1x20x1 light column (`FtueModel.BEACON`) is
--              created here because only the server may parent parts into the world.
--   3. 20–40 s the starter card: Bakery or Grocer, placed through the SAME collaborators the paid path
--              uses — BusinessLogic.validatePlace, CityStore.registerBusiness,
--              BuildingsSystem.placeBusiness, FillerClear.clearSlab, then `BusinessPlaceReply` to the
--              client — with the ADR-012 waiver: buildCost 0 (the entitlement) and +200 signing
--              bonus, so the wallet reads 500 → 700.
--   4. 40–70 s the three levers are observed, not accepted: the server re-reads its OWN record
--              (priceMult / staff / stockAuto) on a 2 s tick, so a client that claims progress it
--              does not have changes nothing.
--   5. < 2 min the ledger explainer is acknowledged by the client (the one real client event left)
--              and THIS system persists `flags.tutorialDone` (+ `advisorDone`, the same teaching
--              surface) through the profile. No DataSystem edit was needed: both keys are already in
--              the §5 template and the template migration fills them for an older save.
--   6. return  a profile whose `tutorialDone` is set syncs `step = "done"` and gets no beacon, card or
--              arrow: the M2 settlement digest owns the return prompt (§9 step 7).
--   7. reset   `Data.reset` (QACommands) drops `flags.tutorialDone` and releases the starter slab.
--              ROUND-10 #5: a tutorial WALKED in this server session stays walked — the reset is
--              absorbed as "completed-skipped" (one log line, `step = done`, no re-arm) and only a
--              FRESH JOIN after the reset replays §9. The per-session latches die on PlayerRemoving,
--              which is what makes a rejoin a fresh session.
--
-- Public surface (unchanged from the stub the bootstrap calls):
--   FTUESystem.init()                 idempotent
--   FTUESystem.state(userId)          read-only snapshot for QA / the critic (nil before join)
--
-- Remotes (both created here, so `Net.remote` resolves on both sides):
--   FtueSync(payload)                          server -> client   (FtueModel.SyncPayload)
--   FtueRequest("place", archetypeId)          client -> server   (the starter card)
--   FtueRequest("step", "done")                client -> server   (the ledger card's "Got it")
--
-- SECURITY (AGENTS.md): every request is rate-limited (Net.limiter), guarded (Net.guard) and
-- validated by type. The client never names a slab (it is the session's reserved plot), never names a
-- price, and never claims a reward: the bonus is paid into the server's own profile table, and the
-- tutorial can only be completed through the ledger step, which `FtueModel.canAdvance` admits only
-- from `levers` — a step the server itself only enters once its own record satisfies all three
-- levers.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Game = ReplicatedStorage:WaitForChild("Game")
local BusinessLogic = require(Game:WaitForChild("BusinessLogic"))
local Catalog = require(Game:WaitForChild("Catalog"))
local CityLogic = require(Game:WaitForChild("CityLogic"))
local FtueModel = require(Game:WaitForChild("FtueModel"))
local Net = require(Game:WaitForChild("Net"))

local BuildingsSystem = require(script.Parent.BuildingsSystem)
local CityStore = require(script.Parent.CityStore)
local CitySystem = require(script.Parent.CitySystem)
local DataSystem = require(script.Parent.DataSystem)
local FillerClear = require(script.Parent.FillerClear)
local FtueLatch = require(Game:WaitForChild("FtueLatch"))

type ProfileData = DataSystem.ProfileData
type BusinessRecord = DataSystem.BusinessRecord
type Step = FtueModel.Step
type Facts = FtueModel.Facts

-- ── tuning ─────────────────────────────────────────────────────────────────────────────────────
local PROFILE_WAIT_SECONDS = 10
-- A first session gets twenty requests a minute: one placement, one ledger ack, and headroom for the
-- client's retry loop.
local REQUEST_LIMIT_PER_MINUTE = 20
-- How often the server re-derives the step from its OWN profile facts (the levers especially).
local TICK_SECONDS = 2
-- The one step name the client may acknowledge (the ledger card's "Got it").
local ACK_DONE = "done"
-- Beacon plant (§9: "a simple light column part (teal, transparent, 1x20x1) at the slab").
local BEACON_FOLDER_NAME = "FTUE"
-- Slabs are 8x8x1 with the centre at y = 0.5, so their top face is y = 1 (WorldGenPlan).
local SLAB_TOP_Y = 1

export type FtueSnapshot = {
	userId: number,
	step: Step,
	-- "greet" | "resume" | "returning" | "city-full" — why this state, for a critic's log line.
	reason: string,
	slabId: string?,
	archetype: string?,
	-- the walk §9 step 2 measured for this player, in studs
	studs: number?,
	placed: boolean,
	tutorialDone: boolean,
	-- ROUND-10 #5: true when a mid-session `Data.reset` dropped `flags.tutorialDone` and this session
	-- absorbed it as "completed-skipped" instead of re-arming §9. Read-only evidence for a critic.
	resetSkipped: boolean,
	cash: number?,
	levers: FtueModel.Levers?,
	-- one-line evidence ("step=place timed=true slab=B32:S54 walk=118 studs")
	describe: string,
}

type Session = {
	userId: number,
	player: Player,
	state: FtueModel.State,
	reason: string,
	slabId: string?,
	studs: number?,
	beacon: BasePart?,
}

-- ── ROUND-10 #5: the reset guard (round-09 wart 3) ────────────────────────────────────
-- `Data.reset` (QACommands) puts the profile back to the template: `flags.tutorialDone` goes false
-- AND the starter slab is released from the city registry. §9's two rules then disagreed mid-session
-- — the JOIN rule (`stepForFacts`) reads the flags and would re-open the starter card, even though
-- the entitlement was spent and the city no longer holds the reservation. The critic saw exactly
-- that: the card came back after `Data.reset` in the same session.
--
-- The rule now: a tutorial WALKED in this server session stays walked. The flags remain the record
-- of truth for a JOIN (a fresh session after a reset legitimately replays §9 — that is the
-- "only a fresh join re-arms" half), but inside one session a true -> false flip can only mean a
-- reset, and that is answered with `step = done` and one named log line instead of a second starter
-- entitlement. Latches are dropped on PlayerRemoving, so a rejoin really is a fresh session.
-- The marks themselves are a pure module (src/shared/FtueLatch.luau) so the rule can be tested:
-- `observe` answers "done" for the rest of the session once the tutorial was walked, and reports the
-- true -> false flip once.
local latch = FtueLatch.new()

type FtueSystemModule = {
	init: () -> (),
	state: (userId: number) -> FtueSnapshot?,
}

local FTUESystem: FtueSystemModule = {} :: FtueSystemModule

local inited = false
local syncRemote: RemoteEvent? = nil
local requestRemote: RemoteEvent? = nil
local limiter = Net.limiter(REQUEST_LIMIT_PER_MINUTE)
local sessions: { [number]: Session } = {}

--- Run one cosmetic/optional step and log its error text. `pcall` alone cannot: Luau types its second
--- return from the CALLEE's return count, so a void function would drop the message entirely.
local function attempt(label: string, body: () -> ()): boolean
	local failure: string? = nil
	local ok = xpcall(body, function(reason: unknown): ()
		failure = tostring(reason)
	end)
	if not ok then
		warn(`[FTUE] {label}: {tostring(failure)}`)
	end
	return ok
end

--- Did this player walk §9 — this session, or per the profile? The session latch is the answer to a
--- mid-session `Data.reset` (round-10 #5): once true it never goes back to false while the player
--- stays, so nothing downstream (join rule, run rule, panel) can re-arm the starter card.
--- The flip itself is reported ONCE per player, with the reason, so a critic reading the log sees
--- "reset absorbed" instead of a second tutorial.
local function tutorialDoneNow(player: Player, data: ProfileData?): boolean
	local flagged = data ~= nil and FtueModel.tutorialDone(data.flags)
	local done, flipped = FtueLatch.observe(latch, player.UserId, flagged)
	if flipped then
		print(
			`[FTUE] {player.Name}: flags.tutorialDone dropped mid-session (Data.reset) - §9 stays `
				.. "completed for THIS session (completed-skipped, no re-arm); the next join replays it"
		)
	end
	return done
end

-- ── profile helpers ───────────────────────────────────────────────────────────────────────────

--- The caller's record for one slab (nil for "no business there"): BusinessSystem's own predicate,
--- copied so this module needs no require of the paid path.
local function findBusiness(data: ProfileData, slabId: string): BusinessRecord?
	for _, record in data.businesses do
		if record.slabId == slabId then
			return record
		end
	end
	return nil
end

--- District stars of a slab id, or nil when the id is not on the map.
local function starsOf(slabId: string): number?
	local row, col = CityLogic.parseSlabId(slabId)
	if row == nil or col == nil then
		return nil
	end
	return CityLogic.districtStars(CityLogic.districtForBlock(row, col))
end

--- The player's own ★1–★2 business (the starter one), ascending slab id: the resume anchor.
--- Deliberately NOT "the first business": a player who bought an Uptown shop mid-tutorial must still
--- resume on the free starter plot instead of jumping the §9 levers.
local function findStarterBusiness(data: ProfileData): string?
	local best: string? = nil
	for _, record in data.businesses do
		local stars = starsOf(record.slabId)
		if stars == nil or not FtueModel.isStarterStars(stars) then
			continue
		end
		if best == nil or record.slabId < best then
			best = record.slabId
		end
	end
	return best
end

--- An owned, empty, non-park ★1–★2 slab this player already holds — the reserved starter plot of an
--- earlier session, which a rejoin must reuse instead of reserving a second one.
local function findReservedSlab(data: ProfileData): string?
	local owned: { string } = {}
	for slabId, held in data.slabs do
		if held == true then
			table.insert(owned, slabId)
		end
	end
	table.sort(owned)
	for _, slabId in owned do
		if not CityLogic.isValidSlabId(slabId) or CityLogic.isParkSlab(slabId) then
			continue
		end
		local stars = starsOf(slabId)
		if stars == nil or not FtueModel.isStarterStars(stars) then
			continue
		end
		if CityStore.businessAt(slabId) ~= nil or findBusiness(data, slabId) ~= nil then
			continue
		end
		return slabId
	end
	return nil
end

--- The world point the walk is measured from: the Central Plaza spawn (§9 step 1) when it exists,
--- else the city centre computed from the layout constants (headless-safe, no plaza required).
local function spawnOrigin(): FtueModel.Origin
	local found = Workspace:FindFirstChild("SpawnLocation", true)
	if found ~= nil and found:IsA("BasePart") then
		local position = (found :: BasePart).Position
		return { x = position.X, z = position.Z }
	end
	local pitch = CityLogic.SLABS_PER_SIDE * CityLogic.SLAB_STUDS + CityLogic.ROAD_STUDS
	return { x = CityLogic.BLOCKS_W * pitch / 2, z = CityLogic.BLOCKS_H * pitch / 2 }
end

--- Every ★1–★2 slab of the city, with the three "not available" flags already resolved. Parks are
--- skipped outright: a free grant must never land on the protected 2x2 park (ADR-014).
local function starterCandidates(): { FtueModel.Candidate }
	local out: { FtueModel.Candidate } = {}
	for _, blockId in CityLogic.allBlockIds() do
		if CityLogic.isParkBlock(blockId) then
			continue
		end
		local stars = CityLogic.blockStars(blockId)
		if not FtueModel.isStarterStars(stars) then
			continue
		end
		for _, slabId in CityLogic.slabsOfBlock(blockId) do
			local x, z = CityLogic.slabCenterWorld(slabId)
			table.insert(out, {
				slabId = slabId,
				x = x,
				z = z,
				stars = stars,
				owned = CityStore.ownerOf(slabId) ~= nil,
				business = CityStore.businessAt(slabId) ~= nil,
				park = CityLogic.isParkSlab(slabId),
			})
		end
	end
	return out
end

-- ── the beacon (§9 step 2) ───────────────────────────────────────────────────────────────────

local function beaconFolder(): Instance
	local existing = Workspace:FindFirstChild(BEACON_FOLDER_NAME)
	if existing ~= nil then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = BEACON_FOLDER_NAME
	folder.Parent = Workspace
	return folder
end

--- Drop this session's column (idempotent: a nil session or an already-destroyed part is a no-op).
local function clearBeacon(session: Session): ()
	local beacon = session.beacon
	session.beacon = nil
	if beacon ~= nil then
		beacon:Destroy()
	end
end

--- Build the teal light column on the reserved slab. Everything visual is pcall-guarded by the caller:
--- a beacon that fails to draw must never cost a player their tutorial.
local function raiseBeacon(session: Session, slabId: string): ()
	clearBeacon(session)
	local x, z = CityLogic.slabCenterWorld(slabId)
	local width = FtueModel.BEACON.width
	local height = FtueModel.BEACON.height
	local part = Instance.new("Part")
	part.Name = `{FtueModel.BEACON.name}_{session.userId}`
	part.Shape = Enum.PartType.Block
	part.Size = Vector3.new(width, height, width)
	part.Position = Vector3.new(x, SLAB_TOP_Y + height / 2, z)
	part.Anchored = true
	part.CanCollide = FtueModel.BEACON.canCollide
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	-- The §7 colour comes from the shared model (asserted against §7 by the spec); the MATERIAL is the
	-- literal Neon the glow needs, and the two are asserted to agree in one place, here.
	part.Color = Color3.fromHex(FtueModel.BEACON.colour)
	part.Material = Enum.Material.Neon
	part.Transparency = FtueModel.BEACON.transparency
	part:SetAttribute("ftueOwner", session.userId)
	part.Parent = beaconFolder()

	-- A low-range light at the foot of the column so the beacon still reads at the 18:00 dusk.
	local light = Instance.new("PointLight")
	light.Name = "Glow"
	light.Color = part.Color
	light.Range = 22
	light.Brightness = 2
	light.Shadows = false
	light.Parent = part

	session.beacon = part
end

-- ── the wire ────────────────────────────────────────────────────────────────────────────────

--- The three levers as the SERVER's own record reports them (`leversSatisfied` is shared with the
--- client's card, so the tick-off the player sees is the server's verdict, not a local guess).
local function leversOf(data: ProfileData, slabId: string?): FtueModel.Levers
	if slabId == nil then
		return { price = false, staff = false, stock = false }
	end
	local record = findBusiness(data, slabId)
	if record == nil then
		return { price = false, staff = false, stock = false }
	end
	local archetype = Catalog.get(record.archetype)
	local slots = if archetype ~= nil then archetype.staffSlots else record.staff
	return FtueModel.leversSatisfied({
		priceMult = record.priceMult,
		staff = record.staff,
		stockAuto = record.stockAuto,
		staffSlots = slots,
	})
end

--- The facts FtueModel advances on, derived from the server's profile (never from a client claim).
local function factsOf(session: Session, data: ProfileData): Facts
	local record = if session.slabId ~= nil
		then findBusiness(data, session.slabId :: string)
		else nil
	return {
		tutorialDone = tutorialDoneNow(session.player, data),
		hasStarterSlab = session.slabId ~= nil,
		hasBusiness = record ~= nil,
		levers = leversOf(data, session.slabId),
	}
end

--- Push the whole FTUE state to the client (one payload, one render path).
local function sync(session: Session): ()
	local event = syncRemote
	local data = DataSystem.get(session.player)
	local slabId = session.slabId
	local record = if data ~= nil and slabId ~= nil
		then findBusiness(data, slabId :: string)
		else nil
	local archetype = if record ~= nil then Catalog.get(record.archetype) else nil
	local levers: FtueModel.Levers = if data ~= nil
		then leversOf(data, slabId)
		else { price = false, staff = false, stock = false }
	local x: number? = nil
	local z: number? = nil
	if slabId ~= nil then
		x, z = CityLogic.slabCenterWorld(slabId :: string)
	end
	local payload = FtueModel.syncPayload({
		step = session.state.step,
		reason = session.reason,
		slabId = slabId,
		archetype = if record ~= nil then record.archetype else nil,
		x = x,
		z = z,
		cash = if data ~= nil then data.cash else nil,
		walkStuds = session.studs,
		-- §9's hire lever is two people, capped by the archetype's own slots.
		staffTarget = if archetype ~= nil then FtueModel.staffTarget(archetype.staffSlots) else nil,
		tutorialDone = if data ~= nil then tutorialDoneNow(session.player, data) else false,
		levers = levers,
	})
	-- QA affordance: the live step is readable straight off the player in Explorer.
	session.player:SetAttribute("ftueStep", session.state.step)
	if event ~= nil then
		event:FireClient(session.player, payload)
	end
end

--- Log one line per transition: the boot-print evidence a critic reads instead of the state table.
local function note(session: Session, label: string): ()
	print(
		`[FTUE] {session.player.Name}: {label} `
			.. `({FtueModel.describe(session.state, session.slabId, session.studs)})`
	)
end

-- ── the tick: the server's own step machine ──────────────────────────────────────────────────

--- Re-derive this session's step from the server's facts and push it when it moved.
--- The §9 pacing floors live in FtueModel.advance, so the tick can run as often as it likes: it only
--- ever enters the NEXT beat, and only once that beat's floor has elapsed.
local function tick(session: Session): ()
	local data = DataSystem.get(session.player)
	if data == nil then
		return
	end
	-- `factsOf` is what detects (and reports) a mid-session reset: it reads `tutorialDoneNow`.
	local facts = factsOf(session, data)
	-- ROUND-10 #5: a reset absorbed this session closes the tutorial instead of letting the run rule
	-- walk a state machine whose entitlement was already spent (the beacon points at a slab the
	-- registry no longer holds). One line, one transition, no second starter card.
	if FtueLatch.peek(latch, session.userId).resetSeen and session.state.step ~= "done" then
		session.state = FtueModel.newState("done", session.state.startedAt, false)
		clearBeacon(session)
		note(session, "closed by a mid-session reset (completed-skipped)")
		sync(session)
		return
	end
	local moved, entered = FtueModel.advance(session.state, os.clock(), facts)
	if entered == nil then
		return
	end
	session.state = moved
	if entered == "done" then
		clearBeacon(session)
	end
	note(session, `step {entered}`)
	sync(session)
end

-- ── the starter entitlement (§9 step 2) ─────────────────────────────────────────────────────

--- Grant the free starter slab and return it with the measured walk, or nil when the city has no
--- ★1–★2 plot left (a 20-block district pair: effectively never, but answered honestly).
local function reserveStarterSlab(player: Player, data: ProfileData): (string?, number?)
	local existing = findReservedSlab(data)
	if existing ~= nil then
		local x, z = CityLogic.slabCenterWorld(existing)
		local origin = spawnOrigin()
		local studs = FtueModel.distance(origin.x, origin.z, x, z)
		return existing, studs
	end

	local slabId, studs = FtueModel.chooseStarterSlab(starterCandidates(), spawnOrigin())
	if slabId == nil or studs == nil then
		return nil, nil
	end

	-- Claim it in the CITY REGISTRY first: `claimSlab` is the atomic "nobody owns this" test, so a
	-- race with a purchase or a QA grant resolves in exactly one winner and this is the loser.
	if not CityStore.claimSlab(slabId, player.UserId) then
		return nil, nil
	end
	data.slabs[slabId] = true
	CityStore.markDirty()
	print(
		`[FTUE] {player.Name}: starter slab {slabId} reserved (free, ADR-012) {math.floor(
			studs + 0.5
		)} ` .. `studs from the plaza spawn`
	)
	-- The ownership snapshot has to reach the client (map dot, and the placement gate below).
	attempt("CitySync after the starter reservation", function()
		CitySystem.syncPlayer(player)
	end)
	return slabId, studs
end

-- ── the starter card (§9 step 3) ────────────────────────────────────────────────────────────

--- The §5 record a starter business is built with. Field-for-field BusinessSystem.newRecord, with the
--- two ADR-012 differences documented in FtueModel: zero staff (the player is the first shopkeeper)
--- and a stamped economics pair, so two Bakeries trade differently from day one (ADR-002).
local function starterRecord(
	slabId: string,
	archetypeId: string,
	staffSlots: number
): BusinessRecord
	local record: BusinessRecord = {
		slabId = slabId,
		archetype = archetypeId,
		priceMult = 1,
		stockAuto = true,
		quality = 1,
		upgrades = { supplier = 0, utilities = 0, training = 0 },
		staff = FtueModel.starterStaff(staffSlots),
		manager = false,
		campaignUntil = 0,
		streak = 0,
		decliningDays = 0,
		ledger = {},
	}
	-- Deterministic per (archetype, slab), never re-rolled — the same rule the paid path stamps.
	BusinessLogic.stampEconomics(record, archetypeId, slabId)
	return record
end

--- Place the starter business FREE through the production collaborators, pay the signing bonus and
--- hand the client the SAME reply the paid path sends. Returns (ok, reason?).
local function placeStarter(
	player: Player,
	data: ProfileData,
	session: Session,
	archetypeId: string
): (boolean, string?)
	local archetype = Catalog.get(archetypeId)
	if archetype == nil then
		return false, "unknown-archetype"
	end
	if not FtueModel.isStarterCard(archetypeId) then
		return false, "not-a-starter-card"
	end
	if
		session.state.step ~= "place"
		and session.state.step ~= "walk"
		and session.state.step ~= "greet"
	then
		return false, "wrong-step"
	end
	local slabId = session.slabId
	if slabId == nil then
		return false, "no-slab"
	end
	if findBusiness(data, slabId) ~= nil then
		return false, "already-placed"
	end

	-- Real server facts, exactly what the paid path feeds BusinessLogic before it charges. The ONE
	-- difference is `buildCost = 0`: the starter build is the ADR-012 free entitlement, so the guard
	-- still refuses an unlocked/unowned/occupied/out-of-permits placement, it just cannot refuse a
	-- player for the 800 studs a Bakery normally costs (a fresh wallet holds 500).
	local ok, reason = BusinessLogic.validatePlace({
		permit = data.permits,
		cash = data.cash,
		slabOwned = CityStore.ownerOf(slabId) == player.UserId and data.slabs[slabId] == true,
		slabEmpty = CityStore.businessAt(slabId) == nil,
		archetypeUnlocked = archetype.unlockPermit <= data.permits,
		buildCost = 0,
		businessesCount = #data.businesses,
		parkBlock = CityLogic.isParkSlab(slabId),
	})
	if not ok then
		return false, reason or "invalid"
	end

	local record = starterRecord(slabId, archetypeId, archetype.staffSlots)
	table.insert(data.businesses, record)
	CityStore.registerBusiness(slabId, record)
	CityStore.markDirty()

	-- ADR-012 signing bonus: 500 -> 700, paid BEFORE the reply so the one payload that lands carries
	-- the final balance and the HUD never shows a stale wallet.
	data.cash = FtueModel.cashAfterStarter(data.cash)

	-- Cosmetic draws: a failure is logged, never a reason to undo a placement that already happened.
	local drawn, modelOrErr = pcall(BuildingsSystem.placeBusiness, slabId, record)
	if drawn then
		local model = modelOrErr :: Model?
		if model ~= nil then
			model:SetAttribute("charm", record.charm)
			model:SetAttribute("upkeepQuirk", record.upkeepQuirk)
		end
	else
		warn(`[FTUE] building for {slabId} not drawn: {modelOrErr}`)
	end
	local cleared, clearErr = pcall(FillerClear.clearSlab, slabId)
	if not cleared then
		warn(`[FTUE] filler on {slabId} not cleared: {clearErr}`)
	end

	-- The beacon's job is done the moment the shop exists.
	clearBeacon(session)

	-- The SAME reply the paid path fires, so the client's existing consumers (BusinessPlaceReply ->
	-- business records + cash + chips + map) do all the UI work and the FTUE needs no second path.
	local placeReply = Net.remote("BusinessPlaceReply")
	placeReply:FireClient(player, {
		ok = true,
		slabId = slabId,
		archetype = archetypeId,
		cash = data.cash,
	})

	-- §9 step 3 is complete the moment the shop stands: the levers open now (the 40 s floor paces the
	-- LEDGER, not the card the player already acted on).
	session.state = FtueModel.newState("levers", session.state.startedAt, session.state.timed)
	note(session, `starter {archetypeId} placed FREE on {slabId}, cash {data.cash} (+200 bonus)`)
	sync(session)
	return true, nil
end

-- ── the ledger card (§9 step 5) ─────────────────────────────────────────────────────────────

--- Persist the §5 flags once the ledger explainer has been read. Idempotent, and it refuses to be the
--- first thing a session does: the step machine only admits `done` from `ledger`, which the server
--- itself only enters once its own record satisfies all three levers.
local function completeTutorial(data: ProfileData, session: Session): (boolean, string?)
	local ok, reason = FtueModel.canAdvance(session.state, "done", os.clock())
	if not ok then
		return false, reason
	end
	if findBusiness(data, session.slabId :: string) == nil then
		return false, "no-business"
	end
	local flags = data.flags
	local persisted = FtueModel.doneFlags()
	flags.tutorialDone = persisted.tutorialDone
	flags.advisorDone = persisted.advisorDone
	FtueLatch.markWalked(latch, session.userId)
	session.state = FtueModel.newState("done", session.state.startedAt, session.state.timed)
	clearBeacon(session)
	note(session, "ledger acknowledged - flags.tutorialDone persisted")
	sync(session)
	return true, nil
end

-- ── requests ───────────────────────────────────────────────────────────────────────────────

local function onRequest(player: Player, action: unknown, argument: unknown): ()
	local name = FtueModel.validRequest(action)
	if name == nil then
		warn(`[FTUE] {player.Name}: unknown request {tostring(action)}`)
		return
	end
	if not limiter:allow(tostring(player.UserId)) then
		warn(`[FTUE] {player.Name}: request rate-limited ({name})`)
		return
	end
	local session = sessions[player.UserId]
	if session == nil then
		warn(`[FTUE] {player.Name}: request before the session opened ({name})`)
		return
	end
	local data = DataSystem.waitReady(player, PROFILE_WAIT_SECONDS)
	if data == nil then
		warn(`[FTUE] {player.Name}: no profile for {name}`)
		return
	end

	if name == FtueModel.REQUEST.place then
		if not FtueModel.isStarterCard(argument) then
			warn(`[FTUE] {player.Name}: refused starter card {tostring(argument)}`)
			return
		end
		local placed, reason = placeStarter(player, data, session, argument :: string)
		if not placed then
			warn(`[FTUE] {player.Name}: starter placement refused ({tostring(reason)})`)
			-- Tell the client so the card can say why instead of hanging on "placing...".
			local event = syncRemote
			if event ~= nil then
				event:FireClient(
					player,
					FtueModel.syncPayload({
						step = session.state.step,
						reason = `refused:{tostring(reason)}`,
						slabId = session.slabId,
						cash = data.cash,
						walkStuds = session.studs,
						levers = leversOf(data, session.slabId),
					})
				)
			end
		end
		return
	end

	-- name == "step": the only acknowledgement left is the ledger card's "Got it".
	if argument ~= ACK_DONE then
		warn(`[FTUE] {player.Name}: unknown step acknowledgement {tostring(argument)}`)
		return
	end
	local completed, reason = completeTutorial(data, session)
	if not completed then
		warn(`[FTUE] {player.Name}: ledger ack refused ({tostring(reason)})`)
	end
end

-- ── session lifecycle ──────────────────────────────────────────────────────────────────────

--- Open (or resume) the FTUE for one player. Everything is derived from the PROFILE, so a rejoin
--- continues where the player was instead of replaying the greeting at somebody who already built.
local function beginSession(player: Player): ()
	local data = DataSystem.waitReady(player, PROFILE_WAIT_SECONDS)
	if data == nil then
		warn(`[FTUE] {player.Name}: profile never became ready - FTUE skipped`)
		return
	end

	local tutorialDone = tutorialDoneNow(player, data)
	local businessSlab = findStarterBusiness(data)
	-- Did this profile already hold a plot BEFORE this join? That is the difference between "first
	-- run" (start at the greeting and let the clock walk the beats) and "resume" (drop the player
	-- back where they were). `reserveStarterSlab` reuses an existing reservation, so asking AFTER it
	-- would make every fresh session look like a resume.
	local resumed = businessSlab ~= nil or findReservedSlab(data) ~= nil
	local reason = "greet"
	local slabId: string? = nil
	local studs: number? = nil

	if tutorialDone then
		reason = "returning"
		slabId = businessSlab
	else
		if businessSlab ~= nil then
			-- Placed on an earlier session: the business is the anchor (the levers/ledger steps need
			-- its record) and NO second plot is reserved — the entitlement was already spent.
			slabId = businessSlab
			local x, z = CityLogic.slabCenterWorld(businessSlab)
			local origin = spawnOrigin()
			studs = FtueModel.distance(origin.x, origin.z, x, z)
		else
			-- §9 step 2: the reservation happens BEFORE the greeting ends, so the beacon is already
			-- up when the advisor line is done.
			slabId, studs = reserveStarterSlab(player, data)
		end
		if slabId == nil then
			reason = "city-full"
		elseif resumed then
			reason = "resume"
		end
	end

	local levers = leversOf(data, slabId)
	-- FIRST RUN: §9 always starts at the greeting, and the 2 s tick walks it forward on the clock
	-- (greet at 0 s, walk at 5 s, starter card at 20 s). A join state must never shortcut that: the
	-- reservation made one line above is exactly why `stepForFacts` alone would answer "place".
	local step: Step
	if not tutorialDone and not resumed then
		step = "greet"
	else
		step = FtueModel.stepForFacts({
			tutorialDone = tutorialDone,
			hasStarterSlab = slabId ~= nil,
			hasBusiness = findBusiness(data, slabId or "") ~= nil,
			levers = levers,
		})
	end
	-- §9 pacing floors pace a FIRST run from the greeting; a resumed session already paid that time.
	local timed = not tutorialDone and step == "greet"

	local session: Session = {
		userId = player.UserId,
		player = player,
		state = FtueModel.newState(step, os.clock(), timed),
		reason = reason,
		slabId = slabId,
		studs = studs,
		beacon = nil,
	}
	sessions[player.UserId] = session

	-- The beacon only exists while there is something to walk to.
	local anchorSlab = slabId
	if anchorSlab ~= nil and step ~= "done" then
		attempt(`beacon on {anchorSlab} not drawn`, function()
			raiseBeacon(session, anchorSlab :: string)
		end)
	end

	note(session, `session opened ({reason})`)
	sync(session)
	-- Belt and braces: the first payload can be fired before the client has connected its listener
	-- (it resolves FtueSync at boot, which races a fast join). One repeat 3 s later costs nothing and
	-- means a missed first payload can never leave the HUD without a tutorial.
	task.delay(3, function()
		if sessions[player.UserId] == session then
			sync(session)
		end
	end)
end

--- End one session: the column must never outlive the tutorial (or the player).
local function endSession(player: Player): ()
	local session = sessions[player.UserId]
	if session == nil then
		return
	end
	sessions[player.UserId] = nil
	-- ROUND-10 #5: the latches are per SESSION, so a rejoin after a reset is a fresh session and §9
	-- legitimately replays (the "only a fresh join re-arms" half of the fix).
	FtueLatch.forget(latch, player.UserId)
	clearBeacon(session)
end

-- ── public surface ─────────────────────────────────────────────────────────────────────────

--- Read-only FTUE snapshot for one player (nil before their session opens). QA and the critic read
--- this instead of guessing from the HUD, and every number comes from the profile, not a cache.
function FTUESystem.state(userId: number): FtueSnapshot?
	local session = sessions[userId]
	if session == nil then
		return nil
	end
	local data = DataSystem.get(session.player)
	local record = if data ~= nil and session.slabId ~= nil
		then findBusiness(data, session.slabId :: string)
		else nil
	return {
		userId = userId,
		step = session.state.step,
		reason = session.reason,
		slabId = session.slabId,
		archetype = if record ~= nil then record.archetype else nil,
		studs = session.studs,
		placed = record ~= nil,
		tutorialDone = if data ~= nil then tutorialDoneNow(session.player, data) else false,
		resetSkipped = FtueLatch.peek(latch, userId).resetSeen,
		cash = if data ~= nil then data.cash else nil,
		levers = if data ~= nil then leversOf(data, session.slabId) else nil,
		describe = FtueModel.describe(session.state, session.slabId, session.studs),
	}
end

--- Wire the remotes, the join heal and the 2 s step tick. Idempotent (the bootstrap may re-require).
local function init(): ()
	if inited then
		return
	end
	inited = true

	-- The city registry must be live before a reservation can be claimed (idempotent; CitySystem
	-- normally got here first).
	CityStore.init()

	syncRemote = Net.remote("FtueSync")
	requestRemote = Net.remote("FtueRequest")

	local request = requestRemote
	if request ~= nil then
		request.OnServerEvent:Connect(Net.guard("FtueRequest", onRequest))
	end

	local function onPlayerAdded(player: Player)
		task.spawn(beginSession, player)
	end

	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
	Players.PlayerRemoving:Connect(endSession)

	-- The step machine's heartbeat: greet -> walk -> place are clock-driven, levers -> ledger are
	-- fact-driven, and the ledger -> done step is the client's one acknowledgement.
	task.spawn(function()
		while true do
			task.wait(TICK_SECONDS)
			for _, session in sessions do
				attempt(`tick for {session.player.Name}`, function()
					tick(session)
				end)
			end
		end
	end)

	print(
		"[FTUESystem] ready (FtueSync / FtueRequest, starter slab reservation + teal beacon, "
			.. "free starter card + "
			.. `{FtueModel.SIGNING_BONUS} signing bonus, three-lever walkthrough, ledger explainer, `
			.. "flags.tutorialDone)"
	)
end

FTUESystem.init = init

return FTUESystem
