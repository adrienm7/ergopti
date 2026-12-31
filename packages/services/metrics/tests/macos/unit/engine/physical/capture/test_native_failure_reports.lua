--- tests/unit/metrics/engine/physical/capture/test_native_failure_reports.lua

--- ==============================================================================
--- MODULE: What Is Reported When A Native Task Fails (macOS)
--- DESCRIPTION:
--- When the identity check, the native clock or the stream fails, no key is
--- counted. These cases state the line the maintainer reads, the reason a caller
--- gets, and that the failed task is asked to end and is not kept forever.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_capture = require("tests.support.layouts.physical_capture_fixture").run

local IDENTITY, CLOCK, STREAM = 1, 2, 3

--- Starts one session; `prepare(task)` runs when the native task `index` is created.
local function start(capture, observed, controls, index, prepare)
	controls.on_spawn = function(task)
		if #observed.tasks == index then prepare(task) end
	end
	helpers.assert_eq(capture.init(controls.dependencies), true)
	return capture.start(controls.options)
end

--- Asserts that exactly one line was reported and that it holds `expected`.
local function reported(lines, expected)
	helpers.assert_eq(#lines, 1, expected)
	helpers.assert_true(lines[1]:find(expected, 1, true) ~= nil, expected .. " | " .. lines[1])
end

local function refuse_observer(task) function task.onSettled() return false end end
local function refuse_start(task) function task.start() return false end end
local function settle_early(task) task.state = "settled" end

helpers.describe("a failed identity check", function()
	helpers.it("names what the identity task did", function()
		for expected, prepare in pairs({
			["Physical identity settlement observer refused"] = refuse_observer,
			["Physical identity task settled before start"] = settle_early,
			["Physical identity task start failed"] = refuse_start,
		}) do
			with_capture(function(capture, observed, controls)
				helpers.assert_eq(start(capture, observed, controls, IDENTITY, prepare), false)
				reported(observed.errors, expected)
				helpers.assert_eq(observed.tasks[1].stops, prepare == settle_early and 0 or 1, expected)
			end)
		end
		with_capture(function(capture, observed, controls)
			controls.dependencies.spawn = function() end
			capture.init(controls.dependencies)
			helpers.assert_eq(capture.start(controls.options), false)
			reported(observed.errors, "Physical identity task was not created")
		end)
	end)

	helpers.it("is unavailable, with its reason, when the executable is not the pinned one", function()
		with_capture(function(capture, observed, controls)
			start(capture, observed, controls, IDENTITY, function() end)
			observed.tasks[1].done(1)
			observed.tasks[1].settle()
			helpers.assert_eq(observed.warnings, { "Physical capture unavailable (identity_verification_refused): "
				.. "Owned capture executable identity was refused." })
		end)
		with_capture(function(capture, observed, controls)
			start(capture, observed, controls, IDENTITY, function() end)
			observed.tasks[1].settle()
			helpers.assert_eq(observed.warnings, { "Physical capture unavailable (identity_verification_incomplete): "
				.. "Owned identity task settled without a completion verdict." })
		end)
	end)
end)

helpers.describe("a failed native clock", function()
	helpers.it("names what the clock task did", function()
		for expected, prepare in pairs({
			["Physical clock settlement observer refused"] = refuse_observer,
			["Physical clock task settled before start"] = settle_early,
			["Physical clock task start failed"] = refuse_start,
		}) do
			with_capture(function(capture, observed, controls)
				start(capture, observed, controls, CLOCK, prepare)
				controls.verified()
				reported(observed.warnings, expected)
				helpers.assert_eq(capture.status().reason, "clock_start_refused")
				helpers.assert_eq(observed.tasks[2].stops, prepare == settle_early and 0 or 1, expected)
			end)
		end
		with_capture(function(capture, observed, controls)
			local spawn = controls.dependencies.spawn
			controls.dependencies.spawn = function(...)
				if #observed.tasks == 0 then return spawn(...) end
			end
			capture.init(controls.dependencies)
			capture.start(controls.options)
			controls.verified()
			reported(observed.warnings, "Physical clock task was not created")
		end)
	end)

	helpers.it("names what was wrong with the answer of the clock", function()
		for _, case in ipairs({
			{ "clock_incomplete", "Native clock task settled without a completion verdict" },
			{ "clock_command_refused", "Owned capture executable could not provide its native clock", 1, "clock\n" },
			{ "invalid_clock", "Invalid physical clock output", 0, 12 },
			{ "invalid_clock", "Invalid physical clock JSON", 0, "nothing the decoder knows" },
			{ "clock_context_refused", "Context owner refused the validated native clock", 0, "clock\n" },
		}) do
			with_capture(function(capture, observed, controls)
				controls.dependencies.clock_ready = function() return false end
				start(capture, observed, controls, CLOCK, function() end)
				controls.verified()
				if case[3] then observed.tasks[2].done(case[3], case[4], "") end
				observed.tasks[2].settle()
				reported(observed.warnings, case[2])
				helpers.assert_eq(capture.status(), { state = "unavailable", reason = case[1], settled = true })
			end)
		end
	end)
end)

helpers.describe("the answer of the native clock", function()
	helpers.it("repeats the reason its decoder gave", function()
		with_capture(function(capture, observed, controls)
			controls.dependencies.decode = function() return nil, "unexpected byte 7" end
			start(capture, observed, controls, CLOCK, function() end)
			controls.verified()
			controls.clocked()
			reported(observed.warnings, "unexpected byte 7")
		end)
	end)

	helpers.it("is no failure when its answer has just the longest accepted size", function()
		with_capture(function(capture, observed, controls)
			local longest = string.rep(" ", 1024)
			controls.frames[longest] = controls.frames.clock
			start(capture, observed, controls, CLOCK, function() end)
			controls.verified()
			observed.tasks[2].done(0, longest, "")
			observed.tasks[2].settle()
			helpers.assert_eq({ capture.status().state, observed.warnings }, { "opening", {} })
		end)
	end)

	helpers.it("keeps no task that was never created: the capture can still be stopped", function()
		for _, stopped_inside in ipairs({ false, true }) do
			with_capture(function(capture, observed, controls)
				start(capture, observed, controls, CLOCK, function()
					if stopped_inside then capture.stop() end
					error("no process left")
				end)
				controls.verified()
				if not stopped_inside then helpers.assert_eq(capture.stop(), true) end
				helpers.assert_eq(capture.status().state, "stopped")
				helpers.assert_eq(controls.mode.credit_source(), "legacy")
			end)
		end
	end)
end)

helpers.describe("a task that refused to be observed", function()
	helpers.it("is observed again by the stop, which then hears its end", function()
		for _, index in ipairs({ IDENTITY, CLOCK }) do
			with_capture(function(capture, observed, controls)
				start(capture, observed, controls, index, function(task)
					local observe, refused = task.onSettled, false
					function task.onSettled(settled)
						if not refused then refused = true; return false end
						return observe(settled)
					end
					function task.terminate() task.stops = task.stops + 1; return true, "pending" end
				end)
				if index == CLOCK then controls.verified() end
				local task, heard = observed.tasks[index], 0
				helpers.assert_eq({ capture.stop(function() heard = heard + 1 end) }, { false, "pending" })
				helpers.assert_eq(type(task.settle), "function", "the stop did not observe the task")
				task.settle()
				helpers.assert_eq({ heard, capture.status().state }, { 1, "stopped" })
			end)
		end
	end)
end)

helpers.describe("a failed stream", function()
	--- Opens a stream whose next frames meet `change`, and returns what was logged.
	local function open(change)
		local errors, warnings
		with_capture(function(capture, observed, controls)
			change(controls)
			start(capture, observed, controls, STREAM, function() end)
			controls.verified()
			controls.open()
			errors, warnings = observed.errors, observed.warnings
			helpers.assert_eq(controls.mode.credit_source(), "gap")
			helpers.assert_eq(observed.credits, {})
		end)
		return errors, warnings
	end

	helpers.it("says that the producer does not cover every key", function()
		local errors, warnings = open(function(controls)
			controls.frames.opened.coverage = "fixture_only"
		end)
		reported(warnings, "Physical producer coverage is not complete")
		helpers.assert_eq(errors, {})
	end)

	helpers.it("says that the accounting refused it", function()
		reported((open(function(controls) controls.mode.admit = function() return false end end)),
			"Physical accounting admission refused")
	end)

	helpers.it("repeats the error of the baseline observer as it was raised", function()
		helpers.assert_eq(open(function(controls)
			controls.dependencies.baseline_ready = function() error("observer exploded", 0) end
		end), { "Physical capture failed: observer exploded." })
	end)
end)
