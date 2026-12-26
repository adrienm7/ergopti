--- tests/unit/core/ui/tooltip/test_prewarm_steps.lua

--- ==============================================================================
--- MODULE: Preview Prewarm Timing And Outcome (Linux)
--- DESCRIPTION:
--- When each prewarm step runs and how the work ends: the first on the loop's
--- next turn, the next one a draw window later, a new look at the keyboard after
--- the shared idle time, and one report of success or of failure.
--- ==============================================================================

local helpers = require("tests.helpers")
local Timings = require("core.timing.engine.timings")

local MODULE = "core.ui.ui.tooltip.prewarm"

--- Loads the prewarm over a scripted keyboard, timers and logger.
--- @param body function Receives the module and { quiet, timers, logs }.
local function with_prewarm(body)
	local restore = helpers.keep_loaded({ MODULE, "core.events.input_activity", "core.events.timer_scheduler",
		"core.logger.engine.shim" })
	local state = { quiet = true, timers = {}, logs = {} }
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(source, format, ...) state.logs[#state.logs + 1] = { level, format:format(...), source } end
	end
	package.loaded["core.logger.engine.shim"] = logger
	package.loaded["core.events.input_activity"] = { config_folder_quiet = function() return state.quiet end }
	package.loaded["core.events.timer_scheduler"] = {
		after = function(delay, fn) state.timers[#state.timers + 1] = { delay = delay, fn = fn } end,
	}
	package.loaded[MODULE] = nil
	local ok, failure = pcall(function() body(require(MODULE), state) end)
	restore()
	if not ok then error(failure, 0) end
end

--- Fires the only armed timer.
--- @param state table
--- @return number delay The delay it was armed with.
local function fire(state)
	helpers.assert_eq(#state.timers, 1, "exactly one timer carries the work")
	local timer = table.remove(state.timers)
	timer.fn()
	return timer.delay
end

helpers.describe("preview prewarm steps", function()
	helpers.it("runs every step in order, one per draw window, and reports the end once", function()
		with_prewarm(function(prewarm, state)
			local ran = {}
			local steps = {}
			for index = 1, 3 do steps[index] = function() ran[#ran + 1] = index end end
			prewarm.start(steps)
			helpers.assert_eq(ran, {}, "nothing runs inside the call")
			local delays = { fire(state), fire(state) }
			helpers.assert_eq(state.logs, {}, "the work is not reported before its last step")
			delays[3] = fire(state)
			local step = Timings.sec("tooltip", "preview_render_throttle_ms")
			helpers.assert_eq(delays, { 0, step, step })
			helpers.assert_eq(ran, { 1, 2, 3 })
			helpers.assert_eq(#state.timers, 0)
			helpers.assert_eq({ #state.logs, state.logs[1][1], state.logs[1][3] }, { 1, "debug", MODULE })
		end)
	end)

	helpers.it("looks at the keyboard again after the shared idle time", function()
		with_prewarm(function(prewarm, state)
			local ran = 0
			state.quiet = false
			prewarm.start({ function() ran = ran + 1 end })
			fire(state)
			helpers.assert_eq(fire(state), Timings.sec("debounce", "config_folder_idle_ms"))
			helpers.assert_eq(ran, 0)
			state.quiet = true
			fire(state)
			helpers.assert_eq(ran, 1)
		end)
	end)

	helpers.it("warns with the cause and runs no later step once one failed", function()
		with_prewarm(function(prewarm, state)
			local later = 0
			prewarm.start({ function() error("no fonts", 0) end, function() later = later + 1 end })
			fire(state)
			helpers.assert_eq({ later, #state.timers, #state.logs }, { 0, 0, 1 })
			helpers.assert_eq(state.logs[1][1], "warn")
			helpers.assert_contains(state.logs[1][2], "no fonts")
		end)
	end)

	helpers.it("measures a text, a label and a glyph, so both fonts are opened", function()
		with_prewarm(function(prewarm)
			helpers.assert_eq(prewarm.ROWS, { { text = "Aa", label = "a", glyph = "✎" } })
		end)
	end)
end)
