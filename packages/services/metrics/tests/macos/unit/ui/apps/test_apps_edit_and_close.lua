--- tests/unit/metrics/ui/apps/test_apps_edit_and_close.lua

--- ==============================================================================
--- MODULE: Apps Dashboard, An Edit Under A Window That Goes Away
--- DESCRIPTION:
--- The score of an application is asked over the dashboard. Closing the dashboard
--- abandons the question, even if the user then answers it, and an edit that was
--- already being written is kept without disturbing the closed window.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.metrics.ui.apps_desk")

local STORED = '{"schema":"ergopti.app_categories","version":1,"apps":{"Code":{"score":1,"type":"Work"}}}'

--- Clicks « edit » in the page, as the user does, and returns with the list up.
local function click_edit(desk)
	desk.settle()
	desk.send({ action = "edit", app = "Code", cat = "Work", score = 1 })
	desk.turn()
	helpers.assert_eq(#desk.choosers, 1)
end

local function with_edit(scenario)
	Desk.open(function(dashboard, desk)
		click_edit(desk)
		scenario(dashboard, desk)
	end, { categories = STORED })
end

helpers.describe("apps dashboard: closed while an edit is under way", function()
	for _, case in ipairs({
		{ name = "a valid score is typed", choice = { _kind = "pick", _value = "Chat" }, text = "1" },
		{ name = "a new category is typed", choice = { _kind = "new" }, text = "Games" },
		{ name = "a new name is typed", choice = { _kind = "rename" }, second = { text = "Work" }, text = "Job" },
	}) do
		helpers.it("writes nothing when " .. case.name, function()
			with_edit(function(dashboard, desk)
				desk.answers = { { text = case.text, during = function() dashboard.close() end }, { text = "1" } }
				desk.choose(case.choice)
				if case.second then desk.choose(case.second) end
				helpers.assert_eq({ desk.category_writes, #desk.prompts, #desk.alerts }, { 0, 1, 0 })
				helpers.assert_eq(desk.logs.error, {})
			end)
		end)
	end

	helpers.it("does nothing when the list itself is answered afterwards", function()
		for _, choice in ipairs({ { _kind = "pick", _value = "Chat" }, { _kind = "new" }, { _kind = "rename" } }) do
			with_edit(function(dashboard, desk)
				dashboard.close()
				desk.choose(choice, 1)
				helpers.assert_eq({ #desk.prompts, #desk.choosers }, { 0, 1 })
			end)
		end
	end)

	helpers.it("does nothing when the list of names is answered afterwards", function()
		with_edit(function(dashboard, desk)
			desk.choose({ _kind = "rename" })
			dashboard.close()
			desk.choose({ text = "Work" })
			helpers.assert_eq(#desk.prompts, 0)
		end)
	end)

	helpers.it("keeps the edit that was being written, without a word about the page", function()
		with_edit(function(dashboard, desk)
			local files = package.loaded["core.fs.adapters.file_system"]
			local write = files.write_if_unchanged
			files.write_if_unchanged = function(...)
				local written = write(...)
				dashboard.close()
				return written
			end
			desk.answers = { { text = "2" } }
			desk.choose({ _kind = "pick", _value = "Chat" })
			helpers.assert_eq(desk.category_writes, 1)
			helpers.assert_eq(#Desk.category_pushes(desk), 0)
			helpers.assert_eq(desk.logs.error, {})
		end)
	end)

	helpers.it("sends no list of applications to pick from", function()
		Desk.open(function(dashboard, desk)
			desk.settle()
			desk.send({ action = "pick" })
			desk.turn()
			dashboard.close()
			desk.discovery({ { text = "Mail" } }, true)
			desk.discovery({}, true)
			helpers.assert_eq({ #desk.choosers, #desk.alerts }, { 0, 0 })
		end)
	end)

	helpers.it("ignores an application picked afterwards", function()
		Desk.open(function(dashboard, desk)
			desk.settle()
			desk.send({ action = "pick" })
			desk.turn()
			desk.discovery({ { text = "Mail" } }, true)
			dashboard.close()
			desk.choose({ text = "Mail" })
			helpers.assert_eq(#desk.choosers, 1)
		end)
	end)
end)

helpers.describe("apps dashboard: after an edit is saved", function()
	helpers.it("reports the file it cannot read back, and nothing else", function()
		with_edit(function(_, desk)
			local files = package.loaded["core.fs.adapters.file_system"]
			local write = files.write_if_unchanged
			files.write_if_unchanged = function(...)
				files.read_with_status = function() return nil, "error", "permission denied" end
				return write(...)
			end
			desk.answers = { { text = "2" } }
			desk.choose({ _kind = "pick", _value = "Chat" })
			helpers.assert_eq(desk.logs.error,
				{ "App categories read did not commit; edit refused — permission denied." })
		end)
	end)

	helpers.it("reports a page that does not say whether it took the categories", function()
		with_edit(function(_, desk)
			desk.answers = { { text = "2" } }
			desk.choose({ _kind = "pick", _value = "Chat" })
			desk.evaluations[#desk.evaluations].done("yes")
			helpers.assert_eq(desk.logs.error,
				{ "Apps dashboard JavaScript publication result invalid (categories, generation=1); repeats suppressed." })
		end)
	end)

	helpers.it("warns, and reports no fault, when the folder moved while the score was asked", function()
		with_edit(function(_, desk)
			desk.answers = { { text = "2", during = function() desk.config_dir = "/virtual/moved/" end } }
			desk.choose({ _kind = "pick", _value = "Chat" })
			helpers.assert_eq(desk.category_writes, 0)
			helpers.assert_eq(desk.logs.warn, { "App categories changed while the editor was open; edit refused." })
			helpers.assert_eq(desk.logs.error, {})
		end)
	end)
end)

helpers.describe("apps dashboard: the categories offered", function()
	helpers.it("appear once each, however many applications hold them", function()
		local general = "metrics_apps.general_category"
		Desk.open(function(dashboard, desk)
			dashboard.prompt_category("A", "none", 0)
			local offered = {}
			for index, item in ipairs(desk.choosers[1].items) do offered[index] = item.text end
			helpers.assert_eq(offered, { "metrics_apps.new_category_item", "metrics_apps.rename_item", general, "Work" })
		end, { categories = '{"A":{"score":0,"type":"Work"},"B":{"score":0,"type":"Work"},'
			.. '"C":{"score":0,"type":"' .. general .. '"},"D":{"score":0,"type":"' .. general .. '"}}' })
	end)
end)
