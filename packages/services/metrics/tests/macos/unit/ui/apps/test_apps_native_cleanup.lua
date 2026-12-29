--- tests/unit/metrics/ui/apps/test_apps_native_cleanup.lua

--- ==============================================================================
--- MODULE: Apps Dashboard, Timers Given Back
--- DESCRIPTION:
--- What the dashboard returns to macOS when it closes, and what the log says when
--- macOS refuses. A timer that is kept would go on reading the history behind a
--- window the user closed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.metrics.ui.apps_desk")

local function scheduler() return package.loaded["core.events.timer_scheduler"] end

--- Counts how often each timer is stopped from now on.
local function count_stops()
	local stops, cancel = {}, scheduler().cancel
	scheduler().cancel = function(handle)
		stops[handle] = (stops[handle] or 0) + 1
		return cancel(handle)
	end
	return stops
end

helpers.describe("apps dashboard: timers it gives back", function()
	helpers.it("are stopped once each, and only while they still wait", function()
		Desk.open(function(dashboard, desk)
			local stops = count_stops()
			local first = desk.timers
			desk.turn()
			local waiting = desk.timers
			helpers.assert_true(#waiting > 0)
			for _ = 1, 3 do helpers.assert_eq(dashboard.close(), true) end
			for _, entry in ipairs(first) do helpers.assert_nil(stops[entry.handle], "it had fired") end
			for _, entry in ipairs(waiting) do helpers.assert_eq(stops[entry.handle], 1) end
		end)
	end)
end)

helpers.describe("apps dashboard: timers macOS refuses to take back", function()
	for label, case in pairs({
		["answers no"] = { cancel = function() return false end, said = "exact handle retained: false." },
		["answers nothing"] = { cancel = function() return nil end, said = "exact handle retained: nil." },
		["raises"] = { cancel = function() error("the run loop is gone") end, said = "the run loop is gone" },
	}) do
		helpers.it("are named when the stop " .. label, function()
			Desk.open(function(dashboard, desk)
				scheduler().cancel = case.cancel
				helpers.assert_eq(dashboard.close(), false)
				helpers.assert_contains(desk.logs.error[1], "Apps dashboard timer cleanup failed; ")
				helpers.assert_contains(desk.logs.error[1], case.said)
			end)
		end)
	end

	helpers.it("are named when the user is the one who closes the window", function()
		Desk.open(function(_, desk)
			desk.cancel_refused = true
			desk.view().options.on_close()
			helpers.assert_eq(desk.logs.error[#desk.logs.error], "Apps dashboard native close retained timer cleanup debt.")
		end)
	end)

	helpers.it("still let their step run, and are named", function()
		Desk.open(function(_, desk)
			local entry = desk.timers[1]
			entry.fn()
			helpers.assert_eq(desk.logs.error, { "Apps dashboard focus step 1 retained timer cleanup debt." })
		end)
	end)
end)

helpers.describe("apps dashboard: a live refresh whose timer is refused", function()
	for label, case in pairs({
		["is not running"] = { answer = function(handle) return handle, false end, said = "false.", stops = 1 },
		["was never given"] = { answer = function() return nil, true end, said = "true." },
		["raises"] = { answer = function() error("the run loop is gone") end, said = "the run loop is gone" },
	}) do
		helpers.it("is reported, and a timer that " .. label .. " is not kept", function()
			Desk.open(function(dashboard, desk)
				local stops, handle = count_stops(), { timer = {} }
				scheduler().after = function() return case.answer(handle) end
				helpers.assert_eq(dashboard.push_live_update(), false)
				helpers.assert_eq(#desk.logs.error, 1)
				helpers.assert_contains(desk.logs.error[1], "Apps dashboard live refresh timer was not committed: ")
				helpers.assert_contains(desk.logs.error[1], case.said)
				helpers.assert_eq(stops[handle], case.stops)
				helpers.assert_eq(dashboard.close(), true)
				helpers.assert_eq(stops[handle], case.stops, "closing has nothing left to stop")
			end)
		end)
	end
end)

helpers.describe("apps dashboard: closing again after the user closed the window", function()
	for label, case in pairs({
		["a timer"] = { hold = function(desk) desk.cancel_refused = true end,
			free = function(desk) desk.cancel_refused = false end },
		["a list"] = { hold = function(desk) desk.chooser_delete_refused = true end,
			free = function(desk) desk.chooser_delete_refused = false end },
		["the bridge"] = { hold = function(desk) desk.bridge_held = true end,
			free = function(desk) desk.bridge_held = false end,
			said = "Apps dashboard callback release did not commit; exact controller retained: nil." },
	}) do
		helpers.it("answers no for as long as macOS keeps " .. label, function()
			local held
			Desk.load(function(dashboard, desk)
				held = desk
				helpers.assert_eq(dashboard.show(), true)
				dashboard.prompt_category("Code", "Work", 1)
				case.hold(desk)
				desk.view().options.on_close()
				helpers.assert_nil(dashboard.window())
				helpers.assert_eq(dashboard.close(), false)
				if case.said then helpers.assert_eq(desk.logs.error[#desk.logs.error], case.said) end
				case.free(desk)
				helpers.assert_eq(dashboard.close(), true)
			end, { usercontent = function()
				return { setCallback = function(self, receiver)
					if receiver == nil and held.bridge_held then return nil end
					return self
				end }
			end })
		end)
	end
end)
