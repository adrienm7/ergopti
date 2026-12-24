--- tests/support/platform/input/keyboard_hook/keyboard_hook_state_engine.lua

--- ==============================================================================
--- MODULE: Recording Engine Fixture
--- DESCRIPTION:
--- A tap-hold engine that takes no key and records what the hook tells it: each
--- event with its time and its source receipt, each tick and each arm. The
--- clock the hook reads is the case's own, so a time can be asserted exactly.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")

local CLOCK, HOOK = "core.logger.engine.monotonic", "platform.input.keyboard_hook"

--- Builds the recording engine.
--- @param fields table|nil Fields laid over the engine's own.
--- @return table engine
function M.new(fields)
	local engine = { events = {}, ticks = {}, arms = {} }
	function engine.process(_, code, value, at_ms, receipt)
		engine.events[#engine.events + 1] = { code = code, value = value, at_ms = at_ms, receipt = receipt }
		return nil
	end
	function engine.tick(_, now_ms) engine.ticks[#engine.ticks + 1] = now_ms; return {} end
	function engine.handles() return false end
	function engine.release_all() return {} end
	function engine.activity() end
	local function arm(kind)
		return function(_, at_ms, ...)
			local arguments = { ... }
			local guard = table.remove(arguments)
			engine.arms[#engine.arms + 1] = { kind = kind, at_ms = at_ms, codes = arguments[1], guard = guard }
			return true
		end
	end
	engine.arm_one_shot, engine.arm_sticky = arm("one_shot"), arm("sticky")
	for name, value in pairs(fields or {}) do engine[name] = value end
	return engine
end

--- Runs `body(hook, clock)` over a fresh hook reading a controlled clock.
--- @param body function clock.now_ms and clock.resolution_ms belong to the case.
function M.with_hook(body)
	local saved_clock, saved_hook = package.loaded[CLOCK], package.loaded[HOOK]
	local clock = { now_ms = 0, resolution_ms = 0 }
	package.loaded[CLOCK] = {
		now_ms = function() return clock.now_ms end,
		now_sec = function() return clock.now_ms / 1000 end,
		resolution_ms = function() return clock.resolution_ms end,
		has_hires = function() return true end,
		backend = function() return "controlled" end,
	}
	local ok, reason = pcall(function() body(helpers.load_module(HOOK), clock) end)
	package.loaded[CLOCK], package.loaded[HOOK] = saved_clock, saved_hook
	if not ok then error(reason, 0) end
end

--- A kernel bitmap answer naming the given codes, for keyState and ledState.
--- @param codes table
--- @return function bits(count) -> string
function M.bits(codes)
	return function(count)
		local bytes = {}
		for index = 1, count do bytes[index] = 0 end
		for _, code in ipairs(codes) do
			local index = math.floor(code / 8) + 1
			if index <= count then bytes[index] = bytes[index] + 2 ^ (code % 8) end
		end
		for index = 1, count do bytes[index] = string.char(bytes[index]) end
		return table.concat(bytes)
	end
end

--- Drives { code, value, kernel ms | nil, type | nil } rows through the hook, over
--- a keyboard with no lock lit unless the case says otherwise.
--- @param hook table
--- @param rows table
--- @param callbacks table|nil Callbacks laid over an accepting output.
--- @param observe boolean|nil True to read without the grab.
--- @return string wire What the virtual keyboard received.
function M.drive(hook, rows, callbacks, observe)
	local wire, stream = {}, {}
	for index, row in ipairs(rows) do
		stream[index] = { type = row[4] or 1, code = row[1], value = row[2], timestamp_us = row[3] and row[3] * 1000 or nil,
			at_ms = row.at_ms }
	end
	local selected = { onEmitRaw = function(code, value) wire[#wire + 1] = code .. ":" .. value; return true end,
		ledState = M.bits({}) }
	for name, callback in pairs(callbacks or {}) do selected[name] = callback end
	hook._test_drive(stream, selected, not observe)
	return table.concat(wire, " ")
end

return M
