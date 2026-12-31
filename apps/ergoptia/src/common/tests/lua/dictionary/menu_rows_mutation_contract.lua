--- common/tests/lua/dictionary/menu_rows_mutation_contract.lua

--- ==============================================================================
--- MODULE: Dictionary Menu Rows Contract (Shared)
--- DESCRIPTION:
--- The rows macOS and Linux draw for the dictionary group: the switches
--- and the choices, the language list with its summary, the next-word models
--- of the languages written, and the row that turns the dictionary off in the
--- application in front. Every port is a recorder.
--- ==============================================================================

local helpers

local MenuRows = require("dictionary.engine.menu_rows")
local Fixture = require("tests.lua.dictionary.dictionary_fixture")

local LABELS = {
	["common.label_value"] = "{1} : {2}",
	["menu.hotstrings.dictionary.languages_none"] = "aucune",
	["menu.hotstrings.dictionary.languages_system"] = "De l’ordinateur : {1}",
	["menu.hotstrings.dictionary.languages"] = "Langues",
	["menu.hotstrings.dictionary.app_disable"] = "Désactiver dans {1} ici",
	["menu.hotstrings.dictionary.correct_send"] = "Avant l’envoi",
	["menu.hotstrings.dictionary.completion"] = "Compléter",
	["menu.hotstrings.dictionary.learn"] = "Apprendre",
	["menu.hotstrings.dictionary.words_coming"] = "En route : {1}",
	["menu.hotstrings.dictionary.words_failed"] = "Pas reçus : {1}",
	["menu.hotstrings.dictionary.words_missing"] = "Sans mots : {1}",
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
-- === 2/ Switches, choices ==
-- ===========================
-- ===========================


-- Every switch of the group under a path of its own, so a row hung on another's shows.
local PATHS = {}
for _, name in ipairs(MenuRows.SWITCHES) do PATHS[name] = "path." .. name end

--- Options over `values`, whose writer is recorded.
local function options(values, calls)
	local paths = {}
	for name, path in pairs(PATHS) do paths[name] = path end
	return { t = t, paths = paths, value = function(name) return values[name] end,
		set = function(name, value) calls[#calls + 1] = { name, value }; return "receipt " .. name end }
end

--- The renderer's context filled from those options.
local function filled(values, calls)
	local ctx = { feature_rows = {}, commands = {}, state_getters = {} }
	MenuRows.build(ctx, options(values, calls))
	return ctx
end

--- The keys of a table, sorted.
local function keys(map)
	local names = {}
	for name in pairs(map) do names[#names + 1] = name end
	table.sort(names)
	return names
end

--- The switches and the choices.
local function switch_cases()
	helpers.it("draws each switch with its current value and asks for the opposite", function()
		local values, calls = { correct_send = true, completion = false, learn = true }, {}
		local ctx = filled(values, calls)
		helpers.assert_eq(keys(ctx.feature_rows), { "path.completion", "path.correct_send", "path.grammar",
			"path.learn", "path.learn_next", "path.words_mild" })
		local send, complete = ctx.feature_rows["path.correct_send"](), ctx.feature_rows["path.completion"]()
		local learn = ctx.feature_rows["path.learn"]()
		helpers.assert_eq({ send.label, send.checked }, { "Avant l’envoi", true })
		helpers.assert_eq({ complete.label, complete.checked }, { "Compléter", false })
		helpers.assert_eq({ learn.label, learn.checked }, { "Apprendre", true })
		helpers.assert_eq(calls, {}, "drawing changes nothing")
		helpers.assert_eq(send.action(), "receipt correct_send")
		helpers.assert_eq(complete.action(), "receipt completion")
		helpers.assert_eq(learn.action(), "receipt learn")
		helpers.assert_eq(calls, { { "correct_send", false }, { "completion", true }, { "learn", false } })
		values.completion = true
		helpers.assert_eq(ctx.feature_rows["path.completion"]().checked, true, "a row reads the value when it is drawn")
	end)

	helpers.it("draws a switch without a boolean value as unchecked", function()
		local calls = {}
		local ctx = filled({ grammar = "yes" }, calls)
		local unknown, unset = ctx.feature_rows["path.grammar"](), ctx.feature_rows["path.learn_next"]()
		helpers.assert_eq({ unknown.checked, unset.checked }, { false, false })
		unknown.action()
		helpers.assert_eq(calls, { { "grammar", true } })
	end)

	helpers.it("gives each choice its value in force and saves the one picked", function()
		local values, calls = { correct = "auto", words_bold = "normal", learn_times = 2 }, {}
		local ctx = filled(values, calls)
		helpers.assert_eq(keys(ctx.commands), { "dictionary_correct", "dictionary_learn_times", "dictionary_words_bold" })
		helpers.assert_eq(keys(ctx.state_getters), { "hotstrings.dictionary.correct",
			"hotstrings.dictionary.learn_times", "hotstrings.dictionary.words_bold" })
		helpers.assert_eq(ctx.state_getters["hotstrings.dictionary.correct"](), "auto")
		helpers.assert_eq(ctx.state_getters["hotstrings.dictionary.learn_times"](), 2)
		values.correct = "offer"
		helpers.assert_eq(ctx.state_getters["hotstrings.dictionary.correct"](), "offer")
		helpers.assert_eq(ctx.commands["dictionary_correct"]("off"), "receipt correct")
		helpers.assert_eq(ctx.commands["dictionary_learn_times"](5), "receipt learn_times")
		helpers.assert_eq(calls, { { "correct", "off" }, { "learn_times", 5 } })
	end)

	helpers.it("keeps what the renderer already knows", function()
		local own = function() return "own" end
		local ctx = { feature_rows = { other = own }, commands = { other = own }, state_getters = { other = own } }
		MenuRows.build(ctx, options({}, {}))
		for _, field in ipairs({ "feature_rows", "commands", "state_getters" }) do
			helpers.assert_true(rawequal(ctx[field].other, own), field)
		end
	end)

	helpers.it("refuses rows with a missing or mistyped port", function()
		for _, port in ipairs({ "value", "set" }) do
			for _, wrong in ipairs({ false, true, {} }) do
				local opts = options({}, {})
				opts[port] = wrong or nil
				Fixture.raises(helpers, function()
					MenuRows.build({ feature_rows = {}, commands = {}, state_getters = {} }, opts)
				end, "The dictionary rows need their value and set ports.")
			end
		end
	end)

	helpers.it("names the switch without a path", function()
		for name in pairs(PATHS) do
			for _, wrong in ipairs({ false, {} }) do
				local opts = options({}, {})
				opts.paths[name] = wrong or nil
				Fixture.raises(helpers, function()
					MenuRows.build({ feature_rows = {}, commands = {}, state_getters = {} }, opts)
				end, "The dictionary setting " .. name .. " has no path.")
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
	local opts = { t = t, available = { "de", "en", "fr" }, languages = { "fr", "de" }, locales = { "en_US.UTF-8" },
		disabled_apps = {},
		waiting = { coming = {}, failed = {}, missing = {} },
		label = function(code) return "[" .. code .. "]" end,
		name = function(code) return code:upper() end,
		set_languages = function(value) calls[#calls + 1] = { "languages", value }; return "languages saved" end,
		set_disabled_apps = function(value) calls[#calls + 1] = { "apps", value }; return "apps saved" end,
		next_word = {}, model_bytes = function() return nil end, model_present = function() return false end,
		set_next_word = function(value) calls[#calls + 1] = { "models", value }; return "models saved" end }
	for key, value in pairs(overrides or {}) do opts[key] = value end
	return opts
end

--- The languages that wait for their words, and why.
local function waiting_cases()
	helpers.it("says, before the application, which languages wait for their words", function()
		local rows = MenuRows.rows(list({}, { waiting = { coming = { "fr", "de" }, failed = { "en" }, missing = { "sv" } }, app = "app" }))
		helpers.assert_eq(#rows, 5)
		helpers.assert_eq(rows[2], { label = "En route : FR, DE", disabled = true })
		helpers.assert_eq(rows[3], { label = "Pas reçus : EN", disabled = true })
		helpers.assert_eq(rows[4], { label = "Sans mots : SV", disabled = true })
		rows = MenuRows.rows(list({}, { waiting = { coming = {}, failed = {}, missing = { "sv" } } }))
		helpers.assert_eq({ #rows, rows[2].label }, { 2, "Sans mots : SV" })
	end)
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
		helpers.assert_eq(shown, { { "De l’ordinateur : EN", false }, { "[de]", true }, { "[en]", false }, { "[fr]", true } })
		helpers.assert_eq(calls, {}, "drawing changes nothing")
		helpers.assert_eq(rows[1].items[3].action(), "languages saved")
		helpers.assert_eq(rows[1].items[4].action(), "languages saved")
		helpers.assert_eq(calls, { { "languages", { "de", "en", "fr" } }, { "languages", { "de" } } })
	end)

	helpers.it("follows the languages of the computer until the user chooses", function()
		local calls = {}
		local items = MenuRows.rows(list(calls, { languages = { "system" }, locales = { "fr-FR", "sv-SE", "en-US" } }))[1].items
		helpers.assert_eq({ items[1].label, items[1].checked }, { "De l’ordinateur : EN, FR", true })
		helpers.assert_eq({ items[2].checked, items[3].checked, items[4].checked }, { false, true, true })
		items[3].action()
		items[2].action()
		items[1].action()
		helpers.assert_eq(calls, { { "languages", { "fr" } }, { "languages", { "de", "en", "fr" } }, { "languages", { "en", "fr" } } },
			"each keeps the languages in force and changes one, or none")
		calls = {}
		MenuRows.rows(list(calls))[1].items[1].action()
		helpers.assert_eq(calls, { { "languages", { "system" } } }, "a choice is given up for the computer's")
	end)

	helpers.it("names the languages in force in the summary, whoever chose them", function()
		local row = MenuRows.rows(list({}, { languages = { "system" }, locales = { "de_DE.UTF-8" } }))[1]
		helpers.assert_eq(row.label, "Langues : DE")
		row = MenuRows.rows(list({}, { languages = { "system" }, locales = { "sv_SE.UTF-8" } }))[1]
		helpers.assert_eq({ row.label, row.items[1].label, row.items[1].checked }, { "Langues : aucune", "De l’ordinateur : aucune", true })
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

	helpers.it("names the language alone once its model is on the device, its size before", function()
		local rows = MenuRows.model_rows(list({}, { next_word = { "fr" }, model_bytes = function(code) return MODELS[code] end,
			model_present = function(code) return code == "fr" end }))
		helpers.assert_eq({ rows[1].items[1].label, rows[1].items[2].label }, { "[de], 2 Mo", "[fr]" },
			"nothing is left to download for French")
	end)

	helpers.it("offers the models of the languages of the computer while the setting follows it", function()
		local rows = MenuRows.model_rows(list({}, { languages = { "system" }, locales = { "fr-FR", "sv-SE" },
			model_bytes = function(code) return MODELS[code] end }))
		helpers.assert_eq(#rows, 1, "French is written, as the language list says")
		helpers.assert_eq(rows[1].items[1].label, "[fr], 3 Mo")
		helpers.assert_eq(#rows[1].items, 1, "German is not written: only the computer's languages are")
	end)

	helpers.it("refuses the models without their writer, their sizes or the models kept", function()
		for _, port in ipairs({ "set_next_word", "model_bytes", "model_present" }) do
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
	waiting_cases()
end
