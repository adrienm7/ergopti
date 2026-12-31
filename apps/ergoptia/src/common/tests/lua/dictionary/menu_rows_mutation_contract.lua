--- common/tests/lua/dictionary/menu_rows_mutation_contract.lua

--- ==============================================================================
--- MODULE: Dictionary Menu Rows Contract (Shared)
--- DESCRIPTION:
--- The rows macOS and Linux draw for the dictionary group: the two switches,
--- the language list with its summary, the next-word models of the languages
--- written, and the row that turns the dictionary off in the application in
--- front. Every port is a recorder.
--- ==============================================================================

local helpers

local MenuRows = require("dictionary.engine.menu_rows")
local Fixture = require("tests.lua.dictionary.dictionary_fixture")

local LABELS = {
	["common.label_value"] = "{1} : {2}",
	["menu.hotstrings.typed_languages_none"] = "aucune",
	["menu.hotstrings.dictionary.languages"] = "Langues",
	["menu.hotstrings.dictionary.app_disable"] = "Désactiver dans {1} ici",
	["menu.hotstrings.dictionary.autocorrect"] = "Corriger",
	["menu.hotstrings.dictionary.completion"] = "Compléter",
	["menu.hotstrings.dictionary.next_word"] = "Mot suivant",
	["menu.hotstrings.dictionary.next_word_item"] = "{1}, {2} Mo",
}
local function t(key) return LABELS[key] or key end





-- ===============================
-- ===============================
-- ======= 1/ Toggled list =======
-- ===============================
-- ===============================


--- The toggled list.
local function toggled_cases()
	helpers.it("adds an absent value in sorted order", function()
		helpers.assert_eq(MenuRows.toggled({ "fr", "de" }, "en"), { "de", "en", "fr" })
		helpers.assert_eq(MenuRows.toggled({}, "en"), { "en" })
	end)

	helpers.it("removes every copy of a present value and sorts the rest", function()
		helpers.assert_eq(MenuRows.toggled({ "fr", "en", "de", "en" }, "en"), { "de", "fr" })
		helpers.assert_eq(MenuRows.toggled({ "en" }, "en"), {})
	end)

	helpers.it("leaves the given list as it was", function()
		local list = { "fr", "en" }
		MenuRows.toggled(list, "en")
		MenuRows.toggled(list, "de")
		helpers.assert_eq(list, { "fr", "en" })
	end)
end





-- ===========================
-- ===========================
-- ======= 2/ Switches =======
-- ===========================
-- ===========================


--- Switch options with a recording toggle over `state`.
local function switches(state, calls)
	return { t = t, paths = { autocorrect = "path.correct", completion = "path.complete" },
		checked = function(key) return state[key] end,
		toggle = function(key, value) calls[#calls + 1] = { key, value }; return "receipt " .. key end }
end

--- The two switches.
local function switch_cases()
	helpers.it("draws each switch with its current state and asks for the opposite", function()
		local state, calls = { autocorrect = true, completion = false }, {}
		local rows = MenuRows.feature_rows(switches(state, calls))
		local paths = {}
		for path in pairs(rows) do paths[#paths + 1] = path end
		table.sort(paths)
		helpers.assert_eq(paths, { "path.complete", "path.correct" })

		local correct, complete = rows["path.correct"](), rows["path.complete"]()
		helpers.assert_eq({ correct.label, correct.checked }, { "Corriger", true })
		helpers.assert_eq({ complete.label, complete.checked }, { "Compléter", false })
		helpers.assert_eq(calls, {}, "drawing changes nothing")
		helpers.assert_eq(correct.action(), "receipt autocorrect")
		helpers.assert_eq(complete.action(), "receipt completion")
		helpers.assert_eq(calls, { { "autocorrect", false }, { "completion", true } })
	end)

	helpers.it("reads a switch again each time its row is drawn", function()
		local state = { autocorrect = false }
		local rows = MenuRows.feature_rows(switches(state, {}))
		helpers.assert_eq(rows["path.correct"]().checked, false)
		state.autocorrect = true
		helpers.assert_eq(rows["path.correct"]().checked, true)
	end)

	helpers.it("draws a switch without a boolean state as unchecked", function()
		local calls = {}
		local rows = MenuRows.feature_rows(switches({ autocorrect = "yes" }, calls))
		local unknown, unset = rows["path.correct"](), rows["path.complete"]()
		helpers.assert_eq({ unknown.checked, unset.checked }, { false, false })
		unknown.action()
		helpers.assert_eq(calls, { { "autocorrect", true } })
	end)

	helpers.it("refuses switches with a missing or mistyped port", function()
		for _, port in ipairs({ "checked", "toggle" }) do
			for _, wrong in ipairs({ false, true, {} }) do
				local opts = switches({}, {})
				opts[port] = wrong or nil
				Fixture.raises(helpers, function() MenuRows.feature_rows(opts) end,
					"The dictionary switches need their checked and toggle ports.")
			end
		end
	end)

	helpers.it("names the switch without a setting path", function()
		for _, key in ipairs({ "autocorrect", "completion" }) do
			for _, wrong in ipairs({ false, {} }) do
				local opts = switches({}, {})
				opts.paths[key] = wrong or nil
				Fixture.raises(helpers, function() MenuRows.feature_rows(opts) end,
					"The dictionary switch " .. key .. " has no setting path.")
			end
		end
	end)
end





-- ================================
-- ================================
-- ======= 3/ Language list =======
-- ================================
-- ================================


--- List options with recording writers.
local function list(calls, overrides)
	local opts = { t = t, available = { "de", "en", "fr" }, languages = { "fr", "de" }, disabled_apps = {},
		label = function(code) return "[" .. code .. "]" end,
		name = function(code) return code:upper() end,
		set_languages = function(value) calls[#calls + 1] = { "languages", value }; return "languages saved" end,
		set_disabled_apps = function(value) calls[#calls + 1] = { "apps", value }; return "apps saved" end,
		next_word = {}, model_bytes = function() return nil end,
		set_next_word = function(value) calls[#calls + 1] = { "models", value }; return "models saved" end }
	for key, value in pairs(overrides or {}) do opts[key] = value end
	return opts
end

--- The language list and the application row.
local function list_cases()
	helpers.it("lists the dictionaries and names the selected ones", function()
		local calls = {}
		local rows = MenuRows.rows(list(calls))
		helpers.assert_eq(#rows, 1, "without an application there is one row")
		helpers.assert_eq(rows[1].label, "Langues : DE, FR")
		local shown = {}
		for index, item in ipairs(rows[1].items) do shown[index] = { item.label, item.checked } end
		helpers.assert_eq(shown, { { "[de]", true }, { "[en]", false }, { "[fr]", true } })
		helpers.assert_eq(calls, {}, "drawing changes nothing")
		helpers.assert_eq(rows[1].items[2].action(), "languages saved")
		helpers.assert_eq(rows[1].items[3].action(), "languages saved")
		helpers.assert_eq(calls, { { "languages", { "de", "en", "fr" } }, { "languages", { "de" } } })
	end)

	helpers.it("summarises one language and none", function()
		helpers.assert_eq(MenuRows.rows(list({}, { languages = { "en" } }))[1].label, "Langues : EN")
		helpers.assert_eq(MenuRows.rows(list({}, { languages = {} }))[1].label, "Langues : aucune")
	end)

	helpers.it("offers to turn the dictionary off in the application in front", function()
		local calls = {}
		local rows = MenuRows.rows(list(calls, { app = "org.editor", app_name = "100% {1} %1", disabled_apps = { "vim" } }))
		helpers.assert_eq(#rows, 2)
		helpers.assert_eq({ rows[2].label, rows[2].checked }, { "Désactiver dans 100% {1} %1 ici", false })
		helpers.assert_eq(rows[2].action(), "apps saved")
		helpers.assert_eq(calls, { { "apps", { "org.editor", "vim" } } })
	end)

	helpers.it("checks the row of a disabled application and turns it back on", function()
		local calls = {}
		local rows = MenuRows.rows(list(calls, { app = "vim", disabled_apps = { "vim", "emacs" } }))
		helpers.assert_eq({ rows[2].label, rows[2].checked }, { "Désactiver dans vim ici", true },
			"an application without a name is shown by its identity")
		rows[2].action()
		helpers.assert_eq(calls, { { "apps", { "emacs" } } })
	end)

	helpers.it("refuses a list with a missing or mistyped writer", function()
		for _, port in ipairs({ "set_languages", "set_disabled_apps" }) do
			for _, wrong in ipairs({ false, true, {} }) do
				local opts = list({})
				opts[port] = wrong or nil
				Fixture.raises(helpers, function() MenuRows.rows(opts) end,
					"The dictionary rows need their " .. port .. " port.")
			end
		end
	end)
end

--- The sizes of the next-word models a release publishes, by language.
local MODELS = { de = 1969744, fr = 2400001, en = 400000 }

--- The next-word models: a check for each language written that has one, its size said.
local function model_cases()
	helpers.it("lists the next-word model of each language written that has one, with its size", function()
		local calls = {}
		local rows = MenuRows.model_rows(list(calls, { next_word = { "fr" },
			model_bytes = function(code) return MODELS[code] end }))
		helpers.assert_eq(#rows, 1, "one row, its checks beneath it")
		helpers.assert_eq(rows[1].label, "Mot suivant : FR")
		local shown = {}
		for index, item in ipairs(rows[1].items) do shown[index] = { item.label, item.checked } end
		helpers.assert_eq(shown, { { "[de], 2 Mo", false }, { "[fr], 3 Mo", true } },
			"the languages written, in order, each rounded up: English is not written")
		helpers.assert_eq(calls, {}, "drawing downloads nothing")
		helpers.assert_eq(rows[1].items[1].action(), "models saved")
		helpers.assert_eq(rows[1].items[2].action(), "models saved")
		helpers.assert_eq(calls, { { "models", { "de", "fr" } }, { "models", {} } })
		helpers.assert_eq(#MenuRows.rows(list({}, { app = "vim" })), 2,
			"the language list draws the languages and the application only")
	end)

	helpers.it("says no model kept, and draws no row without a model to offer", function()
		local sized = function(code) return MODELS[code] end
		helpers.assert_eq(MenuRows.model_rows(list({}, { model_bytes = sized }))[1].label, "Mot suivant : aucune")
		helpers.assert_eq(MenuRows.model_rows(list({}, { languages = { "en" }, model_bytes = function() return nil end })),
			{})
		helpers.assert_eq(MenuRows.model_rows(list({}, { model_bytes = function() return 1 end }))[1].items[1].label,
			"[de], 1 Mo", "a small file never reads as none")
	end)

	helpers.it("refuses the models without their writer, their sizes or the models kept", function()
		for _, port in ipairs({ "set_next_word", "model_bytes" }) do
			for _, wrong in ipairs({ false, true, {} }) do
				local opts = list({})
				opts[port] = wrong or nil
				Fixture.raises(helpers, function() MenuRows.model_rows(opts) end,
					"The next-word rows need their " .. port .. " port.")
			end
		end
		local opts = list({})
		opts.next_word = nil
		Fixture.raises(helpers, function() MenuRows.model_rows(opts) end,
			"The next-word rows need the next-word models kept.")
	end)
end

--- Registers the vectors in a driver suite.
--- @param driver table Driver test API.
return function(driver)
	helpers = driver
	toggled_cases()
	switch_cases()
	list_cases()
	model_cases()
end
