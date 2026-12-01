-- tools/engine_smoke.luau
-- Runs ON Roblox servers via Open Cloud Luau Execution (CI engine-tests job).
-- Limits: no physics, place Scripts do not run, changes never persist.
-- Sanity check: the code build's trees exist and hold instances.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local shared = ReplicatedStorage:FindFirstChild("Shared")
local client = ReplicatedStorage:FindFirstChild("Client")
local server = ServerScriptService:FindFirstChild("Server")

assert(shared, "ReplicatedStorage.Shared missing from the build")
assert(client, "ReplicatedStorage.Client missing from the build")
assert(server, "ServerScriptService.Server missing from the build")

local count = #shared:GetDescendants() + #client:GetDescendants() + #server:GetDescendants()
assert(count > 0, "code trees are empty")

return { ok = true, instances = count }
