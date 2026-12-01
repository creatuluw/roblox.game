# 02 — Code Architecture

How production games structure their Luau so features stay separable, tuning stays in one
place, and player data survives. Primary sources: `desert-bus-2077` and
`Super-Nostalgia-Zone` (both read in full).

---

## 1. One session object per side of the network

**Evidence** — `desert-bus-2077`:

- `src/server/ServerSession.lua` — owns `trips`, `players`, registers to `PlayerAdded` /
  `PlayerRemoving` / `Heartbeat`, and tracks every connection so `stop()` can disconnect them:

```lua
function ServerSession.new(netClient)
	local session = setmetatable({
		netClient = netClient,
		trips = {},
		players = {},
		globalConnections = {},   -- every .Connect goes in here
	}, ServerSession)
	...
end

function ServerSession:stop()
	for _, connection in ipairs(self.globalConnections) do
		connection:Disconnect()
	end
	self.globalConnections = {}
end
```

- `src/packages/Dbs/ClientSession.lua` — the client's mirror: holds local game state
  (`tripId`, `tripStatus`), exposes `subscribe(callback)` via a BindableEvent so the UI layer
  can react without polling.

**Why it matters**: "one session object per side" gives every feature a single place to hook
lifecycle (join/leave/step/teardown). The `globalConnections` list pattern kills the classic
memory leak of connections made in `.new()` that nobody ever disconnects.

---

## 2. Server simulates; client only expresses intent

**Evidence** — `ServerSession:step(dt)` advances all trips on `Heartbeat`; the client's
steering message is *clamped and re-derived* server-side:

```lua
function ServerSession:steerBus(player, tripId, steerInput)
	...
	if playerData.tripId ~= tripId then
		warn("Cannot steer someone else's bus")
		return
	end
	...
	steerInput = math.clamp(steerInput, -1, 1)
	trip.status.busSlopeInput = steerInput + 0.05
end
```

The client's `ClientSession:setSteeringInput` just forwards the value — the *simulation*
(progress, crash detection, win condition) never runs on the client.

**Why it matters**: anything simulated on the client is cheat-editable. Intent-in /
state-out keeps the authoritative loop in exactly one place, and makes desync debugging
possible (compare client-visible state vs server state).

---

## 3. Constants module = single source of tuning truth (with a Studio test mode)

**Evidence** — `src/packages/Dbs/GameConstants.lua`:

```lua
return {
	TripDistance = RunService:IsStudio() and 3 or 8 * 60 * 60,
}
```

**Why it matters**: all tunables in one required module — no magic numbers scattered in
scripts — and the `IsStudio()` branch gives a 3-stud trip in Studio vs 8 hours live, so
playtesting a full loop takes seconds. This is the cheapest possible test harness and it
costs one line.

---

## 4. One script per server feature, zero cross-imports where avoidable

**Evidence** — `Super-Nostalgia-Zone/Server/Scripts/`:

```
Badges.server.lua        Characters.server.lua   Leaderboard.server.lua
Bevels.server.lua        Explosions.server.lua   LoadTools.server.lua
CaptureTheFlag.server.lua ForceFields.server.lua Parts.server.lua
Cylinders/               HatGranter.server.lua   Regeneration.server.lua
                         Heads.server.lua        SessionTracker.server.lua
                                                 Time.server.lua
```

Each is independently startable/stoppable; features coordinate through the DataModel
(tags, values, events) instead of requiring each other. Where they *do* share logic it goes
through `Shared/` modules (`BrickColors.lua`, `AssetUtil.lua`, `PlaceData.lua`, `ItemData/`).

**Why it matters**: features-as-isolated-scripts is the pre-framework version of services.
It still wins for clarity: you can disable any one script and measure its cost. Modern
equivalent: a service/controller framework (Knit etc.) — same principle, enforced shape.

---

## 5. Runtime asset generation, cached and debounced

**Evidence** — `Super-Nostalgia-Zone/Server/Scripts/Bevels.server.lua` generates beveled mesh
unions at runtime via CSG (`SubtractAsync`), with four production-grade safeguards:

```lua
-- 1. cache keyed by content hash: one union per unique size
local bevelKey = bevelHash:format(sx, sy, sz)
if not bevelCache:FindFirstChild(bevelKey) then ... end

-- 2. debounce: yield every 10th cache hit to avoid frame spikes
overload = overload + 1
if overload % 10 == 0 then
	RunService.Heartbeat:Wait()
end

-- 3. opt-out/opt-in via tags, checked before work
if not CollectionService:HasTag(part, "NoBevels") ... 
	if CollectionService:HasTag(part, "ForceBevels") then return true ...

-- 4. debug visualization behind a config flag
local debugMode = getFlag("DevTestMode")
```

Config comes from BoolValues in ServerStorage (`EnableBevels`, `DevTestMode`,
`BevelThreshold`) — operators flip flags without touching code.

**Why it matters**: this is the general shape of any "generate assets at startup" system
(bevels, terrain, procedural props): cache by key, tag-based inclusion, budget your frame
time, keep a debug view, and gate it all behind flags.

---

## 6. A documented data-store wrapper with atomic updates

**Evidence** — `Super-Nostalgia-Zone/Server/Resources/PlayerDataStore.lua` opens with a full
API doc block, then implements the professional DataStore pattern:

- `GetSaveData(player)` yields until ready — callers never race the load.
- Cached reads (`SaveData:Get` returns immediately from the server-local cache).
- Passive autosave + save-on-leave + explicit `Flush()`.
- **Atomic `Update` for purchases** — the anti-duplication pattern:

```lua
saveData:Update({'PurchaseCount', 'Money'}, function(oldPurchaseCount, oldMoney)
	if not oldPurchaseCount then oldPurchaseCount = 0 end
	if not oldMoney then oldMoney = 0 end
	oldMoney = oldMoney + developerProductAmount
	oldPurchaseCount = oldPurchaseCount + 1
	return oldPurchaseCount, oldMoney
end)
```

Comment in the source: *"you should only be using this function to handle developer product
purchases, as the data store throttling limit is quite low."*

**Why it matters**: lost-purchase tickets and duplicated currency are the two most damaging
production bugs in Roblox games. This file is a compact, battle-tested answer to both.

---

## 7. Self-locking shared modules

**Evidence** — `Super-Nostalgia-Zone/core.lua` (a module published as an asset and
`require`d at runtime) checks where it's running before doing anything:

```lua
local isOnline = (game.JobId ~= "")
if isOnline and game.GameId ~= 123949867 then
	script:Destroy()
	return
end
if not workspace.FilteringEnabled then
	initMsg.Text = "FATAL: Workspace.FilteringEnabled MUST be set to true!!!"
	return 0
end
```

**Why it matters**: modules published as assets get stolen and re-hosted constantly. A
game-ID lock plus environment assertions (FilteringEnabled on) turns "leaked module behaves
badly" from a mystery into a designed outcome, and enforces the security posture even when
someone hand-edits the place.

---

## 8. UI as components over a session store (Roact pattern)

**Evidence** — `desert-bus-2077/src/packages/Dbs/Components/`:

- `ClientContext.lua` — Roact context provides the ClientSession to the whole tree; accessing
  it outside a Provider *errors loudly* rather than nil-failing.
- `withTripStatus.lua` — HOC that subscribes to the session and re-renders on change:

```lua
function Connector:didMount()
	self.connection = self.props.clientSession:subscribe(function(tripStatus)
		self:setState({ tripStatus = tripStatus or Roact.None })
	end)
end

function Connector:willUnmount()
	self.connection:Disconnect()
	self.connection = nil
end
```

- `App.lua` — state machine at the root (`"loading"` → loaded), `Roact.Portal` to mount UI
  into PlayerGui *and* world visuals into Workspace from one tree.

**Why it matters**: UI never mutates game state directly — it renders from the session and
calls session methods. `didMount`/`willUnmount` cleanup keeps the subscription count honest.
This is the pattern every modern UI lib on Roblox (Fusion, React-lua) expects.
