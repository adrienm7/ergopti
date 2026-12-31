--- tests/unit/hotstrings/ui/test_submenu_languages.lua

--- ==============================================================================
--- MODULE: Hotstrings Submenu Language Test (Linux driver)
--- DESCRIPTION:
--- The language packs, and the ports handed to the shared language, application,
--- typography and dictionary rows: what each port reads, writes and reports.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.submenu_world")
local Owners = require("tests.support.hotstrings.submenu_owners")
local RowEntries = require("menu.engine.rows.row_entries")

local find, at = World.find, World.at

local FAILURE = { "dialog.bulk_toggle.save_failed", "common.error_title" }
local ALL = "menu.hotstrings.enable_all_sections"
local FRENCH = "🇫🇷 Français"
local APPS, PERSONAL_APPS = "menu.hotstrings.disabled_apps", "menu.hotstrings.personal_only_apps"

--- A French pack of two loaded categories and a missing third.
local function french(world)
	world.packs = { { id = "fr", locale = "fr", categories = { "words", "rolls", "absent" } } }
	world.groups = { "fr_words", "fr_rolls" }
	world.categories.fr_words = { count = 2, description = "Words", sections = { s = { count = 2 } },
		sections_order = {} }
	world.categories.fr_rolls = { count = 3, description = "Rolls", sections = {}, sections_order = {} }
end

--- The tick of the language's « all sections » row.
local function all_on(world) return at(world.rows(), FRENCH, ALL).checked end





-- =================================
-- =================================
-- ======= 1/ Language packs =======
-- =================================
-- =================================

helpers.describe("language packs (linux)", function()
	helpers.it("shows one row per language with its live total, switch and categories", function()
		World.run(french, function(world)
			local row = at(world.rows(), FRENCH)
			helpers.assert_eq(row.title, FRENCH .. " (5)")
			helpers.assert_eq(World.titles(row.menu), { ALL, "-", "Words (2)", "Rolls (3)" })
			helpers.assert_eq(RowEntries.of(row), "fr")
			helpers.assert_eq(all_on(world), true)
		end)
	end)

	helpers.it("unchecks « all » when a gate is closed, a section unchecked or nothing can say", function()
		for _, strip in ipairs({
			function(world) world.gates.fr_rolls = false end,
			function(world) world.unchecked["fr_words.s"] = true end,
			function(world) world.config.is_group_enabled = nil end,
			function(world) world.config.is_section_checked, world.config.is_section_enabled = nil, nil end,
		}) do
			World.run(function(world) french(world); strip(world) end, function(world)
				helpers.assert_eq(all_on(world), false)
			end)
		end
		World.run(function(world)
			french(world)
			world.config.is_section_checked = nil
		end, function(world)
			helpers.assert_eq(all_on(world), true)
		end)
		World.run(function(world)
			french(world)
			world.packs[1].categories = {}
		end, function(world)
			helpers.assert_eq(all_on(world), false, "a language with no category is not « all on »")
		end)
	end)

	helpers.it("lists a language without its records", function()
		World.run(function(world)
			french(world)
			world.config.get_category = nil
		end, function(world)
			local row = at(world.rows(), FRENCH)
			helpers.assert_eq(row.title, FRENCH .. " (0)")
			helpers.assert_eq(World.titles(row.menu), { ALL })
		end)
	end)
end)

helpers.describe("language pack writes (linux)", function()
	helpers.it("leaves a language out when a row of it cannot be declared", function()
		for _, key in ipairs({ "hotstring_scope_checkbox", "hotstring_language_frame",
			"hotstring_language_parent_lua" }) do
			World.run(function(world)
				french(world)
				world.manifest = function(root) root[key] = {} end
			end, function(world)
				helpers.assert_nil((find(world.rows(), FRENCH)), key)
				local errors = table.concat(World.logged(world, "error"), "\n")
				helpers.assert_nil(errors:find("Missing child data", 1, true), errors)
				helpers.assert_true(find(world.rows(), "menu.global.reload") ~= nil)
			end)
		end
	end)

	for _, on in ipairs({ true, false }) do
		helpers.it("switches every section of the language " .. (on and "off" or "on") .. " in one write", function()
			World.run(function(world) french(world); world.gates.fr_words = on end, function(world)
				helpers.assert_eq(at(world.rows(), FRENCH, ALL).fn(), true)
				helpers.assert_eq(Owners.calls(world, "set_categories_sections"),
					{ { { "fr_words", "fr_rolls", "fr_absent" }, not on } })
				helpers.assert_eq(world.errors, {})
			end)
		end)
	end

	helpers.it("reports a bulk write that is not acknowledged", function()
		for _, refusal in ipairs({ false, "raise", "yes", "missing" }) do
			World.run(function(world)
				french(world)
				if refusal == "missing" then world.config.set_categories_sections = nil
				else world.answers.set_categories_sections = refusal end
			end, function(world)
				helpers.assert_eq(at(world.rows(), FRENCH, ALL).fn(), false)
				helpers.assert_eq(world.errors, { FAILURE })
				helpers.assert_contains(table.concat(World.logged(world, "error"), "\n"),
					"The aggregate hotstrings switch did not acknowledge durable publication.")
			end)
		end
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Shared ports =======
-- ===============================
-- ===============================

--- The ports the shared rows were last given under one name, once drawn.
local function ports(world, name)
	world.rows()
	return world.ports[name]
end

--- Checks a write port: what it hands its owner and how the outcome is told.
--- @param setup function|nil
--- @param write function(world) -> any, calls the port.
--- @param owner string The owner call expected.
--- @param arguments table
local function writes(write, owner, arguments)
	World.run(nil, function(world)
		helpers.assert_eq(write(world), true)
		helpers.assert_eq(Owners.calls(world, owner), { arguments })
		helpers.assert_eq(Owners.calls(world, "layer_changed"), { { "language menu" } })
		helpers.assert_eq(world.changes, 1)
		helpers.assert_eq(world.errors, {})
	end)
	World.run(function(world) world.answers[owner] = false end, function(world)
		helpers.assert_eq(write(world), false)
		helpers.assert_eq(world.errors, { FAILURE })
		helpers.assert_eq(Owners.calls(world, "layer_changed"), {})
		helpers.assert_eq(world.changes, 1, "the menu is redrawn with what is saved")
	end)
	World.run(function(world) world.ctx.on_menu_changed = nil end, function(world)
		helpers.assert_eq(write(world), true)
	end)
end

helpers.describe("typed-language and typography ports (linux)", function()
	helpers.it("hands the typed languages the settings and the application in front", function()
		World.run(nil, function(world)
			local given = ports(world, "typed")
			helpers.assert_eq(given.platform, "linux")
			helpers.assert_eq({ given.app, given.app_name }, { "editor.app", "editor.app" })
			helpers.assert_eq(given.settings, { languages = {} })
			helpers.assert_eq(given.t("some.key"), "some.key")
			helpers.assert_eq(given.label("fr"), FRENCH)
			helpers.assert_eq(given.name("fr"), "Français")
		end)
	end)

	helpers.it("writes the typed languages", function()
		writes(function(world) return ports(world, "typed").set_languages({ "fr" }) end, "set_languages", { { "fr" } })
		writes(function(world) return ports(world, "typed").set_app_languages({ "en" }) end,
			"set_app_languages", { "editor.app", { "en" } })
	end)

	helpers.it("hands the typography rows its settings and writes through them", function()
		World.run(nil, function(world)
			world.rows()
			for _, given in ipairs({ world.ports.typography, world.ports.typography_language }) do
				helpers.assert_eq(given.settings, { active = false })
				helpers.assert_eq(given.languages, { "fr" })
				helpers.assert_eq(given.label("fr"), FRENCH)
				helpers.assert_eq(given.name("fr"), "Français")
				helpers.assert_eq(given.t("some.key"), "some.key")
			end
		end)
		writes(function(world) return ports(world, "typography_language").set("language", "fr") end,
			"typography_set", { "language", "fr" })
	end)

	helpers.it("draws the typography group from the shared rows", function()
		World.run(nil, function(world)
			local group = at(world.rows(), "menu.hotstrings.typography").menu
			helpers.assert_eq(World.titles(group), { "typography row", "-", "typography_language row" })
		end)
	end)

	helpers.it("keeps the context's readers in the typography group", function()
		World.run(function(world)
			world.manifest = function(root)
				table.insert(root.hotstrings_typography_group, { type = "check", id = "scope_clear", i18n = "context.row",
					checked_when = { "hotstrings_enabled" } })
			end
		end, function(world)
			helpers.assert_eq(at(world.rows(), "menu.hotstrings.typography", "context.row").checked, true)
		end)
	end)
end)

helpers.describe("disabled entry and application ports (linux)", function()
	helpers.it("disables an entry and reads the catalogue again", function()
		World.run(nil, function(world)
			local given = ports(world, "entries")
			helpers.assert_eq(given.last, "last")
			helpers.assert_eq(given.settings, { languages = {} })
			helpers.assert_eq(given.set_disabled("key", true), true)
			helpers.assert_eq(Owners.calls(world, "set_entry_disabled"), { { "key", true } })
			helpers.assert_eq(#Owners.calls(world, "reload"), 1)
		end)
		World.run(function(world) world.answers.set_entry_disabled = false end, function(world)
			helpers.assert_eq(ports(world, "entries").set_disabled("key", false), false)
			helpers.assert_eq(#Owners.calls(world, "reload"), 0)
			helpers.assert_eq(world.errors, { FAILURE })
		end)
		World.run(function(world) world.config.reload = nil end, function(world)
			helpers.assert_eq(ports(world, "entries").set_disabled("key", true), true)
		end)
	end)

	for title, names in pairs({ [APPS] = { "set_disabled_apps", "menu.metrics.disabled_in_label", "disabled_apps" },
		[PERSONAL_APPS] = { "set_personal_only_apps", "menu.hotstrings.personal_only_in_label", "personal_only" } }) do
		helpers.it("lists the applications of " .. title .. " and counts them", function()
			World.run(function(world) world[names[3]] = { "one", "two" } end, function(world)
				local row = at(world.rows(), title)
				helpers.assert_eq(row.title, title .. " " .. names[2] .. " 2")
				helpers.assert_eq(World.titles(row.menu), { "add an application" })
				local given = world.ports[title]
				helpers.assert_eq(given.get(), { "one", "two" })
				helpers.assert_eq(given.current(), "editor.app")
				helpers.assert_eq(given.title, title)
				given.changed()
				helpers.assert_eq(world.changes, 1)
				helpers.assert_eq(given.prompt("T", "body", "initial", false, "choices", "answer"), "asked")
				helpers.assert_eq(world.asked, { "T", "plain body", "initial", false, "choices", "answer" })
			end)
		end)

		helpers.it("writes the applications of " .. title .. " and reports a refusal", function()
			World.run(nil, function(world)
				helpers.assert_eq(ports(world, title).set({ "one" }), true)
				helpers.assert_eq(Owners.calls(world, names[1]), { { { "one" } } })
				helpers.assert_eq(world.errors, {})
			end)
			World.run(function(world) world.answers[names[1]] = false end, function(world)
				helpers.assert_eq(ports(world, title).set({}), false)
				helpers.assert_eq(world.errors, { FAILURE })
			end)
			World.run(function(world) world.ctx.on_menu_changed = nil end, function(world)
				helpers.assert_nil(ports(world, title).changed())
			end)
		end)
	end
end)

local GROUP = "menu.hotstrings.dictionary"
local reader = require("menu.engine.manifest_reader")

--- The dictionary group's rows.
local function group(world) return at(world.rows(), GROUP).menu end

--- The caption a dictionary switch declares.
local function caption(name)
	return reader.find_entry_by_path("hotstrings.dictionary." .. name).description_key
end

--- The row of a group whose title is, or starts with, a setting's caption.
local function row(world, name)
	for _, candidate in ipairs(group(world)) do
		if candidate.title ~= nil and candidate.title:sub(1, #caption(name)) == caption(name) then return candidate end
	end
	error("no row for " .. name)
end

helpers.describe("dictionary group (linux)", function()
	helpers.it("shows the settings of the words in order, then the languages and the next-word models", function()
		World.run(function(world)
			world.dictionary.correct_send, world.dictionary.completion = true, "yes"
			world.dictionary.correct, world.dictionary.learn_times, world.dictionary.words_bold = "offer", 3, "normal"
		end, function(world)
			local titles = World.titles(group(world))
			local at_title = 0
			for _, name in ipairs({ "correct", "correct_send", "grammar", "-", "completion", "learn", "learn_times", "learn_next", "-",
				"words_bold", "words_mild", "-" }) do
				at_title = at_title + 1
				local expected = name == "-" and "-" or caption(name)
				helpers.assert_eq(titles[at_title]:sub(1, #expected), expected, name)
			end
			helpers.assert_eq(titles[at_title + 1], "dictionary_languages row")
			helpers.assert_eq(titles[at_title + 2], "dictionary_next_word row")
			helpers.assert_eq(#titles, at_title + 2)
			helpers.assert_eq(row(world, "correct_send").checked, true)
			helpers.assert_eq(row(world, "completion").checked, false)
			local checked = {}
			for _, item in ipairs(row(world, "correct").menu) do checked[#checked + 1] = item.checked == true end
			helpers.assert_eq(checked, { false, true, false }, "auto, offer, off")
			local times = row(world, "learn_times").menu
			helpers.assert_eq(#times, 4, "one, two, three and five times")
			helpers.assert_eq(times[3].checked, true)
		end)
	end)

	helpers.it("writes a switch or a choice and announces it", function()
		World.run(function(world) world.dictionary.correct_send = true end, function(world)
			helpers.assert_eq(row(world, "correct_send").fn(), true)
			helpers.assert_eq(row(world, "completion").fn(), true)
			row(world, "correct").menu[1].fn()
			row(world, "learn_times").menu[4].fn()
			helpers.assert_eq(Owners.calls(world, "dictionary_set"), { { "correct_send", false }, { "completion", true },
				{ "correct", "auto" }, { "learn_times", 5 } })
			helpers.assert_eq({ world.features[1], world.features[2] },
				{ { caption("correct_send"), false }, { caption("completion"), true } })
			helpers.assert_eq(world.changes, 4)
		end)
		World.run(function(world) world.answers.dictionary_set = false end, function(world)
			helpers.assert_eq(row(world, "completion").fn(), false)
			helpers.assert_eq(world.features, {})
			helpers.assert_eq(world.errors, { FAILURE })
		end)
	end)
end)

helpers.describe("dictionary languages and context rows (linux)", function()
	helpers.it("hands the languages rows the dictionaries and the application in front", function()
		World.run(function(world)
			world.dictionary.disabled_apps, world.words_waiting, world.system_locales = { "x" }, {}, { "fr_FR.UTF-8" }
		end, function(world)
			local given = ports(world, "dictionary_languages")
			helpers.assert_true(rawequal(given.locales, world.system_locales), "the languages of this computer")
			helpers.assert_eq(given.available, { "fr" })
			local asked = Owners.calls(world, "available_languages")[1]
			helpers.assert_eq(asked[1], require("core.fs.engine.paths").shared("dictionary/data"))
			helpers.assert_true(rawequal(asked[2], require("core.fs.adapters.file_system").read))
			helpers.assert_eq(given.languages, { "fr" })
			helpers.assert_eq(given.disabled_apps, { "x" })
			helpers.assert_true(rawequal(given.waiting, world.words_waiting))
			helpers.assert_eq({ given.app, given.app_name }, { "linux:editor.app", "editor.app" })
			helpers.assert_eq(given.label("fr"), FRENCH)
			helpers.assert_eq(given.name("fr"), "Français")
			helpers.assert_eq(given.t("some.key"), "some.key")
		end)
	end)

	helpers.it("writes the dictionary languages and its disabled applications", function()
		writes(function(world) return ports(world, "dictionary_languages").set_languages({ "en" }) end,
			"dictionary_set", { "languages", { "en" } })
		writes(function(world) return ports(world, "dictionary_languages").set_disabled_apps({ "x" }) end,
			"dictionary_set", { require("settings.engine.keys").LEAF.DISABLED_APPS, { "x" } })
	end)

	helpers.it("keeps the context's feature rows, commands and readers in its group", function()
		World.run(function(world)
			world.ctx.feature_rows = { ["context.path"] = function() return { label = "context feature" } end }
			world.manifest = function(root)
				table.insert(root.hotstrings_dictionary_group, { type = "feature", path = "context.path" })
				table.insert(root.hotstrings_dictionary_group, { type = "check", id = "scope_clear", i18n = "context.row",
					checked_when = { "hotstrings_enabled" } })
			end
		end, function(world)
			local rows = group(world)
			helpers.assert_true(find(rows, "context feature") ~= nil, World.text(rows))
			helpers.assert_eq(at(rows, "context.row").checked, true)
		end)
	end)
end)

helpers.describe("dictionary next-word rows and ports (linux)", function()
	helpers.it("hands the model rows the languages written, the models kept and their sizes", function()
		World.run(function(world) world.dictionary.next_word = { "fr" } end, function(world)
			local given = ports(world, "dictionary_next_word")
			helpers.assert_eq({ given.available, given.languages, given.next_word }, { { "fr" }, { "fr" }, { "fr" } })
			local asked = Owners.calls(world, "model_sizes")[1]
			helpers.assert_eq(asked[1], require("core.fs.engine.paths").shared("dictionary/data"))
			helpers.assert_true(rawequal(asked[2], require("core.fs.adapters.file_system").read))
			helpers.assert_eq({ given.model_bytes("fr"), given.model_bytes("en") }, { 2400001, nil })
			helpers.assert_eq(given.label("fr"), FRENCH)
		end)
		writes(function(world) return ports(world, "dictionary_next_word").set_next_word({}) end,
			"dictionary_set", { require("settings.engine.keys").LEAF.NEXT_WORD, {} })
	end)
end)
