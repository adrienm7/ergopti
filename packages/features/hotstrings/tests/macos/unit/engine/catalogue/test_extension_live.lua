--- tests/unit/hotstrings/engine/catalogue/test_extension_live.lua

--- ==============================================================================
--- MODULE: Live Extension Generation Tests (macOS)
--- DESCRIPTION:
--- Installing or removing a layout extension reloaded the whole driver: the packs
--- were discovered once per boot, the registry could not unload a group, the
--- menu kept the boot catalogue and the bundled categories a pack binds kept
--- their boot route. These tests drive the real registry through a generation
--- change and the layout manager through its live path: no reload, the removed
--- pack's rules gone at once, the new pack registered (off, as installed), the
--- bound category moved to the new file and the menu given the new catalogue.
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
	"hotstrings.engine.catalogue.extension_live",
	"core.fs.adapters.storage",
}

local BUNDLED_ROLLS = "/bundled/rolls.toml"
local ACME_WORDS = "/old/acme/hotstrings/words.toml"
local DEMO_PHRASES = "/new/demo/hotstrings/phrases.toml"
local DEMO_ROLLS = "/new/demo/hotstrings/rolls.toml"

--- One parsed TOML file holding a single section with a single rule.
--- @param section string
--- @param trigger string
--- @param output string
--- @return table
local function one_rule(section, trigger, output)
	return {
		sections_order = { section },
		sections = { [section] = { [trigger] = { output = output } } },
		meta = { description = section },
	}
end

local FILES = {
	[BUNDLED_ROLLS] = one_rule("rolls_main", "bundledroll", "OLD"),
	[ACME_WORDS] = one_rule("words", "acmeword", "ACME"),
	[DEMO_PHRASES] = one_rule("phrases", "demophrase", "DEMO"),
	[DEMO_ROLLS] = one_rule("rolls_main", "demoroll", "NEW"),
}

local MANIFESTS = {
	["/old/acme/manifest.toml"] = '[extension]\nname = "Acme"\n',
	["/new/demo/manifest.toml"] = '[extension.hotstring_bindings.rolls]\ncategory = "rolls"\n'
		.. 'feature_section = "hotstrings.rolls"\nsource = "common"\n',
}

--- Scanner collaborators over the two roots: /old holds acme, /new holds demo.
--- @return table io_fns
local function packs_io()
	return {
		list_dirs = function(root)
			if root == "/old" then return { "/old/acme" } end
			if root == "/new" then return { "/new/demo" } end
			return {}
		end,
		list_files = function(dir)
			if dir == "/old/acme/hotstrings" then return { ACME_WORDS } end
			if dir == "/new/demo/hotstrings" then return { DEMO_PHRASES, DEMO_ROLLS } end
			return {}
		end,
		read_file = function(path) return MANIFESTS[path] end,
	}
end

--- Boots a real registry with the /old generation and binds the live applier.
--- @param callback function Receives (state, Registry, Live, world).
local function with_booted_world(callback)
	return helpers.with_fresh_modules(OWNED_MODULES, function()
		-- The timings read their constants through the real reader, before its stub.
		helpers.provide_timings()
		local settings_before = {}
		for key, value in pairs(hs.settings.__store) do settings_before[key] = value end
		-- The fixture files are parsed in memory; every other file (the driver's
		-- own constants) through the real reader.
		local RealReader = require("core.text.engine.toml.reader")
		package.loaded["core.text.engine.toml.reader"] = setmetatable({
			parse = function(path, ...)
				local data = FILES[path]
				if data ~= nil then return data, true end
				return RealReader.parse(path, ...)
			end,
		}, { __index = RealReader })
		package.loaded["hotstrings.engine.catalogue.config"] = {
			get_user_override = function() return nil end,
		}
		local State = helpers.load_with_stubs("hotstrings.engine.expander.state")
		local Registry = require("hotstrings.engine.expander.registry")
		local state = State.new({ trigger_char = "★", expansion_delay = 0.4 }, {})
		helpers.assert_eq(Registry.init(state), true)

		local Packs = require("hotstrings.engine.catalogue.extension_packs")
		Packs._reset()
		local io_fns = packs_io()
		local world = { roots = { "/old" }, forgotten = {}, hotfiles = {}, hotfile_paths = {} }
		for _, group in ipairs(Packs.load(Packs.discover({ "/old" }, io_fns), Registry)) do
			world.hotfiles[#world.hotfiles + 1] = group.name
			world.hotfile_paths[group.name] = group.path
		end
		helpers.assert_eq(Registry.load_toml("rolls", BUNDLED_ROLLS), true)
		world.hotfiles[#world.hotfiles + 1] = "rolls"
		world.hotfile_paths.rolls = BUNDLED_ROLLS
		Registry.sort_mappings()

		-- The applier rescans the live roots; here they are the test's.
		local packs = setmetatable({
			rescan = function() return Packs.rescan(world.roots, io_fns) end,
		}, { __index = Packs })
		local Live = require("hotstrings.engine.catalogue.extension_live")
		Live._reset()
		helpers.assert_eq(Live.init({
			keymap = Registry,
			hotfiles = world.hotfiles,
			hotfile_paths = world.hotfile_paths,
			bundled_source = function(category)
				if category == "rolls" then return BUNDLED_ROLLS, false end
				return nil, false
			end,
			is_personal_group = function(name) return name == "personal" end,
			config = { forget_categories = function(names)
				for _, name in ipairs(names) do world.forgotten[#world.forgotten + 1] = name end
				return true
			end },
			packs = packs,
		}), true)
		local ok, err = xpcall(callback, debug.traceback, state, Registry, Live, world)
		Live._reset()
		Packs._reset()
		-- Section choices persist in hs.settings: each world starts from the same store.
		local store = hs.settings.__store
		for key in pairs(store) do store[key] = nil end
		for key, value in pairs(settings_before) do store[key] = value end
		if not ok then error(err, 0) end
	end)
end

--- The live triggers, keyed by trigger.
--- @param state table Registry state.
--- @return table
local function triggers(state)
	local out = {}
	for _, mapping in ipairs(state.mappings) do out[mapping.trigger] = mapping end
	return out
end

helpers.describe("Live extension generation: the registry follows the packs on disk", function()
	helpers.it("(layout-extension-live) unloads a removed pack, loads a new one and moves its bound category", function()
		with_booted_world(function(state, Registry, Live, world)
			helpers.assert_eq(triggers(state).acmeword.repl, "ACME", "the boot generation is live")
			world.roots = { "/new" }
			local change
			helpers.assert_eq(Live.apply(function(observed) change = observed end), true)

			local groups = Registry.list_groups()
			helpers.assert_nil(groups["ext:acme:words"], "a removed pack's group leaves the registry")
			helpers.assert_nil(triggers(state).acmeword, "a removed pack's rules stop at once")
			helpers.assert_true(groups["ext:demo:phrases"] ~= nil, "a new pack's group is registered at once")
			helpers.assert_eq(groups["ext:demo:phrases"], false, "installing is not enabling: the new group is off")
			helpers.assert_nil(triggers(state).demophrase, "an off group types nothing")
			-- What the menu's pack row does: the section, then the group.
			helpers.assert_eq(Registry.set_sections_enabled("ext:demo:phrases", { "phrases" }, true), true)
			helpers.assert_eq(Registry.enable_group("ext:demo:phrases"), true)
			helpers.assert_eq(triggers(state).demophrase.repl, "DEMO", "the new pack types at once when turned on")
			helpers.assert_nil(triggers(state).bundledroll, "a category the new pack binds leaves its bundled file")
			helpers.assert_eq(triggers(state).demoroll.repl, "NEW", "and loads the pack's file under its own name")
			helpers.assert_eq(triggers(state).demoroll.group, "rolls")

			helpers.assert_eq(#change.packs, 1, "the menu receives the new catalogue")
			helpers.assert_eq(change.packs[1].id, "demo")
			helpers.assert_eq(change.removed, { "ext:acme:words" })
			helpers.assert_eq(change.loaded, { "ext:demo:phrases" })
			helpers.assert_eq(require("hotstrings.engine.catalogue.extension_packs").catalogue()[1].id, "demo",
				"every catalogue reader sees the committed generation")
			helpers.assert_eq(world.hotfiles, { "ext:demo:phrases", "rolls" })
			helpers.assert_eq(world.hotfile_paths["ext:demo:phrases"], DEMO_PHRASES)
			helpers.assert_nil(world.hotfile_paths["ext:acme:words"])
			helpers.assert_eq(world.hotfile_paths.rolls, DEMO_ROLLS)
			table.sort(world.forgotten)
			helpers.assert_eq(world.forgotten, { "ext:acme:words", "ext:demo:phrases", "rolls" },
				"the metadata of every moved category is read again")
		end)
	end)

	helpers.it("(layout-extension-live) restores the bundled file when the binding pack is removed", function()
		with_booted_world(function(state, Registry, Live, world)
			world.roots = { "/new" }
			helpers.assert_eq(Live.apply(), true)
			world.roots = {}
			helpers.assert_eq(Live.apply(), true)
			helpers.assert_eq(triggers(state).bundledroll.repl, "OLD", "the bundled file loads again")
			helpers.assert_nil(triggers(state).demoroll)
			helpers.assert_nil(Registry.list_groups()["ext:demo:phrases"])
			helpers.assert_eq(world.hotfiles, { "rolls" })
		end)
	end)

	helpers.it("(layout-extension-live) changes nothing when the packs on disk are the committed ones", function()
		with_booted_world(function(state, Registry, Live, world)
			local observed = false
			helpers.assert_eq(Live.apply(function() observed = true end), true)
			helpers.assert_eq(observed, false)
			helpers.assert_eq(triggers(state).acmeword.repl, "ACME")
			helpers.assert_eq(world.forgotten, {})
		end)
	end)

	helpers.it("(layout-extension-live) keeps the previous generation when the registry refuses the new one", function()
		with_booted_world(function(state, Registry, Live, world)
			world.roots = { "/new" }
			local refusing = setmetatable({
				apply_hotstring_preferences = function() return false end,
			}, { __index = Registry })
			Live._reset()
			local Packs = require("hotstrings.engine.catalogue.extension_packs")
			Live.init({
				keymap = refusing, hotfiles = world.hotfiles, hotfile_paths = world.hotfile_paths,
				bundled_source = function() return BUNDLED_ROLLS, false end,
				is_personal_group = function() return false end,
				config = { forget_categories = function() return true end },
				packs = setmetatable({ rescan = function() return Packs.rescan(world.roots, packs_io()) end },
					{ __index = Packs }),
			})
			helpers.assert_eq(Live.apply(function() error("a refused generation reaches no menu") end), false)
			helpers.assert_eq(triggers(state).acmeword.repl, "ACME", "the removed pack's rules stay until a reload")
			helpers.assert_eq(triggers(state).bundledroll.repl, "OLD")
			helpers.assert_nil(Registry.list_groups()["ext:demo:phrases"])
			helpers.assert_eq(Packs.catalogue()[1].id, "acme", "the readers keep the registered generation")
			helpers.assert_eq(world.hotfiles, { "ext:acme:words", "rolls" })
		end)
	end)

	helpers.it("(layout-extension-live) refuses a second initialization", function()
		with_booted_world(function(_, Registry, Live, world)
			helpers.assert_true(not pcall(Live.init, { keymap = Registry, hotfiles = world.hotfiles }),
				"the boot binds the applier once")
		end)
	end)
end)

helpers.describe("Live extension generation: the layout manager applies it without a reload", function()
	--- Runs the layout manager's extension path with a given applier.
	--- @param applier function|nil
	--- @return table reloads, table changes
	local function run_manager(applier)
		local Manager = helpers.load_with_stubs("layouts.ui.layout_manager")
		local reloads, changes = {}, {}
		Manager.set_extension_applier(applier)
		Manager.set_extension_reloader(function(id) reloads[#reloads + 1] = id; return true end)
		Manager.set_layout_change_handler(function(id) changes[#changes + 1] = id end)
		local accepted = Manager._reload_extensions("kaladrius")
		Manager.set_extension_applier(nil)
		Manager.set_extension_reloader(nil)
		Manager.set_layout_change_handler(nil)
		helpers.assert_eq(accepted, true)
		return reloads, changes
	end

	helpers.it("(layout-extension-live) a changed pack catalogue applies live and never reloads", function()
		local reloads, changes = run_manager(function() return true end)
		helpers.assert_eq(reloads, {}, "an extension install or removal must not reload the driver")
		helpers.assert_eq(changes, { "kaladrius" }, "the layout change itself still applies")
	end)

	helpers.it("(layout-extension-live) a refused or failed live application falls back to the reload", function()
		local reloads = run_manager(function() return false end)
		helpers.assert_eq(reloads, { "kaladrius" })
		reloads = run_manager(function() error("scan failed", 0) end)
		helpers.assert_eq(reloads, { "kaladrius" }, "a raise is logged and reloads, never swallowed")
		reloads = run_manager(nil)
		helpers.assert_eq(reloads, { "kaladrius" }, "no bound applier reloads")
	end)
end)
