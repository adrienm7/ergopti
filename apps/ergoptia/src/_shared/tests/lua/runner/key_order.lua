--- _shared/tests/lua/runner/key_order.lua

--- ==============================================================================
--- MODULE: Order Of The Keys Of A Table, By A Seed
--- DESCRIPTION:
--- Lua draws the order of the text keys of a table anew in each process, so a
--- case that walks a table of actions with `pairs` is green or red by chance when
--- one action prepares the next. Under --shuffle=<seed> the seed decides that
--- order: the red comes back with the seed, and every seed tries another order.
---
--- FEATURES & RATIONALE:
--- 1. Only what Lua itself leaves to chance moves: text keys, and keys that are
---    objects. Numbers and booleans keep their place, so no order is asked of a
---    program that no process could give it.
--- 2. The rank of a text key hangs on the seed and the text alone: neither the
---    clock nor the number of walks before changes what a seed replays.
--- 3. Only the walks written in test files move. A case that counts the
---    instructions of the product would count the ones this order costs.
--- ==============================================================================

local M = {}

-- The generator of runner_files.lua, so every product stays exact in a double.
local MULTIPLIER, MODULUS = 16807, 2147483647
local MIXING_ROUNDS, HALF_RANGE = 3, 65536

local native_pairs, native_next, native_type = pairs, next, type
-- Kept from before any test: one may stand in for them, or count their calls.
local byte, find, sort, caller_info = string.byte, string.find, table.sort, debug.getinfo

--- The place of a text among others, for one seed.
--- @param seed number A whole number from 1 to MODULUS - 1.
--- @param text string The key.
--- @return number rank
local function rank_of(seed, text)
	local state = seed
	for index = 1, #text do state = (state * MULTIPLIER + byte(text, index) + 1) % MODULUS end
	-- A multiplier taken from the state itself: a fixed one kept the distance between two
	-- texts of one length whatever the seed, which left most orders out.
	for _ = 1, MIXING_ROUNDS do state = (state * (state % HALF_RANGE + 1) + seed) % MODULUS end
	return state
end

--- Whether the function that called `pairs` is written in a test file.
--- @return boolean
local function called_by_a_test()
	local source = caller_info(3, "S").source
	return find(source, "^@tests[/\\]") ~= nil or find(source, "[/\\]tests[/\\]") ~= nil
end

--- Builds a `pairs` whose order hangs on the seed, for the walks of test files.
--- @param seed_text string A whole number from 1 to 2147483646.
--- @return function pairs
function M.pairs_for(seed_text)
	local seed = tostring(seed_text):match("^[1-9]%d*$") and tonumber(seed_text)
	assert(seed and seed < MODULUS, "a key order needs a whole number from 1 to 2147483646")
	return function(...)
		local step, state, first = native_pairs(...)
		-- A table that answers for itself (__pairs) keeps its answer.
		if step ~= native_next or native_type(state) ~= "table" or not called_by_a_test() then
			return step, state, first
		end
		local keys, texts, objects, ranks = {}, {}, {}, {}
		for key in native_next, state do
			local kind = native_type(key)
			if kind == "string" then
				texts[#texts + 1] = key
				ranks[key] = rank_of(seed, key)
			elseif kind == "number" or kind == "boolean" then keys[#keys + 1] = key
			else objects[#objects + 1] = key end
		end
		if #texts + #objects < 2 then return step, state, first end
		sort(texts, function(a, b)
			if ranks[a] ~= ranks[b] then return ranks[a] < ranks[b] end
			return a < b
		end)
		for index = 1, #texts do keys[#keys + 1] = texts[index] end
		for index = 1, #objects do keys[#keys + 1] = objects[index] end
		local at = 0
		return function()
			while true do
				at = at + 1
				local key = keys[at]
				if key == nil then return nil end
				local value = rawget(state, key)
				-- A walk may remove keys, and Lua then never gives them.
				if value ~= nil then return key, value end
			end
		end, state, nil
	end
end

--- Gives every test file of the process the key order of a seed.
--- @param seed_text string See pairs_for.
function M.install(seed_text) _G.pairs = M.pairs_for(seed_text) end

return M
