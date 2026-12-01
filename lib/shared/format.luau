--!strict
-- src/shared/format.luau
-- Pure, engine-free display helpers. Unit-tested by tests/format.spec.luau via Lune.

local Format = {}

local SUFFIXES: { string } = { "", "K", "M", "B", "T" }

--- Compact a number for UI display: 950 -> "950", 45500 -> "45.5K", 1200000 -> "1.20M".
function Format.compact(n: number): string
	local sign = if n < 0 then "-" else ""
	n = math.abs(n)
	local tier = math.floor(math.log10(math.max(n, 1)) / 3)
	tier = math.min(tier, #SUFFIXES - 1)
	if tier == 0 then
		return sign .. string.format("%.0f", n)
	end
	local scaled = n / (1000 ^ tier)
	local text = if scaled >= 100
		then string.format("%.0f", scaled)
		elseif scaled >= 10 then string.format("%.1f", scaled)
		else string.format("%.2f", scaled)
	return sign .. text .. SUFFIXES[tier + 1]
end

--- Format seconds as mm:ss, e.g. 95 -> "01:35".
function Format.clock(seconds: number): string
	local total = math.floor(math.max(seconds, 0))
	local m = math.floor(total / 60)
	local s = total % 60
	return string.format("%02d:%02d", m, s)
end

return Format
