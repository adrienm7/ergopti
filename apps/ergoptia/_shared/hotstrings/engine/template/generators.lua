--- _shared/hotstrings/engine/template/generators.lua

--- ==============================================================================
--- MODULE: Hotstring Template Random Texts
--- DESCRIPTION:
--- The texts drawn at random: `{password}`, `{short_id}` and `{hex_id}`. Every draw
--- comes from `env.secure_random`, the cryptographic generator of the operating
--- system the driver injects; nothing here has a generator of its own.
---
--- FEATURES & RATIONALE:
--- 1. A password holds at least one character of each class of the registry's
---    alphabet, then is shuffled, so the guaranteed ones have no fixed place.
--- 2. The alphabets leave out the characters people confuse (I, l, O, 0, 1).
--- 3. A generator that fails refuses the expansion; there is no weaker fallback.
---
--- Pure: no logger, no clock, no platform, runs on Lua 5.4 and LuaJIT.
--- ==============================================================================

local Util = require("hotstrings.engine.template.util")

local M = {}

--- Draws one integer, or raises the refusal through `refuse`.
local function draw(env, low, high, refuse)
	assert(type(env.secure_random) == "function", "template env.secure_random is required for random texts")
	local value = env.secure_random(low, high)
	if value == nil then refuse() end
	return value
end

--- A random text of a registry alphabet.
--- @param registry table
--- @param env table The render env.
--- @param name string The variable, which names its alphabet.
--- @param count integer Number of characters.
--- @param refuse function Raises the refusal of a failed generator.
--- @return string
function M.text(registry, env, name, count, refuse)
	local classes, all = {}, {}
	for index, class in ipairs(registry.data.alphabets[name]) do
		classes[index] = Util.chars(class)
		for _, character in ipairs(classes[index]) do all[#all + 1] = character end
	end
	local out = {}
	for index = 1, count do
		local source = #classes > 1 and classes[index] or all
		out[index] = source[draw(env, 1, #source, refuse)]
	end
	if #classes > 1 then
		for index = count, 2, -1 do
			local other = draw(env, 1, index, refuse)
			out[index], out[other] = out[other], out[index]
		end
	end
	return table.concat(out)
end

return M
