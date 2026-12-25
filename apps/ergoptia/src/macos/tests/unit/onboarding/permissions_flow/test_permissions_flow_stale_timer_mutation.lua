--- tests/unit/onboarding/permissions_flow/test_permissions_flow_stale_timer_mutation.lua

--- ==============================================================================
--- MODULE: Permissions Assistant Flow, Spent Timers
--- DESCRIPTION:
--- A timer the flow cancelled, or never armed, must not be cancelled again, and
--- a closed assistant reads nothing when a late poll still arrives.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.onboarding.permissions_flow_fixture")
local with_flow = Fixture.with_flow
local ALL_MISSING, ALL_GRANTED = Fixture.ALL_MISSING, Fixture.ALL_GRANTED

local CLOSE_SECONDS = 3

--- Every cancel of one handle, nil included.
local function cancels(h, handle) return h.count("cancel:" .. tostring(handle)) end

helpers.describe("permissions assistant spent timers", function()
	helpers.it("cancels no close that was never scheduled when guiding again", function()
		with_flow(function(h)
			h.flow.open()
			h.answer(ALL_GRANTED)
			helpers.assert_eq(h.flow.phase(), "done")
			h.clear()
			h.flow.grant("accessibility")
			helpers.assert_eq(cancels(h, nil), 0)
		end)
	end)

	for _, case in ipairs({
		{ "guiding again", function(h) h.flow.grant("accessibility") end },
		{ "closing", function(h) h.flow.close("user") end },
	}) do
		helpers.it("cancels its scheduled close once, after " .. case[1], function()
			with_flow(function(h)
				h.flow.open()
				h.answer({ accessibility = "missing", input_monitoring = "granted", screen_recording = "granted" })
				h.flow.on_status("accessibility", "granted")
				local close_timer = h.timer(CLOSE_SECONDS)
				helpers.assert_true(close_timer ~= nil, "the finished walk scheduled its close")
				h.clear()
				case[2](h)
				helpers.assert_eq(cancels(h, close_timer.handle), 1)
				h.flow.close("user")
				h.flow.open()
				h.flow.close("user")
				helpers.assert_eq(cancels(h, close_timer.handle), 1, "a later session never cancels it again")
			end)
		end)
	end

	helpers.it("reads nothing when a poll arrives after the close", function()
		with_flow(function(h)
			h.flow.open()
			h.answer(ALL_MISSING)
			h.flow.close("user")
			h.clear()
			h.flow.poll()
			helpers.assert_eq(h.events, {})
		end)
	end)
end)
