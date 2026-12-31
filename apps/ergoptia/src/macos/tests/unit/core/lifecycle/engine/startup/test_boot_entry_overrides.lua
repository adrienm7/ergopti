--- tests/unit/core/lifecycle/engine/startup/test_boot_entry_overrides.lua

--- ==============================================================================
--- MODULE: Boot Hotstring Override Wiring Tests
--- DESCRIPTION:
--- Which file a category's delays and colors are read from, what the settings
--- window and a live extension change are given, all as the boot wires them.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.boot_entry_world")

local CONFIG = "hotstrings.engine.catalogue.config"
local PACKS = "hotstrings.engine.catalogue.extension_packs"
local PERSONAL_FILES = "hotstrings.engine.catalogue.personal_files"
local LANGUAGES = "hotstrings.engine.languages"
local WINDOW = "hotstrings.ui.hotstrings_config_window"
local KEYMAP = "hotstrings.engine.expander"
local OWN = "/cfg/HotstringsDirPath/"
local BUNDLED = helpers.driver_root() .. "../common/hotstrings/data/catalogue/"

--- Boots and returns the ports the override owner was initialized with. An
--- extension binds the categories "bound" and "mine".
local function boot(options)
	options = options or {}
	local ports = {}
	local world = World.booted({ dirs = options.dirs or { [OWN] = { "a.toml" } }, files = options.files,
		modules = {
			[CONFIG] = { init = function(given)
				ports.given = given
				return true
			end },
			[PACKS] = {
				route = function(_, own, user) return own, { user } end,
				unbundled_routes = function() return {} end,
				catalogue = function() return {} end,
				load = function() return {} end,
				source = function(category)
					if category == "bound" or category == "mine" then return "/ext/" .. category .. ".toml" end
				end,
			},
			[PERSONAL_FILES] = { components = function(category)
				if category == "nested" then return { "sub", "file.toml" } end
			end },
			[LANGUAGES] = { packs = function() return { { id = "fr", categories = { "words" } } } end,
				group_id = function(language, stem) return language .. "_" .. stem end },
		},
	})
	return ports.given, world
end

helpers.describe("override file of a category", function()
	helpers.it("lives beside config.toml", function()
		local ports = boot()
		helpers.assert_eq(ports.override_path, "/cfg/hotstrings_config.toml")
		helpers.assert_eq(ports.current_override_path(), "/cfg/hotstrings_config.toml")
	end)

	helpers.it("is the hotstrings folder's file of its name by default", function()
		local ports = boot()
		helpers.assert_eq(ports.toml_resolver("a"), OWN .. "a.toml")
	end)

	helpers.it("is the personal file, or the one a personal group names", function()
		local ports = boot()
		helpers.assert_eq(ports.toml_resolver("personal"), "/cfg/PersonalTomlPath/")
		helpers.assert_eq(ports.toml_resolver("nested"), "/cfg/PersonalHotstringsDir/sub/file.toml")
		helpers.assert_eq(ports.toml_resolver("personal_ext_deep__file"),
			"/cfg/PersonalHotstringsDir/deep/file.toml")
	end)

	helpers.it("is the language pack's file for a language group", function()
		local ports = boot({ files = { [OWN .. "_index.toml"] = "i", [BUNDLED .. "fr/words.toml"] = "x" } })
		helpers.assert_eq(ports.toml_resolver("fr_words"), BUNDLED .. "fr/words.toml")
		helpers.assert_eq(ports.toml_resolver("fr_other"), OWN .. "fr_other.toml")
	end)

	helpers.it("is the extension's file for a bound category, unless the user holds a copy", function()
		local ports = boot({ files = { [OWN .. "mine.toml"] = "x" } })
		helpers.assert_eq(ports.toml_resolver("bound"), "/ext/bound.toml")
		helpers.assert_eq(ports.toml_resolver("mine"), OWN .. "mine.toml")
	end)

	helpers.it("never takes the shipped file for the user's copy", function()
		local ports = boot({ dirs = { [BUNDLED] = { "a.toml" } }, files = { [BUNDLED .. "mine.toml"] = "x" } })
		helpers.assert_eq(ports.toml_resolver("mine"), "/ext/mine.toml")
	end)

	helpers.it("is not a folder that carries the category's name", function()
		local ports = boot({ dirs = { [OWN] = { "a.toml" }, [OWN .. "mine.toml"] = {} } })
		helpers.assert_eq(ports.toml_resolver("mine"), "/ext/mine.toml")
	end)

	helpers.it("lists the sections an extension routes, telling it whose file that is", function()
		local ports = boot()
		helpers.assert_eq(ports.section_sources_resolver("a", OWN .. "a.toml")[1], true)
		helpers.assert_eq(ports.section_sources_resolver("a", "/elsewhere/a.toml")[1], false)
		helpers.assert_eq(ports.section_sources_resolver("a", nil)[1], false)
	end)

	helpers.it("delegates the delays to the keymap and projects them again when the base moves", function()
		local ports, world = boot()
		helpers.assert_true(ports.delay_transaction == world.loaded[KEYMAP].with_hotstring_delays)
		helpers.assert_true(ports.base_delay == world.loaded[KEYMAP].get_base_delay)
		helpers.assert_true(world:calls(KEYMAP .. ".on_base_delay_change")[1][1]
			== world.loaded[CONFIG].refresh_delays)
	end)
end)

helpers.describe("settings window and live extensions", function()
	helpers.it("gives the window the personal and extension folders and the current packs", function()
		local _, world = boot({ files = { [OWN .. "_index.toml"] = "i" } })
		local setup = world:calls(WINDOW .. ".setup")[1][1]
		helpers.assert_eq(setup.personal_dir, "/cfg/PersonalHotstringsDir/")
		helpers.assert_eq(setup.extensions_dir, helpers.driver_root() .. "../common/extensions")
		helpers.assert_eq(setup.language_packs()[1].id, "fr")
	end)

	helpers.it("boots without a settings window", function()
		for _, options in ipairs({ { refuse = { [WINDOW] = true } },
			{ modules = { [WINDOW] = { setup = World.ABSENT } } } }) do
			local world = World.booted(options)
			helpers.assert_true(world:called("menu.ui.start"))
		end
	end)

	helpers.it("lets a live change route each bundled category again", function()
		local _, world = boot()
		local live = world:calls("hotstrings.engine.catalogue.extension_live.init")[1][1]
		local own, user = live.bundled_source("a")
		helpers.assert_eq(own, OWN .. "a.toml")
		helpers.assert_eq(user, true)
		helpers.assert_eq(live.bundled_source("unknown"), nil)
		helpers.assert_true(live.packs == world.loaded[PACKS])
		helpers.assert_true(live.config == world.loaded[CONFIG])
		helpers.assert_true(live.keymap == world.loaded[KEYMAP])
		helpers.assert_true(live.hotfiles == world:calls("menu.ui.start")[1][2])
		helpers.assert_eq(live.hotfile_paths, world:calls("menu.ui.start")[1][8])
		helpers.assert_true(live.is_personal_group
			== world.loaded["hotstrings.engine.catalogue.personal_hotstrings"].is_personal_group)
	end)
end)
