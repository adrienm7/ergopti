--- tests/unit/metrics/ui/apps/test_apps_edit_outlives_window.lua

--- ==============================================================================
--- MODULE: Apps Dashboard, An Edit That Ends After Its Window
--- DESCRIPTION:
--- The categories are chosen in lists that stay open longer than the window. A
--- late answer must not reach the next window, nor name faults of a closed one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.metrics.ui.apps_desk")

local STORED = '{"schema":"ergopti.app_categories","version":1,"apps":{"Code":{"score":1,"type":"Work"}}}'

--- Runs an order once, from inside the first line of a level that holds this text.
local function on_line(desk, level, text, order)
	desk.on_log = function(at, template)
		if at ~= level or not template:find(text, 1, true) then return end
		desk.on_log = nil
		order()
	end
end

helpers.describe("apps dashboard: an edit that ends in another window", function()
	for _, case in ipairs({
		{ name = "a new category", first = { _kind = "pick", _value = "Chat" }, text = "2" },
		{ name = "a new name", first = { _kind = "rename" }, second = { text = "Work" }, text = "Job" },
	}) do
		helpers.it("sends " .. case.name .. " to no window opened meanwhile", function()
			Desk.open(function(dashboard, desk)
				desk.settle()
				desk.send({ action = "edit", app = "Code", cat = "Work", score = 1 })
				desk.turn()
				desk.answers = { { text = case.text, during = function()
					on_line(desk, "info", "previous layout", function()
						dashboard.close()
						helpers.assert_eq(dashboard.show(), true)
					end)
				end } }
				desk.choose(case.first)
				if case.second then desk.choose(case.second) end
				helpers.assert_eq({ #desk.views, desk.category_writes }, { 2, 1 })
				helpers.assert_eq(#Desk.category_pushes(desk), 0)
			end)
		end)
	end

	helpers.it("names no fault of the folder the settings moved to", function()
		Desk.open(function(_, desk)
			desk.settle()
			desk.send({ action = "edit", app = "Code", cat = "Work", score = 1 })
			desk.turn()
			desk.answers = { { text = "2", during = function()
				desk.config_dir, desk.categories = "/virtual/moved/", "{"
			end } }
			desk.choose({ _kind = "pick", _value = "Chat" })
			helpers.assert_eq(desk.logs.error, {})
		end, { categories = STORED })
	end)
end)

helpers.describe("apps dashboard: a closed window", function()
	helpers.it("reports no unreadable file for an application picked afterwards", function()
		Desk.open(function(dashboard, desk)
			desk.settle()
			desk.send({ action = "pick" })
			desk.turn()
			desk.discovery({ { text = "Mail" } }, true)
			dashboard.close()
			desk.categories = "{"
			desk.choose({ text = "Mail" })
			helpers.assert_eq(desk.logs.error, {})
		end, { categories = STORED })
	end)

	helpers.it("reports no unreadable file when it closed during the reading", function()
		Desk.open(function(dashboard, desk)
			on_line(desk, "warn", "history read incomplete", function() dashboard.close() end)
			desk.settle()
			helpers.assert_eq(desk.logs.error, {})
		end, { categories = "{", complete = false })
	end)

	helpers.it("reports no refused timer when it closed while its categories were read", function()
		Desk.open(function(dashboard, desk)
			on_line(desk, "info", "previous layout", function()
				dashboard.close()
				desk.on_after = function() return nil, false end
			end)
			desk.settle()
			helpers.assert_eq(desk.logs.error, {})
		end)
	end)
end)
