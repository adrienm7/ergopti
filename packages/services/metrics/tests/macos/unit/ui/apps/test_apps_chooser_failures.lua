--- tests/unit/metrics/ui/apps/test_apps_chooser_failures.lua

--- ==============================================================================
--- MODULE: Apps Dashboard, A List That Fails
--- DESCRIPTION:
--- The categories and the applications are picked in native lists. When macOS
--- refuses one, or a step after the pick breaks, the user sees nothing happen:
--- the log has to name the list and the reason, and no list may stay behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.metrics.ui.apps_desk")

local function edit(dashboard) return dashboard.prompt_category("Code", "Work", 1) end

helpers.describe("apps dashboard: a list that fails", function()
	helpers.it("is named when the step after the pick breaks", function()
		Desk.open(function(dashboard, desk)
			package.loaded["core.ui.engine.dialog_util"].text_prompt = function() error("no dialog") end
			helpers.assert_eq(edit(dashboard), true)
			desk.choose({ _kind = "pick", _value = "Work" })
			helpers.assert_eq(#desk.logs.error, 1)
			helpers.assert_contains(desk.logs.error[1], "Category chooser completion failed: ")
			helpers.assert_contains(desk.logs.error[1], "no dialog")
		end)
	end)

	helpers.it("is given back when macOS answers that it is not shown", function()
		Desk.open(function(dashboard, desk)
			local new = hs.chooser.new
			hs.chooser.new = function(...)
				local chooser = new(...)
				chooser.show = function() return nil end
				return chooser
			end
			helpers.assert_eq(edit(dashboard), false)
			helpers.assert_eq(desk.choosers[1].deleted, 1)
			helpers.assert_eq(desk.logs.error, { "Category chooser presentation failed: nil." })
		end)
	end)

	helpers.it("is named when it can be neither shown nor given back", function()
		Desk.open(function(dashboard, desk)
			helpers.assert_eq(edit(dashboard), false)
			helpers.assert_eq(#desk.logs.error, 2)
			helpers.assert_contains(desk.logs.error[1], "Category chooser presentation failed: ")
			helpers.assert_contains(desk.logs.error[1], "cannot present")
			helpers.assert_contains(desk.logs.error[2], "Category chooser rollback failed; exact owner retained: ")
			helpers.assert_contains(desk.logs.error[2], "cannot delete")
		end, { chooser_show_raises = true, chooser_delete_refused = true })
	end)
end)

helpers.describe("apps dashboard: which list failed", function()
	helpers.it("is told for the names that can be changed", function()
		Desk.open(function(dashboard, desk)
			edit(dashboard)
			desk.chooser_show_raises = true
			desk.choose({ _kind = "rename" })
			helpers.assert_contains(desk.logs.error[1], "Category rename chooser presentation failed: ")
		end)
	end)

	helpers.it("is told for the applications", function()
		Desk.open(function(_, desk)
			desk.settle()
			desk.send({ action = "pick" })
			desk.turn()
			desk.chooser_show_raises = true
			desk.discovery({ { text = "Mail" } }, true)
			helpers.assert_contains(desk.logs.error[1], "Application metrics chooser presentation failed: ")
		end)
	end)
end)

helpers.describe("apps dashboard: the bridge to its page", function()
	helpers.it("is given back once, however often the dashboard is closed", function()
		Desk.open(function(dashboard, desk)
			for _ = 1, 3 do helpers.assert_eq(dashboard.close(), true) end
			helpers.assert_eq(desk.released, 1)
		end)
	end)
end)
