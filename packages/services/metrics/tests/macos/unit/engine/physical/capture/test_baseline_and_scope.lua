--- tests/unit/metrics/engine/physical/capture/test_baseline_and_scope.lua

--- The completed-baseline observer, the position port and the history scope when
--- their owner is revoked, reentered or refused under them.
local helpers = require("tests.helpers")
local with_capture = require("tests.support.layouts.physical_capture_fixture").run

--- Starts a session up to an opened stream that has not yet completed its baseline.
local function open(capture, observed, controls)
	helpers.assert_eq(capture.init(controls.dependencies), true)
	helpers.assert_eq(capture.start(controls.options), true)
	controls.verified()
	controls.clocked()
	observed.tasks[3].chunk(nil, "opened\n")
end

--- Delivers the rest of the baseline.
local function ready(observed)
	observed.tasks[3].chunk(nil, "page\nready\n")
end

--- Returns the logged errors as one searchable text.
local function errors(observed)
	return table.concat(observed.errors, "\n")
end

helpers.describe("physical capture baseline observer", function()
	helpers.it("hears the completed baseline once and leaves the stream capturing", function()
		with_capture(function(capture, observed, controls)
			local heard = 0
			controls.dependencies.baseline_ready = function() heard = heard + 1; return true end
			open(capture, observed, controls)
			ready(observed)
			helpers.assert_eq(heard, 1)
			helpers.assert_eq(capture.status().state, "capturing")
			helpers.assert_eq(controls.mode.credit_source(), "stream")
			helpers.assert_eq(observed.errors, {})
		end)
	end)

	helpers.it("is not called for an accounting stream revoked under the baseline", function()
		with_capture(function(capture, observed, controls)
			local heard = 0
			controls.dependencies.baseline_ready = function() heard = heard + 1; return true end
			open(capture, observed, controls)
			controls.mode.admitted_capture = function() return "another-lease/1" end
			ready(observed)
			helpers.assert_eq(heard, 0)
			helpers.assert_true(errors(observed):find("completion owner was revoked", 1, true) ~= nil,
				errors(observed))
		end)
	end)

	helpers.it("surfaces the observer's own error", function()
		with_capture(function(capture, observed, controls)
			controls.dependencies.baseline_ready = function() error("observer exploded") end
			open(capture, observed, controls)
			ready(observed)
			helpers.assert_eq(capture.status().state, "failed")
			helpers.assert_true(errors(observed):find("observer exploded", 1, true) ~= nil, errors(observed))
		end)
	end)

	helpers.it("holds a stop whose stream settles while the observer is still running", function()
		with_capture(function(capture, observed, controls)
			local inside
			controls.dependencies.baseline_ready = function()
				capture.stop()
				observed.tasks[3].done(0)
				observed.tasks[3].settle()
				inside = capture.status().state
				return true
			end
			open(capture, observed, controls)
			ready(observed)
			helpers.assert_eq(inside, "stopping")
			helpers.assert_eq(capture.status().state, "stopped")
		end)
	end)
end)

helpers.describe("physical capture position port under a revoked stream", function()
	helpers.it("delivers no position once accounting stops admitting the stream", function()
		with_capture(function(capture, observed, controls)
			local positions = 0
			controls.frames.batch = { version = 1, kind = "batch", coverage = "complete",
				incarnation = "production-fixture", lease = "7", records = {
					{ sequence = "1", device = "41", timestamp = "10", has_page = true, has_usage = true,
						page = 7, usage = 44, value = "1", has_cookie = true, cookie = 44 } } }
			-- The stream is revoked while its own credit is being written.
			controls.dependencies.emit = function()
				controls.mode.admitted_capture = function() return "another-lease/1" end
				return true
			end
			open(capture, observed, controls)
			ready(observed)
			helpers.assert_eq(type(capture.capture_position(function() return true end,
				function() positions = positions + 1 end)), "table")
			observed.tasks[3].chunk(nil, "batch\n")
			helpers.assert_eq(positions, 0)
			helpers.assert_eq(capture.position_available(), false)
		end)
	end)
end)

helpers.describe("physical history scope refusals", function()
	helpers.it("names the refusal of a second scope", function()
		with_capture(function(capture, _, controls)
			capture.init(controls.dependencies)
			capture.start(controls.options)
			capture.bind_history_scope({})
			local accepted, reason = capture.bind_history_scope({})
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(reason, "Physical history scope already owned")
		end)
	end)

	helpers.it("denies a question asked from inside another one, then stays denied", function()
		with_capture(function(capture, observed, controls)
			open(capture, observed, controls)
			ready(observed)
			local _, scope = capture.bind_history_scope({})
			local token = scope.identity()
			local admitted, nested = controls.mode.admitted_capture, nil
			controls.mode.admitted_capture = function()
				nested = scope.current(token)
				return admitted()
			end
			helpers.assert_eq(scope.admitted(token), nil)
			controls.mode.admitted_capture = admitted
			helpers.assert_eq(nested, false)
			helpers.assert_eq(scope.current(token), false)
		end)
	end)

	helpers.it("passes a tick conversion error through as the clock raised it", function()
		with_capture(function(capture, observed, controls)
			open(capture, observed, controls)
			local _, scope = capture.bind_history_scope({})
			local _, convert = scope.clock(scope.identity())
			local ok, failure = pcall(convert, "not ticks")
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find("revoked or invalid", 1, true) == nil, tostring(failure))
			helpers.assert_eq(scope.current(scope.identity()), false)
		end)
	end)
end)
