--- tests/unit/hotstrings/engine/catalogue/test_extension_broken_beside.lua

--- ==============================================================================
--- MODULE: Hotstrings Beside a Broken Extension (macOS)
--- DESCRIPTION:
--- One extension nobody can read is left out alone. Over the real registry, the
--- other extension still loads, takes its stored choices and switches on and off,
--- and the projection of the stored choices does not stop on the broken one's.
--- ==============================================================================

local helpers = require("tests.helpers")
local Logger = require("core.logger.engine.logger")
helpers.admit_logger_privacy(Logger)

local OWNED_MODULES = {
	"hotstrings.engine.expander.registry",
	"hotstrings.engine.expander.registry_groups",
	"hotstrings.engine.expander.registry_index",
	"hotstrings.engine.expander.terminators",
	"hotstrings.engine.expander.state",
	"hotstrings.engine.expander.utils",
	"core.text.engine.toml.reader",
	"hotstrings.engine.catalogue.config",
	"hotstrings.engine.catalogue.extension_packs",
	"core.fs.adapters.storage",
}

local GOOD, ALPHA = "ext:good:words", "ext:alpha:words"
local BINDING = '[extension.hotstring_bindings.mine]\ncategory = "magickey"\n'
	.. 'feature_section = "hotstrings.magic_key"\nsource = "common"\nsections = ["near"]\n'

--- What the reader gives for a file: one section "near" holding one rule.
local function rule(trigger)
	return { sections_order = { "near" }, sections = { near = { [trigger] = { output = "b" } } }, meta = {} }
end

--- Boots a real registry over "good" and the given extensions.
--- @param world table { manifests, files }: files maps an extension to its stems.
---   A stem named "broken" is a file that does not read.
--- @param body function body(Registry, triggers, errors)
local function with_registry(world, body)
	world.manifests.good, world.files.good = "", { "words" }
	helpers.with_fresh_modules(OWNED_MODULES, function()
		helpers.provide_timings()
		local settings_before = {}
		for key, value in pairs(hs.settings.__store) do settings_before[key] = value end
		local RealReader = require("core.text.engine.toml.reader")
		package.loaded["core.text.engine.toml.reader"] = setmetatable({
			parse = function(path, ...)
				local id, stem = path:match("^/ext/([^/]+)/hotstrings/(.+)%.toml$")
				if not id then return RealReader.parse(path, ...) end
				if stem == "broken" then return nil, false end
				return rule("zz" .. id .. stem), true
			end,
		}, { __index = RealReader })
		package.loaded["hotstrings.engine.catalogue.config"] = { get_user_override = function() return nil end }
		local State = helpers.load_with_stubs("hotstrings.engine.expander.state")
		local Registry = require("hotstrings.engine.expander.registry")
		local state = State.new({ trigger_char = "★", expansion_delay = 0.4 }, {})
		helpers.assert_eq(Registry.init(state), true)
		local Packs = require("hotstrings.engine.catalogue.extension_packs")
		Packs._reset()
		local saved, errors = Logger.error, {}
		Logger.error = function(_, format, ...) errors[#errors + 1] = tostring(format):format(...) end
		local ok, err = xpcall(function()
			Packs.load(Packs.discover({ "/ext", "/unlisted" }, {
				list_dirs = function(root)
					if root == "/unlisted" then error("Extension directory enumeration did not commit", 0) end
					local dirs = {}
					for id in pairs(world.manifests) do dirs[#dirs + 1] = root .. "/" .. id end
					table.sort(dirs)
					return dirs
				end,
				list_files = function(dir)
					local out = {}
					for _, stem in ipairs(world.files[dir:match("^/ext/([^/]+)/")] or {}) do
						out[#out + 1] = dir .. "/" .. stem .. ".toml"
					end
					return out
				end,
				read_file = function(path) return world.manifests[path:match("^/ext/([^/]+)/")] end,
			}), Registry)
			Registry.sort_mappings()
			body(Registry, function()
				local live = {}
				for _, mapping in ipairs(state.mappings) do live[mapping.trigger] = mapping.group end
				return live
			end, errors)
		end, debug.traceback)
		Logger.error = saved
		Packs._reset()
		local store = hs.settings.__store
		for key in pairs(store) do store[key] = nil end
		for key, value in pairs(settings_before) do store[key] = value end
		if not ok then error(err, 0) end
	end)
end

local SCENARIOS = {
	{ "its manifest cannot be read", { manifests = { alpha = "[extension]\nname = 5\n" }, files = { alpha = { "words" } } } },
	{ "its bound file is lost", { manifests = { alpha = BINDING }, files = { alpha = { "words" } } } },
	{ "its hotstring file cannot be read", { manifests = { alpha = "" }, files = { alpha = { "broken" } } } },
	{ "an earlier one supplies the same built-in section", { manifests = { aaa = BINDING, alpha = BINDING },
		files = { aaa = { "mine" }, alpha = { "mine", "words" } } } },
}

helpers.describe("a broken extension beside a healthy one", function()
	for _, scenario in ipairs(SCENARIOS) do
		helpers.it("(broken-beside) costs itself when " .. scenario[1], function()
			with_registry(scenario[2], function(Registry, triggers, errors)
				helpers.assert_true(#errors >= 2, "the log names it, and the folder that does not list")
				helpers.assert_nil(Registry.list_groups()[ALPHA], "it is not offered")
				-- The stored file holds the broken one's choices too.
				helpers.assert_eq(Registry.apply_hotstring_preferences({
					hotstrings = { [GOOD] = true, [ALPHA] = true },
					section_states = { [GOOD] = { near = true }, [ALPHA] = { near = true } },
				}), true, "the stored choices of the other one are taken")
				helpers.assert_eq(triggers().zzgoodwords, GOOD)
				helpers.assert_eq(Registry.set_groups_sections_enabled(
					{ { name = GOOD, sections = { "near" }, group_enabled = false } }, false), true, "off")
				helpers.assert_nil(triggers().zzgoodwords)
				helpers.assert_eq(Registry.set_groups_sections_enabled(
					{ { name = GOOD, sections = { "near" }, group_enabled = true } }, true), true, "on")
				helpers.assert_eq(triggers().zzgoodwords, GOOD)
			end)
		end)
	end
end)
