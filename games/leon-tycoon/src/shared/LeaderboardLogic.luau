--!strict
-- src/shared/LeaderboardLogic.luau
-- Pure half of the leaderboards (ADR-015, GAME_SPEC §5 / §11, LTY-19 + LTY-20).
--
-- Two global boards, both written server-side at every daily settlement:
--   * BUSINESS COUNT      — descending by the number of businesses the player owns (§5 profile
--                           `businesses`), every owner with at least one business qualifies;
--   * PORTFOLIO AVG (7d)  — descending by the player's trailing-7-settlement net summed over ALL
--                           his businesses, divided by his business count, scaled x100 to an integer
--                           (ADR-015 "integer scaling to sidestep float keys"). A player with fewer
--                           than two businesses is ABSENT (ADR-015 qualification floor).
--
-- The acceptance anchor (LTY-19-AC1): 3 businesses and a trailing-7 net sum of +540 give
--   count == 3 and avg == floor(540 / 3 x 100) == 18000.
-- Note what that formula does NOT do: it does not divide by the number of days in the window, so a
-- full ring and a fresh business read on the same scale ADR-015 describes ("average net profit per
-- business"). AVG_SCALE is the only place the x100 lives.
--
-- Everything decided from tables — the window sum, the min-2 filter, the x100 scaling, the desc
-- ranking with its deterministic tie-break, the top-25 cut, the local-row highlight, the wall text,
-- the write throttle and the Studio sample board — lives here and is headless-tested by
-- tests/leaderboard_logic.spec.luau. src/server/systems/LeaderboardSystem.luau only moves data
-- (profiles, OrderedDataStore, remotes) and src/server/systems/PlazaSystem.luau only paints.
--
-- REQUIRE-FREE, like every other module in src/shared: the caller passes plain tables in.

export type BoardKind = "count" | "avg"

--- One persisted ledger line, as much of it as a board needs (§5 `ledger` ring, last 7 settlements).
export type LedgerLine = { day: number, net: number }

--- One player's board inputs. `lines` may hold the whole ledger ring; only the days inside the
--- trailing window count (see `trailingNetSum`).
export type Portfolio = {
	userId: number,
	name: string,
	businesses: number,
	lines: { LedgerLine },
}

--- A portfolio with its window sum resolved (the shared middle step between profiles and a board).
export type Entry = {
	userId: number,
	name: string,
	businesses: number,
	windowNet: number,
}

--- One rendered row. `value` is the RAW board value (count, or avg x100) — the integer that is
--- written to the OrderedDataStore — and `label` is its display form.
export type Row = {
	rank: number,
	userId: number,
	name: string,
	businesses: number,
	value: number,
	label: string,
	isLocal: boolean,
}

export type Board = {
	kind: BoardKind,
	header: string,
	-- Top `TOP_N` qualified rows, descending.
	rows: { Row },
	-- How many players qualified (>= #rows): the wall footer reports it.
	total: number,
	-- The viewer's rank/value even when he is outside the visible top 25.
	localRank: number?,
	localValue: number?,
	-- true when this board is the Studio sample board, not real player data.
	sample: boolean,
}

export type Snapshot = {
	-- Bumped on every write; a wall or panel repaints only when it changes.
	revision: number,
	day: number,
	-- true when at least one board carries sample rows (Studio, API services off).
	studioPreview: boolean,
	count: Board,
	avg: Board,
}

export type SnapshotOptions = {
	day: number?,
	revision: number?,
	-- Whose row gets `isLocal` / `localRank`. Nil = no highlight (a shared wall).
	localUserId: number?,
	-- Studio only: fill an EMPTY board with the sample board so the plaza walls are never dark.
	studioPreview: boolean?,
	topN: number?,
}

export type WallRow = {
	rank: number,
	rankText: string,
	name: string,
	value: string,
	isLocal: boolean,
}

--- What one plaza wall panel shows for one board.
export type WallView = {
	board: BoardKind,
	header: string,
	rows: { WallRow },
	footer: string,
	studioPreview: boolean,
	-- "YOU #14 · 3" when the viewer is qualified but outside the wall's row budget.
	localLine: string?,
}

export type BoardInfo = { store: string, header: string }

local LeaderboardLogic = {}

--- OrderedDataStore names, verbatim from GAME_SPEC §5.
LeaderboardLogic.BOARDS = {
	count = { store = "LTY_BusinessCount_v1", header = "BUSINESS COUNT" },
	avg = { store = "LTY_AvgNet_v1", header = "PORTFOLIO AVG (7d)" },
} :: { [BoardKind]: BoardInfo }

--- Rows a board keeps (AC: "top-25 desc").
LeaderboardLogic.TOP_N = 25
--- ADR-015 integer scaling of the portfolio average.
LeaderboardLogic.AVG_SCALE = 100
--- ADR-015 qualification floor on the portfolio board.
LeaderboardLogic.MIN_BUSINESSES = 2
--- ADR-015 trailing window, in settlements.
LeaderboardLogic.WINDOW_DAYS = 7
--- GAME_SPEC §4: OrderedDataStore writes are throttled to one per key per 6 s.
LeaderboardLogic.WRITE_THROTTLE_SECONDS = 6
--- Rows a 16x6 stud plaza wall carries legibly: at 40 px/stud the list panel is ~3.5 studs tall, so
--- 6 rows are ~0.58 studs of glyph height (readable from the pad edge); the client panel shows the
--- full top 25, and the wall's footer names the board and the number of qualifying players.
LeaderboardLogic.WALL_ROWS = 6
--- Characters of a name that fit on a wall row before truncation.
LeaderboardLogic.WALL_NAME_CHARS = 13

--- OrderedDataStore name / header for a board kind.
function LeaderboardLogic.storeName(kind: BoardKind): string
	return LeaderboardLogic.BOARDS[kind].store
end

function LeaderboardLogic.header(kind: BoardKind): string
	return LeaderboardLogic.BOARDS[kind].header
end

local function isFinite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

local function asFiniteNumber(value: unknown, fallback: number): number
	if type(value) ~= "number" then
		return fallback
	end
	local number = value :: number
	if not isFinite(number) then
		return fallback
	end
	return number
end

--- Thousands separators on a non-negative integer: 1250 -> "1,250".
local function grouped(whole: number): string
	local text = string.format("%d", whole)
	while true do
		local replaced = string.gsub(text, "^(%d+)(%d%d%d)", "%1,%2")
		if replaced == text then
			return text
		end
		text = replaced
	end
end

--- Money label for a raw scaled value: 18000 -> "$180", -2500 -> "-$25", 12345 -> "$123.45".
function LeaderboardLogic.money(value: number): string
	if not isFinite(value) then
		return "$0"
	end
	local sign = if value < 0 then "-" else ""
	local amount = math.abs(value)
	local whole = math.floor(amount)
	local cents = math.floor((amount - whole) * 100 + 0.5)
	if cents >= 100 then
		whole += 1
		cents = 0
	end
	local body = `{sign}${grouped(whole)}`
	if cents == 0 then
		return body
	end
	return body .. string.format(".%02d", cents)
end

--- Display form of one raw board value. The count board is a plain integer, the avg board is cash.
function LeaderboardLogic.label(kind: BoardKind, value: number): string
	if kind == "count" then
		return string.format("%d", math.floor(value))
	end
	return LeaderboardLogic.money(value / LeaderboardLogic.AVG_SCALE)
end

--- Sum of the ledger lines inside `windowDays` (the trailing settlements from
--- SettlementLogic.recentLedgerDays). Lines outside the window and non-finite nets are ignored, so
--- an old day can never leak into today's average and a corrupt line cannot poison a board.
function LeaderboardLogic.trailingNetSum(lines: { LedgerLine }, windowDays: { number }): number
	local window: { [number]: boolean } = {}
	for _, day in windowDays do
		window[day] = true
	end
	local sum = 0
	for _, line in lines do
		if window[line.day] ~= true then
			continue
		end
		sum += asFiniteNumber(line.net, 0)
	end
	return sum
end

--- Business-count board value; nil for a player with no businesses (he does not rank at all).
function LeaderboardLogic.countValue(businesses: number): number?
	local count = math.floor(asFiniteNumber(businesses, 0))
	if count < 1 then
		return nil
	end
	return count
end

--- Portfolio-average board value, scaled x100: floor(windowNet / businesses x 100), nil below the
--- ADR-015 floor of two businesses. `floor` (not `round`) is what LTY-19-AC1 asserts.
function LeaderboardLogic.avgValue(windowNet: number, businesses: number): number?
	local count = math.floor(asFiniteNumber(businesses, 0))
	if count < LeaderboardLogic.MIN_BUSINESSES then
		return nil
	end
	local net = asFiniteNumber(windowNet, 0)
	local scaled = (net / count) * LeaderboardLogic.AVG_SCALE
	if not isFinite(scaled) then
		return nil
	end
	return math.floor(scaled)
end

--- The trailing-window net of ONE portfolio, over its OWN newest settled days. This is the number
--- the average board is computed from and the number written to the store, so both come from here.
function LeaderboardLogic.windowNet(portfolio: Portfolio, limit: number?): number
	return LeaderboardLogic.trailingNetSum(
		portfolio.lines,
		LeaderboardLogic.recentDays(portfolio.lines, limit)
	)
end

--- Resolve each portfolio's trailing-window net against ONE shared day list (one pass; both boards
--- read from the result). Use `measureOwn` when the portfolios may have settled different days.
function LeaderboardLogic.measure(portfolios: { Portfolio }, windowDays: { number }): { Entry }
	local entries: { Entry } = {}
	for _, portfolio in portfolios do
		if type(portfolio.userId) ~= "number" or portfolio.userId % 1 ~= 0 then
			continue
		end
		table.insert(entries, {
			userId = portfolio.userId,
			name = portfolio.name,
			businesses = math.floor(asFiniteNumber(portfolio.businesses, 0)),
			windowNet = LeaderboardLogic.trailingNetSum(portfolio.lines, windowDays),
		})
	end
	return entries
end

--- Resolve each portfolio's trailing-window net against its OWN newest `limit` settled days. A player
--- who missed days (offline, or a business placed later) is measured on his own window instead of
--- being zeroed by the city's, which is what the server uses.
function LeaderboardLogic.measureOwn(portfolios: { Portfolio }, limit: number?): { Entry }
	local entries: { Entry } = {}
	for _, portfolio in portfolios do
		if type(portfolio.userId) ~= "number" or portfolio.userId % 1 ~= 0 then
			continue
		end
		table.insert(entries, {
			userId = portfolio.userId,
			name = portfolio.name,
			businesses = math.floor(asFiniteNumber(portfolio.businesses, 0)),
			windowNet = LeaderboardLogic.windowNet(portfolio, limit),
		})
	end
	return entries
end

type Ranked = { entry: Entry, value: number }

--- Descending by value; ties break on userId ascending so two runs of the same data agree
--- (ADR-002 determinism reaches the boards too).
local function rankedFirst(a: Ranked, b: Ranked): boolean
	if a.value ~= b.value then
		return a.value > b.value
	end
	return a.entry.userId < b.entry.userId
end

--- One board from already-measured entries.
function LeaderboardLogic.board(
	entries: { Entry },
	kind: BoardKind,
	options: SnapshotOptions?
): Board
	local topN = LeaderboardLogic.TOP_N
	local localUserId: number? = nil
	if options ~= nil then
		local requested = options.topN
		if requested ~= nil and requested >= 1 then
			topN = math.floor(requested)
		end
		localUserId = options.localUserId
	end

	local ranked: { Ranked } = {}
	for _, entry in entries do
		local value: number? = nil
		if kind == "count" then
			value = LeaderboardLogic.countValue(entry.businesses)
		else
			value = LeaderboardLogic.avgValue(entry.windowNet, entry.businesses)
		end
		if value == nil then
			continue
		end
		table.insert(ranked, { entry = entry, value = value :: number })
	end
	table.sort(ranked, rankedFirst)

	local rows: { Row } = {}
	local localRank: number? = nil
	local localValue: number? = nil
	local visible = math.min(#ranked, topN)
	for index = 1, visible do
		local item = ranked[index]
		local isLocal = localUserId ~= nil and item.entry.userId == localUserId
		table.insert(rows, {
			rank = index,
			userId = item.entry.userId,
			name = item.entry.name,
			businesses = item.entry.businesses,
			value = item.value,
			label = LeaderboardLogic.label(kind, item.value),
			isLocal = isLocal,
		})
	end
	if localUserId ~= nil then
		for index, item in ranked do
			if item.entry.userId == localUserId then
				localRank = index
				localValue = item.value
				break
			end
		end
	end

	return {
		kind = kind,
		header = LeaderboardLogic.header(kind),
		rows = rows,
		total = #ranked,
		localRank = localRank,
		localValue = localValue,
		sample = false,
	}
end

--- Sample rows for the Studio walls (API services off, nobody has settled a day yet). Clearly
--- marked: the board carries `sample = true` and the snapshot `studioPreview = true`, and every
--- wall/panel that renders them prints the tag, so a sample can never be mistaken for a player.
local SAMPLE_NAMES: { string } = {
	"Marisol",
	"Dockside Kim",
	"Leon",
	"Brass & Co",
	"Verity",
	"Old Town Ali",
	"Canal Runner",
	"Midtown Jo",
	"Bea",
	"Uptown Rex",
	"Parkside Nia",
	"Slate Sam",
}

local SAMPLE_COUNTS: { number } = { 9, 8, 8, 7, 6, 6, 5, 4, 3, 3, 2, 2 }

local SAMPLE_AVERAGES: { number } = {
	31500,
	28900,
	26400,
	24100,
	21800,
	19500,
	17200,
	15400,
	12800,
	10600,
	8800,
	7100,
}

--- The Studio-only sample board for one kind (`LeaderboardLogic.WALL_ROWS`+ rows, descending).
function LeaderboardLogic.previewBoard(kind: BoardKind): Board
	local rows: { Row } = {}
	for index, name in SAMPLE_NAMES do
		local businesses = SAMPLE_COUNTS[index] or 1
		local value = if kind == "count" then businesses else (SAMPLE_AVERAGES[index] or 0)
		table.insert(rows, {
			rank = index,
			-- Sample ids live outside Roblox's UserId range so they can never shadow a real player.
			userId = -index,
			name = name,
			businesses = businesses,
			value = value,
			label = LeaderboardLogic.label(kind, value),
			isLocal = false,
		})
	end
	return {
		kind = kind,
		header = LeaderboardLogic.header(kind),
		rows = rows,
		total = #rows,
		localRank = nil,
		localValue = nil,
		sample = true,
	}
end

--- Both boards from already-measured entries. `options.studioPreview` fills an EMPTY board with the
--- sample board (Studio only) so the plaza walls are never dark; a board with rows is always real.
function LeaderboardLogic.snapshotFrom(entries: { Entry }, options: SnapshotOptions?): Snapshot
	local opts: SnapshotOptions = if options ~= nil then options else {}

	local count = LeaderboardLogic.board(entries, "count", opts)
	local avg = LeaderboardLogic.board(entries, "avg", opts)

	local studioPreview = opts.studioPreview == true
	if studioPreview then
		if #count.rows == 0 then
			count = LeaderboardLogic.previewBoard("count")
		end
		if #avg.rows == 0 then
			avg = LeaderboardLogic.previewBoard("avg")
		end
	end

	return {
		revision = math.floor(asFiniteNumber(opts.revision, 0)),
		day = math.floor(asFiniteNumber(opts.day, 0)),
		studioPreview = studioPreview and (count.sample or avg.sample),
		count = count,
		avg = avg,
	}
end

--- The convenience form: both boards straight from portfolios measured against ONE shared day list
--- (a snapshot on the same settled days for everyone). The server uses `measureOwn` + `snapshotFrom`.
function LeaderboardLogic.snapshot(
	portfolios: { Portfolio },
	windowDays: { number },
	options: SnapshotOptions?
): Snapshot
	return LeaderboardLogic.snapshotFrom(LeaderboardLogic.measure(portfolios, windowDays), options)
end

--- The board of a snapshot for one kind.
function LeaderboardLogic.boardOf(snapshot: Snapshot, kind: BoardKind): Board
	if kind == "count" then
		return snapshot.count
	end
	return snapshot.avg
end

--- Name trimmed and upper-cased for a 16-stud wall row, with an ellipsis when it was cut.
function LeaderboardLogic.wallName(name: string, maxChars: number?): string
	local limit = if maxChars ~= nil and maxChars >= 4
		then math.floor(maxChars)
		else LeaderboardLogic.WALL_NAME_CHARS
	local upper = string.upper(name)
	if #upper <= limit then
		return upper
	end
	return string.sub(upper, 1, limit - 1) .. "\u{2026}"
end

--- The plaza wall view of one board: the first `WALL_ROWS` rows (big enough to read from the pad),
--- the footer caption, and the viewer's own line when he is qualified but off the visible list.
---
--- Per-viewer limitation: a SurfaceGui is a shared texture, so "the local row" on the WALL can only
--- be the row of the caller's own pick (the server passes the single online player in Studio, nil
--- on a crowded live server). The client panel does the true per-viewer highlight.
function LeaderboardLogic.wallView(board: Board, options: SnapshotOptions?): WallView
	local opts: SnapshotOptions = if options ~= nil then options else {}
	local budget = math.max(1, math.floor(asFiniteNumber(opts.topN, LeaderboardLogic.WALL_ROWS)))
	budget = math.min(budget, LeaderboardLogic.WALL_ROWS)
	local localUserId = opts.localUserId

	local rows: { WallRow } = {}
	local highlight: number? = nil
	for index = 1, math.min(#board.rows, budget) do
		local row = board.rows[index]
		local isLocal = localUserId ~= nil and row.userId == localUserId
		if isLocal then
			highlight = index
		end
		table.insert(rows, {
			rank = row.rank,
			rankText = string.format("%d", row.rank),
			name = LeaderboardLogic.wallName(row.name),
			value = row.label,
			isLocal = isLocal,
		})
	end

	local footer: string
	if board.sample then
		footer = "STUDIO PREVIEW - SAMPLE ROWS"
	elseif board.total == 0 then
		footer = "NO ENTRIES YET - SETTLE A DAY"
	else
		footer = `TOP {LeaderboardLogic.TOP_N} DESC - {board.total} PLAYERS`
	end

	local localLine: string? = nil
	if localUserId ~= nil and board.localRank ~= nil and highlight == nil then
		local localValue = if board.localValue ~= nil then board.localValue else 0
		localLine = `YOU #{board.localRank} - {LeaderboardLogic.label(board.kind, localValue)}`
	end

	return {
		board = board.kind,
		header = board.header,
		rows = rows,
		footer = footer,
		studioPreview = board.sample,
		localLine = localLine,
	}
end

--- The settled day indices inside one ledger, newest `limit` (= the trailing window). The boards use
--- the union of the players' own windows, so a business placed yesterday neither shrinks an older
--- business's window nor leaks a day outside it.
function LeaderboardLogic.recentDays(lines: { LedgerLine }, limit: number?): { number }
	local cap = if limit ~= nil and limit >= 1
		then math.floor(limit)
		else LeaderboardLogic.WINDOW_DAYS
	local seen: { [number]: boolean } = {}
	local days: { number } = {}
	for _, line in lines do
		local day = math.floor(asFiniteNumber(line.day, -1))
		if day < 0 or seen[day] then
			continue
		end
		seen[day] = true
		table.insert(days, day)
	end
	table.sort(days)

	local kept: { number } = {}
	local first = math.max(1, #days - cap + 1)
	for index = first, #days do
		table.insert(kept, days[index])
	end
	return kept
end

--- GAME_SPEC §4: at most one OrderedDataStore write per key per 6 s. `lastWrite` is the previous
--- write's `now` (nil = never written). Time comes from the caller so this stays pure.
function LeaderboardLogic.shouldWrite(
	lastWrite: number?,
	now: number,
	throttleSeconds: number?
): boolean
	if lastWrite == nil then
		return true
	end
	local throttle = if throttleSeconds ~= nil
		then math.max(0, throttleSeconds)
		else LeaderboardLogic.WRITE_THROTTLE_SECONDS
	return now - lastWrite >= throttle
end

--- OrderedDataStore key for one player on one board.
function LeaderboardLogic.throttleKey(kind: BoardKind, userId: number): string
	return `{LeaderboardLogic.storeName(kind)}:{math.floor(userId)}`
end

--- The OrderedDataStore payload: (kind, entry) -> the integer written, or nil when the player does
--- not qualify. One place decides it, so "what we write" and "what we rank" cannot drift.
function LeaderboardLogic.writeValue(kind: BoardKind, entry: Entry): number?
	if kind == "count" then
		return LeaderboardLogic.countValue(entry.businesses)
	end
	return LeaderboardLogic.avgValue(entry.windowNet, entry.businesses)
end

return LeaderboardLogic
