--- tests/support/diagnostics/hot_path_bench_fixture.lua

--- ==============================================================================
--- MODULE: Hot Path Bench Fixture
--- DESCRIPTION:
--- The synthetic checkout and the child set-up of the hot path bench test: a
--- loop, an input reader, a keyboard hook, an engine, a TOML codec and clocks
--- that record what the bench asks and cost what each sample is scripted to.
---
--- FEATURES & RATIONALE:
--- 1. Sample costs come in an order whose middle one is not the median, so a
---    bench that forgot to sort them prints another figure.
--- ==============================================================================

local RepoPaths = require("core.text._generated.repo_paths")

local M = {}

local LOOP = [==[
local M, stopped = {}, false
LOADS = LOADS + 1
function M.stop() stopped = true end
function M.run(options)
	local kind = options.idleWait and "wait" or "bare"
	RUNS[kind] = (RUNS[kind] or 0) + 1
	-- Milliseconds between ticks and share of a core, per sample.
	local step = ({ 100, 50, 200, 40, 80, 160, 25 })[RUNS[kind]]
	local share = ({ 0.01, 0.02, 0.03, 0.07, 0.04, 0.05, 0.06 })[RUNS[kind]]
	local ticks = 0
	stopped = false
	options.onPeriodic()
	while not stopped do
		if options.idleWait then WAITED = WAITED + (options.idleWait(1) and 1 or 0) end
		NOW = NOW + step * 1e6
		CPU = CPU + step / 1000 * share * 1e6
		ticks = ticks + 1
		assert(ticks <= 100, "the bench never stopped the loop")
		options.onIdle()
	end
	FACT("loop", options.periodSec, kind, ticks)
end
return M
]==]

local READER = [==[
local M = { KEYBOARD = "kbd" }
if not NO_WAIT then
	function M.wait_any_readable(timeout_ms) return timeout_ms == 1 end
end
function M.use_ffi_backend() return not NO_FFI end
function M.open(path, device)
	FIFO = path
	local status = os.execute("test -p '" .. path .. "'")
	local is_fifo = status == 0 or status == true
	FACT("reader", "open", is_fifo and "fifo" or "other", device)
	return not NO_OPEN
end
function M.close(device) FACT("reader", "close", device) end
return M
]==]

local HELPERS = [==[
local M = {}
function M.load_module(name)
	assert(name == "platform.input.keyboard_hook", name)
	local hook, remapper = {}, nil
	function hook.set_remapper(engine, emit)
		remapper = engine
		if engine then
			emit()
			REMAPPED.set = REMAPPED.set + 1
		else
			REMAPPED.cleared = REMAPPED.cleared + 1
		end
	end
	function hook._test_drive(events, callbacks, flush)
		local kind = remapper and "engine" or "bare"
		DRIVES[kind] = (DRIVES[kind] or 0) + 1
		local sample = DRIVES[kind]
		local function show(index)
			local event = events[index]
			return table.concat({ event.type, event.code, event.value, event.at_ms }, ":")
		end
		FACT("drive", kind, #events, show(1), show(2), show(3), show(497), show(499), show(500), tostring(flush))
		for _, event in ipairs(events) do
			if callbacks.onEmitRaw(event) ~= true then error("an emission was refused") end
		end
		callbacks.onChar("a")
		if not LETTERS then
			local codes = {}
			for index = 1, 12 do
				-- The first letter typed is the second of the cycle.
				codes[index] = events[((index + 10) % 12) * 2 + 1].code
			end
			LETTERS = table.concat(codes, ",")
		end
		local cost = ({ 3, 1, 5, 7, 2, 6, 4 })[sample] + (remapper and 10 or 0)
		CPU = CPU + cost * #events
		HEAP = HEAP + cost * 100 * #events / 1024
		assert(io.popen("fake") == "a pipe", "the pipe reaches its caller")
		for _ = 2, sample + (remapper and 7 or 0) do
			assert(os.execute("fake") == 7, "the status reaches its caller")
		end
	end
	return hook
end
return M
]==]

local ENGINE = [==[
local M = {}
function M.new(options)
	local names = {}
	for name in pairs(options.keys) do names[#names + 1] = name end
	table.sort(names)
	for index, name in ipairs(names) do
		local key = options.keys[name]
		names[index] = string.format("%s=%s/%s/%s", name, key.tap_action, key.hold_modifier,
			key.time_activation_seconds)
	end
	FACT("engine", options.tap_min_ms, options.lone_tap_max_ms, options.one_shot_timeout_ms, table.concat(names, " "))
	return {}
end
return M
]==]

local CODEC = [==[
return { decode = function(text)
	CODEC_SAMPLE = CODEC_SAMPLE + 1
	PARSED[text] = (PARSED[text] or 0) + 1
	NOW = NOW + ({ 3, 1, 5, 7, 2, 6, 4 })[CODEC_SAMPLE] * 1e12
end }
]==]

local PACKS = [==[
return { parse_text = function(text)
	PARSED[text] = (PARSED[text] or 0) + 1
	NOW = NOW + ({ 3, 1, 5, 7, 2, 6, 4 })[CODEC_SAMPLE] * 5e12
end }
]==]

local SETUP = [==[
NOW, CPU, HEAP, WAITED, CODEC_SAMPLE, LOADS = 0, 0, 100, 0, 0, 0
RUNS, DRIVES, PARSED, REMAPPED = {}, {}, {}, { set = 0, cleared = 0 }
local facts, heap_calls = {}, {}
function FACT(...)
	local parts = {}
	for index = 1, select("#", ...) do parts[index] = tostring((select(index, ...))) end
	facts[#facts + 1] = "FACT " .. table.concat(parts, " ")
end
package.preload.luv = function() return { hrtime = function() return NOW end } end
os.clock = function() return CPU end
collectgarbage = function(option)
	if option == "count" then return HEAP end
	heap_calls[option] = (heap_calls[option] or 0) + 1
end
local popen, execute = io.popen, os.execute
io.popen = function(command, ...)
	if command == "fake" then return "a pipe" end
	return popen(command, ...)
end
os.execute = function(command, ...)
	if command == "fake" then return 7 end
	return execute(command, ...)
end
function REPORT()
	if FIFO then
		FACT("reader", "waited", WAITED)
		local left = io.open(FIFO, "rb") ~= nil and true or false
		FACT("reader", "leftover", left and "yes" or "no")
	else
		FACT("reader", "leftover", "no")
	end
	if LETTERS then FACT("letters", LETTERS) end
	FACT("loads", LOADS)
	FACT("remapper", REMAPPED.set, "set", REMAPPED.cleared, "cleared")
	FACT("heap", heap_calls.collect, "collect", heap_calls.stop, "stop", heap_calls.restart, "restart")
	local texts = {}
	for text in pairs(PARSED) do texts[#texts + 1] = text end
	table.sort(texts, function(a, b) return (a == "registry" and "" or a) < (b == "registry" and "" or b) end)
	for _, text in ipairs(texts) do FACT("parsed", PARSED[text], "[" .. text .. "]") end
	for _, line in ipairs(facts) do print(line) end
end
]==]

--- The synthetic checkout.
function M.files()
	local driver, shared = RepoPaths.ids["ergoptia.linux"] .. "/", RepoPaths.ids["ergoptia.shared"] .. "/"
	local catalogue = shared .. "hotstrings/data/catalogue/"
	return {
		[driver .. "core/events/loop/init.lua"] = LOOP,
		[driver .. "platform/input/evdev_reader.lua"] = READER,
		[driver .. "tests/helpers.lua"] = "require('flat_helper') require('folder_helper')\n" .. HELPERS,
		[driver .. "tests/flat_helper.lua"] = "return true",
		[driver .. "tests/folder_helper/init.lua"] = "return true",
		[driver .. "tap_hold/engine/engine.lua"] = ENGINE,
		[shared .. "core/lifecycle/engine/compat/utf8/init.lua"] =
			"return NO_SHIM and {} or { install = function() FACT('utf8', 'installed') end }",
		[shared .. "core/text/engine/toml_codec.lua"] = CODEC,
		[shared .. "core/text/engine/toml_codec/reader.lua"] = PACKS,
		[shared .. "settings/data/config_schema/migrations.toml"] = "registry",
		[catalogue .. "a.toml"] = "pack a",
		[catalogue .. "nested/b.toml"] = "pack b",
		[catalogue .. "notes.txt"] = "not a pack",
	}
end

--- The child set-up, with the host variant it plays.
function M.setup(variant) return (variant or "") .. "\n" .. SETUP end

return M
