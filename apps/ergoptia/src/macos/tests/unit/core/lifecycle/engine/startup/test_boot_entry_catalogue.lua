--- tests/unit/core/lifecycle/engine/startup/test_boot_entry_catalogue.lua

--- ==============================================================================
--- MODULE: Boot Hotstring Discovery Tests
--- DESCRIPTION:
--- Which hotstring files the boot loads, from which folder and in which order:
--- the order is the priority the user's rules get.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.boot_entry_world")

local COMMON = "hotstrings.engine.common_hotstrings_boot"
local PACKS = "hotstrings.engine.catalogue.extension_packs"
local LANGUAGES = "hotstrings.engine.languages"
local KEYMAP = "hotstrings.engine.expander"
local CODEC = "core.text.engine.toml_codec.codec"
local OWN = "/cfg/HotstringsDirPath/"
local BUNDLED = helpers.driver_root() .. "../common/hotstrings/data/catalogue/"

--- Boots over the given folders. `loads` receives every common load.
local function boot(options)
	local modules = options.modules or {}
	local loads = {}
	modules[COMMON] = modules[COMMON] or { load = function(_, name, path, sources, hotfiles, paths)
		loads[#loads + 1] = { name = name, path = path, sources = sources }
		hotfiles[#hotfiles + 1] = name
		paths[name] = path
		return { committed = not (options.broken and options.broken[name]) }
	end }
	local world = World.booted({ modules = modules, dirs = options.dirs, files = options.files })
	return world, loads
end

local function names(loads)
	local found = {}
	for _, load in ipairs(loads) do found[#found + 1] = load.name end
	return table.concat(found, " ")
end

--- The `hotfiles` list and the paths the menu was started with.
local function menu_args(world)
	return world:calls("menu.ui.start")[1]
end

helpers.describe("hotstring folder", function()
	helpers.it("uses the configured folder when it holds groups", function()
		local _, loads = boot({ dirs = { [OWN] = { "a.toml" }, [BUNDLED] = { "b.toml" } } })
		helpers.assert_eq(loads[1].path, OWN .. "a.toml")
		helpers.assert_eq(#loads, 1)
	end)

	helpers.it("falls back to the bundled catalogue when the configured folder holds none", function()
		for _, own in ipairs({ { "notes.txt" }, { "config.toml", "_index.toml" } }) do
			local world, loads = boot({ dirs = { [OWN] = own, [BUNDLED] = { "b.toml" } } })
			helpers.assert_eq(loads[1].path, BUNDLED .. "b.toml")
			helpers.assert_true(world:logged("info", "No shared hotstring groups in '" .. OWN) ~= nil)
		end
		local world, loads = boot({ dirs = { [BUNDLED] = { "b.toml" } } })
		helpers.assert_eq(loads[1].path, BUNDLED .. "b.toml")
		helpers.assert_true(world:logged("info", "using bundled directory") ~= nil)
	end)

	helpers.it("stays on the configured folder when neither holds a group", function()
		local world, loads = boot({ dirs = { [OWN] = {} } })
		helpers.assert_eq(#loads, 0)
		helpers.assert_eq(world:logged("info", "using bundled directory"), nil)
	end)

	helpers.it("does not take a file for a folder of groups", function()
		local _, loads = boot({ files = { [OWN] = "" }, dirs = { [BUNDLED] = { "b.toml" } } })
		helpers.assert_eq(loads[1].path, BUNDLED .. "b.toml")
	end)

	helpers.it("survives a folder the system will not describe", function()
		local world = World.boot({ hs = { fs = {
			attributes = function() error("denied") end,
			currentDir = function() return "/cwd" end,
		} } })
		helpers.assert_true(world.ok, tostring(world.err))
		helpers.assert_true(world:called("menu.ui.start"))
	end)
end)

helpers.describe("load order", function()
	helpers.it("loads the private file, then the indexed ones, then the rest by name", function()
		local world, loads = boot({
			dirs = { [OWN] = { "zeta.toml", "beta.toml", "alpha.toml", "second.toml", "personal.toml",
				"first.toml", "config.toml", "paths.toml", "personal_info.toml", "personal_hotstrings.toml",
				"hotstrings_config.toml", "readme.md" } },
			files = { [OWN .. "_index.toml"] = "index" },
			modules = { [CODEC] = { decode = function(raw)
				assert(raw == "index")
				return { menu = { categories_order = { "first", "absent", "second" } },
					modules = { first = "section" } }
			end } },
		})
		helpers.assert_eq(names(loads), "personal first second alpha beta zeta")
		helpers.assert_eq(menu_args(world)[6].first, "section")
		helpers.assert_eq(menu_args(world)[2][#menu_args(world)[2]], "zeta")
		helpers.assert_eq(menu_args(world)[8].alpha, OWN .. "alpha.toml")
		helpers.assert_true(world:position(KEYMAP .. ".defer_sort") < world:position(KEYMAP .. ".flush_sort"))
		helpers.assert_true(world:position(KEYMAP .. ".flush_sort") < world:position(KEYMAP .. ".start"))
		helpers.assert_true(world:logged("info", "Loaded 6 TOML hotstring file(s) and 0 language file(s)") ~= nil)
		helpers.assert_true(world:logged("evidence", "Common hotstring load: 6 file(s), slowest '") ~= nil)
	end)

	for _, broken in ipairs({
		{ name = "cannot be decoded", decode = function() error("bad") end },
		{ name = "is not a table", decode = function() return "text" end },
		{ name = "has no usable sections", decode = function() return { menu = "x", modules = "y" } end },
		{ name = "has no usable order", decode = function() return { menu = { categories_order = "z" } } end },
	}) do
		helpers.it("orders by name when the index " .. broken.name, function()
			local world, loads = boot({ dirs = { [OWN] = { "b.toml", "a.toml" } },
				files = { [OWN .. "_index.toml"] = "index" },
				modules = { [CODEC] = { decode = broken.decode } } })
			helpers.assert_eq(names(loads), "a b")
			helpers.assert_eq(menu_args(world)[6], nil)
		end)
	end
end)

helpers.describe("load accounting", function()
	helpers.it("names the slowest common file", function()
		local times = { 1, 9, 3 }
		local world = boot({ dirs = { [OWN] = { "a.toml", "b.toml", "c.toml" } }, modules = {
			["metrics.engine.perf.phase_stats"] = {
				now = function() return 0 end,
				stop = function(name)
					assert(name == "hotstring_load.common_file")
					return table.remove(times, 1)
				end,
			},
		} })
		helpers.assert_true(world:logged("evidence", "slowest 'b' 9.0 ms") ~= nil)
	end)

	helpers.it("adds personal groups and extension packs before the bundled files", function()
		local world = boot({ dirs = { [OWN] = { "a.toml" } }, modules = {
			["hotstrings.engine.catalogue.personal_hotstrings"] = {
				load = function() return { { name = "mine", path = "/mine.toml" } } end,
				is_personal_group = function() return false end,
			},
			[PACKS] = {
				route = function(_, own) return own end,
				unbundled_routes = function() return {} end,
				catalogue = function() return "catalogue" end,
				source = function() return nil end,
				load = function(catalogue)
					assert(catalogue == "catalogue")
					return { { name = "ext:pack", path = "/pack.toml" } }
				end,
			},
		} })
		local args = menu_args(world)
		helpers.assert_eq(table.concat(args[2], " "), "mine ext:pack dynamichotstrings a")
		helpers.assert_eq(args[8]["ext:pack"], "/pack.toml")
		helpers.assert_eq(args[8].mine, "/mine.toml")
		helpers.assert_eq(args[9], "catalogue")
		helpers.assert_eq(args[10][1].name, "mine")
		helpers.assert_eq(args[11], "/cfg/PersonalHotstringsDir")
		local personal = world:calls("hotstrings.engine.catalogue.personal_hotstrings.load")[1][1]
		helpers.assert_eq(personal.bundled_hotstrings_dir, BUNDLED)
	end)
end)

helpers.describe("language packs and extensions", function()
	local function packs(list)
		return { packs = function() return list end,
			group_id = function(language, stem) return language .. "_" .. stem end }
	end
	local FR = { { id = "fr", categories = { "own", "shipped", "gone" } } }

	helpers.it("prefers the user's copy of a pack, takes the shipped one, reports a missing one", function()
		local world, loads = boot({ dirs = { [OWN] = { "a.toml" } },
			files = { [OWN .. "_index.toml"] = "i", [OWN .. "fr/own.toml"] = "x",
				[BUNDLED .. "fr/own.toml"] = "x", [BUNDLED .. "fr/shipped.toml"] = "x" },
			modules = { [LANGUAGES] = packs(FR) } })
		helpers.assert_eq(names(loads), "a fr_own fr_shipped")
		helpers.assert_eq(loads[2].path, OWN .. "fr/own.toml")
		helpers.assert_eq(loads[3].path, BUNDLED .. "fr/shipped.toml")
		helpers.assert_true(world:logged("error", "Language pack file fr/gone.toml is missing.") ~= nil)
		helpers.assert_true(world:logged("info", "1 TOML hotstring file(s) and 2 language file(s)") ~= nil)
		helpers.assert_true(world:logged("warn", "A bundled hotstring source did not load") ~= nil)
		helpers.assert_eq(world:called("hotstrings.engine.matcher.choice_catalogue.publish"), false)
	end)

	for _, broken in ipairs({ "a", "fr_shipped" }) do
		helpers.it("does not judge choices when " .. broken .. " did not load", function()
			local world = boot({ dirs = { [OWN] = { "a.toml" } }, broken = { [broken] = true },
				files = { [OWN .. "_index.toml"] = "i", [BUNDLED .. "fr/shipped.toml"] = "x" },
				modules = { [LANGUAGES] = packs({ { id = "fr", categories = { "shipped" } } }) } })
			helpers.assert_eq(world:called("hotstrings.engine.matcher.choice_catalogue.publish"), false)
		end)
	end

	helpers.it("loads a category an extension binds whole, reports sections it cannot place", function()
		local carried
		local world, loads = boot({ dirs = { [OWN] = { "a.toml" } }, modules = { [PACKS] = {
			route = function(_, own) return own end,
			catalogue = function() return {} end,
			load = function() return {} end,
			source = function() return nil end,
			unbundled_routes = function(categories)
				carried = categories
				return { { category = "extra", path = "/ext/extra.toml", section_sources = "s" },
					{ category = "orphan" } }
			end,
		} } })
		helpers.assert_eq(carried.a, true)
		helpers.assert_eq(names(loads), "a extra")
		helpers.assert_eq(loads[2].path, "/ext/extra.toml")
		helpers.assert_eq(loads[2].sources, "s")
		helpers.assert_true(world:logged("error", "binds sections of 'orphan'") ~= nil)
	end)
end)

helpers.describe("choice catalogue", function()
	--- The judgment the boot publishes, over a build with one plain category,
	--- one an extension routes and one whose sections are unknown.
	local function judge(options)
		options = options or {}
		local published
		local loaded = require("hotstrings.engine.matcher.choice_catalogue").loaded
		local world = boot({ dirs = { [OWN] = options.own or {}, [BUNDLED] = { "a.toml", "routed.toml",
			"replaced.toml" } }, modules = {
			["hotstrings.engine.matcher.choice_catalogue"] = { loaded = loaded, publish = function(fn)
				published = fn
				return true
			end },
			[KEYMAP] = { get_sections = function(id)
				if id == "unknown" then return nil end
				return { { name = "one" }, { name = "two" } }
			end },
			[PACKS] = {
				route = function(name, own)
					if name == "replaced" then return "/ext/replaced.toml" end
					return own, name == "routed" and { "s" } or nil
				end,
				unbundled_routes = function() return {} end,
				catalogue = function() return {} end,
				load = function() return {} end,
				source = function() return nil end,
			},
			["hotstrings.engine.catalogue.personal_hotstrings"] = {
				load = function() return {} end,
				is_personal_group = function(id) return id == "personal" end,
			},
			["hotstrings.engine.extensions"] = { parse_category_key = function(id)
				return id == "ext:x" and "x" or nil
			end },
		} })
		return published, world
	end

	helpers.it("never judges personal, extension or dynamic groups", function()
		local published = judge()
		for _, id in ipairs({ "personal", "ext:x", "dynamichotstrings" }) do
			helpers.assert_eq(published(id).unjudged, true, id)
		end
	end)

	helpers.it("judges the sections of what this build shipped", function()
		local published = judge()
		helpers.assert_eq(published("a").sections.one, true)
		helpers.assert_eq(published("a").sections.two, true)
		helpers.assert_eq(published("unknown"), nil)
		for _, id in ipairs({ "routed", "replaced", "elsewhere" }) do
			helpers.assert_eq(published(id).sections, nil, id)
			helpers.assert_true(published(id).unjudged == nil, id)
		end
	end)

	helpers.it("does not judge the sections of the user's own copy", function()
		local published = judge({ own = { "a.toml" } })
		helpers.assert_eq(published("a").sections, nil)
	end)
end)

local DYNAMIC = "hotstrings.engine.dynamic"
local PREFERENCES = "settings.engine.preferences.preferences"

local function with(prefs, modules)
	modules = modules or {}
	modules[PREFERENCES] = { load = function() return prefs end, current_view = function() return {} end }
	return World.booted({ modules = modules })
end

helpers.describe("saved typing preferences", function()
	helpers.it("publishes the language and dictionary settings before they are used", function()
		local world = with({ typed_languages = 1, typed_languages_apps = 2, disabled_entries = 3,
			hotstrings_disabled_apps = 4, hotstrings_personal_only_apps = 5, dictionary_autocorrect = 6,
			dictionary_completion = 7, dictionary_languages = 8, dictionary_disabled_apps = 9 })
		local language = world:calls(KEYMAP .. ".set_language_settings")[1][1]
		helpers.assert_eq(table.concat({ language.typed_languages, language.typed_languages_apps,
			language.disabled_entries, language.disabled_apps, language.personal_only_apps }, " "), "1 2 3 4 5")
		local dictionary = world:calls(KEYMAP .. ".set_dictionary_settings")[1][1]
		helpers.assert_eq(table.concat({ dictionary.autocorrect, dictionary.completion, dictionary.languages,
			dictionary.disabled_apps }, " "), "6 7 8 9")
		helpers.assert_true(world:position("dictionary.engine.dictionary_layer.init")
			< world:position(KEYMAP .. ".set_dictionary_settings"))
		helpers.assert_true(world:position(KEYMAP .. ".start")
			< world:position("dictionary.engine.dictionary_layer.mark_ready"))
	end)

	helpers.it("arms the dynamic hotstrings with the saved values", function()
		local world = with({ dynamichotstrings_user_code_time_activation_seconds = 9,
			dynamichotstrings_user_code_enabled = true, personal_info = false })
		helpers.assert_eq(world:calls(DYNAMIC .. ".set_user_code_time_activation")[1][1], 9)
		helpers.assert_eq(world:calls(DYNAMIC .. ".set_user_code_enabled")[1][1], true)
		helpers.assert_eq(world:calls(DYNAMIC .. ".set_enabled")[1][1], false)
		local start = world:calls(DYNAMIC .. ".start")[1]
		helpers.assert_eq(start[1], helpers.driver_root())
		helpers.assert_eq(start[3], "/cfg/PersonalInfoTomlPath/")
	end)

	helpers.it("arms them with the defaults when nothing is saved", function()
		local world = with({})
		helpers.assert_eq(world:calls(DYNAMIC .. ".set_user_code_time_activation")[1][1], 2)
		helpers.assert_eq(world:calls(DYNAMIC .. ".set_user_code_enabled")[1][1], false)
		helpers.assert_eq(world:calls(DYNAMIC .. ".set_enabled")[1][1], true)
	end)

	helpers.it("keeps booting when the programmable source is refused", function()
		local world = with({}, { [DYNAMIC] = {
			DEFAULT_STATE = { personal_info = true },
			set_user_code_enabled = function() return false end,
			set_enabled = function() return true end,
			is_enabled = function() return true end,
		} })
		helpers.assert_true(world:logged("error", "Programmable hotstrings remain closed") ~= nil)
		helpers.assert_true(world:called("menu.ui.start"))
	end)
end)

helpers.describe("the magic key and category metadata", function()
	helpers.it("registers the magic key before any file is read", function()
		local world = with({})
		helpers.assert_eq(world:calls(KEYMAP .. ".set_trigger_char")[1][1], "default:trigger_char")
		helpers.assert_true(world:position(KEYMAP .. ".set_trigger_char")
			< world:position(KEYMAP .. ".defer_sort"))
		local without = with({}, { [KEYMAP] = { set_trigger_char = World.ABSENT } })
		helpers.assert_true(without.ok and without:called("menu.ui.start"))
	end)

	helpers.it("shows the live magic key in translated text", function()
		local trigger = "ù"
		local world = with({}, { [KEYMAP] = { get_trigger_char = function() return trigger end },
			["hotstrings.engine.magic_key_display"] = { display_text = function(text, key, name)
				return text .. "/" .. key .. "/" .. name
			end } })
		helpers.assert_eq(world.display_provider("t", "k"), "t/ù/k")
		trigger = nil
		helpers.assert_eq(world.display_provider("t", "k"), "t/default:trigger_char/k")
		local without = with({}, { [KEYMAP] = { get_trigger_char = World.ABSENT },
			["hotstrings.engine.magic_key_display"] = { display_text = function(_, key) return key end } })
		helpers.assert_eq(without.display_provider("t", "k"), "default:trigger_char")
	end)

	helpers.it("reports categories whose metadata is read late", function()
		local CONFIG = "hotstrings.engine.catalogue.config"
		local world = with({}, { [CONFIG] = { prewarm_meta = function() return false end } })
		helpers.assert_true(world:logged("error", "metadata is read on each category's first preview") ~= nil)
		helpers.assert_eq(with({}):logged("error", "first preview"), nil)
	end)
end)
