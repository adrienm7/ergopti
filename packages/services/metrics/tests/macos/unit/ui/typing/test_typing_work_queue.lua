--- tests/unit/metrics/ui/typing/test_typing_work_queue.lua

--- ==============================================================================
--- MODULE: Typing Dashboard, One Reading At A Time
--- DESCRIPTION:
--- The opening, the live refreshes and the filters of the page all read the same
--- history. They wait for each other, and one that ends badly must not leave
--- the following ones waiting for ever.
--- ==============================================================================

local helpers = require("tests.helpers")
local Page = require("tests.support.metrics.ui.typing_page")

local function has(lines, text)
	for _, line in ipairs(lines) do if line:find(text, 1, true) then return true end end
	return false
end

--- From now on a timer fires but macOS does not give it back.
local function hold_timers(desk)
	local after, cancel = desk.scheduler.after, desk.scheduler.cancel
	desk.scheduler.after = function(delay, run)
		local _, committed = after(delay, run)
		return { timer = {} }, committed
	end
	desk.scheduler.cancel = function() return false end
	return function() desk.scheduler.after, desk.scheduler.cancel = after, cancel end
end

helpers.describe("typing dashboard: readings that wait for each other", function()
	helpers.it("opens without complaint while a live refresh is already reading", function()
		Page.run(function(desk)
			helpers.assert_eq(desk.dashboard.push_live_update(), true)
			desk.timers[#desk.timers]()
			desk.timers[1]()
			desk.settle()
			helpers.assert_eq(desk.errors, {})
			helpers.assert_eq(#Page.publications(desk), 2, "the refresh, then the opening")
		end)
	end)

	helpers.it("reads the figures once when the opening and a live refresh both wait", function()
		Page.run(function(desk)
			desk.post({ request_id = 1 })
			helpers.assert_eq(desk.dashboard.push_live_update(), true)
			desk.timers[#desk.timers]()
			desk.timers[1]()
			desk.settle()
			helpers.assert_eq(#Page.publications(desk), 1, "the opening already shows what the refresh would")
		end)
	end)

	helpers.it("serves a request after a reading that broke and whose timer was held", function()
		Page.run(function(desk)
			local release = hold_timers(desk)
			desk.reader.read_today_split = function() error("the store is unreadable") end
			desk.post({ request_id = 1 })
			desk.context.settle_jobs()
			release()
			desk.reader.read_today_split = function() return {}, true end
			desk.post({ request_id = 2 })
			desk.settle()
			local answers = Page.scripts(desk, "window.receive_range_data(")
			helpers.assert_eq(answers[#answers]:match(",(%d+)%)$"), "2")
			helpers.assert_true(answers[#answers]:find("null", 1, true) == nil, answers[#answers])
		end)
	end)

	helpers.it("says once that macOS kept the timer of an ended reading", function()
		Page.run(function(desk)
			hold_timers(desk)
			desk.post({ request_id = 1 })
			desk.context.settle_jobs()
			helpers.assert_eq(desk.errors, { "Typing metrics projection job retained timer cleanup debt." })
		end)
	end)

	helpers.it("says the fresh figures cannot be read while an ended reading keeps its timer", function()
		Page.run(function(desk)
			helpers.assert_eq(desk.dashboard.push_live_update(), true)
			hold_timers(desk)
			desk.timers[#desk.timers]()
			desk.context.settle_jobs()
			desk.timers[1]()
			helpers.assert_true(has(desk.errors, "Dashboard fresh-data load could not be scheduled."),
				table.concat(desk.errors, " | "))
		end)
	end)
end)
