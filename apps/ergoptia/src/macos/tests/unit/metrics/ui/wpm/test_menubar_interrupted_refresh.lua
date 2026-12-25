--- tests/unit/metrics/ui/wpm/test_menubar_interrupted_refresh.lua

--- ==============================================================================
--- MODULE: WPM Menubar, Interrupted and Degraded Refreshes
--- DESCRIPTION:
--- What the menubar readout shows and answers when the preview tooltip gives no
--- answer, when a stop or restart lands in the middle of a refresh, when macOS
--- refuses to remove the item, and how long a source colour lingers.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_menubar = require("tests.support.metrics.wpm_menubar_fixture")

--- The number the readout would print, and the titles each item received.
local function recording(state)
	local shared = require("metrics.ui.wpm.shared")
	shared.format_mpm_label = function(wpm) return tostring(wpm) end
	require("metrics.engine").get_live_stats = function() return { wpm = state.wpm or 10 } end
	local set_title = {}
	state.on_new = function()
		local item = state.items[#state.items]
		item.setTitle = function(self, title) set_title[#set_title + 1] = { self, title } return self end
	end
	return set_title
end

helpers.describe("WPM menubar: a preview that cannot be asked", function()
	for _, case in ipairs({ { "has no visibility answer", {} }, { "is not a module", true } }) do
		helpers.it("still shows the speed when the tooltip " .. case[1], function()
			with_menubar(function(menubar, state)
				local titles = recording(state)
				package.loaded["core.ui.ui.tooltip"] = case[2]
				helpers.assert_eq(menubar.start(), true)
				helpers.assert_eq(titles[1][2], "10")
				helpers.assert_true(menubar.stop())
			end)
		end)
	end
end)

helpers.describe("WPM menubar: interrupted runs", function()
	helpers.it("never lets a replaced run overwrite the new run's speed", function()
		with_menubar(function(menubar, state)
			local titles = recording(state)
			local restarted = false
			state.on_log = function(_, message)
				if restarted or not message:find("item created", 1, true) then return end
				restarted = true
				helpers.assert_true(menubar.stop())
				state.wpm = 80
				menubar.start()
			end
			menubar.start()
			helpers.assert_eq(titles[#titles][2], "80")
			helpers.assert_eq(titles[#titles][1], state.items[#state.items])
		end)
	end)

	helpers.it("stays off when a stop lands while the previous timer is released", function()
		with_menubar(function(menubar, state)
			local Scheduler = require("core.events.timer_scheduler")
			local cancel = Scheduler.cancel
			helpers.assert_true(menubar.start())
			Scheduler.cancel = function() return false end
			helpers.assert_eq(menubar.stop(), false, "the timer stays owned")
			local stopped = false
			Scheduler.cancel = function(timer)
				if not stopped then
					stopped = true
					menubar.stop()
				end
				return cancel(timer)
			end
			helpers.assert_eq(menubar.start(), false)
			helpers.assert_eq(menubar.is_running(), false)
			helpers.assert_eq(#state.timers, 1, "no successor is armed")
		end)
	end)

	helpers.it("does not report a stop while macOS keeps the item", function()
		with_menubar(function(menubar, state)
			helpers.assert_true(menubar.start())
			state.delete_failure = true
			helpers.assert_eq(menubar.stop(), false)
			state.delete_failure = false
			helpers.assert_eq(menubar.stop(), true)
			helpers.assert_eq(state.items[1].deleted, true)
		end)
	end)
end)

helpers.describe("WPM source colour hold", function()
	helpers.it("ends on time after days of uptime", function()
		with_menubar(function()
			package.loaded["metrics.ui.wpm.shared"] = nil
			-- Eleven days of uptime, half a millisecond past a one second hold.
			local uptime_s, hold_s = 1000000, 1
			local shared = helpers.load_with_stubs("metrics.ui.wpm.shared", {
				timer = { absoluteTime = function() return uptime_s * 1000000000 end },
			})
			local held = { source_holds = { { variant = "autocorrection", time = uptime_s - hold_s - 0.0005 } } }
			helpers.assert_eq(shared.get_active_source(held, hold_s), "none")
			held.source_holds[1].time = uptime_s - hold_s + 0.0005
			helpers.assert_eq(shared.get_active_source(held, hold_s), "autocorrection")
		end)
	end)
end)
