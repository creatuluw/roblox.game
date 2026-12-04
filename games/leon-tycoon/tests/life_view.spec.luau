--!strict
-- tests/life_view.spec.luau
-- Headless contract for the Wave-UI client pieces that have a PURE half:
--   * src/client/life/LifeView.luau — the CityLife batch/roster cache (the consumer that fixes the
--     1024+ dropped-event console flood) — its decode + stats logic runs with no engine at all.
--   * src/client/ui/Hud.luau        — Hud.clock, the clock-chip text (round-00 bugs: mojibake
--     glyph, truncated countdown) — pure string formatting.
--   * src/client/ui/Theme.luau      — CORE-08 tokens; §7 hexes and the 18 px floor.
--
-- The runner only pre-resolves lib/shared and games/<game>/src/shared, so the three client modules
-- are read from disk and `luau.load`ed here. That is deliberate: their load-time code is
-- engine-free (the palette is hex strings, the cache takes LifePlan by injection), which is what
-- makes the pure half testable at all. Run: `lune run tools/test.luau leon-tycoon`.

return function(t, m)
	local fs = require("@lune/fs")
	local process = require("@lune/process")
	local luau = require("@lune/luau")

	local ClockLogic = m["game/ClockLogic"]
	local LifePlan = m["game/LifePlan"]

	--- Client modules are outside the runner's module map: resolve them from the repo root (or
	--- from the game directory if the spec is run from there).
	local function resolvePath(relative: string): string
		local candidates = { `{process.cwd}/{relative}`, `{process.cwd}/../../{relative}` }
		for _, candidate in candidates do
			if fs.isFile(candidate) then
				return candidate
			end
		end
		error(`cannot find {relative} from {process.cwd}`)
	end

	local function loadClient(relative: string)
		local chunk = luau.load(fs.readFile(resolvePath(relative)), { debugName = relative })
		return chunk()
	end

	local LifeView = loadClient("games/leon-tycoon/src/client/life/LifeView.luau")
	local Hud = loadClient("games/leon-tycoon/src/client/ui/Hud.luau")
	local Theme = loadClient("games/leon-tycoon/src/client/ui/Theme.luau")

	local DAY = ClockLogic.DAY_SECONDS

	local function isAscii(text: string): boolean
		for index = 1, #text do
			if string.byte(text, index) > 127 then
				return false
			end
		end
		return true
	end

	--- Every day-relative fixture is built from the clock's own anchor day (never from os.time).
	local function atUtc(hour: number, minute: number): number
		local dayStart = ClockLogic.ANCHOR - ClockLogic.ANCHOR % DAY
		return dayStart + hour * 3600 + minute * 60
	end

	-- ── Theme (CORE-08) ────────────────────────────────────────────────────────────────────────

	t:test("theme palette is the §7 hexes verbatim", function()
		local hex = Theme.Hex
		assert(hex.brick == "#B5482F", `brick {hex.brick}`)
		assert(hex.cream == "#F2E8D5", `cream {hex.cream}`)
		assert(hex.slate == "#4A5568", `slate {hex.slate}`)
		assert(hex.canal == "#2E8B8B", `canal {hex.canal}`)
		assert(hex.park == "#5A8F4C", `park {hex.park}`)
		assert(hex.brass == "#D9A441", `brass {hex.brass}`)
		assert(hex.asphalt == "#3A3F46", `asphalt {hex.asphalt}`)
		for name, value in hex do
			assert(string.match(value, "^#%x%x%x%x%x%x$") ~= nil, `{name} is not a hex colour`)
		end
	end)

	t:test("theme never goes below the 18 px accessibility floor", function()
		assert(Theme.Text.min == 18, `min text {Theme.Text.min}`)
		for name, size in Theme.Text do
			assert(size >= Theme.Text.min, `{name} text is {size}px, below the floor`)
		end
		assert(Theme.Touch >= 56, `touch target {Theme.Touch}`)
		for name, radius in Theme.Radius do
			assert(radius > 0, `{name} radius {radius}`)
		end
		for name, amount in Theme.Space do
			assert(amount > 0, `{name} spacing {amount}`)
		end
	end)

	-- ── Theme typography (round-04, one-swap fonts) ─────────────────────────────────────────────

	t:test(
		"theme fonts are two swap-point families: BuilderSans for words, RobotoMono for numbers",
		function()
			local fonts = Theme.fonts
			assert(type(fonts) == "table", "Theme.fonts is missing - the UI has no type system")
			assert(type(fonts.FAMILIES) == "table", "Theme.fonts.FAMILIES is missing")
			-- The ONE-SWAP contract: swapping in real Inter later is editing these two strings.
			assert(
				string.find(fonts.FAMILIES.sans, "fonts/families/") ~= nil,
				`sans family is not a bundled font family: {fonts.FAMILIES.sans}`
			)
			assert(
				string.find(fonts.FAMILIES.mono, "fonts/families/") ~= nil,
				`mono family is not a bundled font family: {fonts.FAMILIES.mono}`
			)
			assert(
				string.find(fonts.FAMILIES.sans, "BuilderSans") ~= nil,
				`the sans face is {fonts.FAMILIES.sans}, expected BuilderSans (interim Inter)`
			)
			assert(
				string.find(fonts.FAMILIES.mono, "RobotoMono") ~= nil,
				`the mono face is {fonts.FAMILIES.mono}, expected RobotoMono (all numbers)`
			)
			assert(fonts.FAMILIES.sans ~= fonts.FAMILIES.mono, "sans and mono are the same family")
			-- Load-time purity: the makers are closures, so this module loads headless (no Font.new at
			-- load). The spec must never call them - Lune has no Font datatype.
			assert(type(fonts.sans) == "function", "fonts.sans is not callable")
			assert(type(fonts.mono) == "function", "fonts.mono is not callable")
		end
	)

	t:test("client theme and server signage name the SAME two families", function()
		-- Theme is loaded headless (it cannot require Game modules), so the two constants live in
		-- two files. This test is the guard: a swap that lands in one place and not the other fails
		-- here instead of shipping a HUD in BuilderSans and street plates in something else.
		local WorldGenPlan = m["game/WorldGenPlan"]
		local signage = WorldGenPlan.SIGNAGE_FONTS
		assert(signage ~= nil, "WorldGenPlan.SIGNAGE_FONTS is missing")
		assert(
			signage.sans == Theme.fonts.FAMILIES.sans,
			`signage sans ({signage.sans}) != theme sans ({Theme.fonts.FAMILIES.sans})`
		)
		assert(
			signage.mono == Theme.fonts.FAMILIES.mono,
			`signage mono ({signage.mono}) != theme mono ({Theme.fonts.FAMILIES.mono})`
		)
	end)

	-- ── Hud.clock (round-00 HUD bugs) ──────────────────────────────────────────────────────────

	t:test("clock face is text-only ASCII for every phase", function()
		local cases = {
			{ bucket = "day", phase = "day", text = "DAY" },
			{ bucket = "night", phase = "night", text = "NIGHT" },
			{ bucket = "golden", phase = "closed", text = "CLOSED" },
			{ bucket = "dawn", phase = "closed", text = "CLOSED" },
		}
		for _, case in cases do
			local face = Hud.clock(ClockLogic, case.bucket, 12, atUtc(12, 0))
			assert(face.phase == case.phase, `bucket {case.bucket} -> phase {face.phase}`)
			assert(face.phaseText == case.text, `bucket {case.bucket} -> text {face.phaseText}`)
			-- The round-00 bug was a glyph that fell back to a tofu box: no non-ASCII byte may
			-- ever reach the chip.
			assert(isAscii(face.phaseText), `non-ASCII in phase text {face.phaseText}`)
			assert(isAscii(face.countdown), `non-ASCII in countdown {face.countdown}`)
		end
	end)

	t:test("clock countdown always carries a time value", function()
		local face = Hud.clock(ClockLogic, "night", 22, atUtc(22, 0))
		assert(
			string.match(face.countdown, "^in %d+h %d+m$") ~= nil,
			`countdown shape was "{face.countdown}"`
		)
		-- The old chip rendered "next settlement in" with the time clipped off. The caption and
		-- the value are separate rows now, so the value must stand alone.
		assert(string.find(face.countdown, "settlement") == nil, "countdown must be just the time")
		assert(
			string.find(face.countdown, "--", 1, true) == nil,
			"countdown must not be a placeholder"
		)
	end)

	t:test("clock countdown follows the server clock, not the local one", function()
		-- Local wall clock at 03:00, server sun at 05:30 (Lighting.ClockTime). The countdown has to
		-- be built from the SERVER instant, otherwise a QA Clock.set would leave the chip lying.
		local localNow = atUtc(3, 0)
		local clockTime = 5.5
		local face = Hud.clock(ClockLogic, "dawn", clockTime, localNow)

		local stamp = localNow - localNow % DAY + clockTime * 3600
		local expected =
			`in {ClockLogic.formatCountdown(ClockLogic.secondsUntilNextSettlement(stamp))}`
		assert(face.countdown == expected, `got {face.countdown}, expected {expected}`)
		-- Both instants sit on the same day, so the two texts must genuinely differ here.
		local localCountdown =
			`in {ClockLogic.formatCountdown(ClockLogic.secondsUntilNextSettlement(localNow))}`
		assert(face.countdown ~= localCountdown, "server clock was ignored")
	end)

	t:test("clock falls back to the local clock when Lighting has not replicated", function()
		local now = atUtc(22, 30)
		local face = Hud.clock(ClockLogic, nil, nil, now)
		assert(face.phase == ClockLogic.phaseAt(now), `phase {face.phase}`)
		assert(face.phaseText == "NIGHT", `phase text {face.phaseText}`)

		-- An unknown bucket is not a phase: it must fall back instead of inventing one.
		local unknown = Hud.clock(ClockLogic, "dusk", 12, now)
		assert(unknown.phase == ClockLogic.phaseAt(now), `unknown bucket phase {unknown.phase}`)
	end)

	-- ── Hud.chipGlyph (ROUND-06: the tofu fix) ────────────────────────────────────────

	t:test("streak chip glyphs are ASCII, and the three states read differently", function()
		local fresh = Hud.chipGlyph({
			label = "Bakery",
			detail = "not settled yet",
			positive = false,
			muted = true,
		})
		local up =
			Hud.chipGlyph({ label = "Bakery", detail = "streak 2, last +$48", positive = true })
		local down =
			Hud.chipGlyph({ label = "Bakery", detail = "streak 0, last -$12", positive = false })
		for _, glyph in { fresh, up, down } do
			assert(#glyph > 0, "an empty glyph is not a cue")
			assert(isAscii(glyph), `chip glyph "{glyph}" is not plain ASCII (round-05 tofu bug)`)
		end
		-- No tick/cross code point may come back: no bundled family here carries one.
		assert(
			fresh ~= up and up ~= down and fresh ~= down,
			"the states must differ without colour"
		)
		assert(fresh == "-", `the no-verdict glyph is {fresh}`)
		assert(up == "OK", `the profitable glyph is {up}`)
		assert(down == "X", `the loss glyph is {down}`)
		-- muted wins over positive: an explicit empty state never claims a profit.
		assert(
			Hud.chipGlyph({ label = "x", detail = "", positive = true, muted = true }) == "-",
			"a muted chip must stay neutral even if a payload sets positive"
		)
	end)

	-- ── LifeView cache (the CityLife consumer) ─────────────────────────────────────────────────

	local function roster(serverVisuals: boolean)
		return {
			phase = "night",
			serverVisuals = serverVisuals,
			entries = {
				{ id = 1, kind = "ped", variant = 2 },
				{ id = 2, kind = "ped", variant = 7 },
				{ id = 3, kind = "car", variant = 4 },
				{ id = 4, kind = "bus", variant = 1 },
			},
		}
	end

	t:test("a fresh cache matches CityLife's server-renders default", function()
		local cache = LifeView.newCache()
		assert(cache.serverVisuals == true, "server visuals must default to true")
		assert(
			cache.batches == 0 and cache.rosterSize == 0 and cache.decodeErrors == 0,
			"a fresh cache must be empty"
		)
		local stats = LifeView.stats(cache)
		assert(
			stats.byKind.ped == 0 and stats.byKind.car == 0 and stats.byKind.bus == 0,
			"fresh stats must report zero actors"
		)
	end)

	t:test("roster fills the cache and carries the serverVisuals flag", function()
		local cache = LifeView.newCache()
		assert(LifeView.applyRoster(cache, roster(true)) == true, "valid roster was rejected")
		assert(cache.rosterSize == 4, `roster size {cache.rosterSize}`)
		assert(cache.phase == "night", `phase {cache.phase}`)
		assert(cache.serverVisuals == true, "roster must keep server visuals on")
		assert(
			cache.byKind.ped == 2 and cache.byKind.car == 1 and cache.byKind.bus == 1,
			`roster counts {cache.byKind.ped}/{cache.byKind.car}/{cache.byKind.bus}`
		)
		assert(
			cache.roster[3] ~= nil and cache.roster[3].kind == "car",
			"roster must be keyed by id"
		)

		assert(LifeView.applyRoster(cache, roster(false)) == true, "takeover roster was rejected")
		assert(cache.serverVisuals == false, "takeover flag must be honoured")
	end)

	t:test("malformed rosters are counted, never raised", function()
		local cache = LifeView.newCache()
		assert(LifeView.applyRoster(cache, nil) == false, "nil roster was accepted")
		assert(LifeView.applyRoster(cache, "nope") == false, "string roster was accepted")
		assert(
			LifeView.applyRoster(cache, { phase = "day" }) == false,
			"roster without entries was accepted"
		)
		assert(cache.decodeErrors == 3, `decode errors {cache.decodeErrors}`)

		-- Bad rows are dropped, good rows survive.
		local mixed = {
			phase = "day",
			serverVisuals = true,
			entries = { { id = 1, kind = "ped" }, { id = "x", kind = "car" }, "" },
		}
		assert(LifeView.applyRoster(cache, mixed) == true, "mixed roster was rejected")
		assert(cache.rosterSize == 1, `roster size {cache.rosterSize}`)
	end)

	t:test("a real packed batch decodes through LifePlan into the cache", function()
		local cache = LifeView.newCache()
		local payload = LifePlan.packBatch({
			{ id = 1, kind = "ped", x = 12.4, z = -30.2, facing = 4 },
			{ id = 2, kind = "ped", x = -3.5, z = 44, facing = 9 },
			{ id = 3, kind = "car", x = 100.1, z = 0.5, facing = 0 },
			{ id = 4, kind = "bus", x = 250, z = 130.3, facing = 15 },
		}, "night", 42)

		local batch = LifeView.decode(cache, LifePlan, payload, 123.5)
		assert(batch ~= nil, "batch did not decode")
		assert(cache.batches == 1, `batches {cache.batches}`)
		assert(cache.actors == 4, `actors {cache.actors}`)
		assert(cache.tick == 42, `tick {cache.tick}`)
		assert(cache.phase == "night", `phase {cache.phase}`)
		assert(cache.lastBatchClock == 123.5, `clock {cache.lastBatchClock}`)
		assert(
			cache.byKind.ped == 2 and cache.byKind.car == 1 and cache.byKind.bus == 1,
			`batch counts {cache.byKind.ped}/{cache.byKind.car}/{cache.byKind.bus}`
		)
		assert(cache.decodeErrors == 0, "a good batch counted as an error")
	end)

	t:test("bad batch payloads are counted and returned as nil", function()
		local cache = LifeView.newCache()
		assert(LifeView.decode(cache, LifePlan, "not a batch", 1) == nil, "junk was accepted")
		assert(LifeView.decode(cache, LifePlan, 42, 1) == nil, "a number decoded as a batch")
		assert(LifeView.decode(cache, LifePlan, nil, 1) == nil, "nil decoded as a batch")
		assert(cache.decodeErrors == 3, `decode errors {cache.decodeErrors}`)
		assert(cache.batches == 0, "a rejected payload must not count as a tick")
	end)

	t:test("the cache stays bounded over thousands of ticks", function()
		local cache = LifeView.newCache()
		local payload = LifePlan.packBatch({
			{ id = 1, kind = "ped", x = 1, z = 2, facing = 0 },
			{ id = 2, kind = "car", x = 3, z = 4, facing = 8 },
		}, "day", 1)
		for _ = 1, 500 do
			assert(LifeView.decode(cache, LifePlan, payload, 1) ~= nil, "batch dropped mid-stream")
		end
		assert(cache.batches == 500, `batches {cache.batches}`)
		assert(cache.actors == 2, "actor count must not accumulate")
		assert(cache.byKind.ped == 1 and cache.byKind.car == 1, "counts must not accumulate")
		assert(cache.rosterSize == 0, "batches must not invent roster rows")
	end)

	t:test("stats is a snapshot, not the live cache", function()
		local cache = LifeView.newCache()
		LifeView.applyRoster(cache, roster(true))
		local stats = LifeView.stats(cache)
		stats.byKind.ped = 999
		stats.phase = "mutated"
		assert(cache.byKind.ped == 2, "stats leaks the live byKind table")
		assert(cache.phase == "night", "stats leaks the live phase")
	end)

	t:test("the message dispatcher drives roster then batches like the real remote", function()
		-- A fake RemoteEvent: LifeView.consume is exactly what start()'s OnClientEvent handler
		-- calls, so this is the whole 10 Hz stream without needing an Instance.
		local cache = LifeView.newCache()
		assert(
			LifeView.consume(cache, LifePlan, "Roster", roster(true), 0) == nil,
			"a roster must not hand back a batch"
		)
		assert(cache.rosterSize == 4, `roster size {cache.rosterSize}`)

		local payload = LifePlan.packBatch({
			{ id = 1, kind = "ped", x = 5, z = 6, facing = 2 },
			{ id = 3, kind = "car", x = 7, z = 8, facing = 9 },
		}, "day", 3)
		for tick = 1, 30 do
			local batch = LifeView.consume(cache, LifePlan, "Batch", payload, tick)
			assert(batch ~= nil, `batch {tick} was dropped`)
		end
		assert(cache.batches == 30, `batches {cache.batches}`)
		assert(cache.decodeErrors == 0, "a clean stream counted errors")

		-- An unknown mode and a malformed batch are ignored/counted, never thrown.
		assert(LifeView.consume(cache, LifePlan, "Ping", {}, 1) == nil, "unknown mode was handled")
		assert(LifeView.consume(cache, LifePlan, "Batch", {}, 1) == nil, "junk batch was handled")
		assert(cache.decodeErrors == 1, `decode errors {cache.decodeErrors}`)
		assert(cache.batches == 30, "a rejected batch advanced the tick counter")
	end)

	-- ── LTY-30: the perf range filter (PerfGuard's first degradation step) ────────────────────────
	-- Pure: a 2D disc around the camera, where 0 means "no filter" so every existing behaviour (and
	-- every test above) is unchanged unless somebody asks for a range.
	t:test(
		"LifeView.withinRange: 0 draws everything, otherwise a 2D disc around the origin",
		function()
			assert(LifeView.withinRange(9999, 9999, 0, 0, 0), "range 0 must draw the whole city")
			assert(LifeView.withinRange(0, 0, 0, 0, 5), "the origin is always inside its own disc")
			assert(LifeView.withinRange(3, 4, 0, 0, 5), "3-4-5 sits exactly on the boundary")
			assert(not LifeView.withinRange(4, 4, 0, 0, 5), "5.7 studs is outside a 5 stud disc")
			assert(not LifeView.withinRange(0, 0, 100, 100, 50), "the disc follows the camera")
			assert(LifeView.withinRange(100, 100, 100, 100, 50), "an actor at the camera is inside")
		end
	)

	-- ── ROUND-13 #2 (E4): gait recruitment by SCREEN COVERAGE ────────────────────────────────────
	-- Round-12 capped the walk cycle at 24 rigs picked by raw radius, so a 71-ped foreground had 47
	-- gliding citizens while rigs behind the camera swung. The cap doubles and the key becomes
	-- `coverageScore` (apparent size x bearing weight). These are the properties that claim rests on.
	t:test("coverageScore: the frame-owning citizen outranks the merely near one", function()
		-- Camera at the origin looking down -Z (a street camera facing north).
		local fwdX, fwdZ = 0, -1
		local function score(x: number, z: number): number
			local distSq = x * x + z * z
			return LifeView.coverageScore(x, z, distSq, fwdX, fwdZ)
		end
		local deadAheadNear = score(0, -10) -- 10 studs ahead: the ped filling the frame
		local deadAheadFar = score(0, -20) -- 20 studs ahead: a quarter of the screen area
		local besideNear = score(10, 0) -- 10 studs to the side, edge of the frame
		local behind = score(0, 10) -- 10 studs BEHIND the camera: owns no screen
		assert(deadAheadNear > deadAheadFar, "apparent area must fall with distance")
		-- The round-12 bug in one assertion: the near ped at the edge of the frame lost to a ped the
		-- camera could not even see. Now the ahead one wins at the same distance, and a 20-stud
		-- dead-ahead ped still beats a 10-stud one seen exactly edge-on.
		assert(deadAheadNear > besideNear, "bearing must count as well as distance")
		-- cosFloor 0.35 means dead-centre is worth ~1.69x the distance of an edge-on ped: a centred
		-- citizen 1.4x further out still beats the one at the frame edge.
		assert(score(0, -14) > besideNear, "a centred ped 1.4x further out is still worth posing")
		assert(besideNear > behind, "behind the camera is worth less than edge-on")
		-- Edge-on keeps the declared floor of the near ped's share, not zero: a citizen walking past
		-- the camera at arm's length animates even at 90 degrees.
		local floor = LifeView.ANIMATION.cosFloor
		assert(
			math.abs(besideNear - floor / 100) < 1e-9,
			`edge-on score {besideNear} is not cosFloor/d^2`
		)
		assert(floor > 0 and floor < 1, `cosFloor {floor} must be a fraction`)
	end)

	t:test("coverageScore: a straight-down camera falls back to nearest-first", function()
		-- Looking straight down (the aerial pose) gives no usable bearing: forward is (0,0) and every
		-- citizen is then ranked by distance alone - the right answer for a top-down frame.
		local near = LifeView.coverageScore(0, -5, 25, 0, 0)
		local far = LifeView.coverageScore(0, -50, 2500, 0, 0)
		assert(near > far, "the aerial fallback is not nearest-first")
		local a = LifeView.coverageScore(3, 4, 25, 0, 0)
		local b = LifeView.coverageScore(-3, -4, 25, 0, 0)
		assert(math.abs(a - b) < 1e-12, "the aerial fallback is direction-dependent")
		-- A citizen exactly at the camera owns the whole frame (and must never divide by zero).
		assert(LifeView.coverageScore(0, 0, 0, 0, -1) == math.huge, "zero distance is not infinite")
	end)

	t:test("the walk-cycle budget is 48 rigs, and the cost is stated in limbs", function()
		local animation = LifeView.ANIMATION
		assert(animation.maxNpcs == 48, `the gait cap is {animation.maxNpcs}, not 48`)
		assert(
			animation.maxNpcs * 4 == 192,
			"four limbs per rig is the write budget the header quotes"
		)
		assert(animation.radiusStuds == 80, "the radius gate moved")
		assert(animation.swingDegrees == 35, "the swing peak moved")
	end)

	t:test("LifeView.clampRange: nil/0/NaN mean everything, a real request is sane", function()
		assert(LifeView.clampRange(nil) == 0, "no request = no filter")
		assert(LifeView.clampRange(0) == 0, "0 = no filter")
		assert(LifeView.clampRange(-25) == 0, "a negative range cannot hide the whole city")
		assert(LifeView.clampRange(0 / 0) == 0, "NaN is not a range")
		assert(LifeView.clampRange(10) == 40, "a sub-street range snaps up to one street")
		assert(LifeView.clampRange(260) == 260, "a real range is taken as given")
		assert(LifeView.clampRange(99999) == 4000, "an absurd range is capped at the whole city")
		assert(LifeView.viewRange() == 0, "nothing is filtered until a caller asks for it")
	end)
end
