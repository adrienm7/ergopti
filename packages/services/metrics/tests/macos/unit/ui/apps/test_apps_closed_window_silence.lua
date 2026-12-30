--- tests/unit/metrics/ui/apps/test_apps_closed_window_silence.lua

--- ==============================================================================
--- MODULE: Apps Dashboard, Nothing Follows A Closed Window
--- DESCRIPTION:
--- An answer, a click or a list that belongs to a dashboard the user closed must
--- do nothing: neither send a script to a destroyed window, nor open a prompt
--- nobody asked for, nor write in the log that figures were shown.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.metrics.ui.apps_desk")

helpers.describe("apps dashboard: a window that is not there yet or any more", function()
	helpers.it("ignores a click sent while its first timers are armed", function()
		Desk.load(function(dashboard, desk)
			desk.on_after = function()
				desk.on_after = nil
				desk.send({ action = "pick" })
			end
			helpers.assert_eq(dashboard.show(), true)
			desk.settle()
			helpers.assert_nil(desk.discovery, "no list of applications opens by itself")
		end)
	end)

	helpers.it("receives no script when it closes while the saved figures are read", function()
		Desk.open(function(dashboard, desk)
			desk.on_read = function(path)
				if path:find("metrics_apps_cache", 1, true) then dashboard.close() end
			end
			desk.settle()
			helpers.assert_eq(#desk.evaluations, 0)
		end, { cache = '{"manifest":"{}"}' })
	end)

	helpers.it("does not count a script its own closing refused as a failure", function()
		Desk.open(function(dashboard, desk)
			desk.evaluate = function() dashboard.close() end
			desk.settle()
			helpers.assert_eq(desk.logs.error, {})
		end)
	end)

	helpers.it("is not said to show figures by an answer that comes after its closing", function()
		Desk.open(function(dashboard, desk)
			while #desk.evaluations == 0 do desk.turn() end
			desk.evaluations[1].done("function")
			helpers.assert_eq(#Desk.publications(desk), 1)
			local late, said = desk.evaluations[2], #desk.logs.success
			helpers.assert_eq(dashboard.close(), true)
			late.done(true)
			helpers.assert_eq(#desk.logs.success, said)
		end)
	end)

	helpers.it("lets no edit through on its generation alone", function()
		Desk.open(function(dashboard, desk)
			helpers.assert_eq(dashboard.prompt_category("Code", "Work", 1, 1, nil), false)
			helpers.assert_eq(dashboard.prompt_category("Code", "Work", 1, nil, {}), false)
			helpers.assert_eq(#desk.choosers, 0)
		end)
	end)
end)

helpers.describe("apps dashboard: an answer macOS delivers twice", function()
	helpers.it("publishes the figures once", function()
		Desk.open(function(_, desk)
			while #desk.evaluations == 0 do desk.turn() end
			desk.evaluations[1].done("function")
			desk.evaluations[1].done("function")
			helpers.assert_eq(#Desk.publications(desk), 1)
		end)
	end)
end)

helpers.describe("apps dashboard: lists left open", function()
	helpers.it("are deleted once, though the window is closed again", function()
		Desk.open(function(dashboard, desk)
			dashboard.prompt_category("Code", "Work", 1)
			for _ = 1, 3 do helpers.assert_eq(dashboard.close(), true) end
			helpers.assert_eq(desk.choosers[1].deleted, 1)
		end)
	end)

	helpers.it("are named when macOS refuses to delete them", function()
		Desk.open(function(dashboard, desk)
			dashboard.prompt_category("Code", "Work", 1)
			desk.chooser_delete_refused = true
			helpers.assert_eq(dashboard.close(), false)
			helpers.assert_eq(#desk.logs.error, 1)
			helpers.assert_contains(desk.logs.error[1], "chooser cleanup failed; exact owner retained: ")
			helpers.assert_contains(desk.logs.error[1], "cannot delete")
		end)
	end)
end)
