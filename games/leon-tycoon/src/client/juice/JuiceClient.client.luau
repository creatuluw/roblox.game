--!strict
-- src/client/juice/JuiceClient.client.luau
-- LTY-28 client entry for the juice layer.
--
-- WHY A SECOND CLIENT SCRIPT INSTEAD OF A LINE IN init.client.luau: the bootstrap file is shared
-- ground (several waves edit it), so this layer boots from its own RunContext=Client script — the
-- same mechanism init.client.luau itself uses under `emitLegacyScripts = false`. Juice builds its
-- own ScreenGui ("LeonTycoonJuice", DisplayOrder 20), so nothing here touches the HUD's layout,
-- DisplayOrder or parent chain, and a failure in this script cannot take the HUD down with it.
--
-- The module is idempotent: if some future wave calls Juice.start() from the bootstrap as well, the
-- second call returns the same api and no second ScreenGui, remote binding or sweep loop appears.

local Juice = require(script.Parent:WaitForChild("Juice"))

Juice.start()
