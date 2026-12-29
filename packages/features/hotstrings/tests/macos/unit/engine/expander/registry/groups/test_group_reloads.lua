--- tests/unit/hotstrings/engine/expander/registry/groups/test_group_reloads.lua

--- ==============================================================================
--- MODULE: Hotstring group reloads and sources
--- DESCRIPTION:
--- Reloading, rerouting and binding a category to other files, loading a Lua
--- file, and publishing a personal source: what stays live when a step refuses.
--- ==============================================================================

local helpers = require("tests.helpers")
local world = require("tests.support.hotstrings.worlds.registry_groups_world")

local BUNDLED, EXTENSION = "/bundled/a.toml", "/ext/a.toml"
local PERSONAL = "personal-file:6d696e652e746f6d6c"
--- The two sections category "a" takes from the extension file.
local SOURCES = { { path = EXTENSION, sections = { "bound", "added" } } }

local function case(name, body, options)
	helpers.it(name, function() world.with(options, body) end)
end

local function rules(w, path, section, trigger, meta)
	w.file(path, { section }, { [section] = { entries = { { trigger = trigger, output = trigger:upper() } } } }, meta)
end

--- Writes a Lua mapping file for the duration of `body`.
local function with_lua_file(source, body)
	local path = os.tmpname()
	local handle = assert(io.open(path, "w"))
	handle:write(source)
	handle:close()
	local ok, err = pcall(body, path)
	os.remove(path)
	assert(ok, err)
end

helpers.describe("Lua mapping files", function()
	case("a file's mappings are grouped, sorted and listed", function(w)
		w.state.SECTION_DELAYS.luag = { s = 2 }
		_G.__registry_world = w.registry
		with_lua_file("__registry_world.add('lua', 'L', { is_case_sensitive = true })\n"
			.. "__registry_world.add('luaaa', 'LL', { is_case_sensitive = true })\n", function(path)
			helpers.assert_eq(w.groups.load_file("luag", path), true)
			helpers.assert_eq(w.state.mappings[1].trigger, "luaaa")
			helpers.assert_eq(w.state.mappings[1].group, "luag")
			helpers.assert_eq(w.state.groups.luag.kind, "lua")
			helpers.assert_eq(w.state.groups.luag.path, path)
			helpers.assert_eq(w.state.current_group, nil)
			helpers.assert_nil(w.state.SECTION_DELAYS.luag)
			helpers.assert_eq(w.logged("loaded (2 total mapping(s))."), 1)
			w.groups.disable_group("luag")
			helpers.assert_eq(w.groups.enable_group("luag"), true)
			helpers.assert_eq(#w.state.mappings, 2)
			helpers.assert_eq(w.state.groups.luag.group_order, 1)
		end)
		_G.__registry_world = nil
	end)

	case("a reload keeps its group's order and the next new group still comes after every other", function(w)
		_G.__registry_world = w.registry
		with_lua_file("__registry_world.add('lua', 'L', { is_case_sensitive = true })\n", function(path)
			for _, name in ipairs({ "luaa", "luab", "luaa", "luac" }) do
				helpers.assert_eq(w.groups.load_file(name, path), true, name)
			end
		end)
		_G.__registry_world = nil
		local orders = {}
		for _, name in ipairs({ "luaa", "luab", "luac" }) do orders[#orders + 1] = w.state.groups[name].group_order end
		helpers.assert_eq(orders, { 1, 2, 3 })
	end)

	case("a file that raises leaves no group behind", function(w)
		with_lua_file("error('broken')", function(path)
			helpers.assert_eq(w.groups.load_file("luag", path), false)
			helpers.assert_eq(w.logged("Error loading '" .. path .. "'"), 1)
		end)
		helpers.assert_nil(w.groups.list_groups().luag)
		helpers.assert_eq(w.state.current_group, nil)
	end)
end)

helpers.describe("TOML groups: reload and reroute", function()
	case("a reload replaces the group's rules; a refused one keeps them", function(w)
		rules(w, BUNDLED, "one", "old")
		w.groups.load_toml("a", BUNDLED)
		rules(w, BUNDLED, "one", "new")
		helpers.assert_eq(w.groups.reload_toml("a", BUNDLED), true)
		helpers.assert_nil(w.live().old)
		helpers.assert_eq(w.live().new.repl, "NEW")
		w.files[BUNDLED] = "throw"
		helpers.assert_eq(w.groups.reload_toml("a", BUNDLED), false)
		helpers.assert_eq(w.live().new.repl, "NEW")
		helpers.assert_eq(w.groups.is_group_enabled("a"), true)
		helpers.assert_eq(w.logged("did not load its saved file; the previous mappings stay live."), 1)
		package.loaded["core.logger.engine.logger"].debug = function() error("cannot disable") end
		helpers.assert_eq(w.groups.reload_toml("a", BUNDLED), false)
		helpers.assert_eq(w.logged("could not be disabled before its reload."), 1)
	end)

	case("lists the enabled TOML groups by name", function(w)
		rules(w, BUNDLED, "one", "old")
		local names = { "kilo", "alpha", "juliet", "bravo", "india", "charlie", "hotel", "delta", "golf", "echo" }
		for _, name in ipairs(names) do helpers.assert_eq(w.groups.load_toml(name, BUNDLED), true, name) end
		w.groups.disable_group("golf")
		helpers.assert_eq(w.groups.list_toml_groups(),
			{ "alpha", "bravo", "charlie", "delta", "echo", "hotel", "india", "juliet", "kilo" })
	end)

	case("a disabled group records its new route without loading it", function(w)
		rules(w, BUNDLED, "one", "old")
		w.groups.load_toml("a", BUNDLED)
		w.state.groups.a.personal_source = "kept while the path is the same"
		w.groups.disable_group("a")
		local reads = #w.parsed
		helpers.assert_eq(w.groups.reload_toml("a", BUNDLED), true)
		helpers.assert_eq(w.state.groups.a.personal_source, "kept while the path is the same")
		local sources = { { path = EXTENSION, sections = { "one" } } }
		helpers.assert_eq(w.groups.reroute_toml("a", "/other.toml", sources), true)
		helpers.assert_nil(w.state.groups.a.personal_source)
		helpers.assert_eq(w.state.groups.a.path, "/other.toml")
		helpers.assert_eq(w.state.groups.a.section_sources, sources)
		helpers.assert_eq(w.state.groups.a.kind, "toml")
		helpers.assert_eq(w.groups.is_group_enabled("a"), false)
		helpers.assert_eq(#w.parsed, reads)
	end)

	case("bad arguments and unknown groups are named for the operation", function(w)
		for _, operation in ipairs({ "reload_toml", "reroute_toml" }) do
			helpers.assert_eq(w.groups[operation]("", BUNDLED), false)
			helpers.assert_eq(w.groups[operation](4, BUNDLED), false)
			helpers.assert_eq(w.groups[operation]("a", ""), false)
			helpers.assert_eq(w.groups[operation]("a", 4), false)
			helpers.assert_eq(w.groups[operation]("a", BUNDLED), false)
			helpers.assert_eq(w.logged(operation .. ": name must be a non-empty string"), 2)
			helpers.assert_eq(w.logged(operation .. ": path must be a non-empty string"), 2)
			helpers.assert_eq(w.logged(operation .. ": unknown group"), 1)
		end
		helpers.assert_eq(w.groups.reroute_toml("a", BUNDLED, "x"), false)
		helpers.assert_eq(w.logged("reroute_toml: section sources must be a dense list"), 1)
		helpers.assert_eq(#w.parsed, 0)
	end)
end)

helpers.describe("TOML groups: sections bound to other files", function()
	case("bound sections, their metadata and delays come from the other file", function(w)
		w.file(BUNDLED, { "bound", "own" }, {
			bound = { entries = { { trigger = "old", output = "OLD" } } },
			own = { entries = { { trigger = "own", output = "OWN" } } },
		}, { description = "Bundled", section_delays = { bound = 3, own = 2 },
			sections = { bound = { priority = 7 }, own = { priority = 8 } } })
		w.file(EXTENSION, { "bound", "added" }, {
			bound = { entries = { { trigger = "new", output = "NEW" } } },
			added = { entries = { { trigger = "add", output = "ADD" } } },
		}, { description = "Extension", section_delays = { added = 0.5 }, sections = { added = { priority = 9 } } })
		helpers.assert_eq(w.groups.load_toml("a", BUNDLED, SOURCES), true)
		local errors = 0
		for _, line in ipairs(w.lines) do
			if line:sub(1, 6) == "error " then errors = errors + 1 end
		end
		helpers.assert_eq(errors, 0, table.concat(w.lines, " | "))
		local listed = w.state.groups.a.sections
		helpers.assert_eq(listed[1].name .. listed[2].name .. listed[3].name, "boundownadded")
		helpers.assert_eq(#listed, 3)
		helpers.assert_nil(w.live().old)
		helpers.assert_eq(w.live().add.priority, 9)
		helpers.assert_eq(w.live().own.priority, 8)
		helpers.assert_eq(w.state.SECTION_DELAYS.a.added, 0.5)
		helpers.assert_eq(w.state.SECTION_DELAYS.a.own, 2)
		helpers.assert_nil(w.state.SECTION_DELAYS.a.bound)
		helpers.assert_eq(w.state.groups.a.meta_description, "Bundled")
		helpers.assert_eq(w.files[BUNDLED].meta.section_delays.bound, 3, "the shared parse is not edited")
		helpers.assert_nil(w.files[BUNDLED].sections.added)
		helpers.assert_eq(#w.files[BUNDLED].sections_order, 2)
	end)

	case("files without metadata still bind their sections", function(w)
		w.file(BUNDLED, {}, {}, { sections_order = { "bound" } })
		w.files[BUNDLED].sections = nil
		rules(w, EXTENSION, "bound", "new")
		helpers.assert_eq(w.groups.load_toml("a", BUNDLED, { { path = EXTENSION, sections = { "bound" } } }), true)
		helpers.assert_eq(w.live().new.repl, "NEW")
	end)

	case("a file that lists its order in its metadata alone keeps that order around a bound section", function(w)
		w.file(BUNDLED, {}, {
			own = { entries = { { trigger = "own", output = "OWN" } } },
			bound = { entries = { { trigger = "old", output = "OLD" } } },
		}, { sections_order = { "own", "bound" } })
		rules(w, EXTENSION, "bound", "new")
		helpers.assert_eq(w.groups.load_toml("a", BUNDLED, { { path = EXTENSION, sections = { "bound" } } }), true)
		local names = {}
		for _, section in ipairs(w.state.groups.a.sections) do names[#names + 1] = section.name end
		helpers.assert_eq(names, { "own", "bound" })
		helpers.assert_eq(w.live().own.repl, "OWN")
		helpers.assert_eq(w.live().new.repl, "NEW")
	end)
end)

helpers.describe("TOML groups: a bound file that cannot serve its sections", function()
	for label, extension in pairs({ unreadable = "throw", partial = "partial" }) do
		case("a bound file that is " .. label .. " keeps the category's own section", function(w)
			rules(w, BUNDLED, "bound", "old")
			w.files[EXTENSION] = extension
			helpers.assert_eq(w.groups.load_toml("a", BUNDLED, SOURCES), true)
			helpers.assert_eq(w.logged("cannot parse the bound file '" .. EXTENSION .. "'"), 1)
			helpers.assert_eq(w.live().old.repl, "OLD")
		end)
	end

	case("a bound file that is absent refuses the whole category", function(w)
		rules(w, BUNDLED, "bound", "old")
		w.files[EXTENSION] = nil
		helpers.assert_eq(w.groups.load_toml("a", BUNDLED, SOURCES), false)
		helpers.assert_eq(w.logged("cannot parse the bound file '" .. EXTENSION .. "'"), 1)
		helpers.assert_eq(w.logged("cannot take its bound sections: cannot parse the bound file '"
			.. EXTENSION .. "': the file is missing."), 1)
		helpers.assert_nil(w.groups.list_groups().a)
	end)

	case("a bound file without the section refuses the whole category", function(w)
		rules(w, BUNDLED, "bound", "old")
		w.files[EXTENSION] = {}
		helpers.assert_eq(w.groups.load_toml("a", BUNDLED, SOURCES), false)
		helpers.assert_eq(w.logged("carries no section 'bound'"), 1)
	end)
end)
