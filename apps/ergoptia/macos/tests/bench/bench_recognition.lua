--- tests/bench/bench_recognition.lua

--- ==============================================================================
--- MODULE: Trigger Recognition Benchmark
--- DESCRIPTION:
--- Times one question alone: which hotstring, if any, does the character just
--- typed complete? Asked over synthetic catalogues of several sizes, of the
--- macOS registry and expander and of the shared engine Linux runs.
---
--- USAGE (from the driver root):
---     lua5.4 tests/bench/bench_recognition.lua
---
--- FEATURES & RATIONALE:
--- 1. Recognition only: no tap, no buffer upkeep, no preview and no output. The
---    whole callback is measured by bench_booted_driver.lua.
--- 2. Keys that complete nothing, the ordinary case. A size-independent matcher
---    prints the same figures on every row.
--- 3. A batch per sample: one recognition is shorter than the clock's own cost.
--- ==============================================================================

local self_path = debug.getinfo(1, "S").source:gsub("^@", "")
local driver_root = self_path:match("^(.*)/tests/bench/bench_recognition%.lua$") or "."
local shared = driver_root .. "/../_shared"
package.path = table.concat({ driver_root .. "/?.lua", driver_root .. "/?/init.lua", shared .. "/?.lua",
	shared .. "/?/init.lua", driver_root .. "/tests/stubs/?.lua", package.path }, ";")

local SIZES = { 1000, 5000, 20000 }
local TEXTS, ROUNDS, BATCH = 2000, 5, 10
local ALPHABET = "etaoinsrhldcumfpgwybvkxjqz"
local GENERATOR_MULTIPLIER, GENERATOR_MODULUS = 16807, 2147483647

local helpers = require("tests.helpers")
helpers.load_with_stubs("core.logger.engine.logger")
package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
package.loaded["core.logger.engine.shim"] = helpers.make_logger_stub()
_G.hs = _G.hs or require("tests.stubs.hs")
local State = require("hotstrings.engine.expander.state")

local seed = 42
local function draw(limit)
	seed = seed * GENERATOR_MULTIPLIER % GENERATOR_MODULUS
	return seed % limit + 1
end
local function word(length)
	local letters = {}
	for index = 1, length do
		-- Two draws, the lower kept: common letters are common, as in a language.
		local at = math.min(draw(#ALPHABET), draw(#ALPHABET))
		letters[index] = ALPHABET:sub(at, at)
	end
	return table.concat(letters)
end

--- Distinct triggers of three to seven letters.
local function catalogue(size)
	local seen, triggers = {}, {}
	while #triggers < size do
		local trigger = word(2 + draw(5))
		if not seen[trigger] then seen[trigger] = true; triggers[#triggers + 1] = trigger end
	end
	return triggers
end

--- The registry and expander a Mac runs, holding one catalogue.
local function macos_recogniser(triggers)
	for _, name in ipairs({ "registry", "registry_groups", "registry_index", "terminators", "terminator_replay",
		"expander" }) do package.loaded["hotstrings.engine.expander." .. name] = nil end
	local registry = require("hotstrings.engine.expander.registry")
	local expander = require("hotstrings.engine.expander.expander")
	local state = State.new({ trigger_char = "★", expansion_delay = 0.4 }, {})
	assert(registry.init(state) and expander.init(state, registry, {}))
	registry.register_lua_group("bench", "", {})
	registry.set_group_context("bench")
	for _, trigger in ipairs(triggers) do registry.add(trigger, "=" .. trigger, { auto_expand = true }) end
	registry.set_group_context(nil)
	registry.sort_mappings()
	-- An empty registry would look flat and fast: each trigger must be known.
	for index = 1, #triggers, 97 do
		local fires = false
		local typed = "un " .. triggers[index]
		for _, mapping in ipairs(registry.mappings_for_tail(typed:sub(-1), typed) or {}) do
			fires = fires or expander.would_fire(mapping, typed) ~= nil
		end
		assert(fires, "the catalogue does not recognise its own trigger")
	end
	return function(text)
		state.buffer = text
		return expander.expand_typed(text:sub(-1), 1, true)
	end
end

--- The shared matcher, holding the same catalogue.
local function shared_recogniser(triggers)
	local Matcher = require("hotstrings.engine.matcher")
	local engine, mappings = Matcher.new(), {}
	for index, trigger in ipairs(triggers) do
		mappings[index] = { trigger = trigger, replacement = "=" .. trigger, auto_expand = true }
	end
	assert(engine:load_mappings(mappings))
	return engine
end

--- A long text in which no key completes a trigger, one letter drawn at a time.
--- @return table letters
local function silent_letters(triggers)
	local set, letters, tail = {}, {}, ""
	for _, trigger in ipairs(triggers) do set[trigger] = true end
	while #letters < TEXTS do
		local letter, silent = word(1), true
		if #letters % 6 == 5 then letter = " " end
		local candidate = (tail .. letter):sub(-7)
		for length = 3, 7 do silent = silent and not set[candidate:sub(-length)] end
		if silent then letters[#letters + 1], tail = letter, candidate end
	end
	return letters
end

local has_luv, luv = pcall(require, "luv")
local now_ns = has_luv and luv.hrtime or function() return os.clock() * 1e9 end

--- Prints the per-call distribution of one recogniser.
local function report(name, size, calls)
	for _, call in ipairs(calls) do call() end
	collectgarbage("collect")
	local samples = {}
	for _ = 1, ROUNDS do
		for first = 1, #calls - BATCH + 1, BATCH do
			local started = now_ns()
			for index = first, first + BATCH - 1 do calls[index]() end
			samples[#samples + 1] = (now_ns() - started) / BATCH / 1000
		end
	end
	table.sort(samples)
	collectgarbage("collect")
	collectgarbage("stop")
	local before = collectgarbage("count")
	for _, call in ipairs(calls) do call() end
	local bytes = (collectgarbage("count") - before) * 1024 / #calls
	collectgarbage("restart")
	local function at(quantile) return samples[math.ceil(#samples * quantile)] end
	print(string.format("%-7s %6d triggers  p50 %7.2f  p95 %7.2f  p99 %7.2f  max %8.2f us  %6.0f B", name, size,
		at(0.5), at(0.95), at(0.99), samples[#samples], bytes))
end

print(_VERSION .. (rawget(_G, "jit") and " (LuaJIT)" or "") .. ", keys that complete no trigger")
for _, size in ipairs(SIZES) do
	local triggers = catalogue(size)
	local letters = silent_letters(triggers)
	local recognise, calls = macos_recogniser(triggers), {}
	for index = 20, #letters do
		local text = table.concat(letters, "", index - 19, index)
		calls[#calls + 1] = function() assert(not recognise(text)) end
	end
	report("macOS", size, calls)

	local engine = shared_recogniser(triggers)
	calls = {}
	for index, letter in ipairs(letters) do calls[index] = function() engine:on_char(letter) end end
	report("shared", size, calls)
end
