--!strict
-- tests/mobile_layout.spec.luau
-- LTY-30: the mobile pass, asserted as numbers. `src/client/ui/Theme.luau` now owns the viewport ->
-- layout arithmetic that `Hud`, `CityMap` and `SettingsPanel` all read, so this spec pins the two
-- things §8/§13 actually promise:
--   * LEGIBILITY: no layout number below the 18 px text floor and the 56 px touch floor.
--   * FIT: every strip and every card stays inside the screen it was measured against — including the
--     390x844 phone §13 names and a 844x390 landscape phone that used to hang the map card off the
--     bottom edge (a 560 px UISizeConstraint floor beat a 0.9 scale factor).
--   * ROUND-07: the capture-ready fits assertion — Theme.cardFits is the ONE rule the manage and
--     settings panels' capture lines print (fits=true/false), pinned true for every card the panels
--     draw on all four viewports and false for overflow and unmeasured viewports.
-- The module is loaded from disk (the same trick tests/life_view.spec.luau uses) because
-- src/client is not in the runner's module map; its load-time code is engine-free, which is what
-- makes the arithmetic testable at all.

return function(t, m)
	local fs = require("@lune/fs")
	local process = require("@lune/process")
	local luau = require("@lune/luau")
	-- The runner's module map is not needed here (this piece is client-only), but touching it keeps
	-- the contract explicit: an empty map means the runner, not the spec, is broken.
	assert(type(m) == "table" and next(m) ~= nil, "the runner must hand over the module map")

	local function resolvePath(relative: string): string
		local candidates = { `{process.cwd}/{relative}`, `{process.cwd}/../../{relative}` }
		for _, candidate in candidates do
			if fs.isFile(candidate) then
				return candidate
			end
		end
		error(`cannot find {relative} from {process.cwd}`)
	end

	local Theme =
		luau.load(fs.readFile(resolvePath("games/leon-tycoon/src/client/ui/Theme.luau")), {
			debugName = "Theme.luau",
		})()

	-- The three viewports this piece is judged on: the §13 phone, a common mid phone, and the
	-- desktop the game is built in (plus a landscape phone, which is the case that used to break).
	local PHONE: Theme.Viewport = { width = 390, height = 844 }
	local SMALL_PHONE: Theme.Viewport = { width = 320, height = 568 }
	local LANDSCAPE_PHONE: Theme.Viewport = { width = 844, height = 390 }
	local DESKTOP: Theme.Viewport = { width = 1366, height = 728 }
	local ALL: { { name: string, viewport: Theme.Viewport } } = {
		{ name = "390x844 phone", viewport = PHONE },
		{ name = "320x568 phone", viewport = SMALL_PHONE },
		{ name = "844x390 landscape", viewport = LANDSCAPE_PHONE },
		{ name = "1366x728 desktop", viewport = DESKTOP },
	}

	t:test("Theme.viewportSize/normaliseViewport never produce a 0 px layout", function()
		local empty = Theme.normaliseViewport({ width = 0, height = 0 })
		assert(empty.width == 1280 and empty.height == 720, "an unmeasured viewport must fall back")
		local missing = Theme.normaliseViewport(nil)
		assert(missing.width == 1280, "nil viewport must fall back to the desktop default")
		assert(Theme.normaliseViewport(PHONE).width == 390, "a real viewport is passed through")
	end)

	t:test("Theme.isPhone: narrow OR short, never a desktop", function()
		assert(Theme.isPhone(PHONE), "390x844 is a phone")
		assert(Theme.isPhone(SMALL_PHONE), "320x568 is a phone")
		assert(Theme.isPhone(LANDSCAPE_PHONE), "844x390 is a phone in landscape")
		assert(not Theme.isPhone(DESKTOP), "1366x728 is not a phone")
		assert(not Theme.isPhone(nil), "an unmeasured viewport defaults to desktop margins")
	end)

	t:test(
		"Theme.insets: zero on desktop, a real safe area on a phone, capped on a short screen",
		function()
			local desktop = Theme.insets(DESKTOP)
			assert(desktop.top == 0 and desktop.bottom == 0, "a desktop has no notch")
			assert(
				desktop.left == 0 and desktop.right == 0,
				"a desktop has no rounded corner bleed"
			)

			local phone = Theme.insets(PHONE)
			assert(phone.top > 0, "a phone needs a top inset for the notch/status bar")
			assert(phone.bottom > 0, "a phone needs a bottom inset for the home indicator")
			assert(phone.left == phone.right, "side insets are symmetric")

			local landscape = Theme.insets(LANDSCAPE_PHONE)
			assert(
				landscape.top <= math.floor(390 * 0.1),
				`a 390 px-tall screen may not spend more than 10% on padding (got {landscape.top})`
			)
			assert(
				landscape.top + landscape.bottom < 390 * 0.25,
				"insets must leave the screen to the game"
			)
		end
	)

	t:test("Theme.cardSize: inside the viewport on every screen, capped on a desktop", function()
		for _, entry in ALL do
			local viewport = entry.viewport
			local card = Theme.cardSize(viewport, 660, 820)
			local insets = Theme.insets(viewport)
			assert(card.width > 0 and card.height > 0, `{entry.name}: card has no size`)
			assert(
				card.height <= viewport.height - insets.top - insets.bottom,
				`{entry.name}: card {card.height} px is taller than the usable screen`
			)
			assert(
				card.width <= viewport.width - insets.left - insets.right,
				`{entry.name}: card {card.width} px is wider than the usable screen`
			)
			assert(
				card.width >= 280 and card.height >= 280,
				`{entry.name}: card is unreadably small`
			)
		end

		local desktopCard = Theme.cardSize(DESKTOP, 660, 820)
		assert(desktopCard.width == 660, `a desktop card is capped (got {desktopCard.width})`)
		assert(
			desktopCard.height == 655,
			`a 728 px screen gives 0.9 x 728 (got {desktopCard.height})`
		)

		-- The landscape case that used to overflow: 0.9 x 390 = 351, so the card must be ~351, NOT the
		-- old 560 px floor.
		local landscapeCard = Theme.cardSize(LANDSCAPE_PHONE, 660, 820)
		assert(
			landscapeCard.height <= 390,
			`landscape card {landscapeCard.height} px must fit a 390 px screen`
		)
		assert(landscapeCard.height >= 280, "landscape card must stay usable")
	end)

	-- ── ROUND-07: the capture-ready fits assertion ──────────────────────────────────────────────
	-- The round-07 critic's "capture contract is not deterministic" finding: ManagePanel and
	-- SettingsPanel now print `fits=true/false` on every open, and the verdict is ONE pure rule
	-- (Theme.cardFits) so the two capture lines can never disagree about what "fits" means. These
	-- specs pin the rule itself: every card the panels actually draw fits the viewport it was
	-- measured on (true), and overflow / unmeasured viewports are a verdict of false, never a guess.
	t:test(
		"round-07 capture assertion: every panel card Theme.cardSize draws fits its viewport",
		function()
			-- The desktop maxima the three cards build with: ManagePanel (560x780), SettingsPanel
			-- (520x720), CityMap (660x820). The DRAWN card is cardSize(viewport, ...) — whatever that
			-- returns must fit, on all four viewports, or a capture line would print fits=false.
			local maxima = {
				{ name = "manage card (560x780)", width = 560, height = 780 },
				{ name = "settings card (520x720)", width = 520, height = 720 },
				{ name = "map card (660x820)", width = 660, height = 820 },
			}
			for _, limit in maxima do
				for _, entry in ALL do
					local card = Theme.cardSize(entry.viewport, limit.width, limit.height)
					assert(
						Theme.cardFits(card.width, card.height, entry.viewport) == true,
						`{entry.name}: the drawn {limit.name} {card.width}x{card.height} px must fit`
					)
				end
			end
		end
	)

	t:test(
		"round-07 capture assertion: cardFits answers false for overflow and unmeasured viewports",
		function()
			-- The exact boundary: exactly the viewport is a PASS, one px over in either axis is a REJECT
			-- (a clip the capture line must name, not hide).
			assert(
				Theme.cardFits(1366, 728, DESKTOP) == true,
				"a card exactly the viewport size fits"
			)
			assert(Theme.cardFits(1367, 728, DESKTOP) == false, "one px wider must not fit")
			assert(Theme.cardFits(1366, 729, DESKTOP) == false, "one px taller must not fit")

			-- Fractional AbsoluteSize (Studio viewports are rarely whole pixels) is judged as-is:
			-- rounding the viewport UP would claim a fit the screen cannot honour.
			local fractional = { width = 1631.5, height = 1042 }
			assert(
				Theme.cardFits(1631.5, 1042, fractional) == true,
				"a fractional exact fit passes"
			)
			assert(
				Theme.cardFits(1632, 1042, fractional) == false,
				"rounded up past a fractional viewport fails"
			)

			-- The §13 phone: the clamped drawn card fits, the desktop maximum does NOT — which is
			-- exactly why cardSize clamps before drawing.
			local phoneCard = Theme.cardSize(PHONE, 560, 780)
			assert(
				Theme.cardFits(phoneCard.width, phoneCard.height, PHONE) == true,
				"the drawn phone card fits"
			)
			assert(
				Theme.cardFits(560, 780, PHONE) == false,
				"the desktop maximum cannot fit a 390 px phone"
			)
			assert(Theme.cardFits(100000, 100, PHONE) == false, "an absurd width cannot fit")
			assert(Theme.cardFits(100, 100000, PHONE) == false, "an absurd height cannot fit")
			assert(
				Theme.cardFits(845, 100, LANDSCAPE_PHONE) == false,
				"one px past a landscape phone fails"
			)

			-- An unmeasured viewport never claims a fit: a capture aid that cannot see the screen
			-- must report fits=false, not silently compare against a default.
			assert(Theme.cardFits(100, 100, nil) == false, "nil viewport = no claim")
			assert(
				Theme.cardFits(100, 100, { width = 0, height = 0 }) == false,
				"a 0x0 viewport = no claim"
			)
		end
	)

	t:test("Theme.hudLayout: cash chip, clock chip and streak column never overlap", function()
		for _, entry in ALL do
			local viewport = entry.viewport
			local layout = Theme.hudLayout(viewport)
			local insets = layout.insets
			-- Cash chip: centred, never wider than the screen minus its safe area.
			assert(
				layout.cashWidth + insets.left + insets.right <= viewport.width,
				`{entry.name}: the cash chip is wider than the screen`
			)
			assert(layout.cashTop >= insets.top, `{entry.name}: the cash chip sits under the notch`)
			-- Clock chip: right-aligned inside the right inset, and narrow enough to leave a column.
			assert(
				layout.clockWidth >= 150,
				`{entry.name}: a {layout.clockWidth} px clock chip cannot show "next settlement"`
			)
			assert(
				insets.left + layout.streakWidth + 12
					<= viewport.width - insets.right - layout.clockWidth,
				`{entry.name}: the streak column runs under the clock chip`
			)
			assert(layout.streakWidth >= 120, `{entry.name}: the chip column is too narrow to read`)
			assert(
				layout.rowTop >= layout.cashTop + layout.cashHeight,
				`{entry.name}: the second row overlaps the cash chip`
			)
		end
	end)

	t:test("Theme.hudLayout: the tracker button stays in the bottom safe area", function()
		for _, entry in ALL do
			local viewport = entry.viewport
			local layout = Theme.hudLayout(viewport)
			assert(
				layout.manageWidth >= Theme.Touch and layout.manageHeight >= Theme.Touch,
				`{entry.name}: the tracker button is under the 56 px touch floor`
			)
			local bottomEdge = layout.manageBottom
			assert(
				bottomEdge >= layout.insets.bottom,
				`{entry.name}: the tracker button ignores the inset`
			)
			assert(
				bottomEdge + layout.manageHeight <= viewport.height,
				`{entry.name}: the tracker button hangs off the bottom of the screen`
			)
			assert(
				layout.manageWidth <= viewport.width - layout.insets.left - layout.insets.right,
				`{entry.name}: the tracker button is wider than the usable screen`
			)
			assert(
				layout.advisorBottom > bottomEdge + layout.manageHeight,
				`{entry.name}: the advisor card overlaps the tracker button`
			)
			assert(
				layout.advisorWidth <= viewport.width,
				`{entry.name}: the advisor card is wider than the screen`
			)
		end
	end)

	t:test(
		"Theme.hudLayout: the right-hand strip is ordered and fits (map, minimap, settings)",
		function()
			for _, entry in ALL do
				local viewport = entry.viewport
				local layout = Theme.hudLayout(viewport)
				assert(
					layout.mapButtonWidth >= Theme.Touch - 8,
					`{entry.name}: the Map button is not a touch target`
				)
				assert(
					layout.mapButtonTop >= layout.rowTop + layout.clockHeight,
					`{entry.name}: the Map button overlaps the clock chip`
				)
				assert(layout.entryWidth >= 120, `{entry.name}: the Settings entry is too narrow`)
				assert(
					layout.entryTop + Theme.Touch <= viewport.height,
					`{entry.name}: the Settings entry is off the bottom of the screen`
				)
				assert(
					layout.entryFromRight >= layout.insets.right,
					`{entry.name}: the Settings entry ignores the side inset`
				)
				if layout.showMinimap then
					assert(
						layout.minimapTop + layout.minimapHeight <= viewport.height,
						`{entry.name}: the minimap runs off the screen`
					)
					assert(
						layout.entryTop >= layout.minimapTop + layout.minimapHeight,
						`{entry.name}: the Settings entry overlaps the minimap`
					)
				end
			end
			-- The desktop numbers are the ones the pre-LTY-30 code hard-coded, so nothing moved there.
			local desktop = Theme.hudLayout(DESKTOP)
			assert(desktop.short == false, "a desktop is not a short screen")
			assert(
				desktop.rowTop == 100,
				`desktop second row stays at y=100 (got {desktop.rowTop})`
			)
			assert(
				desktop.mapButtonTop == 208,
				`desktop Map button stays at y=208 (got {desktop.mapButtonTop})`
			)
			assert(
				desktop.minimapTop == 272,
				`desktop minimap stays at y=272 (got {desktop.minimapTop})`
			)
			assert(
				desktop.entryTop == 398,
				`desktop Settings entry stays at y=398 (got {desktop.entryTop})`
			)
			assert(desktop.clockWidth == 196, "desktop clock chip keeps its 196 px width")
			assert(desktop.manageWidth == 200, "desktop tracker keeps its 200 px width")
		end
	)

	t:test("Theme.hudLayout: a landscape phone drops the minimap and keeps 56 px rows", function()
		local layout = Theme.hudLayout(LANDSCAPE_PHONE)
		assert(layout.short, "844x390 must take the short layout")
		assert(
			layout.showMinimap == false,
			"there is no room for the minimap on a 390 px-tall screen"
		)
		assert(layout.entryTop == layout.mapButtonTop, "the entry moves beside the Map button")
		assert(
			layout.entryFromRight >= layout.insets.right + layout.mapButtonWidth,
			"the entry must sit to the left of the Map button, not on top of it"
		)
		assert(layout.manageHeight >= Theme.Touch, "the tracker stays a touch target")
		local phone = Theme.hudLayout(PHONE)
		assert(phone.phone and not phone.short, "390x844 is a phone but not a short screen")
		assert(phone.showMinimap, "a portrait phone keeps its minimap")
	end)

	t:test("Theme.hudLayout: the tracker clears Roblox's own touch controls on a phone", function()
		-- The thumbstick (bottom-left) and jump button (bottom-right) are drawn ABOVE every ScreenGui,
		-- so a tracker pinned to the corner is half-covered on a phone. It sits above that zone; on a
		-- desktop nothing moves.
		local phone = Theme.hudLayout(PHONE)
		assert(
			phone.manageBottom >= Theme.Mobile.SAFE_BOTTOM + 72,
			`the tracker sits {phone.manageBottom} px up, inside the jump-button zone`
		)
		local landscape = Theme.hudLayout(LANDSCAPE_PHONE)
		assert(
			landscape.manageBottom >= Theme.Mobile.SAFE_BOTTOM + 72,
			"a landscape phone has the same touch controls"
		)
		local desktop = Theme.hudLayout(DESKTOP)
		assert(desktop.manageBottom == Theme.Space.xl, `desktop margin is {desktop.manageBottom}`)
	end)

	t:test("Theme.hudLayout: a short clock chip still fits its three rows", function()
		-- Hud draws the chip as 26 + 22 + 30 px rows inside 6 px of padding: 90 px is the floor, and the
		-- short layout must not go under it (78 px clipped the countdown row in review).
		local landscape = Theme.hudLayout(LANDSCAPE_PHONE)
		assert(landscape.short, "844x390 is the short layout")
		assert(
			landscape.clockHeight >= 90,
			`short clock chip is {landscape.clockHeight} px, rows need 90`
		)
		local phone = Theme.hudLayout(PHONE)
		assert(phone.clockHeight >= 90, "a portrait phone keeps the roomy chip")
	end)

	t:test("mobile text never drops below the §8 floor", function()
		-- The layout carries no text sizes, so the floor is asserted where it lives: every token.
		for name, size in Theme.Text do
			assert(size >= Theme.Text.min, `{name} text is {size} px, below the floor`)
		end
		assert(Theme.Touch >= 56, `touch target {Theme.Touch} is below §8's 56 px`)
		-- The HUD's TextScaled labels clamp with a UITextSizeConstraint whose minimum is this floor
		-- (Hud.luau: cash, countdown, tracker, Settings entry) - so the token IS the guarantee.
		assert(Theme.Text.min == 18, "the floor moved; every TextScaled constraint moved with it")
	end)
end
