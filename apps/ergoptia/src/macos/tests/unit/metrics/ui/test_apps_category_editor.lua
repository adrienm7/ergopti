--- tests/unit/metrics/ui/test_apps_category_editor.lua

--- ==============================================================================
--- MODULE: Apps Category Editor
--- DESCRIPTION:
--- What the user does from the dashboard: edit an application's category and
--- score, pick another application, create or rename a category. Each case
--- reads back the file that was saved and what the page was told.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.metrics.ui.apps_desk")
local Json = require("core.text.engine.json")

local GENERAL = "metrics_apps.general_category"
local TWO = '{"Code":{"score":1,"type":"Work"},"Mail":{"score":0,"type":"chat"}}'

--- The saved map, name to { type, score }.
local function saved(desk)
	local document = Json.decode(desk.categories)
	return document.apps or document
end

local function labels(chooser)
	local out = {}
	for index, item in ipairs(chooser.items) do out[index] = item.text end
	return out
end

--- Clicks "edit" on the page and returns once the chooser is up.
local function click_edit(desk, body)
	desk.settle()
	desk.send(body or { action = "edit", app = "Code", cat = "Work", score = 2 })
	desk.turn()
end

--- Opens the dashboard with the two-category file and the given spec.
local function with_editor(scenario, spec)
	spec = spec or {}
	spec.categories = spec.categories or TWO
	Desk.open(scenario, spec)
end

helpers.describe("apps category editor: the category list", function()
	helpers.it("offers creation, renaming, then every category sorted, the current one ticked", function()
		with_editor(function(_, desk)
			click_edit(desk)
			helpers.assert_eq(labels(desk.choosers[1]), {
				"metrics_apps.new_category_item", "metrics_apps.rename_item", "chat", GENERAL, "Work  ✓",
			})
		end)
	end)

	helpers.it("offers categories differing only in case", function()
		local apps = {}
		for index, name in ipairs({ "work", "Work", "WORK", "wORK", "woRK", "worK", "WOrk", "WORk" }) do
			apps["App" .. index] = { score = 0, type = name }
		end
		with_editor(function(_, desk)
			click_edit(desk)
			helpers.assert_eq(#desk.choosers[1].items, 11)
		end, { categories = Json.encode(apps) })
	end)

	helpers.it("ticks the general category and proposes score zero when the page sends none", function()
		with_editor(function(_, desk)
			click_edit(desk, { action = "edit", app = "Code" })
			helpers.assert_eq(desk.choosers[1].items[4].text, GENERAL .. "  ✓")
			desk.choose({ _kind = "pick", _value = "chat" })
			helpers.assert_eq(desk.prompts[1].default, "0")
		end)
	end)

	helpers.it("proposes the current score and saves the picked category, then tells the page", function()
		with_editor(function(_, desk)
			click_edit(desk)
			desk.answers = { { text = "-1" } }
			desk.choose({ _kind = "pick", _value = "chat" })
			helpers.assert_eq(desk.prompts[1].default, "2")
			helpers.assert_eq(saved(desk).Code, { type = "chat", score = -1 })
			helpers.assert_eq(saved(desk).Mail, { type = "chat", score = 0 })
			helpers.assert_eq(Desk.category_pushes(desk), { { Code = { type = "chat", score = -1 },
				Mail = { type = "chat", score = 0 } } })
		end)
	end)

	helpers.it("records whether the page applied the new categories", function()
		for applied, word in pairs({ [true] = "applied", [false] = "obsolete" }) do
			with_editor(function(_, desk)
				click_edit(desk)
				desk.answers = { { text = "1" } }
				desk.choose({ _kind = "pick", _value = "chat" })
				desk.page = function() return applied end
				desk.answer()
				helpers.assert_true(Desk.logged(desk, "debug", "categories publication " .. word))
			end)
		end
	end)
end)

helpers.describe("apps category editor: leaving without a change", function()
	local cases = {
		["dismissing the category list"] = function(desk) desk.choose(nil) end,
		["cancelling the score prompt"] = function(desk)
			desk.choose({ _kind = "pick", _value = "chat" })
		end,
		["cancelling the new name"] = function(desk) desk.choose({ _kind = "new" }) end,
		["an empty new name"] = function(desk)
			desk.answers = { { text = "" }, { text = "1" } }
			desk.choose({ _kind = "new" })
		end,
		["dismissing the rename list"] = function(desk)
			desk.choose({ _kind = "rename" })
			desk.choose(nil)
		end,
		["cancelling the rename prompt"] = function(desk)
			desk.choose({ _kind = "rename" })
			desk.choose({ text = "Work" })
		end,
		["an empty renaming"] = function(desk)
			desk.answers = { { text = "" } }
			desk.choose({ _kind = "rename" })
			desk.choose({ text = "Work" })
		end,
		["renaming a category to its own name"] = function(desk)
			desk.answers = { { text = "Work" } }
			desk.choose({ _kind = "rename" })
			desk.choose({ text = "Work" })
		end,
	}
	for label, act in pairs(cases) do
		helpers.it(label .. " writes nothing, silently", function()
			with_editor(function(_, desk)
				click_edit(desk)
				act(desk)
				helpers.assert_eq(desk.category_writes, 0)
				helpers.assert_eq(#desk.logs.error, 0, table.concat(desk.logs.error, " | "))
				helpers.assert_eq(#desk.alerts, 0)
				helpers.assert_eq(#Desk.category_pushes(desk), 0)
			end)
		end)
	end
end)

helpers.describe("apps category editor: new and renamed categories", function()
	helpers.it("creates a category with its score", function()
		with_editor(function(_, desk)
			click_edit(desk)
			desk.answers = { { text = "Games" }, { text = "-2" } }
			desk.choose({ _kind = "new" })
			helpers.assert_eq(saved(desk).Code, { type = "Games", score = -2 })
			helpers.assert_eq(Desk.category_pushes(desk)[1].Code.type, "Games")
		end)
	end)

	helpers.it("renames a category for every application that holds it", function()
		with_editor(function(_, desk)
			click_edit(desk)
			desk.answers = { { text = "Talk" } }
			desk.choose({ _kind = "rename" })
			helpers.assert_eq(labels(desk.choosers[2]), { "chat", GENERAL, "Work" })
			desk.choose({ text = "chat" })
			helpers.assert_eq(saved(desk).Mail.type, "Talk")
			helpers.assert_eq(saved(desk).Code.type, "Work")
			helpers.assert_eq(Desk.category_pushes(desk)[1].Mail.type, "Talk")
		end)
	end)

	for label, act in pairs({
		["a pick"] = function(dashboard, desk)
			desk.answers = { { text = "1" } }
			dashboard.prompt_category("Code", "Work", 1)
			desk.choose({ _kind = "pick", _value = "chat" })
		end,
		["a renaming"] = function(dashboard, desk)
			desk.answers = { { text = "Talk" } }
			dashboard.prompt_category("Code", "Work", 1)
			desk.choose({ _kind = "rename" })
			desk.choose({ text = "chat" })
		end,
	}) do
		helpers.it("refreshes the open dashboard after " .. label .. " made outside it", function()
			with_editor(function(dashboard, desk)
				desk.settle()
				act(dashboard, desk)
				helpers.assert_eq(#Desk.category_pushes(desk), 1)
			end)
		end)
		helpers.it("saves " .. label .. " with no dashboard open, telling no page", function()
			Desk.load(function(dashboard, desk)
				act(dashboard, desk)
				helpers.assert_eq(desk.category_writes, 1)
				helpers.assert_eq(#desk.evaluations, 0)
			end, { categories = TWO })
		end)
		helpers.it("tells the page nothing when " .. label .. " cannot be written", function()
			with_editor(function(dashboard, desk)
				desk.settle()
				act(dashboard, desk)
				helpers.assert_eq(desk.categories, TWO)
				helpers.assert_eq(#Desk.category_pushes(desk), 0)
				helpers.assert_true(Desk.logged(desk, "error", "did not commit"))
			end, { write_refused = true })
		end)
	end
end)

helpers.describe("apps category editor: refusals", function()
	helpers.it("warns about a score outside the range", function()
		with_editor(function(_, desk)
			click_edit(desk)
			desk.answers = { { text = "9" } }
			desk.choose({ _kind = "pick", _value = "chat" })
			helpers.assert_eq(#desk.alerts, 1)
			helpers.assert_eq(desk.category_writes, 0)
		end)
	end)

	helpers.it("refuses a category the store does not accept, and says why", function()
		with_editor(function(_, desk)
			click_edit(desk, { action = "edit", app = "" })
			desk.answers = { { text = "1" } }
			desk.choose({ _kind = "pick", _value = "chat" })
			helpers.assert_eq(desk.category_writes, 0)
			helpers.assert_true(Desk.logged(desk, "error", "App category refused: "))
		end)
	end)

	helpers.it("refuses to save when the configuration folder moves at the last moment", function()
		with_editor(function(_, desk)
			click_edit(desk)
			local reads = 0
			desk.answers = { { text = "1", during = function()
				desk.on_read = function() reads = reads + 1; desk.config_dir = "/virtual/moved/" end
			end } }
			desk.choose({ _kind = "pick", _value = "chat" })
			helpers.assert_eq(reads, 1)
			helpers.assert_eq(desk.category_writes, 0)
			helpers.assert_true(Desk.logged(desk, "error", "without an exact source snapshot"))
		end)
	end)

	helpers.it("abandons the edit when the dashboard closes while a prompt is up", function()
		for _, kind in ipairs({ "pick", "new", "rename" }) do
			with_editor(function(dashboard, desk)
				click_edit(desk)
				desk.answers = { { text = "Other", during = function() dashboard.close() end }, { text = "1" } }
				desk.choose({ _kind = kind, _value = "chat" })
				if kind == "rename" then desk.choose({ text = "chat" }) end
				helpers.assert_eq(desk.category_writes, 0)
				helpers.assert_eq(#desk.prompts, 1)
			end)
		end
	end)
end)

helpers.describe("apps category editor: choosing an application", function()
	--- Clicks "pick an application" and returns the discovery continuation.
	local function click_pick(desk)
		desk.settle()
		desk.send({ action = "pick" })
		desk.turn()
		return desk.discovery
	end

	helpers.it("opens the chosen application with its current category and score", function()
		with_editor(function(_, desk)
			click_pick(desk)({ { text = "Mail" } }, true)
			desk.choose({ text = "Mail" })
			helpers.assert_eq(desk.choosers[2].items[3].text, "chat  ✓")
			desk.choose({ _kind = "pick", _value = "chat" })
			helpers.assert_eq(desk.prompts[1].default, "0")
		end)
	end)

	helpers.it("opens an unclassified application under the general category", function()
		with_editor(function(_, desk)
			click_pick(desk)({ { text = "New" } }, true)
			desk.choose({ text = "New" })
			helpers.assert_eq(desk.choosers[2].items[4].text, GENERAL .. "  ✓")
		end)
	end)

	helpers.it("does nothing when the application list is dismissed", function()
		with_editor(function(_, desk)
			click_pick(desk)({ { text = "Mail" } }, true)
			desk.choose(nil)
			helpers.assert_eq(#desk.choosers, 1)
			helpers.assert_eq(#desk.logs.error, 0, table.concat(desk.logs.error, " | "))
		end)
	end)

	helpers.it("warns when no application is installed, but not after a failed scan", function()
		with_editor(function(_, desk)
			click_pick(desk)({}, false)
			helpers.assert_eq(#desk.alerts, 0)
			click_pick(desk)({}, true)
			helpers.assert_eq(desk.alerts[1].message, "metrics_apps.no_app_detected")
			helpers.assert_eq(#desk.choosers, 0)
		end)
	end)

	helpers.it("warns about an action it does not know", function()
		with_editor(function(_, desk)
			desk.settle()
			desk.send({ action = "erase" })
			desk.send("not a table")
			desk.send(nil)
			helpers.assert_eq(desk.logs.warn, { "Unknown bridge action received: erase." })
			helpers.assert_eq(desk.turn(), 0)
		end)
	end)
end)

helpers.describe("apps category editor: a chooser that fails", function()
	helpers.it("answers false when no chooser can be built", function()
		for _, factory in ipairs({ function() error("no chooser") end, function() return nil end,
			function() return false end }) do
			with_editor(function(dashboard, desk)
				helpers.assert_eq(dashboard.prompt_category("Code", "Work", 1), false)
				helpers.assert_true(Desk.logged(desk, "error", "construction failed"))
			end, { chooser_factory = factory })
		end
	end)

	helpers.it("deletes a chooser that cannot be shown", function()
		with_editor(function(dashboard, desk)
			helpers.assert_eq(dashboard.prompt_category("Code", "Work", 1), false)
			helpers.assert_eq(desk.choosers[1].deleted, 1)
			helpers.assert_eq(dashboard.close(), true)
			helpers.assert_eq(desk.choosers[1].deleted, 1, "the rolled-back chooser is forgotten")
		end, { chooser_show_raises = true })
	end)

	helpers.it("keeps a chooser it could neither show nor delete, and retries on close", function()
		with_editor(function(dashboard, desk)
			helpers.assert_eq(dashboard.prompt_category("Code", "Work", 1), false)
			helpers.assert_eq(dashboard.close(), false)
			desk.chooser_delete_refused = false
			helpers.assert_eq(dashboard.close(), true)
			helpers.assert_eq(desk.choosers[1].deleted, 1)
		end, { chooser_show_raises = true, chooser_delete_refused = true })
	end)

	helpers.it("forgets an answered chooser and deletes an unanswered one on close", function()
		with_editor(function(dashboard, desk)
			dashboard.prompt_category("Code", "Work", 1)
			dashboard.prompt_category("Mail", "chat", 0)
			desk.choose(nil, 1)
			helpers.assert_eq(dashboard.close(), true)
			helpers.assert_eq(desk.choosers[1].deleted, 0)
			helpers.assert_eq(desk.choosers[2].deleted, 1)
		end)
	end)

	helpers.it("survives a dismissal delivered while the chooser is still being built", function()
		local chooser = {}
		function chooser:placeholderText() return self end
		function chooser:choices() return self end
		function chooser:show() return self end
		with_editor(function(dashboard)
			helpers.assert_eq(dashboard.prompt_category("Code", "Work", 1), true)
		end, { chooser_factory = function(on_choice)
			on_choice(nil)
			return chooser
		end })
	end)
end)
