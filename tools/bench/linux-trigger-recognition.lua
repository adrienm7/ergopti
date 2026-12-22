-- tools/bench/linux-trigger-recognition.lua
-- What one typed key costs the shared hotstring matcher under LuaJIT, for a
-- key that completes no trigger, by catalogue size. Run from the Linux driver's
-- folder with its LUA_PATH, as its unit tests are:
--   luajit <this file> [budget in microseconds]
-- With a budget, exits 1 when a size's median exceeds it. The triggers are
-- synthetic and seeded: a real catalogue stops at a few thousand.
local budget_us = tonumber(arg[1])
local SIZES = { 1000, 5000, 20000 }
local SEED, WARM_PASSES, TIMED_PASSES = 5, 10, 20
local TEXT = ("the quick brown fox jumps over the lazy dog because people think about "
	.. "government before the morning comes and nothing else really matters here "):rep(8)

require("core.lifecycle.engine.compat.utf8").install()
-- A user's level: DEBUG formats one more line per key.
require("core.logger.engine.shim").set_level("INFO")
local luv = require("luv")
local Matcher = require("hotstrings.engine.matcher.init")

--- Triggers of 3 to 7 letters, consonants and vowels in turn, as words are.
local function catalogue(size)
	local letters, seen, mappings = { "bcdfghjklmnpqrstvwxz", "aeiouy" }, {}, {}
	math.randomseed(SEED)
	while #mappings < size do
		local word = {}
		for index = 1, math.random(3, 7) do
			local set = letters[(index - 1) % 2 + 1]
			local at = math.random(#set)
			word[index] = set:sub(at, at)
		end
		word = table.concat(word)
		if not seen[word] then
			seen[word] = true
			mappings[#mappings + 1] = { trigger = word, replacement = word:upper(), is_word = #mappings % 2 == 0,
				auto_expand = #mappings % 3 ~= 0, is_case_sensitive = false, final_result = false,
				group = "bench", section = "bench", priority = 0 }
		end
	end
	return mappings
end

local function percentile(ordered, share)
	return ordered[math.min(#ordered, math.floor(share * #ordered) + 1)] / 1000
end

local held = true
for _, size in ipairs(SIZES) do
	local engine = Matcher.new()
	assert(engine:load_mappings(catalogue(size)) ~= false, "the bench catalogue was refused")
	local letter, space = { is_terminator = false }, { is_terminator = true }
	--- Types the text once; `timings` receives the keys that completed nothing.
	local function pass(timings)
		for index = 1, #TEXT do
			local key = TEXT:sub(index, index)
			local started = luv.hrtime()
			local match = engine:on_char(key, key == " " and space or letter)
			local elapsed = luv.hrtime() - started
			if match then engine:reset(true) elseif timings then timings[#timings + 1] = elapsed end
		end
	end
	for _ = 1, WARM_PASSES do pass() end
	local timings = {}
	for _ = 1, TIMED_PASSES do pass(timings) end
	collectgarbage(); collectgarbage("stop")
	local before = collectgarbage("count")
	pass()
	local bytes = (collectgarbage("count") - before) * 1024 / #TEXT
	collectgarbage("restart")
	table.sort(timings)
	local median = percentile(timings, 0.5)
	local ok = budget_us == nil or median <= budget_us
	held = held and ok
	print(string.format("%s %6d triggers: median %8.2f us, p95 %8.2f, p99 %8.2f, %4.0f bytes per key",
		ok and "  ok  " or "  FAIL", size, median, percentile(timings, 0.95), percentile(timings, 0.99), bytes))
end
if not held then os.exit(1) end
