--- tests/unit/metrics/ui/apps/test_apps_windows_that_cross.lua

--- ==============================================================================
--- MODULE: Apps Dashboard, Windows That Open And Close Across Each Other
--- DESCRIPTION:
--- A window can be opened or closed while another one is built, deleted or taken
--- back. None may be forgotten on the screen, and a failure names its own.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.metrics.ui.apps_desk")

--- Makes a deletion run an order once before it is done, as the line the
--- window factory logs when a window closes can.
local function during_delete(view, order)
	local delete = view.delete
	view.delete = function(self)
		view.delete = delete
		order()
		return delete(self)
	end
end

--- Opens a window whose page refuses its scripts, and answers the generation the log names.
local function logged_generation(dashboard, desk)
	helpers.assert_eq(dashboard.show(), true)
	desk.evaluate = function() return nil end
	desk.settle()
	return desk.logs.error[#desk.logs.error]:match("generation=(%-?%d+)")
end

helpers.describe("apps dashboard: the number a failure names", function()
	helpers.it("counts the closing between two windows", function()
		Desk.open(function(dashboard, desk)
			helpers.assert_eq(dashboard.close(), true)
			helpers.assert_eq(logged_generation(dashboard, desk), "3")
		end)
	end)

	helpers.it("counts an opening that was taken back", function()
		Desk.load(function(dashboard, desk)
			desk.on_after = function() return nil, false end
			helpers.assert_eq(dashboard.show(), false)
			desk.on_after = nil
			helpers.assert_eq(logged_generation(dashboard, desk), "3")
		end)
	end)
end)

helpers.describe("apps dashboard: a window opened during another order", function()
	helpers.it("stays the open one when it came during the deletion of the last", function()
		Desk.open(function(dashboard, desk)
			during_delete(desk.views[1], function()
				dashboard.close()
				helpers.assert_eq(dashboard.show(), true)
			end)
			dashboard.close()
			helpers.assert_eq(#desk.views, 2)
			helpers.assert_true(dashboard.window() == desk.views[2])
		end)
	end)

	helpers.it("is deleted later when macOS kept it during another deletion", function()
		Desk.load(function(dashboard, desk)
			desk.on_after = function() return nil, false end
			desk.during_create = function()
				if #desk.views == 1 then
					during_delete(desk.view(), function() helpers.assert_eq(dashboard.show(), false) end)
				else
					during_delete(desk.view(), function() error("the window server is busy") end)
				end
			end
			helpers.assert_eq(dashboard.show(), false)
			helpers.assert_eq({ #desk.views, desk.views[2].deleted }, { 2, 0 })
			dashboard.close()
			helpers.assert_eq(desk.views[2].deleted, 1, "the kept window is deleted at the next occasion")
		end)
	end)

	helpers.it("is still known to close when the last opening is taken back", function()
		Desk.load(function(dashboard, desk)
			desk.on_after = function()
				desk.on_after = nil
				helpers.assert_eq(dashboard.show(), true)
				return nil, false
			end
			helpers.assert_eq(dashboard.show(), false)
			helpers.assert_true(dashboard.window() == desk.views[2])
			desk.views[2].options.on_close()
			helpers.assert_nil(dashboard.window(), "the user closed it")
		end)
	end)
end)

helpers.describe("apps dashboard: a window while another opening fails", function()
	helpers.it("is not raised any more once an opening refused by its timers retired it", function()
		Desk.load(function(dashboard, desk)
			local logger, lifecycle = package.loaded["core.logger.engine.logger"], nil
			package.loaded["core.ui.ui.builder"].force_focus = function(_, _, given) lifecycle = given; return true end
			logger.start = function()
				logger.start = function() end
				helpers.assert_eq(dashboard.show(), true)
				helpers.assert_eq(dashboard.show(), true)
				helpers.assert_eq(lifecycle.is_current(), true)
				desk.cancel_refused = true
			end
			helpers.assert_eq(dashboard.show(), false)
			helpers.assert_eq(lifecycle.is_current(), false)
		end)
	end)

	helpers.it("still refreshes when the last window could not be built", function()
		Desk.load(function(dashboard)
			local builder = package.loaded["core.ui.ui.builder"]
			local create = builder.show_webview
			builder.show_webview = function()
				builder.show_webview = create
				helpers.assert_eq(dashboard.show(), true)
				return nil
			end
			helpers.assert_eq(dashboard.show(), false)
			helpers.assert_eq(dashboard.push_live_update(), true)
		end)
	end)

	helpers.it("is not covered by the older one, and nothing false is logged", function()
		Desk.load(function(dashboard, desk)
			local armed, shown = 0, 0
			desk.during_create = function()
				if #desk.views > 1 then return end
				desk.view().show = function(self) shown = shown + 1; return self end
			end
			desk.on_after = function()
				armed = armed + 1
				if armed < 5 then return end
				desk.on_after = nil
				helpers.assert_eq(dashboard.show(), true)
			end
			helpers.assert_eq(dashboard.show(), false)
			helpers.assert_eq({ #desk.views, shown }, { 2, 0 })
			helpers.assert_eq(desk.logs.error, {})
		end)
	end)
end)

helpers.describe("apps dashboard: what macOS kept", function()
	for _, order in ipairs({ "close", "show" }) do
		helpers.it("is not asked again by a " .. order .. " that comes while the bridge is released", function()
			Desk.load(function(dashboard, desk)
				local attempts = 0
				desk.during_create = function()
					desk.view().delete = function() attempts = attempts + 1; error("the window server is busy") end
				end
				desk.on_after = function() return nil, false end
				desk.on_set_callback = function(receiver)
					if receiver == nil then helpers.assert_eq(dashboard[order](), false) end
				end
				helpers.assert_eq(dashboard.show(), false)
				helpers.assert_eq(attempts, 1)
			end)
		end)
	end

	helpers.it("is kept when a first closing came while the window was shown", function()
		Desk.load(function(dashboard, desk)
			local attempts = 0
			desk.during_create = function()
				local view = desk.view()
				view.delete = function() attempts = attempts + 1; error("the window server is busy") end
				view.show = function() dashboard.close(); return view end
			end
			helpers.assert_eq(dashboard.show(), false)
			helpers.assert_eq(attempts, 1)
		end)
	end)

	helpers.it("is not kept in memory after a refused opening", function()
		Desk.load(function(dashboard, desk)
			desk.on_after = function() return nil, false end
			helpers.assert_eq(dashboard.show(), false)
			local seen = setmetatable({ desk.views[1] }, { __mode = "v" })
			desk.views, desk.bridge = {}, nil
			collectgarbage()
			collectgarbage()
			helpers.assert_nil(seen[1])
		end)
	end)
end)
