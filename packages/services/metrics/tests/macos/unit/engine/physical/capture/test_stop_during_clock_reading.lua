--- tests/unit/metrics/engine/physical/capture/test_stop_during_clock_reading.lua

--- ==============================================================================
--- MODULE: A Capture Stopped While Its Clock Is Read (macOS)
--- DESCRIPTION:
--- The user may turn the metrics off while the capture reads the answer of its
--- clock task. Every task has ended by then, so nothing would ask again: a stop
--- left owed here would keep the next capture from ever starting.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_capture = require("tests.support.layouts.physical_capture_fixture").run

helpers.describe("a stop asked while the clock's answer is read", function()
	helpers.it("ends the capture even when the accounting refuses its release the first time", function()
		with_capture(function(capture, observed, controls)
			local release, refusals = controls.mode.release, 0
			controls.mode.release = function(...)
				if refusals == 0 then refusals = 1; return false end
				return release(...)
			end
			local decode, heard, inside = controls.dependencies.decode, 0, nil
			controls.dependencies.decode = function(line)
				if not inside then inside = { capture.stop(function() heard = heard + 1 end) } end
				return decode(line)
			end
			capture.init(controls.dependencies)
			capture.start(controls.options)
			controls.verified()
			controls.clocked()
			helpers.assert_eq({ inside, refusals }, { { false, "pending" }, 1 })
			helpers.assert_eq({ heard, capture.status().state, #observed.tasks }, { 1, "stopped", 2 })
			helpers.assert_eq(controls.mode.credit_source(), "legacy")
			helpers.assert_eq(capture.start(controls.options), true, "the next capture may start")
		end)
	end)
end)
