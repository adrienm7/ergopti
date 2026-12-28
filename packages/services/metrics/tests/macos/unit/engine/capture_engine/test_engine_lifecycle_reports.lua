--- tests/unit/metrics/engine/capture_engine/test_engine_lifecycle_reports.lua

--- ==============================================================================
--- MODULE: Capture Engine Lifecycle Reports
--- DESCRIPTION:
--- What the engine reports and keeps when it starts, stops and recovers: its
--- native timers, the tap watchdog, the first context and the lifecycle
--- observer.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.engine.engine_ports_world")

local CONTROL = { is_paused = function() return false end }

--- Records every message of the given logger levels, in order.
local function record(...)
	local lines = {}
	local logger = package.loaded["core.logger.engine.logger"]
	for _, level in ipairs({ ... }) do
		logger[level] = function(_, message, ...)
			lines[#lines + 1] = level .. ": " .. string.format(message, ...)
		end
	end
	return lines
end

--- True when one recorded line holds the fragment.
local function holds(lines, fragment)
	return table.concat(lines, "\n"):find(fragment, 1, true) ~= nil
end

--- Registers one scenario over an engine that has not started.
local function it(name, scenario)
	helpers.it(name, function() World.run(scenario) end)
end

--- The timers created for one delivery, not repeating.
local function bootstrap_timer(w)
	for _, timer in ipairs(w.hs.timer.__timers) do
		if timer.delay == 0 and timer.running then return timer end
	end
	error("no first-context timer is running")
end

helpers.describe("capture engine: start", function()
	it("says so when the input-source broker is missing", function(w)
		package.loaded["layouts.adapters.input_source_broker"].subscribe = nil
		helpers.assert_eq(w.engine.start(CONTROL), false)
		helpers.assert_true(w.logged("input-source broker is unavailable"), table.concat(w.lines, "\n"))
	end)

	it("says the keymap is unavailable when its module cannot load", function(w)
		local name = "hotstrings.engine.expander"
		helpers.with_stub_scope({ name }, function()
			package.loaded[name] = nil
			local previous = package.preload[name]
			package.preload[name] = function() error("unavailable") end
			local lines = record("debug")
			local ok, started = pcall(w.engine.start, CONTROL)
			package.preload[name] = previous
			helpers.assert_eq({ ok, started }, { true, true })
			helpers.assert_true(holds(lines, "Keymap module not available"), table.concat(lines, "\n"))
		end)
	end)

	it("refuses a first-context timer that fires inside its own start", function(w)
		local native = w.hs.timer.new
		w.hs.timer.new = function(delay, fn)
			local timer = native(delay, fn)
			if delay == 0 then
				function timer:start() self.running = true; self.fn(); return self end
			end
			return timer
		end
		helpers.assert_eq(w.engine.start(CONTROL), false)
		helpers.assert_eq(w.engine.is_running(), false)
	end)

	it("releases a first-context timer once, after a refused stop", function(w)
		helpers.assert_eq(w.engine.start(CONTROL), true)
		local timer, stops = bootstrap_timer(w), 0
		function timer:stop()
			stops = stops + 1
			if stops == 1 then return false end
			self.running = false
			return self
		end
		timer.fn()
		timer.fn()
		timer.fn()
		helpers.assert_eq({ stops, w.captures }, { 2, 1 })
	end)

	it("hands a sleep notification to the sensors", function(w)
		local native, received
		w.hs.caffeinate = { watcher = { new = function(callback)
			native = callback
			return { start = function(self) return self end, stop = function(self) return self end }
		end } }
		package.loaded["metrics.engine.system.watchers"].caffeinate_cb = function(event) received = event end
		w.start()
		native("system_will_sleep")
		helpers.assert_eq(received, "system_will_sleep")
	end)

	it("counts trigger statistics from the monotonic time in milliseconds", function(w)
		local roi = require("metrics.engine.privacy.trigger_roi")
		local create, started_at = roi.new, nil
		roi.new = function(now, enabled)
			started_at = now
			return create(now, enabled)
		end
		w.start()
		helpers.assert_eq(started_at, 100000)
	end)
end)

helpers.describe("capture engine: recovery", function()
	it("revokes the context when the grant cannot read the front application", function(w)
		w.start()
		w.state.is_secure_field = false
		w.tracker.capture_frontmost_app = function() return false end
		w.gate(true)
		helpers.assert_eq(w.state.is_secure_field, true)
	end)

	it("keeps recording after a tap restart that read its context", function(w)
		w.start()
		local hook = package.loaded["platform.input.keyboard_hook"]
		hook.start = function() w.tap_down = false; return true end
		w.tap_down = true
		w.tick()
		helpers.assert_eq(w.state.is_secure_field, false)
		helpers.assert_true(not w.logged("without a trusted context"), table.concat(w.lines, "\n"))
	end)

	it("names the watchdog whose check raised", function(w)
		w.start()
		package.loaded["platform.input.keyboard_hook"].isRunning = function() error("tap broke") end
		w.tick()
		helpers.assert_true(w.logged("Event tap watchdog callback raised"), table.concat(w.lines, "\n"))
	end)

	it("names the idle timer whose check raised", function(w)
		w.start()
		package.loaded["metrics.engine.system.watchers"].check_idle = function() error("idle broke") end
		w.tick()
		helpers.assert_true(w.logged("Idle timer callback raised"), table.concat(w.lines, "\n"))
	end)
end)

helpers.describe("capture engine: stop", function()
	it("announces the stop before reporting it done", function(w)
		w.start()
		local lines = record("start", "success")
		helpers.assert_eq(w.engine.stop(), true)
		helpers.assert_eq(lines, { "start: Stopping keystats engine…", "success: Keystats engine stopped." })
	end)
end)

helpers.describe("capture engine: lifecycle observer", function()
	it("names a refused initial observation option", function(w)
		local token, reason = w.engine.bind_physical_lifecycle_observer({}, 8, function() return true end, nil, "yes")
		helpers.assert_eq({ token, reason }, { nil, "Invalid initial lifecycle observation option" })
	end)

	it("observes nothing while the pause state changes under it", function(w)
		local name = "shortcuts.adapters.physical_observation_clock"
		helpers.with_stub_scope({ name }, function()
			local at = 0
			package.loaded[name] = { now = function() at = at + 1; return at end }
			local reads, records = 0, {}
			local control = {
				is_paused = function() reads = reads + 1; return reads == 1 end,
				is_pause_transition_pending = function() return false end,
			}
			helpers.assert_eq(w.engine.start(control), true)
			reads = 0
			local token = w.engine.bind_physical_lifecycle_observer({}, 8, function(row)
				records[#records + 1] = row
				return true
			end, nil, true)
			helpers.assert_eq(type(token), "table")
			local observed = records[#records]
			helpers.assert_eq({ observed.stage, observed.qualification }, { "observed", "unknown" })
			helpers.assert_eq({ observed.paused, observed.enabled }, {})
		end)
	end)
end)
