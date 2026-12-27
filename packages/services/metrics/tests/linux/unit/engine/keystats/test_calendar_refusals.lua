--- tests/unit/metrics/engine/keystats/test_calendar_refusals.lua

--- ==============================================================================
--- MODULE: A Calendar That Refuses To Guess
--- DESCRIPTION:
--- A day is never invented: a native clock that answers nothing, a date no local
--- midnight reaches and a store with no application constructor are each refused
--- with a message that names what is missing.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "metrics.engine.calendar"

local function refusal(body)
	local ok, reason = pcall(body)
	helpers.assert_eq(ok, false)
	return tostring(reason)
end

helpers.describe("capture calendar: refusals", function()
	helpers.it("calendar-refusal: a native clock that answers nothing is not read as midnight 1970", function()
		local previous = package.loaded.luv
		package.loaded.luv = { gettimeofday = function() return nil end }
		local ok, reason = pcall(function() return refusal(helpers.fresh_module(MODULE).wall_ms) end)
		package.loaded.luv = previous
		assert(ok, reason)
		helpers.assert_contains(reason, "calendar clock refused")
	end)

	helpers.it("calendar-refusal: a date no midnight reaches is refused", function()
		local Calendar = helpers.fresh_module(MODULE)
		local wall = os.time({ year = 2026, month = 3, day = 10, hour = 12 }) * 1000
		local previous = { date = "2026-03-10", wall_ms = wall, mono_ms = 0 }
		local reason = refusal(function()
			Calendar.boundaries(previous, { date = "2026-03-11", wall_ms = wall + 1, mono_ms = 1 }, function() end)
		end)
		helpers.assert_contains(reason, "without a native midnight")
	end)

	helpers.it("calendar-refusal: one instant cannot lie on two days", function()
		local Calendar = helpers.fresh_module(MODULE)
		local wall = os.time({ year = 2026, month = 3, day = 10, hour = 12 }) * 1000
		local reason = refusal(function()
			Calendar.boundaries({ date = "2026-03-10", wall_ms = wall, mono_ms = 0 },
				{ date = "2026-03-11", wall_ms = wall, mono_ms = 1 }, function() end)
		end)
		helpers.assert_contains(reason, "without a native midnight")
	end)

	helpers.it("calendar-refusal: a store needs the application constructor", function()
		helpers.assert_contains(refusal(function() helpers.fresh_module(MODULE).new() end), "app constructor")
	end)
end)
