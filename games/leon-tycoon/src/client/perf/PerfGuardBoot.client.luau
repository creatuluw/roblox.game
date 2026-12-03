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
--
-- ROUND-09: this script also injects `PerfBudget` (ReplicatedStorage.Game.PerfBudget) into the guard,
-- because PerfGuard must not `require` anything at load time (its spec luau.loads it from disk with
-- no require available). One dependency, wired here, visible at the boot site.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Game = ReplicatedStorage:WaitForChild("Game")

local PerfGuard = require(script.Parent:WaitForChild("PerfGuard"))
local PerfBudget = require(Game:WaitForChild("PerfBudget"))

-- `StartDeps.budget` is the SLICE of PerfBudget the boot audit reads (the guard must stay loadable
-- with no `require`, so that contract is structural), while the module itself carries extra public
-- members (LIFE_CAPS, BUCKETS, classifyInstance, summarise, ...). Luau table subtyping is by property
-- set, so the slice is named here rather than left to inference: one cast, at the injection site,
-- where the difference is visible. The guard's own calls stay checked against `PerfGuard.BudgetApi`.
local budget: PerfGuard.BudgetApi = PerfBudget :: PerfGuard.BudgetApi

PerfGuard.start({ budget = budget })
