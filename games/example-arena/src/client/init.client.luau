--!strict
-- src/client/init.client.luau
-- Client bootstrap. With emitLegacyScripts=false this builds a Script with RunContext=Client
-- mapped to ReplicatedStorage.Client (per Roblox docs guidance: a RunContext=Client Script in
-- StarterPlayerScripts runs twice, so the client entry lives here).

print("[client] boot")
