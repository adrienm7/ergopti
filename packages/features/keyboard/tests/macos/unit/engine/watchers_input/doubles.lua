--- tests/unit/keyboard/engine/watchers_input/doubles.lua

--- ==============================================================================
--- MODULE: Runtime Watcher Doubles
--- DESCRIPTION:
--- The native edges every world of keyboard.engine.runtime.watchers shares: the
--- log its maintainer reads, the one-shot scheduler, and native handles that
--- refuse to stop as many times as a case asks.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MODULE = "keyboard.engine.runtime.watchers"
-- The tag the module writes its lines under; another module's lines are apart.
local LOG_TAG = "karabiner"
local LEVELS = { "trace", "debug", "info", "warn", "error", "success", "done", "start" }

-- Replaced or reloaded for every world, and put back after it.
local OWNED = {
	MODULE,
	"core.logger.engine.logger",
	"core.events.timer_scheduler",
	"core.process.adapters.shell_runner",
	"layouts.adapters.input_source_broker",
	"platform.system.info",
	"platform.input.key_state",
	"platform.input.hotkey_registrar",
	"platform.input.synthetic_input",
	"platform.focus.running_application",
	"shortcuts.adapters.mouse_control",
	"keyboard.adapters.event_tap_gate",
	"keyboard.adapters.karabiner.ke_variables",
	"keyboard.adapters.capsword_touch",
	"keyboard.adapters.capsword_keys",
	"keyboard.engine.capsword_auto_off",
	"keyboard.engine.capsword_output",
	"keyboard.engine.capsword_reports",
	"hotstrings.engine.expander.control_sentinels",
}





-- ============================================
-- ============================================
-- ======= 1/ Log and Assertions ==============
-- ============================================
-- ============================================

--- A logger that keeps the module's lines as « level: text », in order.
--- @param w table World.
--- @return table logger
local function recording_logger(w)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs(LEVELS) do
		logger[level] = function(tag, format_string, ...)
			local line = level .. ": " .. string.format(format_string, ...)
			local kept = tag == LOG_TAG and w.lines or w.foreign_lines
			kept[#kept + 1] = line
		end
	end
	logger.pcall = function(tag, fn, ...)
		local results = table.pack(pcall(fn, ...))
		if not results[1] then logger.error(tag, "Exception: %s", tostring(results[2])) end
		return table.unpack(results, 1, results.n)
	end
	return logger
end

--- Removes the « file:line: » a raised message starts with.
local function without_position(line)
	return (line:gsub("[%w_%./%-]+%.lua:%d+: ", ""))
end

--- Adds what every world answers: the log since the last look, and its check.
--- @param w table World.
local function add_log_reader(w)
	--- Takes the lines written since the last call.
	function w.take()
		local lines = {}
		for index, line in ipairs(w.lines) do lines[index] = without_position(line) end
		w.lines = {}
		return lines
	end
	--- Asserts the exact lines written since the last look.
	function w.expect(expected, message)
		helpers.assert_eq(w.take(), expected, message or "what the log says")
	end
end





-- ========================================
-- ========================================
-- ======= 2/ Native Handles ==============
-- ========================================
-- ========================================

--- Gives a handle a stop() that refuses `refuses` times, then settles.
--- `refuse_by` is "false" (the default), or "throw".
--- @param handle table
--- @return table handle
function M.stoppable(handle)
	handle.stops, handle.refuses = 0, handle.refuses or 0
	function handle:stop()
		self.stops = self.stops + 1
		if self.refuses > 0 then
			self.refuses = self.refuses - 1
			if self.refuse_by == "throw" then error("the native stop raised", 0) end
			return false
		end
		self.live = false
		return self
	end
	return handle
end

--- The scheduler: handles are kept in w.timers, and `w.arm(delay, handle)`
--- replaces the answer of after() when a case sets it.
--- @param w table World.
--- @return table scheduler
local function scheduler(w)
	return {
		now_ns = function() return w.clock_ms * 1000000 end,
		after = function(delay, callback)
			local handle = { delay = delay, callback = callback, fired = false, cancels = 0, refuses = 0 }
			w.timers[#w.timers + 1] = handle
			if w.arm then return w.arm(handle) end
			return handle, true
		end,
		cancel = function(handle)
			handle.cancels = handle.cancels + 1
			if handle.refuses > 0 then
				handle.refuses = handle.refuses - 1
				if handle.refuse_by == "throw" then error("the scheduler raised", 0) end
				return handle.refuse_by == "answer" and "maybe" or false
			end
			handle.cancelled = true
			return true
		end,
	}
end

--- The ways after() fails to arm a timer, with what the log says of each.
--- `cancels` tells whether a handle came back, to be released.
M.ARMING_FAILURES = {
	{ name = "it raises", detail = "no timer left", cancels = false,
		arm = function() error("no timer left", 0) end },
	{ name = "it answers nothing", detail = "timer unavailable", cancels = false,
		arm = function() return nil, true end },
	{ name = "it is not committed", detail = "timer unavailable", cancels = true,
		arm = function(handle) return handle, false end },
	{ name = "it fires before it returns", detail = "timer unavailable", cancels = true,
		arm = function(handle) handle.callback(); return handle, true end },
}





-- ===================================
-- ===================================
-- ======= 3/ The World ==============
-- ===================================
-- ===================================

--- Runs one case in a world of its own and restores every module after it.
--- @param build function build(w) installs the case's doubles in package.loaded
---   and returns the overrides of `hs`.
--- @param body function body(w) with w.watchers, the module under test.
function M.run(build, body)
	helpers.with_stub_scope(OWNED, function()
		local w = { lines = {}, foreign_lines = {}, timers = {}, clock_ms = 1000000 }
		add_log_reader(w)
		package.loaded["core.logger.engine.logger"] = recording_logger(w)
		package.loaded["core.events.timer_scheduler"] = scheduler(w)
		local overrides = build(w)
		w.watchers = helpers.load_with_stubs(MODULE, overrides)
		body(w)
	end)
end

return M
