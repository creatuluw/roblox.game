# 03 — Networking

The strongest material in the source set: desert-bus-2077's `Net` library is a complete,
small, typed remote layer — and Super-Nostalgia-Zone contributes the practical per-tool
gateway and server-side validation habits.

---

## 1. Declare the protocol in one shared spec

**Evidence** — `desert-bus-2077/src/packages/Dbs/Api.lua`:

```lua
local TripStatus = t.union(
	t.strictInterface({
		type = t.literal("driving"),
		progress = t.number,
		busX = t.number,
		busSlope = t.number,
		busSlopeInput = t.number,
	}),
	t.strictInterface({
		type = t.literal("crashed"),
		progress = t.number,
		busX = t.number
	})
)

return {
	fromClient = {
		steerBus = { arguments = Net.args(
			{"tripId", t.string},
			{"steerInput", t.number}
		)},
	},
	fromServer = {
		tripStatusUpdated = { arguments = Net.args(
			{"tripId", t.string},
			{"tripStatus", TripStatus}
		)},
		...
	},
}
```

Every endpoint has a name, a direction, and per-argument validators (`t` library) with
*named* arguments — so error messages read `Invalid argument tripId (#1): ...`.

**Why it matters**: the spec is the contract. Client, server, and reviewers all read the same
file to know what crosses the network. Adding a remote = adding a spec entry; forgetting a
handler fails loudly at connect time (see practice 3).

---

## 2. Generate remotes from the spec — validate on both ends

**Evidence** — `src/packages/Net/NetServer.lua` (client side mirrors it):

```lua
for name, endpoint in pairs(apiSpec.fromClient) do
	local remote = Instance.new("RemoteEvent")
	remote.Name = "fromClient-" .. name
	remote.Parent = remotes

	remote.OnServerEvent:Connect(function(player, ...)
		assert(typeof(player) == "Instance" and player:IsA("Player"))
		assert(endpoint.arguments(...))
		handler(player, ...)
	end)
end
```

The server creates the remotes (`fromClient-<name>` / `fromServer-<name>` naming keeps
directions obvious in the Explorer), and **every** message — in both directions — passes
through `assert(endpoint.arguments(...))`. The client fires with the same check
(`NetClient.lua`), so a dev-side bug fails at the sender instead of corrupting the server.

**Why it matters**: unvalidated remote args are the #1 exploit vector in Roblox games
(`FireServer("GiveCash", 1e9)`). With a generated layer, validation is not a habit you have
to remember — it's the only path that exists.

---

## 3. Fail fast on incomplete contracts

**Evidence** — both `NetClient.connect` and `NetServer.create` require every handler:

```lua
local handler = handlers[name]
if handler == nil then
	error(("Need to implement client handler for %q"):format(name), 2)
end
```

Plus typo protection — unknown members error instead of silently returning nil:

```lua
function NetClient:__index(key)
	error(("%q is not a valid member of NetClient"):format(tostring(key)), 2)
end
```

And the spec itself is validated at startup (`Net/validateApiSpec.lua` checks the shape of
the spec table with `t.strictInterface`).

**Why it matters**: protocol drift (server sends a field the client never handled) becomes a
loud startup error instead of a silent gameplay bug found by players.

---

## 4. A sentinel for "all players" instead of nil-sprinkling

**Evidence** — `src/packages/Net/AllPlayers.lua` + `NetServer.lua`:

```lua
local AllPlayers = newproxy(true)   -- unique, unforgeable marker

self[name] = function(_, player, ...)
	if player == AllPlayers then
		remote:FireAllClients(...)
	else
		assert(typeof(player) == "Instance" and player:IsA("Player"), "Missing player argument")
		remote:FireClient(player, ...)
	end
end
```

**Why it matters**: calling `netClient:tripCompleted(nil, id)` is a bug that nil-checks hide.
The sentinel makes "target" an explicit, validated choice: either a Player instance or the
marker, never nothing.

---

## 5. Server-side identity + ownership checks at the handler

**Evidence** — `Super-Nostalgia-Zone` `Server/Resources/InputGateway/Server.server.lua`:

```lua
local player = game.Players:GetPlayerFromCharacter(char)
assert(sendingPlayer == player)                 -- only the holder can drive this tool

if request == "SetActive" then
	local down, target = ...
	assert(typeof(target) == "CFrame", "Expected CFrame")
	...
elseif request == "KeyEvent" then
	local key, down = ...
	assert(typeof(key) == "string", "Expected string")
```

**Why it matters**: `OnServerEvent` hands you the *claimed* player for free — but you must
verify it's the *right* player for the object being acted on, and re-validate every arg,
because everything else is attacker-controlled. This pair of checks (identity match, type
asserts) is the minimum bar for any remote handler.

---

## 6. The gateway pattern: one remote per tool/system, messages by name

**Evidence** — SNZ's InputGateway is a reusable folder dropped into any Tool:

```
InputGateway/
├── Gateway.model.json    -- declares the single RemoteEvent
├── Client.client.lua     -- captures input, FireServer("SetActive"/"SetTarget"/"KeyEvent", ...)
└── Server.server.lua     -- validates + dispatches; tool.ManualActivationOnly = true
```

The client never calls `tool:Activate()` — it reports intent (`"SetActive", active, cf`),
and the *server* activates the tool after setting `humanoid.TargetPoint` from the validated
CFrame. Client and server agree on a small message vocabulary; the gateway is the only
remote the tool needs.

**Why it matters**: N remotes per weapon is N attack surfaces and an unmanageable Explorer.
One gateway remote + named messages + strict per-message validation is the scalable shape —
it's what commercial frameworks rediscovered as "networking middleware".

---

## 7. Enforce FilteringEnabled — assert it, don't hope for it

**Evidence**:

- desert-bus pins it in the project file: `"Workspace": { "$properties": { "FilteringEnabled": true } }`
- SNZ's `core.lua` refuses to run without it:

```lua
if not workspace.FilteringEnabled then
	initMsg.Text = "FATAL: Workspace.FilteringEnabled MUST be set to true!!!"
	return 0
end
```

**Why it matters**: legacy games pre-2018 shipped with client-authoritative state (see doc
05's archive — the maintainer notes most pre-mid-2018 games are *broken* because of this
transition). Modern code asserts the security model at boot so a misconfigured place fails
with a message instead of leaking an exploitable game.

---

## Checklist: every remote in your game should be able to answer

1. Where is its contract declared? (spec entry, named + validated args)
2. Who validates args on receipt? (generated layer or explicit asserts)
3. Does the handler verify the caller's identity *and* ownership of the target object?
4. Is the resulting state change computed server-side only?
5. Is there one gateway per system, not one remote per button?
