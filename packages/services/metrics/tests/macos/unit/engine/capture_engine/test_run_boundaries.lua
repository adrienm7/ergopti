--- tests/unit/metrics/engine/capture_engine/test_run_boundaries.lua

--- ==============================================================================
--- MODULE: What Happens While a Run Begins or Ends
--- DESCRIPTION:
--- Without these, an application that comes to the front while the metrics start
--- opens the recording before its fields are read, a failed resume can be
--- recorded through while it is being reported, or two runs share one number.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.engine.engine_ports_world")

local CLOCK = "shortcuts.adapters.physical_observation_clock"
local CONTROL = { is_paused = function() return false end }

--- Makes an activation do what the real tracker does for an ordinary field.
local function opens_the_context(w)
	w.tracker.app_watcher_cb = function()
		w.state.is_secure_field = false
		require("metrics.engine.wpm.activity").record_break(w.state.wpm_activity, w.now)
	end
end

--- Runs a scenario over a native clock that moves at each reading.
local function with_clock(scenario)
	World.run(function(w)
		helpers.with_stub_scope({ CLOCK }, function()
			local at = 0
			package.loaded[CLOCK] = { now = function() at = at + 1; return at end }
			scenario(w)
		end)
	end)
end

helpers.describe("engine start: an application comes to the front meanwhile", function()
	helpers.it("records nothing until the context is read, and shows no end of typing", function()
		World.run(function(w)
			opens_the_context(w)
			package.loaded["core.process.adapters.lifecycle"].start = function()
				w.activate("Notes")
				return true
			end
			helpers.assert_eq(w.engine.start(CONTROL), true)
			helpers.assert_eq(w.engine.may_persist(), false)
			helpers.assert_nil(w.engine.get_live_stats().last_break_time)
		end)
	end)

	helpers.it("closes the context before it says that the start failed", function()
		World.run(function(w)
			opens_the_context(w)
			package.loaded["platform.input.keyboard_hook"].start = function()
				w.activate("Notes")
				return false
			end
			local allowed
			package.loaded["core.logger.engine.logger"].error = function(_, message)
				if message:find("start aborted", 1, true) then allowed = w.engine.context_allows_logging() end
			end
			helpers.assert_eq(w.engine.start(CONTROL), false)
			helpers.assert_eq(allowed, false)
		end)
	end)
end)

helpers.describe("engine resume: while its failure is told", function()
	helpers.it("records nothing during the log line of a context that could not be read", function()
		World.run(function(w)
			w.start()
			w.tracker.resync_context = function()
				w.state.foreground_refresh_pending = false
				error("no front application", 0)
			end
			local allowed
			package.loaded["core.logger.engine.logger"].error = function() allowed = w.engine.may_persist() end
			helpers.assert_eq(w.engine.resync_context(), false)
			helpers.assert_eq(allowed, false)
		end)
	end)

	helpers.it("records nothing during the receipt of a context that is refused", function()
		with_clock(function(w)
			w.start()
			w.tracker.resync_context = function()
				w.state.foreground_refresh_pending = false
				return false
			end
			local allowed = {}
			w.engine.bind_physical_lifecycle_observer({}, 8, function(record)
				if record.source == "resync" then allowed[#allowed + 1] = w.engine.may_persist() end
				return true
			end)
			helpers.assert_eq(w.engine.resync_context(), false)
			helpers.assert_eq(allowed, { false, false })
		end)
	end)
end)

helpers.describe("engine: receipts of its lifecycle", function()
	helpers.it("number each run and each end of a run, from the first", function()
		with_clock(function(w)
			local numbers = {}
			w.engine.bind_physical_lifecycle_observer({}, 16, function(record)
				if record.stage == "complete" then
					numbers[#numbers + 1] = record.source .. " " .. record.runtime_generation
				end
				return true
			end)
			for _ = 1, 2 do
				helpers.assert_eq(w.engine.start(CONTROL), true)
				helpers.assert_eq(w.engine.stop(), true)
			end
			helpers.assert_eq(numbers, { "start 2", "stop 3", "start 5", "stop 6" })
		end)
	end)

	helpers.it("vouch for nothing when a pause port was replaced during the look, even put back", function()
		for _, during in ipairs({ "is_paused", "is_pause_transition_pending" }) do
			with_clock(function(w)
				local other = during == "is_paused" and "is_pause_transition_pending" or "is_paused"
				local control, original, looks = {}, nil, 0
				control[during] = function()
					looks = looks + 1
					if looks == 1 then control[other] = function() return false end end
					return false
				end
				original = function() control[other] = original; return false end
				control[other] = original
				helpers.assert_eq(w.engine.start({ is_paused = control.is_paused,
					is_pause_transition_pending = control.is_pause_transition_pending }), true)
				helpers.assert_eq(w.engine.stop(), true)
				looks = 1
				control[other] = original
				helpers.assert_eq(w.engine.start(control), true)
				looks = 0
				local seen
				w.engine.bind_physical_lifecycle_observer({}, 8, function(record)
					seen = record.qualification
					return true
				end, nil, true)
				helpers.assert_eq(seen, "unknown", during)
			end)
		end
	end)
end)

helpers.describe("engine: what it hands over or refuses", function()

	helpers.it("names a list of excluded applications it cannot copy", function()
		World.run(function(w)
			w.engine.set_disabled_apps(setmetatable({}, {}))
			local function noop() return true end
			local ok, failure = pcall(w.engine.bind_physical_configuration_observer, {}, 8, noop, noop)
			helpers.assert_eq(ok, false)
			helpers.assert_true(failure:find("Invalid physical disabled applications", 1, true) ~= nil, failure)
		end)
	end)

	helpers.it("sends nothing for a private expansion it refuses", function()
		World.run(function(w)
			local Roi, sent = require("metrics.engine.privacy.trigger_roi"), 0
			w.start()
			Roi.hotstring = function() return false end
			Roi.drain = function() sent = sent + 1; return true end
			helpers.assert_eq(w.engine.log_private_hotstring("\255", "x"), false)
			helpers.assert_eq(sent, 0)
		end)
	end)
end)
