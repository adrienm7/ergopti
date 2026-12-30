--- tests/unit/metrics/engine/capture_engine/test_native_handles_of_a_run.lua

--- ==============================================================================
--- MODULE: Native Handles of One Run
--- DESCRIPTION:
--- Without these, a timer that macOS did not stop keeps firing into the next run,
--- one broken handle keeps the metrics from ever starting again, or the user who
--- opens the statistics window sees nothing at all.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.engine.engine_ports_world")

local CONTROL = { is_paused = function() return false end }

--- Registers one scenario over an engine that has not started.
local function it(name, scenario)
	helpers.it(name, function() World.run(scenario) end)
end

--- Wraps every native timer made from now on.
local function wrap_timers(w, wrap)
	local real = w.hs.timer.new
	w.hs.timer.new = function(delay, callback) return wrap(real(delay, callback), delay) end
	return function() w.hs.timer.new = real end
end

--- Counts the stops of every timer made from now on.
local function count_stops(w)
	local made = {}
	wrap_timers(w, function(timer)
		local stop = timer.stop
		local entry = { timer = timer, stops = 0 }
		made[#made + 1] = entry
		function timer.stop(self) entry.stops = entry.stops + 1; return stop(self) or self end
		return timer
	end)
	return made
end

--- A method that answers when called but is no function, as no macOS object has.
local function no_function()
	return setmetatable({}, { __call = function(_, handle, running) handle.running = running == true; return handle end })
end

helpers.describe("engine: timers and watchers of one run", function()
	it("stops each one once and hands none to the next run", function(w)
		local made, sleep_stops = count_stops(w), 0
		w.hs.caffeinate = { watcher = { new = function()
			return { start = function(self) return self end,
				stop = function(self) sleep_stops = sleep_stops + 1; return self end }
		end } }
		w.engine.start(CONTROL)
		local first_run = #made
		helpers.assert_true(first_run >= 4)
		w.engine.stop()
		w.engine.start(CONTROL)
		w.engine.stop()
		for index, entry in ipairs(made) do helpers.assert_eq(entry.stops, 1, "timer " .. index) end
		helpers.assert_eq({ #made, sleep_stops }, { first_run * 2, 2 })
		package.loaded["layouts.adapters.input_source_broker"].subscribe = function() return false end
		helpers.assert_eq(w.engine.start(CONTROL), false)
		for index, entry in ipairs(made) do helpers.assert_eq(entry.stops, 1, "timer " .. index) end
		helpers.assert_eq(sleep_stops, 2, "a start refused early finds nothing of the last run")
	end)

	it("releases each owner once, even when the next start is refused at once", function(w)
		local broker = package.loaded["layouts.adapters.input_source_broker"]
		local owners = { { broker, "unsubscribe" }, { package.loaded["core.process.adapters.lifecycle"], "stop" },
			{ package.loaded["platform.input.keyboard_hook"], "stop" }, { w.log, "stop" },
			{ require("platform.input.synthetic_input"), "unregister_action_listener" } }
		local releases = {}
		for index, owner in ipairs(owners) do
			releases[index] = 0
			owner[1][owner[2]] = function() releases[index] = releases[index] + 1; return true end
		end
		w.engine.start(CONTROL)
		w.engine.stop()
		broker.subscribe = nil
		helpers.assert_eq(w.engine.start(CONTROL), false)
		helpers.assert_eq(releases, { 1, 1, 1, 1, 1 })
	end)

	it("does nothing for a timer of the run before", function(w)
		local ran, made = 0, count_stops(w)
		package.loaded["metrics.engine.system.watchers"].check_idle = function() ran = ran + 1 end
		package.loaded["metrics.engine.system.watchers"].perform_maintenance = function() ran = ran + 1 end
		w.engine.start(CONTROL)
		local earlier = #made
		w.engine.stop()
		w.engine.start(CONTROL)
		local captures = w.captures
		for index = 1, earlier do made[index].timer.fn() end
		helpers.assert_eq({ ran, w.captures }, { 0, captures })
	end)
end)

helpers.describe("engine: sleep notifications", function()
	it("hears the sleep of this run only, with everything macOS says", function(w)
		local heard, native = {}, {}
		w.hs.caffeinate = { watcher = { new = function(callback)
			native[#native + 1] = callback
			return { start = function(self) return self end, stop = function(self) return self end }
		end } }
		package.loaded["metrics.engine.system.watchers"].caffeinate_cb = function(...) heard[#heard + 1] = { ... } end
		w.engine.start(CONTROL)
		native[1]("sleep", "detail")
		w.engine.stop()
		w.engine.start(CONTROL)
		native[1]("wake")
		helpers.assert_eq(heard, { { "sleep", "detail" } })
	end)

	it("lets the sensors observe a sleep before they record it", function(w)
		local heard, native = {}, nil
		w.hs.caffeinate = { watcher = { new = function(callback)
			native = callback
			return { start = function(self) return self end, stop = function(self) return self end }
		end } }
		local watchers = package.loaded["metrics.engine.system.watchers"]
		watchers.caffeinate_cb = function(...) heard[#heard + 1] = { "recorded", ... } end
		watchers.observe_caffeinate_callback = function(event, record, ...)
			heard[#heard + 1] = { "observed", event, ... }
			record(event, ...)
			return "answer"
		end
		w.engine.start(CONTROL)
		helpers.assert_eq(native("sleep", "detail"), "answer")
		helpers.assert_eq(heard, { { "observed", "sleep", "detail" }, { "recorded", "sleep", "detail" } })
		w.engine.stop()
		native("wake")
		helpers.assert_eq(#heard, 2, "nothing once stopped")
		w.engine.start(CONTROL)
		watchers.caffeinate_cb = function() error("sensors broke") end
		native("wake")
		helpers.assert_true(w.logged("Caffeinate watcher callback raised"), table.concat(w.lines, "\n"))
	end)
end)

helpers.describe("engine: broken native timers", function()
	it("does not call stopped a timer that may still run", function(w)
		local cases = {
			{ "no stop", nil },
			{ "a stop that is no function", no_function() },
			{ "a stop that raises", function() error("gone") end },
			{ "a stop that answers nothing", function(self) self.running = false end },
			{ "a stop that refuses", function(self) self.running = false; return false end },
			{ "a stop that leaves it running", function(self) return self end },
		}
		for _, case in ipairs(cases) do
			local broken, made = true, {}
			local restore = wrap_timers(w, function(timer)
				made[#made + 1] = timer
				if broken then timer.stop = case[2] end
				return timer
			end)
			w.engine.start(CONTROL)
			broken = false
			helpers.assert_eq(w.engine.stop(), false, case[1])
			for _, timer in ipairs(made) do
				function timer.stop(self) self.running = false; return self end
			end
			helpers.assert_eq(w.engine.stop(), true, case[1])
			restore()
		end
	end)

	it("starts and stops nothing through a port that is no function", function(w)
		local restore = wrap_timers(w, function(timer)
			timer.start = setmetatable({}, { __call = function(_, handle) handle.running = true; return handle end })
			return timer
		end)
		helpers.assert_eq(w.engine.start(CONTROL), false, "a timer")
		restore()
		local watcher
		w.hs.caffeinate = { watcher = { new = function() return watcher end } }
		watcher = { start = no_function(), stop = function(self) return self end }
		helpers.assert_eq(w.engine.start(CONTROL), false, "the start of the sleep watcher")
		watcher = { start = function(self) return self end, stop = no_function() }
		w.engine.start(CONTROL)
		helpers.assert_eq(w.engine.stop(), false, "the stop of the sleep watcher")
		watcher.stop = function(self) return self end
		helpers.assert_eq(w.engine.stop(), true)
		w.state.ax_observer = { stop = no_function() }
		w.engine.start(CONTROL)
		helpers.assert_eq(w.engine.stop(), false, "the stop of the focus observer")
		w.state.ax_observer = nil
	end)

	it("starts again after a timer that could not be made or read", function(w)
		local restore = wrap_timers(w, function() error("no timer") end)
		helpers.assert_eq(w.engine.start(CONTROL), false)
		restore()
		helpers.assert_eq(w.engine.start(CONTROL), true, "nothing is left of the refused start")
		w.engine.stop()
		restore = wrap_timers(w, function(timer)
			local native = { start = function(self) return self end, stop = function(self) return self end }
			return setmetatable(native, { __index = function(_, field)
				if field == "running" then error(true, 0) end
				return timer[field]
			end })
		end)
		helpers.assert_eq(w.engine.start(CONTROL), false)
		restore()
	end)
end)

helpers.describe("engine: statistics window", function()
	local WINDOW = "metrics.ui.metrics_typing"

	--- Opens the window over one loader; returns the levels and lines kept and the alerts.
	local function open(w, loaded, loader)
		local lines, alerts, logger = {}, {}, package.loaded["core.logger.engine.logger"]
		for _, level in ipairs({ "debug", "info", "error" }) do
			logger[level] = function(_, message, ...) lines[#lines + 1] = level .. ": " .. string.format(message, ...) end
		end
		package.loaded["core.ui.engine.dialog_util"].block_alert = function(...) alerts[#alerts + 1] = { ... } end
		helpers.with_stub_scope({ WINDOW }, function()
			local previous = package.preload[WINDOW]
			package.loaded[WINDOW], package.preload[WINDOW] = loaded, loader
			local ok, failure = pcall(w.engine.show_metrics)
			package.preload[WINDOW] = previous
			helpers.assert_true(ok, tostring(failure))
		end)
		return lines, alerts
	end

	it("opens over the metrics folder, loaded already or not", function(w)
		local shown = {}
		local window = { show = function(path) shown[#shown + 1] = path end }
		for _, case in ipairs({ { window }, { nil, function() return window end } }) do
			local lines, alerts = open(w, case[1], case[2])
			helpers.assert_eq({ lines, alerts }, { { "debug: Loading metrics UI…", "info: Metrics UI opened." }, {} })
		end
		helpers.assert_eq(shown, { w.state.LOG_DIR, w.state.LOG_DIR })
	end)

	it("tells the user in three texts when there is no window to show", function(w)
		local i18n = require("core.i18n.engine.i18n")
		for _, loader in ipairs({ function() return true end, function() return {} end, function() error("broken") end }) do
			local lines, alerts = open(w, nil, loader)
			helpers.assert_eq(lines[2], "error: Failed to load metrics UI — metrics.ui.metrics_typing not found.")
			helpers.assert_eq(alerts, { { i18n.get("keystats.error_title"), i18n.get("keystats.error_body"),
				i18n.get("button.ok") } })
		end
	end)
end)
