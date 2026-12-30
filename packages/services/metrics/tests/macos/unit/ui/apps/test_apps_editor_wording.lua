--- tests/unit/metrics/ui/apps/test_apps_editor_wording.lua

--- ==============================================================================
--- MODULE: Apps Dashboard, What The Editor Says
--- DESCRIPTION:
--- The words of every list and prompt the user meets while classifying an
--- application. Each question has to name the application or the category it is
--- about: several can be waiting, and a blank prompt cannot be answered.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.metrics.ui.apps_desk")

local TWO = '{"Code":{"score":1,"type":"Work"},"Mail":{"score":0,"type":"Chat"}}'

--- Opens the desk with translations that show which text was asked, and for whom.
local function with_words(scenario, spec)
	spec = spec or {}
	spec.categories = TWO
	Desk.open(function(dashboard, desk)
		local i18n = require("core.i18n.engine.i18n")
		local get = i18n.get
		i18n.get = function(key)
			local name = key:gsub("^metrics_apps%.", "")
			if name:find("prompt$") or name == "chooser_placeholder" then return name .. " <%s>" end
			return name
		end
		local asked = {}
		local dialogs = package.loaded["core.ui.engine.dialog_util"]
		local prompt = dialogs.text_prompt
		dialogs.text_prompt = function(...)
			asked[#asked + 1] = { ... }
			return prompt(...)
		end
		local ok, err = xpcall(scenario, debug.traceback, dashboard, desk, asked)
		i18n.get = get
		if not ok then error(err, 0) end
	end, spec)
end

helpers.describe("apps dashboard: the list of categories", function()
	helpers.it("names the application and explains every row", function()
		with_words(function(dashboard, desk)
			helpers.assert_eq(dashboard.prompt_category("Code", "Work", 1), true)
			local list = desk.choosers[1]
			helpers.assert_eq(list.placeholder, "chooser_placeholder <Code>")
			helpers.assert_eq(list.items, {
				{ text = "new_category_item", subText = "new_category_create_subtext", _kind = "new" },
				{ text = "rename_item", subText = "rename_subtext", _kind = "rename" },
				{ text = "Chat", subText = "use_category_subtext", _kind = "pick", _value = "Chat" },
				{ text = "general_category", subText = "use_category_subtext", _kind = "pick", _value = "general_category" },
				{ text = "Work  ✓", subText = "use_category_subtext", _kind = "pick", _value = "Work" },
			})
		end)
	end)

	helpers.it("explains every category that can be renamed", function()
		with_words(function(dashboard, desk)
			dashboard.prompt_category("Code", "Work", 1)
			desk.choose({ _kind = "rename" })
			helpers.assert_eq(desk.choosers[2].placeholder, "rename_chooser_placeholder")
			helpers.assert_eq(desk.choosers[2].items, {
				{ text = "Chat", subText = "rename_title" },
				{ text = "general_category", subText = "rename_title" },
				{ text = "Work", subText = "rename_title" },
			})
		end)
	end)
end)

helpers.describe("apps dashboard: the questions of the editor", function()
	for _, case in ipairs({
		{ name = "the score", choose = { _kind = "pick", _value = "Chat" },
			asked = { "score_title", "score_prompt <Code>", "1", "button.ok", "common.cancel" } },
		{ name = "a new category", choose = { _kind = "new" },
			asked = { "new_category_title", "new_category_prompt <Code>", "", "button.ok", "common.cancel" } },
		{ name = "a new name", choose = { _kind = "rename" }, second = { text = "Chat" },
			asked = { "rename_title", "rename_prompt <Chat>", "Chat", "button.ok", "common.cancel" } },
	}) do
		helpers.it("ask for " .. case.name .. " of the right one", function()
			with_words(function(dashboard, desk, asked)
				dashboard.prompt_category("Code", "Work", 1)
				desk.choose(case.choose)
				if case.second then desk.choose(case.second) end
				helpers.assert_eq(asked, { case.asked })
			end)
		end)
	end

	helpers.it("propose zero to an application without a score", function()
		with_words(function(dashboard, desk, asked)
			dashboard.prompt_category("New", "Work")
			desk.choose({ _kind = "pick", _value = "Chat" })
			helpers.assert_eq(asked[1][3], "0")
		end)
	end)

	helpers.it("explain a refused score, which the log keeps", function()
		with_words(function(dashboard, desk)
			desk.answers = { { text = "9" } }
			dashboard.prompt_category("Code", "Work", 1)
			desk.choose({ _kind = "pick", _value = "Chat" })
			helpers.assert_eq(desk.alerts[1].title, "dialog.value_check.title")
			helpers.assert_eq(desk.logs.warn, { "Typed score '9' for 'Code' refused." })
		end)
	end)
end)

helpers.describe("apps dashboard: the list of applications", function()
	local function open_picker(desk)
		desk.settle()
		desk.send({ action = "pick" })
		desk.turn()
	end

	helpers.it("can be searched by the path of the application as well", function()
		with_words(function(_, desk)
			open_picker(desk)
			local new, by_path = hs.chooser.new, nil
			hs.chooser.new = function(...)
				local chooser = new(...)
				chooser.searchSubText = function(_, value) by_path = value end
				return chooser
			end
			local apps = { { text = "Mail", subText = "/Applications/Mail.app" } }
			desk.discovery(apps, true)
			helpers.assert_eq(desk.choosers[1].placeholder, "pick_app_placeholder")
			helpers.assert_eq(desk.choosers[1].items, apps)
			helpers.assert_eq(by_path, true)
		end)
	end)

	helpers.it("warns when no application was found", function()
		with_words(function(_, desk)
			open_picker(desk)
			desk.discovery({}, true)
			helpers.assert_eq(desk.alerts, { { title = "common.warning", message = "no_app_detected" } })
		end)
	end)

	helpers.it("proposes the score an application already has, and zero to a new one", function()
		for name, score in pairs({ Code = "1", Fresh = "0" }) do
			with_words(function(_, desk)
				open_picker(desk)
				desk.discovery({ { text = name } }, true)
				desk.choose({ text = name })
				desk.choose({ _kind = "pick", _value = "Chat" })
				helpers.assert_eq(desk.prompts[1].default, score, name)
			end)
		end
	end)

	helpers.it("is named in the log when it cannot be loaded", function()
		with_words(function(_, desk)
			package.loaded["apps.engine.picker"] = nil
			local preload = package.preload["apps.engine.picker"]
			package.preload["apps.engine.picker"] = function() error("damaged") end
			open_picker(desk)
			package.preload["apps.engine.picker"] = preload
			helpers.assert_eq(desk.logs.error, { "lib.app_picker module unavailable." })
		end)
	end)
end)
