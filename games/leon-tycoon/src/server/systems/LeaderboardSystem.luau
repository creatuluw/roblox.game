--!strict
-- src/server/systems/LeaderboardSystem.luau
-- The two global leaderboards (ADR-015, GAME_SPEC §4 LeaderboardSystem, §5, §11; LTY-19 + LTY-20).
--
-- Owns: two OrderedDataStore boards + the replicated read-only board snapshot.
--   * "LTY_BusinessCount_v1" — businesses owned, descending.
--   * "LTY_AvgNet_v1"        — trailing-7-settlement net over ALL his businesses / business count,
--                              x100 integers, players with fewer than two businesses absent.
-- Both are written once per daily settlement for every player this server holds a profile for, and
-- the pure maths (window sum, min-2 filter, x100 floor, desc ranking, top-25 cut, the 6 s/key
-- throttle decision) lives in src/shared/LeaderboardLogic.luau where Lune can test it. This file
-- only gathers engine facts: profiles, DataSystem, OrderedDataStore, remotes, the clock.
--
-- ADR-002 determinism: a board value is a READ of the persisted ledger ring, never a running
-- accumulator, so replaying the same day produces the same integer and a player who never settles
-- cannot drift. Nothing here feeds the demand simulation, the net line or the permit chain.
--
-- WHEN IT WRITES (and why it is decoupled):
--   1. `settlementLoop` sleeps until the next settlement instant + SETTLE_SETTLE_DELAY_SECONDS and
--      writes then. It never pokes SettlementSystem, so a settlement always lands first.
--   2. The exported `SettlementSystem.runSettlement` is WRAPPED (not modified) so a QA
--      `Settlement.run {}` — which goes through the module table — writes immediately too. The
--      06:00 scheduler calls its own local function, which is exactly why (1) exists.
--   3. A player join writes that player's two keys once his profile is loaded, so a returning
--      player's row is his current one rather than his last session's.
--   Writes are idempotent by construction: recomputing a board from the same ledgers is the same
--   number, so a duplicate write costs one throttled store call and nothing else.
--
-- STUDIO: OrderedDataStore writes need API services, which Studio normally has off. Every store
-- call is pcall'd; the first failure prints ONE warning and the boards continue to be served from
-- memory, with `studioPreview = true` so the plaza walls and the panel print the STUDIO PREVIEW
-- tag instead of pretending (round-04: the flag is true whenever the STORE IS DOWN, not only when
-- sample rows had to be substituted - round-03b: "the boot log promises a banner no pixel shows").
-- A settlement, profile load or board read can never be lost to a disabled DataStore.
--
-- READABLE SURFACE (round-04 decision, round-03b C16 gap 3): the 3D plaza walls carry the HEADER and
-- a five-row read, and the client panel (src/client/ui/LeaderboardPanel.luau) is declared the readable
-- surface for row text: 18 px rows on a cream card inside the CityMap screen, versus a SurfaceGui read
-- from 20+ studs.
--
-- ROUND-10 #5 (round-09 wart 6: "wall text illegible at plaza distance"): the wall row font is now
-- sized by arithmetic instead of inherited from a 6-row budget. src/shared/WallText.luau owns the
-- contract - an 8.5-stud face buys 5 rows in its 0.72-fraction well, i.e. a 1.224-stud band and a
-- ~0.88-stud cap height against a 0.80-stud floor - and src/server/systems/PlazaSystem.luau applies
-- it and prints the derivation at boot. The two rows that went to legibility are not lost content:
-- the wall's footer names the board and `TOP 25 DESC`, and the map panel scrolls the full top 25.
-- tests/wall_text.spec.luau asserts the floor for every wall height, so a shorter wall cannot quietly
-- regress to 0.58-stud glyphs.
--
-- READ PATH: `Net.remote("LeaderboardSync")` fires one snapshot per player on join and on every
-- write (top-25 rows x2, the viewer's rank even when he is outside the cut). No per-frame traffic:
-- a write is the only trigger. `snapshot()` / `subscribe()` are the server-side surface the plaza
-- walls use, so the walls do not need the remote at all.
--
-- Cross-server rows: on init both stores are read back (top 25 each) and players who are NOT on
-- this server are reconstructed from their persisted integers — the count store gives the business
-- count exactly, and because `avg == floor(windowNet / businesses x 100)` the avg store's integer
-- inverts back to a `windowNet` that reproduces the identical integer. They carry a
-- "Player <id>" name unless the name lookup succeeds, and live data always overrides them.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Game = ReplicatedStorage:WaitForChild("Game")
local Net = require(Game:WaitForChild("Net"))
local LeaderboardLogic = require(Game:WaitForChild("LeaderboardLogic"))
local ClockLogic = require(Game:WaitForChild("ClockLogic"))

local DataSystem = require(script.Parent.DataSystem)

type Snapshot = LeaderboardLogic.Snapshot
type Portfolio = LeaderboardLogic.Portfolio
type Entry = LeaderboardLogic.Entry
type BoardKind = LeaderboardLogic.BoardKind
type LedgerLine = LeaderboardLogic.LedgerLine

local BOARD_KINDS: { BoardKind } = { "count", "avg" }
-- Rows read back from the store per board (the rendered cut is the same 25).
local STORE_PAGE_SIZE = LeaderboardLogic.TOP_N
-- ADR-002 / settlement ordering: write this long after the settlement instant, so the ledger lines
-- the boards read are the ones that settlement just wrote.
local SETTLE_SETTLE_DELAY_SECONDS = 10
-- A join waits this long for the profile before giving up on the write (the row then arrives with
-- the next settlement instead).
local PROFILE_WAIT_SECONDS = 10
-- Name lookup for a cross-server row is one web call: cache it, never block a board on it.
local NAME_MAX_CHARS = 40

type ValueMap = { [number]: number }

type LeaderboardModule = {
	init: () -> (),
	-- The current snapshot for one viewer (nil = no local highlight). Nil until init.
	snapshot: (localUserId: number?) -> Snapshot?,
	-- Repaint hook for the plaza walls: called with the shared snapshot on every write.
	subscribe: (listener: (Snapshot) -> ()) -> () -> (),
	-- Bumped on every publish; a cheap "did anything change" probe for a poll-based consumer.
	revision: () -> number,
	-- Force a write now (QA / playtest evidence). Returns the number of keys actually written.
	writeNow: (reason: string?) -> number,
	-- The last day a write ran for (-1 before the first).
	lastWriteDay: () -> number,
	-- true once OrderedDataStore answered; false after a failure (Studio with API services off).
	storeAvailable: () -> boolean,
	BOARD_NAMES: { [BoardKind]: string },
}

-- The board values this server knows: every write lands here, and `hydrateFromStore` seeds it with
-- the persisted top 25 on boot. Online players are measured from their live profiles (which always
-- wins); everyone else is rendered from this map, so a row does not vanish the moment its owner
-- leaves. Two explicit buckets instead of one union-keyed table: Luau cannot resolve `t[kind]` on a
-- record type, and the accessors below keep every call site honest about which board it means.
local persisted: { count: ValueMap, avg: ValueMap } = { count = {}, avg = {} }
local knownNames: { [number]: string } = {}
-- Throttle stamps (os.clock, monotonic) keyed by "store:userId" (LeaderboardLogic.throttleKey).
local writeStamps: { [string]: number } = {}
-- nil = untried, true = the stores answered, false = API services off (Studio).
local storeState: boolean? = nil
local storeWarningPrinted = false
local lastWriteDay = -1
local revision = 0
local latest: Snapshot? = nil
local listeners: { (Snapshot) -> () } = {}
local boardRemote: RemoteEvent? = nil
local inited = false

--- Seconds added to os.time() by Studio QA (QACommands.state.timeOffset); 0 when absent.
local function qaTimeOffset(): number
	local sibling = script.Parent:FindFirstChild("QACommands")
	if sibling == nil or not sibling:IsA("ModuleScript") then
		return 0
	end
	local loaded, module = pcall(require, sibling :: ModuleScript)
	if not loaded or type(module) ~= "table" then
		return 0
	end
	local qaState = (module :: { [string]: unknown }).state
	if type(qaState) ~= "table" then
		return 0
	end
	local offset = (qaState :: { [string]: unknown }).timeOffset
	if type(offset) ~= "number" then
		return 0
	end
	return offset
end

--- The board clock: real time plus the Studio QA offset, the same clock the settlement uses.
local function nowSeconds(): number
	return os.time() + qaTimeOffset()
end

local function currentDay(): number
	return ClockLogic.dayIndexAt(nowSeconds())
end

--- The day the settlement loop last settled (SettlementSystem's own counter), or today.
local function settledDay(): number
	local sibling = script.Parent:FindFirstChild("SettlementSystem")
	if sibling == nil or not sibling:IsA("ModuleScript") then
		return currentDay()
	end
	local loaded, module = pcall(require, sibling :: ModuleScript)
	if not loaded or type(module) ~= "table" then
		return currentDay()
	end
	local read = (module :: { [string]: unknown }).lastSettledDay
	if type(read) ~= "function" then
		return currentDay()
	end
	local ok, value = pcall(read :: () -> number)
	if not ok or type(value) ~= "number" then
		return currentDay()
	end
	return if value >= 0 then value else currentDay()
end

local function persistedOf(kind: BoardKind): ValueMap
	if kind == "avg" then
		return persisted.avg
	end
	return persisted.count
end

local function setPersisted(kind: BoardKind, bucket: ValueMap): ()
	if kind == "avg" then
		persisted.avg = bucket
	else
		persisted.count = bucket
	end
end

--- Warn once when OrderedDataStore is not usable (Studio with API services off) and degrade to
--- memory. Never fatal: a settlement must not fail because telemetry has nowhere to go.
local function markStoreUnavailable(reason: unknown): ()
	storeState = false
	if storeWarningPrinted then
		return
	end
	storeWarningPrinted = true
	warn(
		`[LeaderboardSystem] OrderedDataStore unavailable ({reason}) - boards stay IN MEMORY this `
			.. `session and the walls/panel show STUDIO PREVIEW. Writes resume on a live server.`
	)
end

local function orderedStore(kind: BoardKind): OrderedDataStore?
	if storeState == false then
		return nil
	end
	local ok, store = pcall(function(): OrderedDataStore
		return game:GetService("DataStoreService")
			:GetOrderedDataStore(LeaderboardLogic.storeName(kind))
	end)
	if not ok then
		markStoreUnavailable(store)
		return nil
	end
	return store :: OrderedDataStore
end

--- One OrderedDataStore write. Returns true when the store accepted it (or was correctly skipped
--- by the 6 s/key throttle); `false` means the value lives in memory only. `force` bypasses the
--- throttle — QA evidence only, never the settlement path (GAME_SPEC §4 caps writes at 6 s/key).
local function writeKey(
	kind: BoardKind,
	userId: number,
	name: string,
	value: number,
	force: boolean?
): boolean
	knownNames[userId] = name
	-- Mirror the write: the map is what the board renders from, online or not.
	persistedOf(kind)[userId] = value

	local key = LeaderboardLogic.throttleKey(kind, userId)
	local now = os.clock()
	if force ~= true and not LeaderboardLogic.shouldWrite(writeStamps[key], now) then
		return true
	end
	writeStamps[key] = now

	local store = orderedStore(kind)
	if store == nil then
		return false
	end
	local ok, err = pcall(function(): boolean
		store:SetAsync(tostring(math.floor(userId)), math.floor(value))
		return true
	end)
	if not ok then
		markStoreUnavailable(err)
		return false
	end
	storeState = true
	return true
end

--- Drop a key: the player no longer qualifies (0 businesses on the count board, fewer than two on
--- the average board). Memory first, then the store, so a refusal to delete can never fake a row.
local function clearKey(kind: BoardKind, userId: number, force: boolean?): boolean
	local had = persistedOf(kind)[userId] ~= nil
	persistedOf(kind)[userId] = nil
	local key = LeaderboardLogic.throttleKey(kind, userId)
	local now = os.clock()
	if force ~= true and not LeaderboardLogic.shouldWrite(writeStamps[key], now) then
		return had
	end
	writeStamps[key] = now
	local store = orderedStore(kind)
	if store == nil then
		return had
	end
	local ok, err = pcall(function(): boolean
		store:RemoveAsync(tostring(math.floor(userId)))
		return true
	end)
	if not ok then
		markStoreUnavailable(err)
	end
	return had
end

--- Re-read both stores' top 25 into `persisted` (cross-server + previous-run rows).
local function hydrateFromStore(): number
	local restored = 0
	for _, kind: BoardKind in BOARD_KINDS do
		local store = orderedStore(kind)
		if store == nil then
			continue
		end
		local ok, page = pcall(function(): { any }
			local pages = store:GetSortedAsync(false, STORE_PAGE_SIZE)
			return pages:GetCurrentPage()
		end)
		if not ok then
			markStoreUnavailable(page)
			continue
		end
		storeState = true
		local bucket: { [number]: number } = {}
		for _, raw in page :: { any } do
			local item = raw :: { key: string, value: number }
			local userId = tonumber(item.key)
			local value = item.value
			if userId == nil or userId % 1 ~= 0 or type(value) ~= "number" then
				continue
			end
			bucket[math.floor(userId)] = math.floor(value)
			restored += 1
		end
		setPersisted(kind, bucket)
	end
	return restored
end

--- Display name for a userId that is not on this server (a persisted board row).
local function nameFor(userId: number): string
	local known = knownNames[userId]
	if known ~= nil then
		return known
	end
	local ok, name = pcall(function(): string
		return Players:GetNameFromUserIdAsync(userId)
	end)
	if ok and type(name) == "string" and #name > 0 then
		local trimmed = if #name > NAME_MAX_CHARS then string.sub(name, 1, NAME_MAX_CHARS) else name
		knownNames[userId] = trimmed
		return trimmed
	end
	return `Player {userId}`
end

--- One online player as a board portfolio, or nil when his profile is not loaded yet.
local function portfolioOf(player: Player): Portfolio?
	local data = DataSystem.get(player)
	if data == nil then
		return nil
	end
	local lines: { LedgerLine } = {}
	for _, record in data.businesses do
		for _, line in record.ledger do
			table.insert(lines, { day = line.day, net = line.net })
		end
	end
	return {
		userId = player.UserId,
		name = player.DisplayName,
		businesses = #data.businesses,
		lines = lines,
	}
end

--- One reconstructed portfolio for a persisted (offline / other-server) row: the count store gives
--- the business count exactly, and because `avg == floor(windowNet / businesses x 100)` the avg
--- store's integer inverts back to a `windowNet` that reproduces the identical integer.
--- Deterministic day 0 keeps the reconstructed line inside any window the real rows use.
local function persistedPortfolio(userId: number, businesses: number, avg: number?): Portfolio
	local lines: { LedgerLine } = {}
	if avg ~= nil then
		table.insert(lines, {
			day = 0,
			net = (avg * businesses) / LeaderboardLogic.AVG_SCALE,
		})
	end
	return { userId = userId, name = nameFor(userId), businesses = businesses, lines = lines }
end

--- Cross-server rows: players persisted in the store who are not on this server.
local function persistedPortfolios(online: { [number]: boolean }): { Portfolio }
	local out: { Portfolio } = {}
	local counts = persisted.count
	local avgs = persisted.avg
	for userId, businesses in counts do
		if online[userId] == true or businesses < 1 then
			continue
		end
		table.insert(out, persistedPortfolio(userId, businesses, avgs[userId]))
	end
	for userId, avg in avgs do
		if online[userId] == true or counts[userId] ~= nil then
			continue
		end
		-- An avg row implies at least the ADR-015 floor of two businesses.
		table.insert(out, persistedPortfolio(userId, LeaderboardLogic.MIN_BUSINESSES, avg))
	end
	return out
end

--- Every portfolio the boards can see: online players first (live wins), then persisted rows.
local function portfolios(): { Portfolio }
	local out: { Portfolio } = {}
	local online: { [number]: boolean } = {}
	for _, player in Players:GetPlayers() do
		local portfolio = portfolioOf(player)
		if portfolio == nil then
			continue
		end
		online[player.UserId] = true
		table.insert(out, portfolio)
	end
	for _, item in persistedPortfolios(online) do
		table.insert(out, item)
	end
	return out
end

--- Build a snapshot for one viewer from ONE profile pass. `entries` is passed in so a publish reuses
--- it for every viewer (one profile read per write, not one per player).
---
--- STUDIO PREVIEW, honestly (round-03b: "the boot log promises a banner the panel never renders").
--- `LeaderboardLogic.snapshotFrom` only marks `studioPreview` when it had to substitute SAMPLE rows,
--- so a Studio session with real in-memory rows (OrderedDataStore refused: API access off) shipped
--- `studioPreview = false` and every renderer hid its tag over boards that are NOT the global ones.
--- Store-down now means preview, rows real or not: the panel's existing `StudioTag` and the plaza
--- wall's corner tag are the consumers and neither needed a change.
local function snapshotFrom(entries: { Entry }, day: number, localUserId: number?): Snapshot
	local snapshot = LeaderboardLogic.snapshotFrom(entries, {
		day = day,
		revision = revision,
		localUserId = localUserId,
		studioPreview = RunService:IsStudio(),
	})
	if RunService:IsStudio() and storeState == false and not snapshot.studioPreview then
		local tagged = table.clone(snapshot)
		tagged.studioPreview = true
		return tagged
	end
	return snapshot
end

local function buildSnapshot(localUserId: number?): Snapshot
	return snapshotFrom(
		LeaderboardLogic.measureOwn(portfolios(), LeaderboardLogic.WINDOW_DAYS),
		settledDay(),
		localUserId
	)
end

--- Tell every subscriber (the plaza walls) and every client about the new boards. One remote fire
--- per player per write: the payload is the boards, not a per-frame heartbeat.
local function publish(): Snapshot
	revision += 1
	local entries = LeaderboardLogic.measureOwn(portfolios(), LeaderboardLogic.WINDOW_DAYS)
	local day = settledDay()
	local shared = snapshotFrom(entries, day, nil)
	latest = shared

	for _, listener in listeners do
		task.spawn(function()
			local ok, err = pcall(function(): boolean
				listener(shared)
				return true
			end)
			if not ok then
				warn(`[LeaderboardSystem] board listener failed: {err}`)
			end
		end)
	end

	local event = boardRemote
	if event ~= nil then
		for _, player in Players:GetPlayers() do
			local payload = snapshotFrom(entries, day, player.UserId)
			event:FireClient(player, payload)
		end
	end
	return shared
end

--- Write both boards for every player whose profile is loaded. `force` skips the 6 s/key throttle
--- (QA evidence only). Returns the number of store keys actually written.
local function writeBoards(reason: string, force: boolean?): number
	local day = settledDay()
	local written = 0
	local refused = 0
	local removed = 0
	for _, player in Players:GetPlayers() do
		local portfolio = portfolioOf(player)
		if portfolio == nil then
			continue
		end
		local entry: Entry = {
			userId = portfolio.userId,
			name = portfolio.name,
			businesses = portfolio.businesses,
			windowNet = LeaderboardLogic.windowNet(portfolio, LeaderboardLogic.WINDOW_DAYS),
		}
		for _, kind: BoardKind in BOARD_KINDS do
			local value = LeaderboardLogic.writeValue(kind, entry)
			if value == nil then
				if clearKey(kind, player.UserId, force) then
					removed += 1
				end
				continue
			end
			-- Called for its throttle + store side effect; the value is already stamped on entry.
			local ok = writeKey(kind, player.UserId, player.DisplayName, value, force)
			if ok then
				written += 1
			else
				refused += 1
			end
			print(
				`[LeaderboardSystem] {kind} {player.Name} = {value}`
					.. ` ({LeaderboardLogic.label(kind, value)}, `
					.. `{entry.businesses} business(es), window net {entry.windowNet})`
			)
		end
	end
	lastWriteDay = math.max(lastWriteDay, day)
	local snapshot = publish()
	print(
		`[LeaderboardSystem] {reason}: day {day}, {written} key(s) written, {refused} kept in memory `
			.. `only, {removed} removed; boards count {snapshot.count.total} / avg {snapshot.avg.total} `
			.. `(count store {LeaderboardLogic.storeName("count")})`
	)
	return written
end

--- The settlement hook (1): write a few seconds after the settlement instant, then sleep to the
--- next one. Uses the QA-aware clock, so a clock fast-forward moves the write with the settlement.
local function settlementLoop(): ()
	while true do
		local now = nowSeconds()
		local nextAt = ClockLogic.nextSettlementAt(now)
		task.wait(math.max(1, nextAt - now) + SETTLE_SETTLE_DELAY_SECONDS)
		local ok, err = pcall(writeBoards, "settlement")
		if not ok then
			warn(`[LeaderboardSystem] settlement write failed: {err}`)
		end
	end
end

--- The settlement hook (2): wrap the EXPORTED runSettlement so a QA `Settlement.run {}` (and any
--- other module-table caller) also produces a write. The 06:00 scheduler calls its own local
--- function, which cannot be wrapped — `settlementLoop` covers that path. Decoupled on purpose:
--- SettlementSystem keeps owning the money and knows nothing about boards.
local function hookSettlement(): boolean
	local sibling = script.Parent:FindFirstChild("SettlementSystem")
	if sibling == nil or not sibling:IsA("ModuleScript") then
		return false
	end
	local loaded, module = pcall(require, sibling :: ModuleScript)
	if not loaded or type(module) ~= "table" then
		return false
	end
	local target = module :: { [string]: unknown }
	local original = target.runSettlement
	if type(original) ~= "function" then
		return false
	end
	if target.__leaderboardHooked == true then
		return true
	end
	target.__leaderboardHooked = true

	local run = original :: (number | Player, { [string]: unknown }?) -> unknown
	target.runSettlement = function(dayOrPlayer: number | Player, options: { [string]: unknown }?)
		local report = run(dayOrPlayer, options)
		local already = if type(report) == "table"
			then (report :: { [string]: unknown }).alreadySettled == true
			else false
		if not already then
			task.defer(function()
				local ok, err = pcall(writeBoards, "settlement (hooked)")
				if not ok then
					warn(`[LeaderboardSystem] hooked write failed: {err}`)
				end
			end)
		end
		return report
	end
	return true
end

local function onPlayerAdded(player: Player): ()
	task.spawn(function()
		local data = DataSystem.waitReady(player, PROFILE_WAIT_SECONDS)
		if data == nil or player.Parent == nil then
			return
		end
		knownNames[player.UserId] = player.DisplayName
		-- One join write per player: his row must be current, not last session's.
		local portfolio = portfolioOf(player)
		if portfolio ~= nil then
			local entry: Entry = {
				userId = portfolio.userId,
				name = portfolio.name,
				businesses = portfolio.businesses,
				windowNet = LeaderboardLogic.windowNet(portfolio, LeaderboardLogic.WINDOW_DAYS),
			}
			for _, kind: BoardKind in BOARD_KINDS do
				local value = LeaderboardLogic.writeValue(kind, entry)
				if value ~= nil then
					writeKey(kind, player.UserId, player.DisplayName, value)
				else
					clearKey(kind, player.UserId)
				end
			end
		end
		local shared = publish()
		local event = boardRemote
		if event ~= nil then
			local entries = LeaderboardLogic.measureOwn(portfolios(), LeaderboardLogic.WINDOW_DAYS)
			event:FireClient(player, snapshotFrom(entries, settledDay(), player.UserId))
		end
		print(
			`[LeaderboardSystem] {player.Name} joined: boards count {shared.count.total} / `
				.. `avg {shared.avg.total}`
		)
	end)
end

--- Wire the remote, restore the persisted rows, start the settlement loop. Idempotent.
local function init(): ()
	if inited then
		return
	end
	inited = true

	boardRemote = Net.remote("LeaderboardSync")

	local restored = hydrateFromStore()
	publish()
	local restoredNote = if restored > 0 then `, {restored} persisted row(s) restored` else ""
	local studioNote = if storeState == false then ", STUDIO PREVIEW (in-memory boards)" else ""
	print(
		`[LeaderboardSystem] ready (LeaderboardSync, {LeaderboardLogic.storeName("count")} / `
			.. `{LeaderboardLogic.storeName("avg")}, throttle `
			.. `{LeaderboardLogic.WRITE_THROTTLE_SECONDS}s/key{restoredNote}{studioNote})`
	)

	hookSettlement()

	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(function(player: Player)
		-- His last written value stays in `persisted`, so his row survives the session instead of
		-- vanishing the moment he leaves; the name is cached for that row's label.
		knownNames[player.UserId] = player.DisplayName
		publish()
	end)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end

	task.spawn(settlementLoop)
end

local function snapshot(localUserId: number?): Snapshot?
	if not inited then
		return nil
	end
	if localUserId == nil then
		return latest
	end
	return buildSnapshot(localUserId)
end

local function subscribe(listener: (Snapshot) -> ()): () -> ()
	table.insert(listeners, listener)
	if latest ~= nil then
		local initial = latest :: Snapshot
		task.spawn(function()
			pcall(function(): boolean
				listener(initial)
				return true
			end)
		end)
	end
	return function()
		for index, item in listeners do
			if item == listener then
				table.remove(listeners, index)
				return
			end
		end
	end
end

local function revisionOf(): number
	return revision
end

local function writeNow(reason: string?): number
	if not inited then
		init()
	end
	return writeBoards(if reason ~= nil then reason else "manual write", true)
end

local function storeAvailable(): boolean
	return storeState == true
end

local function lastWriteDayOf(): number
	return lastWriteDay
end

local LeaderboardSystem: LeaderboardModule = {
	init = init,
	snapshot = snapshot,
	subscribe = subscribe,
	revision = revisionOf,
	writeNow = writeNow,
	lastWriteDay = lastWriteDayOf,
	storeAvailable = storeAvailable,
	BOARD_NAMES = {
		count = LeaderboardLogic.storeName("count"),
		avg = LeaderboardLogic.storeName("avg"),
	},
}

return LeaderboardSystem
