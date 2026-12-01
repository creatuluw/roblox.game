--!strict
-- src/server/systems/FillerClear.luau
-- Removes the decorative filler building that every sellable slab starts with (WorldGenPlan
-- "Filler_<slabId>" + "Filler_<slabId>_Roof", tag Filler, under Workspace.City).
--
-- Why it exists: the zoomed-out city reads dense because every non-park slab carries a filler
-- (Monopoly Tycoon reference look). A player's real business must replace that filler instead of
-- growing through it, so BusinessSystem calls clearSlab once the authoritative building exists.
--
-- Deliberately dumb and stateless: it looks the slab's fillers up by name in Workspace.City, so
-- it never has to remember what the plan generated, a re-run is a no-op (0 removed), and a slab
-- that legitimately has no filler (park, plaza clearance, a second placement) is harmless.
--
-- Cosmetic only: nothing here is authoritative. Destroying parts cannot fail a placement, which
-- is why every caller wraps the call in pcall.

local CITY_FOLDER_NAME = "City"
local FILLER_PREFIX = "Filler_"

export type FillerClearModule = {
	-- Destroy every filler part on `slabId`; returns how many were removed.
	clearSlab: (slabId: string) -> number,
	-- True when `slabId` still has any filler part (used by QA/debug, never by gameplay).
	hasFiller: (slabId: string) -> boolean,
}

local FillerClear = {} :: FillerClearModule

local function cityFolder(): Instance?
	local city = workspace:FindFirstChild(CITY_FOLDER_NAME)
	if city ~= nil and city:IsA("Folder") then
		return city
	end
	return nil
end

--- Every City child that belongs to the slab's filler, body first (the plan's insertion order).
--- Both the body and the roof share the "Filler_<slabId>" prefix; slab ids are fixed-width
--- ("B<r><c>:S<x><y>"), so the prefix cannot match another slab.
local function fillerPartsOf(city: Instance, slabId: string): { Instance }
	local prefix = FILLER_PREFIX .. slabId
	local matches: { Instance } = {}
	for _, child in city:GetChildren() do
		if string.sub(child.Name, 1, #prefix) == prefix then
			table.insert(matches, child)
		end
	end
	return matches
end

--- Destroy the filler building on `slabId`. Returns the number of parts removed (0 when the
--- slab has none — park slab, plaza clearance, or a business placed on a rejoin).
function FillerClear.clearSlab(slabId: string): number
	local city = cityFolder()
	if city == nil then
		return 0
	end
	local parts = fillerPartsOf(city, slabId)
	for _, part in parts do
		part:Destroy()
	end
	return #parts
end

--- True when the slab still has filler parts on it.
function FillerClear.hasFiller(slabId: string): boolean
	local city = cityFolder()
	if city == nil then
		return false
	end
	return #fillerPartsOf(city, slabId) > 0
end

return FillerClear
