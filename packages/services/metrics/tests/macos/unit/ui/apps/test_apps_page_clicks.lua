--- tests/unit/metrics/ui/apps/test_apps_page_clicks.lua

--- ==============================================================================
--- MODULE: Apps Dashboard, Clicks That Lead Nowhere
--- DESCRIPTION:
--- What happens when a click of the page is damaged, comes without the name of an
--- application, or cannot be served: nothing is saved under an invented name,
--- and the log tells which click failed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.metrics.ui.apps_desk")

helpers.describe("apps dashboard: a click of its page", function()
	helpers.it("is ignored in silence when it carries nothing", function()
		Desk.open(function(_, desk)
			desk.settle()
			for _, message in ipairs({ "text", 12, {}, { body = "text" }, { body = 12 } }) do desk.bridge(message) end
			desk.bridge(nil)
			helpers.assert_eq(desk.turn(), 0)
			helpers.assert_eq({ #desk.logs.warn, #desk.logs.error }, { 0, 0 })
		end)
	end)

	helpers.it("saves nothing when it names no application", function()
		Desk.open(function(_, desk)
			desk.settle()
			desk.send({ action = "edit", cat = "Work" })
			desk.turn()
			desk.answers = { { text = "1" } }
			desk.choose({ _kind = "pick", _value = "Work" })
			helpers.assert_eq(desk.category_writes, 0)
			helpers.assert_eq(desk.logs.error, { "App category refused: an application name must be a nonempty string." })
		end)
	end)

	for action, label in pairs({ edit = "Apps category prompt", pick = "Apps picker prompt" }) do
		helpers.it("is named when macOS refuses the timer of « " .. action .. " »", function()
			Desk.open(function(_, desk)
				desk.settle()
				desk.on_after = function() return nil, false end
				desk.send({ action = action, app = "Code" })
				helpers.assert_eq(desk.logs.error, { label .. " timer was not committed: false." })
			end)
		end)
	end

	helpers.it("opens no editor for a picked application while the categories are unreadable", function()
		Desk.open(function(_, desk)
			desk.settle()
			desk.send({ action = "pick" })
			desk.turn()
			desk.discovery({ { text = "Mail" } }, true)
			package.loaded["core.fs.adapters.file_system"].read_with_status = function()
				return nil, "error", "permission denied"
			end
			desk.choose({ text = "Mail" })
			helpers.assert_eq(#desk.choosers, 1)
			helpers.assert_eq(desk.logs.error,
				{ "App categories read did not commit; edit refused — permission denied." })
		end)
	end)
end)
