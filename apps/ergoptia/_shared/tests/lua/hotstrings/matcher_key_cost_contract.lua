--- _shared/tests/lua/hotstrings/matcher_key_cost_contract.lua

--- ==============================================================================
--- MODULE: Hotstring Matcher Key Cost Contract
--- DESCRIPTION:
--- What one key press costs the shared engine: a key that completes nothing, the
--- ordinary case, must cost the same whatever the size of the catalogue, and
--- leave next to nothing for the collector. Both drivers replay these cases.
---
--- FEATURES & RATIONALE:
--- 1. Counters, not clocks: instructions and bytes are the same on a busy host,
---    so a budget here fails on a regression and on nothing else.
--- ==============================================================================

local M = {}

local SMALL_CATALOGUE, LARGE_CATALOGUE = 500, 8000
-- The same key may meet one or two more letters of a denser index.
local GROWTH_MAX = 1.6
-- An array per key costs more than this on either runtime.
local BYTES_PER_KEY_MAX = 130
local KEYS = 200
local LETTERS = "etaoinsrhldcumfpgwybvk"
-- No trigger holds a "z" and each ends one position away from the typed text.
local SILENT_TEXT = "ze za zo zi zn "

--- An engine holding `size` distinct triggers, none of which the text completes.
local function engine_of(Matcher, size)
	local mappings, base = {}, #LETTERS
	for number = 0, size - 1 do
		local letters, rest = {}, number
		for _ = 1, 4 do
			local at = rest % base + 1
			letters[#letters + 1] = LETTERS:sub(at, at)
			rest = math.floor(rest / base)
		end
		mappings[#mappings + 1] = { trigger = table.concat(letters), replacement = "R", auto_expand = true }
	end
	local engine = Matcher.new()
	assert(engine:load_mappings(mappings))
	return engine
end

--- Types the silent text. The first round builds what an engine builds once.
local function type_keys(engine)
	for key = 1, KEYS do
		local at = (key - 1) % #SILENT_TEXT + 1
		assert(engine:on_char(SILENT_TEXT:sub(at, at)) == nil, "the text must complete no trigger")
	end
end

--- Runs `measure` at the threshold a driver ships with: a debug line that is
--- shown is formatted, which would be all this case measures.
local function without_debug_lines(measure)
	local Logger = require("core.logger.engine.shim")
	local level = Logger.get_level()
	Logger.set_level("WARNING")
	local ok, result = pcall(measure)
	Logger.set_level(level)
	assert(ok, result)
	return result
end

--- Bytes KEYS key presses leave behind.
local function allocated_bytes(engine)
	type_keys(engine)
	collectgarbage("collect")
	collectgarbage("stop")
	local before = collectgarbage("count")
	type_keys(engine)
	local bytes = (collectgarbage("count") - before) * 1024
	collectgarbage("restart")
	return bytes
end

--- Virtual machine instructions of KEYS key presses.
local function instructions(engine)
	type_keys(engine)
	local compiler = rawget(_G, "jit")
	-- LuaJIT counts only what its interpreter runs.
	if compiler then compiler.off(); compiler.flush() end
	local hook, mask, step = debug.gethook()
	local steps = 0
	debug.sethook(function() steps = steps + 1 end, "", 1)
	type_keys(engine)
	debug.sethook(hook, mask, step)
	if compiler then compiler.on() end
	return steps
end

local function register_size_case(helpers, Matcher)
	helpers.it("(matcher-key-cost) costs a key the same in a small and in a large catalogue", function()
		local small = without_debug_lines(function() return instructions(engine_of(Matcher, SMALL_CATALOGUE)) end)
		local large = without_debug_lines(function() return instructions(engine_of(Matcher, LARGE_CATALOGUE)) end)
		helpers.assert_true(small > KEYS, "the counter must count: " .. small)
		helpers.assert_true(large < small * GROWTH_MAX,
			string.format("%.0f instructions a key became %.0f", small / KEYS, large / KEYS))
	end)
end

local function register_allocation_case(helpers, Matcher)
	helpers.it("(matcher-key-cost) leaves next to nothing for the collector", function()
		local engine = engine_of(Matcher, SMALL_CATALOGUE)
		local bytes = without_debug_lines(function() return allocated_bytes(engine) end) / KEYS
		helpers.assert_true(bytes < BYTES_PER_KEY_MAX, string.format("%.0f bytes a key", bytes))
	end)
end

--- A key arrives as one character, a paste as several, and a byte string may be
--- cut: the engine must hold the same characters whichever way they came.
local function register_character_case(helpers, Matcher)
	helpers.it("(matcher-key-cost) reads one character as it reads a longer text", function()
		local pieces = { "a", "é", "★", "\240\159\152\128", "\195", "\226\128", "\240\159\152", "\169",
			"\169\169", "ab", "éa", "a\195", "\195\169\169", "\240\159\152\128a", "\255", "\255a" }
		local expected_counts = { 1, 1, 1, 1, 1, 1, 1, 1, 2, 2, 2, 2, 2, 2, 1, 1 }
		for index, piece in ipairs(pieces) do
			local engine = Matcher.new()
			engine:on_char(piece)
			helpers.assert_eq(engine:current_buffer(), piece)
			local removed = 0
			while engine:current_buffer() ~= "" do engine:backspace(); removed = removed + 1 end
			helpers.assert_eq(removed, expected_counts[index], "characters of piece " .. index)
		end
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	local Matcher = require("hotstrings.engine.matcher")
	helpers.describe("shared matcher: cost of a key", function()
		register_size_case(helpers, Matcher)
		register_allocation_case(helpers, Matcher)
		register_character_case(helpers, Matcher)
	end)
end

return M
