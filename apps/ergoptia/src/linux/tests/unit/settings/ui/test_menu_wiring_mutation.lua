--- tests/unit/settings/ui/test_menu_wiring_mutation.lua

--- ==============================================================================
--- MODULE: Unused-Keys Wiring And Language Submenu Behaviour
--- DESCRIPTION:
--- Pins that the cleanup asks every Linux reader of config.toml what it
--- consumes, what the menu row hands the shared page, and what the language
--- submenu builds from the shipped locales.
--- ==============================================================================

local helpers = require("tests.helpers")

local with_modules = require("tests.support.onboarding_bridge_mutation_fixture").with_modules





-- ===========================
-- ===========================
-- ======= 1/ Fixtures =======
-- ===========================
-- ===========================

local MARK_READERS = {
	"gestures.engine.manager", "shortcuts.engine.manager", "shortcuts.engine.chatgpt",
	"hotstrings.engine.repeat_key", "hotstrings.engine.word_reset",
	"hotstrings.engine.catalogue.language_settings", "dictionary.engine.dictionary_settings",
	"hotstrings.engine.dynamic.typography.typography_settings", "hotstrings.engine.catalogue.config",
	"hotstrings.engine.matcher.preferences", "hotstrings.engine.matcher.terminator_settings",
	"shortcuts.engine.tap_keys", "shortcuts.engine.caps_word_auto_off", "shortcuts.engine.script_chords",
	"shortcuts.engine.accented_shortcuts", "shortcuts.engine.keyboard_shortcuts",
	"shortcuts.engine.sequences.config", "ai.engine.settings.settings", "ai.engine.settings.trigger_settings",
	"ai.engine.settings.display_settings", "ai.engine.settings.navigation_settings",
	"ai.engine.settings.profile_settings", "ai.engine.settings.profiles",
	"ai.engine.settings.agent_settings", "updater.engine.manager",
}
local RESOLVERS = {
	"metrics.engine.preferences", "layouts.engine.emulation.pause_layout_preferences",
	"layouts.engine.emulation.number_row_preferences",
}





-- ==============================
-- ==============================
-- ======= 2/ Unused Keys =======
-- ==============================
-- ==============================

--- Doubles for every reader of config.toml, each recording its name.
--- @return table stubs, table expected names, table backend values asked, function accepted answers
local function reader_stubs(calls, decoded, mark)
	local expected, stubs = {}, {}
	local function record(name)
		return function(got_decoded, got_mark)
			helpers.assert_true(got_decoded == decoded and got_mark == mark, name .. " arguments")
			calls[#calls + 1] = name
		end
	end
	for _, name in ipairs(MARK_READERS) do
		stubs[name] = { mark_config_reads = record(name) }
		expected[#expected + 1] = name
	end
	for _, name in ipairs(RESOLVERS) do
		stubs[name] = { resolve = record(name) }
		expected[#expected + 1] = name
	end
	stubs["onboarding.ui.bridge"] = { config_values = record("onboarding.ui.bridge") }
	expected[#expected + 1] = "onboarding.ui.bridge"
	local backend_asked, accepts = {}, nil
	stubs["ai.engine.prediction.engine"] = { is_backend = function(value)
		backend_asked[#backend_asked + 1] = value
		return value == "ollama"
	end }
	stubs["ai.engine.preferences"] = { mark_config_read = function(got_decoded, key, got_mark, admit)
		helpers.assert_true(got_decoded == decoded and got_mark == mark, "preferences arguments")
		helpers.assert_eq(key, require("settings._generated.keys").KEY.LLM_MODELS_SELECTED)
		calls[#calls + 1] = "ai.engine.preferences"
		accepts = { admit("ollama"), admit("other") }
	end }
	expected[#expected + 1] = "ai.engine.preferences"
	return stubs, expected, backend_asked, function() return accepts end
end

helpers.describe("unused keys wiring (menu-wiring-mutation)", function()
	helpers.it("asks every reader once with the decoded file and the marker", function()
		local calls, decoded, mark = {}, {}, function() end
		local stubs, expected, backend_asked, accepted = reader_stubs(calls, decoded, mark)
		with_modules(stubs, function()
			helpers.fresh_module("settings.ui.menu.unused_keys_cleanup").collect(decoded, mark)
		end)
		table.sort(calls)
		table.sort(expected)
		helpers.assert_eq(calls, expected)
		helpers.assert_eq(accepted(), { true, false })
		helpers.assert_eq(backend_asked, { "ollama", "other" })
	end)

	helpers.it("scans one file under the Linux ownership rule", function()
		local asked, scan = nil, { status = "ok", keys = {} }
		with_modules({ ["settings.engine.migration.unused_keys"] = { find = function(options)
			asked = options
			return scan
		end } }, function()
			local Cleanup = helpers.fresh_module("settings.ui.menu.unused_keys_cleanup")
			helpers.assert_true(Cleanup.find("/c/config.toml") == scan)
			helpers.assert_eq(asked.path, "/c/config.toml")
			helpers.assert_true(asked.collect == Cleanup.collect)
			helpers.assert_eq(asked.whole_unread_roots, true)
		end)
	end)

	helpers.it("opens the review page with the injected ports", function()
		local Cleanup = helpers.fresh_module("settings.ui.menu.unused_keys_cleanup")
		local options
		local adapter = {}
		local host = { open = function(given) options = given; return "opened" end }
		helpers.assert_eq(Cleanup.run_from_menu({ host = host, path = "/p", file_adapter = adapter }), "opened")
		helpers.assert_eq(options.path, "/p")
		helpers.assert_true(options.collect == Cleanup.collect)
		helpers.assert_true(options.file_adapter == adapter)
		helpers.assert_eq(options.whole_unread_roots, true)
	end)

	helpers.it("opens the user's config.toml through the shared page by default", function()
		local seen, asked = {}, {}
		with_modules({
			["settings.ui.cleanup"] = { open = function(options) seen[#seen + 1] = options; return true end },
			["settings.engine.paths"] = { config = function(name)
				asked[#asked + 1] = name
				return "/user/" .. name
			end },
		}, function()
			local Cleanup = helpers.fresh_module("settings.ui.menu.unused_keys_cleanup")
			helpers.assert_eq(Cleanup.run_from_menu(), true)
			helpers.assert_eq(Cleanup.run_from_menu("not a table"), true)
		end)
		helpers.assert_eq(asked, { "config.toml", "config.toml" })
		helpers.assert_eq(seen[1].path, "/user/config.toml")
		helpers.assert_eq(seen[1].file_adapter, nil)
		helpers.assert_eq(seen[2].path, "/user/config.toml")
	end)
end)





-- ===========================
-- ===========================
-- ======= 3/ Language =======
-- ===========================
-- ===========================

local RowIcons = require("menu.engine.row_icons")

--- Builds the language submenu over a recording renderer and catalogue.
--- @param options table { locales, active, ctx, admit, renderer, i18n_fails }.
--- @return table outcome
local function build_language(options)
	local outcome = { set = {}, errors = {}, templates = {}, groups = {} }
	local renderer = options.renderer
	if renderer == nil then
		renderer = {
			template_rows = function(key, commands, getters, children)
				outcome.templates[#outcome.templates + 1] = { key, commands, getters }
				if options.admit == false then return nil end
				return { admitted = children.locales() }
			end,
			render_rows = function(rows, list_id)
				outcome.rendered_from = list_id
				return rows.admitted
			end,
			group_row = function(manifest_key, row_id, rows, getters)
				outcome.groups[#outcome.groups + 1] = { manifest_key, row_id, getters }
				return { label = "Language", submenu = rows }
			end,
		}
	end
	local i18n = {
		get_locale = function() return options.active or "fr" end,
		list_locales = function() return options.locales end,
		display_name = function(code) return "Name of " .. code end,
		set_locale = function(code) outcome.set[#outcome.set + 1] = code; return options.commit end,
	}
	local logger = { error = function(_, message) outcome.errors[#outcome.errors + 1] = message end }
	local saved_preload = package.preload["core.i18n.engine.i18n"]
	local ok, err = pcall(function()
		with_modules({ ["menu.engine.manifest_menu"] = renderer, ["core.logger.engine.shim"] = logger }, function()
			local Language = helpers.fresh_module("settings.ui.menu.language")
			local loaded = package.loaded["core.i18n.engine.i18n"]
			package.loaded["core.i18n.engine.i18n"] = i18n
			if options.i18n_fails then
				package.loaded["core.i18n.engine.i18n"] = nil
				package.preload["core.i18n.engine.i18n"] = function() error("no catalogue") end
			end
			local built, result = pcall(Language.build, options.ctx or {})
			package.loaded["core.i18n.engine.i18n"] = loaded
			if not built then error(result, 0) end
			outcome.result = result
		end)
	end)
	package.preload["core.i18n.engine.i18n"] = saved_preload
	if not ok then error(err, 0) end
	return outcome
end

helpers.describe("language submenu (menu-wiring-mutation)", function()
	helpers.it("lists every locale with its flag and ticks the active one", function()
		local outcome = build_language({ locales = { "en", "fr" }, active = "fr" })
		local rows = outcome.result.submenu
		helpers.assert_eq(#rows, 2)
		helpers.assert_eq(rows[1].label, "Name of en (en)")
		helpers.assert_eq(rows[1].checked, false)
		helpers.assert_eq(rows[1].image, RowIcons.flag("en"))
		helpers.assert_eq(rows[2].label, "Name of fr (fr)")
		helpers.assert_eq(rows[2].checked, true)
		helpers.assert_eq(rows[2].image, RowIcons.flag("fr"))
		helpers.assert_eq(outcome.templates, { { "language_menu", {}, {} } })
		helpers.assert_eq(outcome.rendered_from, "language_menu")
		helpers.assert_eq(outcome.groups, { { "top_level", "language", {} } })
	end)

	helpers.it("switches to the clicked locale and redraws whatever the verdict", function()
		for _, verdict in ipairs({ true, false }) do
			local redraws = 0
			local outcome = build_language({ locales = { "en", "fr" }, commit = verdict,
				ctx = { on_menu_changed = function() redraws = redraws + 1 end } })
			helpers.assert_eq(outcome.result.submenu[1].action(), verdict)
			helpers.assert_eq(outcome.set, { "en" })
			helpers.assert_eq(redraws, 1)
		end
		local outcome = build_language({ locales = { "de" }, commit = true })
		helpers.assert_eq(outcome.result.submenu[1].action(), true)
		helpers.assert_eq(outcome.set, { "de" })
	end)

	helpers.it("refuses a locale list that is not a plain dense list of codes", function()
		local refused = {
			"en", setmetatable({ "en" }, {}), { x = "en" }, { [1.5] = "en", [1] = "fr", [3] = "de" },
			{ [0] = "en", [2] = "fr" }, { "en", 2 }, { "" }, { "en", [3] = "fr" },
		}
		for index, locales in ipairs(refused) do
			local outcome = build_language({ locales = locales })
			helpers.assert_eq(outcome.result, nil, "locales case " .. index)
			helpers.assert_eq(#outcome.templates, 0, "locales case " .. index)
		end
	end)

	helpers.it("publishes nothing without its renderer or an admitted template", function()
		local refused = build_language({ locales = { "en" }, admit = false })
		helpers.assert_eq(refused.result, nil)
		helpers.assert_eq(#refused.groups, 0)
		helpers.assert_eq(build_language({ locales = { "en" }, renderer = true }).result, nil)
		local name = "menu.engine.manifest_menu"
		local saved_loaded, saved_preload = package.loaded[name], package.preload[name]
		package.loaded[name], package.preload[name] = nil, function() error("no renderer", 0) end
		local ok, result = pcall(function()
			return helpers.fresh_module("settings.ui.menu.language").build({})
		end)
		package.loaded[name], package.preload[name] = saved_loaded, saved_preload
		helpers.assert_eq(ok, true)
		helpers.assert_eq(result, nil)
	end)

	helpers.it("says so when the catalogue cannot load", function()
		local outcome = build_language({ i18n_fails = true })
		helpers.assert_eq(outcome.result, nil)
		helpers.assert_eq(outcome.errors, { "i18n unavailable — the language menu has no locale to offer." })
		helpers.assert_eq(#outcome.templates, 0)
	end)
end)
