--- tests/unit/hotstrings/engine/expander/registry/groups/test_group_toml_loading.lua

--- ==============================================================================
--- MODULE: Hotstring TOML group loading
--- DESCRIPTION:
--- What a category file registers: its sections and counts, its priorities and
--- delays, what a refused file leaves behind, and what the log says about it.
--- ==============================================================================

local helpers = require("tests.helpers")
local world = require("tests.support.hotstrings.worlds.registry_groups_world")

local function case(name, body, options)
	helpers.it(name, function() world.with(options, body) end)
end

local function entry(output, extra)
	local value = { output = output }
	for key, field in pairs(extra or {}) do value[key] = field end
	return value
end

--- A category with one rule in section "one".
local function simple(w, path, meta)
	w.file(path or "/bundled/a.toml", { "one" }, { one = { aaa = entry("A") } }, meta)
end

helpers.describe("TOML groups: what a file registers", function()
	case("separators, placeholders and counts are listed for the menu", function(w)
		w.file("/bundled/a.toml", { "map", "-", "legacy", "module", "missing" }, {
			map = { description = "Map rules", aaa = entry("A"), bbb = "B" },
			legacy = { entries = { { trigger = "ccc", output = "C" },
				{ trigger = "ddd", output = "D", enabled = false } } },
			module = { is_placeholder = true, description = "Module" },
		}, { description = "Category" })
		helpers.assert_eq(w.groups.load_toml("a", "/bundled/a.toml"), true)
		local listed = w.state.groups.a.sections
		helpers.assert_eq(#listed, 4)
		helpers.assert_eq(listed[1].name .. "|" .. listed[1].description .. "|" .. listed[1].count, "map|Map rules|2")
		helpers.assert_eq(listed[2].name .. "|" .. listed[2].description .. "|" .. listed[2].count, "-|-|0")
		helpers.assert_eq(listed[3].name .. "|" .. listed[3].description .. "|" .. listed[3].count, "legacy|legacy|1")
		helpers.assert_eq(listed[4].description .. "|" .. listed[4].count, "Module|0")
		helpers.assert_eq(listed[4].is_module_placeholder, true)
		helpers.assert_eq(w.live().bbb.repl, "B")
		helpers.assert_eq(w.live().ccc.repl, "C")
		helpers.assert_nil(w.live().ddd)
		helpers.assert_nil(w.live().description)
		helpers.assert_eq(w.state.groups.a.meta_description, "Category")
		helpers.assert_eq(w.state.groups.a.kind, "toml")
		helpers.assert_eq(w.groups.list_toml_groups()[1], "a")
		helpers.assert_eq(w.state.current_group, nil)
		helpers.assert_eq(w.logged("success TOML mapping file #1 (bundled, "), 1)
		helpers.assert_eq(w.logged("loaded (9 mapping(s); 9 total)."), 1)
	end)

	case("a file that orders no section registers none", function(w)
		w.file("/bundled/b.toml", nil, { one = { bbb = entry("B") } })
		helpers.assert_eq(w.groups.load_toml("b", "/bundled/b.toml"), true)
		helpers.assert_nil(w.live().bbb)
	end)

	case("a group keeps its order across reloads", function(w)
		simple(w)
		w.file("/bundled/b.toml", { "one" }, { one = { bbb = entry("B") } })
		w.groups.load_toml("a", "/bundled/a.toml")
		w.groups.load_toml("b", "/bundled/b.toml")
		helpers.assert_eq(w.state.groups.a.group_order, 1)
		helpers.assert_eq(w.state.groups.b.group_order, 2)
		w.groups.disable_group("a")
		w.groups.enable_group("a")
		helpers.assert_eq(w.state.groups.a.group_order, 1)
		helpers.assert_eq(w.live().aaa.group_order, 1)
		helpers.assert_eq(w.logged("(kind: toml)"), 1)
		helpers.assert_eq(w.logged("#2 (bundled, "), 1)
	end)
end)

helpers.describe("TOML groups: a file that registers nothing", function()
	case("sections switched off are reported as such", function(w)
		simple(w)
		require("core.fs.adapters.storage").set(w.registry.section_setting_key("a", "one"), false)
		helpers.assert_eq(w.groups.load_toml("a", "/bundled/a.toml"), true)
		helpers.assert_nil(w.live().aaa)
		helpers.assert_eq(w.logged("registered no mapping: its 1 section(s) are disabled."), 1)
		helpers.assert_eq(w.logged("debug Section "), 1)
		helpers.assert_eq(w.state.groups.a.sections[1].count, 1)
	end)

	case("an empty personal file is not a warning", function(w)
		w.file("/users/me/config/p.toml", { "one" }, { one = {} })
		w.groups.load_toml("p", "/users/me/config/p.toml")
		helpers.assert_eq(w.logged("(user, "), 1)
		helpers.assert_eq(w.logged("holds no mapping yet."), 1)
		helpers.assert_eq(w.logged("ZERO mappings"), 0)
	end)

	case("an empty shipped file is a warning, even next to a disabled section", function(w)
		w.file("/bundled/a.toml", { "one", "two" }, { one = { aaa = entry("A") }, two = {} })
		require("core.fs.adapters.storage").set(w.registry.section_setting_key("a", "one"), false)
		w.groups.load_toml("a", "/bundled/a.toml")
		helpers.assert_eq(w.logged("registered ZERO mappings"), 1)
		helpers.assert_eq(w.logged("are disabled."), 0)
		w.file("/bundled/b.toml", {}, {})
		w.groups.load_toml("b", "/bundled/b.toml")
		helpers.assert_eq(w.logged("registered ZERO mappings"), 2)
	end)
end)

helpers.describe("TOML groups: priorities and delays", function()
	case("the override cascade is entry, user section, user file, section meta, file meta", function(w)
		local function priority(entry_priority)
			w.file("/bundled/a.toml", { "one" }, { one = { aaa = entry("A", { priority = entry_priority }) } },
				w.meta)
			assert(w.groups.load_toml("a", "/bundled/a.toml"))
			local found = w.live().aaa.priority
			w.groups.unregister_group("a")
			return found
		end
		local shipped = priority(nil)
		w.meta = { priority = 11 }
		helpers.assert_eq(priority(nil), 11)
		w.meta = { priority = 11, sections = { one = { priority = 12 } } }
		helpers.assert_eq(priority(nil), 12)
		w.overrides["a/nil"] = { priority = 13 }
		helpers.assert_eq(priority(nil), 13)
		w.overrides["a/one"] = { priority = 14 }
		helpers.assert_eq(priority(nil), 14)
		helpers.assert_eq(priority(15), 15)
		w.overrides, w.meta = { ["a/one"] = "loud" }, { priority = "high", sections = { one = "x" } }
		helpers.assert_eq(priority(nil), shipped)
	end)

	case("section delays are the file's numbers, replaced on each load", function(w)
		simple(w, nil, { section_delays = { one = 1.5, two = "slow" } })
		w.groups.load_toml("a", "/bundled/a.toml")
		helpers.assert_eq(w.state.SECTION_DELAYS.a.one, 1.5)
		helpers.assert_nil(w.state.SECTION_DELAYS.a.two)
		helpers.assert_eq(w.state.groups.a.delay_resolved, false)
		helpers.assert_eq(w.state.groups.a.delay_metadata.section_delays.one, 1.5)
		simple(w)
		w.groups.reload_toml("a", "/bundled/a.toml")
		helpers.assert_nil(w.state.SECTION_DELAYS.a.one)
		helpers.assert_eq(next(w.state.groups.a.delay_metadata), nil)
		helpers.assert_eq(w.state.groups.a.meta_description, nil)
	end)
end)

helpers.describe("TOML groups: refused arguments and files", function()
	case("bad names, paths, sources and descriptors are refused before any read", function(w)
		local G = w.groups
		for _, name in ipairs({ "", 3 }) do
			helpers.assert_eq(G.load_toml(name, "/a.toml"), false)
			helpers.assert_eq(G.load_file(name, "/a.lua"), false)
			helpers.assert_eq(G.load_toml("a", name), false)
			helpers.assert_eq(G.load_file("a", name), false)
		end
		for _, sources in ipairs({ "x", { "x" }, { { path = "", sections = { "s" } } },
			{ { path = 4, sections = { "s" } } }, { { path = "/e", sections = {} } },
			{ { path = "/e", sections = "s" } }, { { path = "/e", sections = { "" } } },
			{ { path = "/e", sections = { 7 } } }, { { path = "/e", sections = { [2] = "s" } } },
			{ [2] = { path = "/e", sections = { "s" } } }, { a = 1 }, { [1.5] = 1 } }) do
			helpers.assert_eq(G.load_toml("a", "/a.toml", sources), false)
		end
		helpers.assert_eq(G.load_toml("a", "/a.toml", nil, { id = "personal-file:00" }), false)
		helpers.assert_eq(#w.parsed, 0)
		helpers.assert_eq(w.logged("name must be a non-empty string"), 4)
		helpers.assert_eq(w.logged("path must be a non-empty string"), 4)
		helpers.assert_eq(w.logged("section sources must be"), 12)
		helpers.assert_eq(w.logged("personal source descriptor is invalid"), 1)
	end)

	case("a file that cannot be read completely registers nothing", function(w)
		for index, data in ipairs({ "throw", "partial", false }) do
			w.files["/bundled/a.toml"] = data or nil
			helpers.assert_eq(w.groups.load_toml("a", "/bundled/a.toml"), false)
			helpers.assert_eq(w.logged("Failed to parse TOML '/bundled/a.toml'"), index)
		end
		helpers.assert_nil(w.groups.list_groups().a)
		helpers.assert_eq(w.logged("start Loading TOML mapping file"), 3)
	end)

	case("unadmitted common overrides refuse the category unless all of it is off", function(w)
		package.loaded["hotstrings.engine.catalogue.config"].common_autocorrection_admitted = function()
			return w.admitted
		end
		w.files["/bundled/autocorrection.toml"] = { sections_order = { "one" }, registration_order = "sections",
			sections = { one = { aaa = entry("A") } } }
		w.admitted = false
		helpers.assert_eq(w.groups.load_toml("autocorrection", "/bundled/autocorrection.toml"), false)
		helpers.assert_eq(w.logged("overrides are unadmitted"), 1)
		w.admitted = nil
		helpers.assert_eq(w.groups.load_toml("autocorrection", "/bundled/autocorrection.toml"), true)
		w.groups.unregister_group("autocorrection")
		w.admitted = false
		require("core.fs.adapters.storage").set(w.registry.section_setting_key("autocorrection", "one"), false)
		helpers.assert_eq(w.groups.load_toml("autocorrection", "/bundled/autocorrection.toml"), true)
		simple(w)
		helpers.assert_eq(w.groups.load_toml("a", "/bundled/a.toml"), true)
	end)

	case("an entry with invalid actions or template is skipped with its reason", function(w)
		w.file("/bundled/a.toml", { "one" }, { one = { entries = {
			{ trigger = "aaa", output = "A", workflow = "x" },
			{ trigger = "bbb", output = "B", template = "yes" },
			{ trigger = "ccc", output = "C" },
		} } })
		helpers.assert_eq(w.groups.load_toml("a", "/bundled/a.toml"), true)
		helpers.assert_eq(w.live().ccc.repl, "C")
		helpers.assert_eq(w.logged("action fields are invalid"), 1)
		helpers.assert_eq(w.logged("A template hotstring of"), 1)
		helpers.assert_eq(w.logged("(entry 2) was skipped"), 1)
		helpers.assert_eq(#w.state.mappings > 0, true)
		helpers.assert_nil(w.live().aaa)
		helpers.assert_nil(w.live().bbb)
	end)
end)
