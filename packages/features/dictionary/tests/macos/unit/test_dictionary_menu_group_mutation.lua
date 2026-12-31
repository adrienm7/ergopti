--- tests/unit/dictionary/test_dictionary_menu_group_mutation.lua

--- ==============================================================================
--- MODULE: Dictionary Menu Rows (macOS) — Exact Rows And Writes
--- DESCRIPTION:
--- The « Dictionnaire » group over the real shared rows and the real locale
--- table: what each row shows, and what a click does — save, publish every
--- setting, redraw — with a refused save undone and a refused publication said.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.lua.dictionary.recorder")

local ROWS = "dictionary.menu_rows"
local SEND, COMPLETION = "hotstrings.dictionary.correct_send", "hotstrings.dictionary.completion"
local CORRECT, LEARN = "hotstrings.dictionary.correct", "hotstrings.dictionary.learn"
-- The real names of the settings: the rows and the publication are built from them.
local Layer = require("dictionary.engine.dictionary_layer")

-- Loaded now with the runner's own logger, so no dependency keeps a case's.
require(ROWS)





-- ========================
-- ========================
-- ======= 1/ World =======
-- ========================
-- ========================

local TEXTS = {
	["menu.hotstrings.dictionary.languages_system"] = "Computer = {1}",
	["common.label_value"] = "{1} = {2}",
	["menu.hotstrings.dictionary.languages"] = "Languages",
	["menu.hotstrings.dictionary.app_disable"] = "Off in {1}",
	["menu.hotstrings.dictionary.next_word"] = "Next word",
	["menu.hotstrings.dictionary.next_word_item"] = "{1}, {2} MB",
}

--- Loads the rows over a layer, an application in front and a menu context.
--- @param body function body(Rows, world)
local function with_rows(body)
	local logger, lines = Recorder.logger()
	local world = {
		lines = lines, events = {}, saves = true, applies = true,
		settings = { correct = "auto", correct_send = true, completion = false, learn = true, languages = { "fr" },
			disabled_apps = { "com.example.Mail" }, next_word = { "fr" } },
		waiting = { coming = {}, failed = {}, missing = {} }, stored_models = {},
		front = { pid = 42, bundle_id = "com.example.Notes" }, front_name = "Notes",
	}
	world.ctx = {
		state = { dictionary_correct = "auto", dictionary_correct_send = true, dictionary_completion = false,
			dictionary_learn = true, dictionary_languages = { "fr" }, dictionary_disabled_apps = { "com.example.Mail" },
			dictionary_next_word = { "fr" }, other = "untouched" },
		save_prefs = function()
			local saved = {}
			for key, value in pairs(world.ctx.state) do saved[key] = value end
			world.events[#world.events + 1] = { "save", saved }
			return world.saves
		end,
		keymap = { set_dictionary_settings = function(settings)
			world.events[#world.events + 1] = { "publish", settings }
			return world.applies
		end },
		updateMenu = function() world.events[#world.events + 1] = { "redraw" } end,
	}
	-- What the shared renderer receives, as M.group hands it over.
	world.drawn = function(Rows)
		local drawn
		Rows.group(world.ctx, { build = function(...) drawn = select(5, ...); return {} end,
			native_child_rows = function() return {} end })
		return drawn
	end
	Recorder.with_modules({
		[ROWS] = false,
		["core.logger.engine.logger"] = logger,
		["core.i18n.engine.i18n"] = { get = function(key) return TEXTS[key] or key end,
			system_locales = function() return { "fr-FR" } end },
		["dictionary.engine.dictionary_layer"] = {
			SETTING = Layer.SETTING, field = Layer.field, of_state = Layer.of_state,
			settings = function() return world.settings end,
			available_languages = function() return { "en", "fr" } end,
			model_sizes = function() return { fr = 1969744 } end,
		},
		["dictionary.engine.word_owner"] = { waiting = function() return world.waiting end,
			model_stored = function(code) return world.stored_models[code] == true end },
		["platform.focus.window_info"] = {
			frontmost_application = function() return world.front end,
			frontmost_application_name = function() return world.front_name end,
		},
	}, function() body(require(ROWS), world) end)
end

--- What each row shows, without its actions.
local function shown(rows)
	local texts = {}
	for index, row in ipairs(rows) do
		texts[index] = { label = row.label, checked = row.checked, items = row.items and shown(row.items) or nil }
	end
	return texts
end





-- =======================
-- =======================
-- ======= 2/ Rows =======
-- =======================
-- =======================

local function register_shown_row_cases()
	helpers.it("shows the switches and the choices with the layer's settings", function()
		with_rows(function(Rows, world)
			local drawn = world.drawn(Rows)
			local rows = drawn.feature_rows
			helpers.assert_eq(shown({ rows[SEND](), rows[COMPLETION](), rows[LEARN]() }), {
				{ label = "menu.hotstrings.dictionary.correct_send", checked = true },
				{ label = "menu.hotstrings.dictionary.completion", checked = false },
				{ label = "menu.hotstrings.dictionary.learn", checked = true },
			})
			helpers.assert_eq(drawn.state_getters[CORRECT](), "auto")
			world.settings = { correct = "offer", correct_send = false, completion = true }
			helpers.assert_eq(rows[SEND]().checked, false, "a row reads the state when it is drawn")
			helpers.assert_eq(rows[COMPLETION]().checked, true)
			helpers.assert_eq(drawn.state_getters[CORRECT](), "offer")
		end)
	end)

	helpers.it("shows the languages by name and flag, the application in front and the models", function()
		with_rows(function(Rows, world)
			world.settings.languages = { "en", "fr" }
			local names = {}
			for _, row in ipairs(require("_generated.locale_table")) do names[row.code] = row end
			local languages = { label = "Languages = " .. names.en.name .. ", " .. names.fr.name, items = {
				{ label = "Computer = " .. names.fr.name, checked = false },
				{ label = names.en.flag .. " " .. names.en.name, checked = true },
				{ label = names.fr.flag .. " " .. names.fr.name, checked = true },
			} }
			local models = { label = "Next word = " .. names.fr.name, items = {
				{ label = names.fr.flag .. " " .. names.fr.name .. ", 2 MB", checked = true },
			} }
			helpers.assert_eq(shown(Rows.languages(world.ctx)),
				{ languages, { label = "Off in Notes", checked = false } })
			helpers.assert_eq(shown(Rows.next_word(world.ctx)), { models }, "English has no model")
			world.stored_models.fr = true
			models.items[1].label = names.fr.flag .. " " .. names.fr.name
			helpers.assert_eq(shown(Rows.next_word(world.ctx)), { models }, "nothing left to download")
			world.front, world.front_name = { pid = 43, bundle_id = "com.example.Mail" }, nil
			helpers.assert_eq(shown(Rows.languages(world.ctx))[2], { label = "Off in com.example.Mail", checked = true },
				"an unnamed application shows its identifier")
			world.front, world.front_name = nil, "Stale"
			helpers.assert_eq(shown(Rows.languages(world.ctx)), { languages }, "no application, no row for it")
		end)
	end)

	helpers.it("shows the languages whose words still come", function()
		with_rows(function(Rows, world)
			world.waiting = { coming = { "fr" }, failed = {}, missing = {} }
			local row = Rows.languages(world.ctx)[2]
			helpers.assert_eq(row, { label = "menu.hotstrings.dictionary.words_coming", disabled = true })
		end)
	end)
end

local function register_saved_row_cases()
	helpers.it("saves a switch or a choice, publishes every setting and redraws", function()
		local function press(path) return function(drawn) return drawn.feature_rows[path]().action() end end
		for _, case in ipairs({ { press(SEND), "correct_send", false }, { press(COMPLETION), "completion", true }, { press(LEARN), "learn", false },
			{ function(drawn) return drawn.commands["dictionary_correct"]("off") end, "correct", "off" } }) do
			with_rows(function(Rows, world)
				helpers.assert_eq(case[1](world.drawn(Rows)), true)
				local state = { dictionary_correct = "auto", dictionary_correct_send = true, dictionary_completion = false,
					dictionary_learn = true, dictionary_languages = { "fr" }, dictionary_disabled_apps = { "com.example.Mail" },
					dictionary_next_word = { "fr" }, other = "untouched" }
				state["dictionary_" .. case[2]] = case[3]
				helpers.assert_eq(world.ctx.state, state)
				helpers.assert_eq(world.events, { { "save", state }, { "publish", {
					correct = state.dictionary_correct, correct_send = state.dictionary_correct_send,
					completion = state.dictionary_completion, learn = state.dictionary_learn,
					languages = { "fr" }, disabled_apps = { "com.example.Mail" }, next_word = { "fr" },
				} }, { "redraw" } })
				helpers.assert_eq(world.lines, { "info dictionary.menu_rows hotstrings.dictionary." .. case[2] .. " updated." })
			end)
		end
	end)

	helpers.it("saves a language and an application under their own settings", function()
		with_rows(function(Rows, world)
			local rows = Rows.languages(world.ctx)
			helpers.assert_eq(rows[1].items[2].action(), true)
			helpers.assert_eq(world.ctx.state.dictionary_languages, { "en", "fr" })
			helpers.assert_eq(rows[2].action(), true)
			helpers.assert_eq(world.ctx.state.dictionary_disabled_apps, { "com.example.Mail", "com.example.Notes" })
			local published = { correct = "auto", correct_send = true, completion = false, learn = true,
				languages = { "en", "fr" }, disabled_apps = { "com.example.Mail", "com.example.Notes" }, next_word = { "fr" } }
			helpers.assert_eq(world.events[5], { "publish", published })
			helpers.assert_eq(Rows.next_word(world.ctx)[1].items[1].action(), true)
			helpers.assert_eq(world.ctx.state.dictionary_next_word, {}, "the model of fr is no longer kept")
			published.next_word = {}
			helpers.assert_eq(world.events[8], { "publish", published })
			helpers.assert_eq(world.lines, {
				"info dictionary.menu_rows hotstrings.dictionary.languages updated.",
				"info dictionary.menu_rows hotstrings.dictionary.disabled_apps updated.",
				"info dictionary.menu_rows hotstrings.dictionary.next_word updated.",
			})
		end)
	end)
end

local function register_refused_write_cases()
	helpers.it("undoes a setting that was not saved and publishes nothing", function()
		for _, refusal in ipairs({ false, "saved" }) do
			with_rows(function(Rows, world)
				world.saves = refusal
				helpers.assert_eq(world.drawn(Rows).feature_rows[SEND]().action(), false)
				helpers.assert_eq(world.ctx.state.dictionary_correct_send, true)
				helpers.assert_eq(#world.events, 1, "the refused save is the only effect")
				helpers.assert_eq(world.events[1][2].dictionary_correct_send, false, "the new value was offered to it")
				helpers.assert_eq(world.lines,
					{ "error dictionary.menu_rows hotstrings.dictionary.correct_send was not saved." })
			end)
		end
	end)

	helpers.it("says a saved setting was not applied and does not redraw", function()
		for _, refusal in ipairs({ false, "applied" }) do
			with_rows(function(Rows, world)
				world.applies = refusal
				helpers.assert_eq(world.drawn(Rows).feature_rows[COMPLETION]().action(), false)
				helpers.assert_eq(world.ctx.state.dictionary_completion, true, "the file holds it: the state stays with it")
				helpers.assert_eq({ world.events[1][1], world.events[2][1], #world.events }, { "save", "publish", 2 })
				helpers.assert_eq(world.lines,
					{ "error dictionary.menu_rows hotstrings.dictionary.completion was saved but not applied." })
			end)
		end
	end)
end

helpers.describe("dictionary menu rows, exactly (macOS)", function()
	register_shown_row_cases()
	register_saved_row_cases()
	register_refused_write_cases()
end)





-- ========================
-- ========================
-- ======= 3/ Group =======
-- ========================
-- ========================

helpers.describe("dictionary menu group, exactly (macOS)", function()
	helpers.it("renders the manifest group with its own feature rows and list", function()
		with_rows(function(Rows, world)
			local built, rendered, native = nil, { "rendered" }, { "native" }
			local group = Rows.group(world.ctx, {
				build = function(...) built = table.pack(...); return rendered end,
				native_child_rows = function(rows) return rows == rendered and native or nil end,
			})
			helpers.assert_eq(group, { items = { "native" } })
			helpers.assert_eq({ built[1], built[2], built[3], built[4], n = built.n },
				{ "hotstrings_dictionary_group", "Hotstrings", nil, nil, n = 6 })
			local ctx = built[5]
			for key, value in pairs(world.ctx) do helpers.assert_true(rawequal(ctx[key], value), key) end
			helpers.assert_eq(world.ctx.feature_rows, nil, "the menu's own context is left as it was")
			helpers.assert_eq(ctx.feature_rows[SEND]().checked, true)
			helpers.assert_eq(ctx.feature_rows[COMPLETION]().checked, false)
			local providers = {}
			for name in pairs(built[6]) do providers[#providers + 1] = name end
			table.sort(providers)
			helpers.assert_eq(providers, { "hotstring_dictionary_languages", "hotstring_dictionary_next_word" })
			helpers.assert_eq(shown(built[6].hotstring_dictionary_languages()), shown(Rows.languages(world.ctx)))
			helpers.assert_eq(#built[6].hotstring_dictionary_languages(), 2, "the languages, the application")
			helpers.assert_eq(shown(built[6].hotstring_dictionary_next_word()), shown(Rows.next_word(world.ctx)))
			helpers.assert_eq(#built[6].hotstring_dictionary_next_word(), 1, "the models")
			helpers.assert_eq(world.lines, {})
		end)
	end)

	helpers.it("leaves the submenu out when its rows cannot be converted", function()
		with_rows(function(Rows, world)
			helpers.assert_eq(Rows.group(world.ctx, {
				build = function() return {} end, native_child_rows = function() return nil end,
			}), nil)
			helpers.assert_eq(world.lines, { "error dictionary.menu_rows The dictionary rows could not be converted "
				.. "— their submenu is left out." })
		end)
	end)
end)
