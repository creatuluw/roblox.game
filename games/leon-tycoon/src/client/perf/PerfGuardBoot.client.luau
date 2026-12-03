--!strict
-- src/client/perf/PerfGuardBoot.client.luau
-- LTY-30 client entry for the perf guard (src/client/perf/PerfGuard.luau).
--
-- WHY ITS OWN SCRIPT: `init.client.luau` is shared ground that several waves edit at once, while this
-- layer must run exactly once, on every client, and outlive any single screen. It boots from its own
-- RunContext=Client script — the same mechanism JuiceClient.client.luau uses under
-- `emitLegacyScripts = false`, so no bootstrap edit is needed and a failure here cannot take the HUD
-- down with it.
--
-- `PerfGuard.start` is idempotent: if a later wave calls it from the bootstrap as well, the second
-- call returns the same snapshot and no second Heartbeat connection or boot print appears.

local PerfGuard = require(script.Parent:WaitForChild("PerfGuard"))

PerfGuard.start()
