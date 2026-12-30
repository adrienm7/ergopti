--- tests/unit/metrics/engine/physical/capture/test_stop_failures_and_late_signals.lua

--- ==============================================================================
--- MODULE: Failed Stops And Signals That Come Too Late (macOS)
--- DESCRIPTION:
--- A native task may signal twice, or after the capture stopped or failed: that
--- must never start a task again nor change a decision. An accounting or a task
--- that fails during a stop must be reported, never taken for a finished stop.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_capture = require("tests.support.layouts.physical_capture_fixture").run

local function start(capture, controls)
	helpers.assert_eq(capture.init(controls.dependencies), true)
	return capture.start(controls.options)
end

--- Starts a session and brings it to an admitted stream.
local function capturing(capture, controls)
	start(capture, controls)
	controls.verified()
	controls.open()
	helpers.assert_eq(controls.mode.credit_source(), "stream")
end

--- Counts what the decoder is asked.
local function count_decodes(controls)
	local decode, asked = controls.dependencies.decode, { count = 0 }
	controls.dependencies.decode = function(line) asked.count = asked.count + 1; return decode(line) end
	return asked
end

helpers.describe("a native completion that comes too late", function()
	helpers.it("starts no clock after the capture stopped or failed", function()
		for _, ending in ipairs({ "stopped", "unavailable" }) do
			with_capture(function(capture, observed, controls)
				start(capture, controls)
				if ending == "stopped" then capture.stop() end
				observed.tasks[1].settle()
				observed.tasks[1].done(0)
				helpers.assert_eq({ capture.status().state, #observed.tasks }, { ending, 1 })
			end)
		end
	end)

	helpers.it("reads no clock after the capture stopped or failed", function()
		for _, ending in ipairs({ "stopped", "unavailable" }) do
			with_capture(function(capture, observed, controls)
				local asked = count_decodes(controls)
				start(capture, controls)
				controls.verified()
				if ending == "stopped" then capture.stop() end
				observed.tasks[2].settle()
				observed.tasks[2].done(0, "clock\n", "")
				helpers.assert_eq({ capture.status().state, asked.count, #observed.clocks }, { ending, 0, 0 })
			end)
		end
	end)
end)

helpers.describe("a native signal that comes twice", function()
	helpers.it("keeps the first completion code", function()
		with_capture(function(capture, observed, controls)
			start(capture, controls)
			observed.tasks[1].done(0)
			observed.tasks[1].done(1)
			observed.tasks[1].settle()
			helpers.assert_eq(capture.status().state, "clocking")
			observed.tasks[2].done(0, "clock\n", "")
			observed.tasks[2].done(1, "", "")
			observed.tasks[2].settle()
			helpers.assert_eq({ capture.status().state, observed.warnings }, { "opening", {} })
		end)
	end)

	helpers.it("does not ask the accounting again for a release it refused", function()
		for _, index in ipairs({ 1, 2 }) do
			with_capture(function(capture, observed, controls)
				start(capture, controls)
				if index == 2 then controls.verified() end
				local release, refused, asked = controls.mode.release, true, 0
				controls.mode.release = function(...)
					asked = asked + 1
					if refused then return false end
					return release(...)
				end
				capture.stop()
				observed.tasks[index].settle()
				refused = false
				observed.tasks[index].settle()
				helpers.assert_eq({ asked, capture.status().state }, { 1, "stopping" })
				helpers.assert_eq(capture.stop(), true)
			end)
		end
	end)

	helpers.it("is watched by one observer only", function()
		for _, index in ipairs({ 1, 2 }) do
			with_capture(function(capture, observed, controls)
				local observers = 0
				controls.on_spawn = function(task)
					if #observed.tasks ~= index then return end
					local observe = task.onSettled
					function task.onSettled(settled) observers = observers + 1; return observe(settled) end
				end
				start(capture, controls)
				if index == 2 then controls.verified() end
				capture.stop()
				capture.stop()
				helpers.assert_eq(observers, 1)
			end)
		end
	end)
end)

helpers.describe("a stop that meets a failure", function()
	helpers.it("raises the error of the accounting as it was raised", function()
		with_capture(function(capture, _, controls)
			capturing(capture, controls)
			controls.mode.interrupt = function() error("ledger broke", 0) end
			helpers.assert_eq({ pcall(capture.stop) }, { false, "ledger broke" })
			helpers.assert_eq(capture.status().state, "stopping")
		end)
	end)

	helpers.it("reports a task that could not be ended, and stays pending", function()
		with_capture(function(capture, observed, controls)
			start(capture, controls)
			observed.tasks[1].terminate = function() error("no such process", 0) end
			helpers.assert_eq({ capture.stop() }, { false, "pending" })
			helpers.assert_eq(observed.errors,
				{ "Physical capture native stop remains pending: no such process." })
		end)
	end)

	helpers.it("asks nothing of the identity task that ended long ago", function()
		with_capture(function(capture, observed, controls)
			start(capture, controls)
			controls.verified()
			capture.stop()
			helpers.assert_eq({ observed.tasks[1].stops, observed.tasks[2].stops }, { 0, 1 })
			helpers.assert_eq(observed.errors, {})
		end)
	end)
end)

helpers.describe("a stop that succeeds", function()
	helpers.it("answers true even when its observer has already started the next capture", function()
		with_capture(function(capture, observed, controls)
			start(capture, controls)
			observed.tasks[1].terminate = function() observed.tasks[1].settle(); return true, "settled" end
			local again
			helpers.assert_eq({ capture.stop(function() again = capture.start(controls.options) end) }, { true })
			helpers.assert_eq({ again, capture.status().state }, { true, "verifying" })
		end)
	end)

	helpers.it("keeps no observer once the capture is over", function()
		with_capture(function(capture, observed, controls)
			start(capture, controls)
			capture.stop()
			observed.tasks[1].settle()
			local heard = 0
			for _ = 1, 2 do
				helpers.assert_eq({ capture.stop(function() heard = heard + 1 end) }, { true })
			end
			helpers.assert_eq(heard, 0)
		end)
	end)
end)

helpers.describe("the start of a capture", function()
	helpers.it("is accepted when the identity is proven before the start returns", function()
		with_capture(function(capture, observed, controls)
			controls.on_spawn = function(task)
				if #observed.tasks > 1 then return end
				function task.start()
					task.state = "running"
					controls.verified()
					return true
				end
			end
			helpers.assert_eq(start(capture, controls), true)
			helpers.assert_eq(capture.status().state, "clocking")
		end)
	end)

	helpers.it("raises the error of the source selection as it was raised", function()
		with_capture(function(capture, observed, controls)
			controls.mode.select_stream = function() error("ledger broke", 0) end
			capture.init(controls.dependencies)
			helpers.assert_eq({ pcall(capture.start, controls.options) }, { false, "ledger broke" })
			helpers.assert_eq({ capture.status().state, #observed.spawns }, { "idle", 0 })
		end)
	end)
end)

helpers.describe("the verdict of a lost capture", function()
	--- Fails an admitted stream, or its identity check, in front of an observer.
	local function verdict(accepted, unavailable, before)
		local status, errors
		with_capture(function(capture, observed, controls)
			controls.dependencies.on_verdict = function() return accepted end
			if unavailable then
				start(capture, controls)
				observed.tasks[1].done(1)
				observed.tasks[1].settle()
			else
				capturing(capture, controls)
				if before then before(controls) end
				observed.tasks[3].done(1)
			end
			status, errors = capture.status(), observed.errors
		end)
		return { status.state, status.reason }, errors
	end

	helpers.it("keeps its reason unless its observer refused it", function()
		helpers.assert_eq((verdict(true)), { "failed", "capture_failed" })
		helpers.assert_eq((verdict(false)), { "failed", "verdict_refused" })
		helpers.assert_eq((verdict(false, true)), { "unavailable", "identity_verification_refused" })
	end)

	helpers.it("reports an accounting that still owes its settlement", function()
		local _, errors = verdict(true, false, function(controls)
			controls.mode.interrupt = function() return false end
		end)
		helpers.assert_eq(errors, { "Physical capture accounting settlement remains pending.",
			"Physical capture failed: Physical stream exited before shutdown: 1." })
	end)
end)
