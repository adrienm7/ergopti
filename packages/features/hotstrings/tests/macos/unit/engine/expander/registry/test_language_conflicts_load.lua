--- tests/unit/hotstrings/engine/expander/registry/test_language_conflicts_load.lua

--- ==============================================================================
--- MODULE: « Je tape aussi en » and disabled entries — the TOML loader (macOS)
--- DESCRIPTION:
--- Loads a group through the real registry_groups.load_toml with the reader
--- stubbed: a tagged entry is registered with its checked tag and its written
--- trigger, a disabled entry is not registered in any case variant, and the
--- other entries of its section are. A fired mapping is then noted for the
--- tray's « Ne plus jamais corriger « … » », a personal group's never.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED_MODULES = {
	"hotstrings.engine.expander.registry",
	"hotstrings.engine.expander.registry_groups",
	"hotstrings.engine.expander.registry_index",
	"hotstrings.engine.expander.terminators",
	"hotstrings.engine.expander.state",
	"hotstrings.engine.expander.utils",
	"hotstrings.engine.expander.language_filter",
	"hotstrings.engine.catalogue.personal_hotstrings",
	"core.text.engine.toml.reader",
	"core.timing.engine.timings",
	"hotstrings.engine.catalogue.config",
	"settings.engine.paths",
}

local PATH = "/virtual/autocorrection.toml"

local PACK = {
	sections_order = { "accents" },
	sections = { accents = {
		diner = { output = "dîner", conflicts = { "en" } },
		cote = { output = "côte" },
		bete = { output = "bête", conflicts = { "en", "it" } },
	} },
	meta = {},
}

--- Runs a callback over a fresh registry, the published settings and its state.
local function with_registry(hotstrings, callback)
	return helpers.with_fresh_modules(OWNED_MODULES, function()
		package.loaded["core.text.engine.toml.reader"] = { parse = function(path) return path == PATH and PACK or nil, true end }
		package.loaded["hotstrings.engine.catalogue.config"] = { get_user_override = function() return nil end }
		package.loaded["settings.engine.paths"] = { get_config_dir = function() return "/virtual/config/" end }
		package.loaded["hotstrings.engine.catalogue.personal_hotstrings"] = {
			is_personal_group = function(name) return name == "personal" end,
		}
		local State = helpers.load_with_stubs("hotstrings.engine.expander.state")
		-- After load_with_stubs, which drops a timings stub so the real registry
		-- reloads; that registry reads constants.toml through the reader stubbed here.
		package.loaded["core.timing.engine.timings"] = { sec = function() return 0.01 end, count = function() return 1 end }
		local Registry = require("hotstrings.engine.expander.registry")
		local state = State.new({ trigger_char = "★", expansion_delay = 0.4 }, {})
		helpers.assert_eq(Registry.init(state), true)
		local Filter = require("hotstrings.engine.expander.language_filter")
		Filter.publish(hotstrings)
		local ok, err = pcall(callback, Registry, state, Filter)
		Filter.publish({})
		if not ok then error(err, 0) end
	end)
end

--- The registered mappings whose written trigger is `trigger`.
local function registered(state, trigger)
	local found = {}
	for _, mapping in ipairs(state.mappings) do
		if mapping.source_trigger == trigger then found[#found + 1] = mapping end
	end
	return found
end

helpers.describe("macOS hotstrings: the loader reads the language settings", function()
	helpers.it("(language-conflicts-load) a tagged entry keeps its tag, a disabled one is not registered", function()
		with_registry({ disabled_entries = { "french_autocorrection/accents/diner" } }, function(Registry, state)
			helpers.assert_eq(Registry.load_toml("french_autocorrection", PATH), true)
			helpers.assert_eq(#registered(state, "diner"), 0, "a disabled entry is not registered, in any case variant")
			helpers.assert_true(#registered(state, "cote") > 0, "the other entries of its section are")
			local bete = registered(state, "bete")
			helpers.assert_true(#bete > 0, "a tagged entry is registered")
			for _, mapping in ipairs(bete) do
				helpers.assert_eq(table.concat(mapping.conflicts, ","), "en,it", "with its checked tag")
			end
			helpers.assert_eq(registered(state, "cote")[1].conflicts, nil, "an untagged entry carries no tag")
		end)
	end)

	helpers.it("(language-conflicts-load-enabled) without a disabled list every entry is registered", function()
		with_registry({}, function(Registry, state)
			helpers.assert_eq(Registry.load_toml("french_autocorrection", PATH), true)
			helpers.assert_true(#registered(state, "diner") > 0)
		end)
	end)

	helpers.it("(language-conflicts-last-entry) a fired bundled mapping is noted, a personal one never", function()
		with_registry({}, function(Registry, state, Filter)
			helpers.assert_eq(Registry.load_toml("french_autocorrection", PATH), true)
			Filter._reset_last_for_tests()
			Filter.note_fired({ group = "personal", section = "mine", source_trigger = "bete" })
			helpers.assert_eq(Filter.last_entry(), nil, "a personal group is never offered")
			Filter.note_fired(registered(state, "bete")[1])
			helpers.assert_eq(Filter.last_entry().key, "french_autocorrection/accents/bete",
				"a registered mapping names its group, section and written trigger")
			Filter._reset_last_for_tests()
		end)
	end)
end)
