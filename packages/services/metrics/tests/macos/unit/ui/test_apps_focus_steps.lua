--- tests/unit/metrics/ui/test_apps_focus_steps.lua

--- ==============================================================================
--- MODULE: Regression — the app-time dashboard kept taking the keyboard back
--- DESCRIPTION:
--- Opening the dashboard raised and focused it again 0.05, 0.15, 0.35 and 0.70 s
--- later, whatever window the user had gone to meanwhile. The later steps only
--- serve a window that has not held the focus yet.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_window = require("tests.support.dashboard_window_fixture")

--- Opens the dashboard behind a window the test focuses and unfocuses.
--- @param focus_works function Answers whether a focus call takes effect.
--- @param body function Receives the focus state and the timer runner.
local function with_focus(focus_works, body)
	with_window("metrics.ui.metrics_apps", function(dashboard, state)
		local steps = {}
		package.loaded["core.events.timer_scheduler"].after = function(delay, callback)
			local handle = { timer = {} }
			if delay > 0 then
				steps[#steps + 1] = { delay = delay, run = function() handle.timer = nil; callback() end }
			end
			return handle, true
		end
		local desk = { focused = nil, takes = 0 }
		local window = { id = function() return 7 end, raise = function(self) return self end }
		window.focus = function(self)
			desk.takes = desk.takes + 1
			if focus_works(desk) then desk.focused = self end
			return self
		end
		hs.focus = function() end
		hs.window.focusedWindow = function() return desk.focused end
		local builder = package.loaded["core.ui.ui.builder"]
		local create = builder.show_webview
		builder.show_webview = function(options)
			local view = create(options)
			view.hswindow = function() return window end
			return view
		end
		helpers.assert_true(dashboard.show())
		--- Runs every presentation step, in the order of its delay.
		local function run_steps()
			local pending = steps
			steps = {}
			table.sort(pending, function(a, b) return a.delay < b.delay end)
			for _, step in ipairs(pending) do
				if step.delay <= 0.70 and step.delay ~= 0.40 then step.run() end
			end
		end
		body(desk, run_steps)
		helpers.assert_eq(state.deleted, 0)
	end)
end

helpers.describe("app-time dashboard presentation steps", function()
	helpers.it("leave the keyboard to the window the user went to", function()
		with_focus(function() return true end, function(desk, run_steps)
			local elsewhere = { id = function() return 99 end }
			desk.focused = elsewhere
			run_steps()
			helpers.assert_eq(desk.focused, elsewhere, "the dashboard did not take the focus back")
			helpers.assert_eq(desk.takes, 1, "only the opening focused it")
		end)
	end)
	helpers.it("still focus a window that was not ready at opening, once", function()
		local ready = false
		with_focus(function() return ready end, function(desk, run_steps)
			ready = true
			run_steps()
			helpers.assert_eq(desk.takes, 2, "one later step focused it, the others let it be")
			helpers.assert_eq(desk.focused:id(), 7)
		end)
	end)
end)
