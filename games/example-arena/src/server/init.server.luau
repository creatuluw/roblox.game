--!strict
-- src/server/init.server.luau
-- Server bootstrap. Keep each gameplay system in its own module under src/server/systems/
-- and register it here. Never trust the client: all state mutations are server-authoritative.

local Players = game:GetService("Players")

local function onPlayerAdded(player: Player)
	print(`[server] {player.Name} joined`)
end

Players.PlayerAdded:Connect(onPlayerAdded)

print("[server] boot complete")
