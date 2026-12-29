--- _shared/tests/lua/dictionary/menu_rows_mutation_contract.lua

--- ==============================================================================
--- MODULE: Dictionary Menu Rows Contract (Shared)
--- DESCRIPTION:
--- The rows macOS and Linux draw for the dictionary group: the switches,
--- the language list with its summary, and the row that turns the dictionary
--- off in the application in front. Every port is a recorder.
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
	["menu.hotstrings.dictionary.learn"] = "Apprendre",
	["menu.hotstrings.dictionary.words_coming"] = "En route : {1}",
	["menu.hotstrings.dictionary.words_missing"] = "Sans mots : {1}",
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
	return { t = t, paths = { autocorrect = "path.correct", completion = "path.complete", learn = "path.learn" },
		checked = function(key) return state[key] end,
		toggle = function(key, value) calls[#calls + 1] = { key, value }; return "receipt " .. key end }
end

--- The switches.
local function switch_cases()
	helpers.it("draws each switch with its current state and asks for the opposite", function()
		local state, calls = { autocorrect = true, completion = false, learn = true }, {}
		local rows = MenuRows.feature_rows(switches(state, calls))
		local paths = {}
		for path in pairs(rows) do paths[#paths + 1] = path end
		table.sort(paths)
		helpers.assert_eq(paths, { "path.complete", "path.correct", "path.learn" })

		local correct, complete, learn = rows["path.correct"](), rows["path.complete"](), rows["path.learn"]()
		helpers.assert_eq({ correct.label, correct.checked }, { "Corriger", true })
		helpers.assert_eq({ complete.label, complete.checked }, { "Compléter", false })
		helpers.assert_eq({ learn.label, learn.checked }, { "Apprendre", true })
		helpers.assert_eq(calls, {}, "drawing changes nothing")
		helpers.assert_eq(correct.action(), "receipt autocorrect")
		helpers.assert_eq(complete.action(), "receipt completion")
		helpers.assert_eq(learn.action(), "receipt learn")
		helpers.assert_eq(calls, { { "autocorrect", false }, { "completion", true }, { "learn", false } })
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
		for _, key in ipairs({ "autocorrect", "completion", "learn" }) do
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
		waiting = { coming = {}, missing = {} },
		label = function(code) return "[" .. code .. "]" end,
		name = function(code) return code:upper() end,
		set_languages = function(value) calls[#calls + 1] = { "languages", value }; return "languages saved" end,
		set_disabled_apps = function(value) calls[#calls + 1] = { "apps", value }; return "apps saved" end }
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

	helpers.it("says, before the application, which languages wait for their words", function()
		local rows = MenuRows.rows(list({}, { waiting = { coming = { "fr", "de" }, missing = { "sv" } }, app = "app" }))
		helpers.assert_eq(#rows, 4)
		helpers.assert_eq(rows[2], { label = "En route : FR, DE", disabled = true })
		helpers.assert_eq(rows[3], { label = "Sans mots : SV", disabled = true })
		rows = MenuRows.rows(list({}, { waiting = { coming = {}, missing = { "sv" } } }))
		helpers.assert_eq({ #rows, rows[2].label }, { 2, "Sans mots : SV" })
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
					"The dictionary rows need their set_languages and set_disabled_apps ports.")
			end
		end
	end)
end

--- Registers the vectors in a driver suite.
--- @param driver table Driver test API.
return function(driver)
	helpers = driver
	toggled_cases()
	switch_cases()
	list_cases()
end
