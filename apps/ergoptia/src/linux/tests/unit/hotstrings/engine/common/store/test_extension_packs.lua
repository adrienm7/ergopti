--- tests/unit/hotstrings/engine/common/store/test_extension_packs.lua

--- Which extension packs are listed from injected folders, what their manifest
--- may declare, and which file supplies a category.
local helpers = require("tests.helpers")
local Extensions = require("hotstrings.engine.extensions")

local BOUND = '[extension.hotstring_bindings.old]\ncategory = "rolls"\nfeature_section = "hotstrings.rolls"\n'
	.. 'source = "common"\n'

--- Ports over a table of folders: dirs[root], files[dir/hotstrings], manifests[dir].
local function ports(dirs, files, manifests, errors)
	return {
		list_dirs = function(root) return dirs[root] end,
		list_files = function(path) return files[path] end,
		read_file = function(path) return (manifests or {})[path] end,
		on_error = errors and function(where, err) errors[#errors + 1] = { where, tostring(err) } end or nil,
	}
end

helpers.describe("common extension packs: the manifest", function()
	helpers.it("reads the name and the descriptions", function()
		local text = '[extension]\nname = "Demo"\ndescription = { en = "A", fr = "B" }'
		helpers.assert_eq(Extensions.parse_name(text), "Demo")
		helpers.assert_eq(Extensions.parse_descriptions(text), { en = "A", fr = "B" })
		helpers.assert_nil(Extensions.parse_name('[extension]\nname = ""'))
		helpers.assert_nil(Extensions.parse_name(nil))
		helpers.assert_nil(Extensions.parse_name("x = 1"))
		helpers.assert_eq(Extensions.parse_descriptions("x = 1"), {})
		helpers.assert_eq(Extensions.parse_descriptions(nil), {})
		helpers.assert_eq(Extensions.parse_descriptions("[extension]"), {})
	end)

	helpers.it("refuses malformed metadata and bindings", function()
		local header = "[extension.hotstring_bindings.old]\n"
		local common = 'category = "rolls"\nfeature_section = "hotstrings.rolls"\nsource = "common"\n'
		for index, text in ipairs({
			"[broken", "extension = 1", "[extension]\nname = 1", "[extension]\ndescription = 1",
			"[extension]\ndescription = { en = 1 }", "[extension]\nhotstring_bindings = 1",
			"[extension.hotstring_bindings]\nold = 1",
			BOUND:gsub("%.old%]", ".Old]"), BOUND .. "enabled = true",
			header .. common:gsub('category = "rolls"', 'category = "Rolls"'),
			header .. common:gsub('category = "rolls"', "category = 1"),
			header .. common:gsub('"hotstrings%.rolls"', '"other.rolls"'),
			header .. common:gsub('"hotstrings%.rolls"', "1"),
			header .. common:gsub('source = "common"', 'source = "package"'),
			BOUND .. "sections = 1", BOUND .. "sections = []", BOUND .. 'sections = ["a", "a"]',
			BOUND .. 'sections = ["A"]', BOUND .. "sections = [1]", BOUND .. 'sections = { a = "b" }',
		}) do
			helpers.assert_throws(function() Extensions.parse_name(text) end, "case " .. index)
		end
		helpers.assert_throws(function() Extensions.parse_name(3) end)
		helpers.assert_eq(Extensions.parse_name(BOUND .. 'sections = ["a", "b"]'), nil)
	end)
end)

helpers.describe("common extension packs: scanning", function()
	helpers.it("lists packs, sorted files apart from bound ones, later roots winning", function()
		local packs = Extensions.scan({ "one", { pack = "two/demo/" }, "", 4 }, ports(
			{ one = { "one/demo/", "one/b" }, [""] = { "no" } },
			{ ["one/demo//hotstrings"] = {}, ["one/b/hotstrings"] = { "one/b/hotstrings/z.toml",
					"one/b/hotstrings/a.toml", "one/b/hotstrings/note.txt" },
				["two/demo/hotstrings"] = { "t/old.toml", "t/new.toml" } },
			{ ["two/demo/manifest.toml"] = BOUND }))
		helpers.assert_eq(#packs, 2)
		helpers.assert_eq({ packs[1].id, packs[1].dir, packs[1].name }, { "demo", "two/demo", "demo" })
		helpers.assert_eq(packs[1].toml_files, { { path = "t/new.toml", stem = "new" } })
		helpers.assert_eq(packs[1].bound_files[1].path, "t/old.toml")
		helpers.assert_eq(packs[1].bound_files[1].binding.category, "rolls")
		helpers.assert_eq({ packs[2].toml_files[1].stem, packs[2].toml_files[2].stem }, { "a", "z" })
	end)

	helpers.it("raises without an error port, and reports only the broken part with one", function()
		local dirs = { r = { "r/a.b", "r/ok", "r/missing" } }
		local files = { ["r/ok/hotstrings"] = { "f/x.old.toml", "f/x:y.toml", "f/fine.toml" } }
		local manifests = { ["r/missing/manifest.toml"] = BOUND }
		helpers.assert_throws(function() Extensions.scan({ "r" }, ports(dirs, files, manifests)) end)
		helpers.assert_throws(function() Extensions.scan({ { pack = "r/ok" } }, ports({}, files)) end)
		helpers.assert_throws(function() Extensions.scan({ { pack = "" } }, ports({}, {})) end)
		local errors = {}
		local packs = Extensions.scan({ { pack = 1 }, "r" }, ports(dirs, files, manifests, errors))
		helpers.assert_eq(#packs, 1)
		helpers.assert_eq(packs[1].toml_files, { { path = "f/fine.toml", stem = "fine" } })
		helpers.assert_eq(#errors, 5)
		helpers.assert_eq(errors[1][1], { root = { pack = 1 } })
		helpers.assert_eq(errors[2][1], { root = "r", dir = "r/a.b", id = "a.b" })
		helpers.assert_eq(errors[3][1], { root = "r", dir = "r/ok", id = "ok", path = "f/x.old.toml" })
		helpers.assert_contains(errors[5][2], "missing")
	end)

	helpers.it("needs roots and both listing ports", function()
		local f = function() return {} end
		helpers.assert_eq(Extensions.scan(nil, {}), {})
		helpers.assert_eq(Extensions.scan({}, nil), {})
		helpers.assert_eq(Extensions.scan({ "r" }, { list_dirs = f }), {})
		helpers.assert_eq(Extensions.scan({ "r" }, { list_files = f }), {})
		helpers.assert_contains(helpers.assert_throws(function()
			Extensions.scan({}, { list_dirs = f, list_files = f, on_error = 1 })
		end), "on_error")
		local bare = Extensions.scan({ { pack = "p/q" } }, { list_dirs = f, list_files = function() end })
		helpers.assert_eq({ bare[1].id, #bare[1].toml_files }, { "q", 0 })
	end)
end)

helpers.describe("common extension packs: category ownership", function()
	local function file(path, category, sections)
		return { path = path, stem = path, binding = { category = category, sections = sections } }
	end
	local packs = {
		{ id = "e", name = "E", toml_files = { { path = "own", stem = "s" } },
			bound_files = { file("whole", "rolls"), file("part", "sfb", { "x", "y" }) } },
		{ id = "f", name = "F" },
	}

	helpers.it("builds and reads back a namespaced key", function()
		helpers.assert_eq(Extensions.category_key("e", "s"), "ext:e:s")
		helpers.assert_eq({ Extensions.parse_category_key("ext:e:s:t") }, { "e", "s:t" })
		helpers.assert_eq({ Extensions.parse_category_key("xext:e:s") }, {})
		helpers.assert_eq({ Extensions.parse_category_key(1) }, {})
	end)

	helpers.it("answers the file that supplies a category or a section", function()
		helpers.assert_eq(Extensions.bound_source(packs, "ext:e:s"), "own")
		helpers.assert_nil(Extensions.bound_source(packs, "ext:f:s"))
		helpers.assert_nil(Extensions.bound_source(packs, "ext:e:none"))
		helpers.assert_eq(Extensions.bound_source(packs, "rolls"), "whole")
		helpers.assert_eq(Extensions.bound_source(packs, "rolls", "any"), "whole")
		helpers.assert_eq(Extensions.bound_source(packs, "sfb", "y"), "part")
		helpers.assert_nil(Extensions.bound_source(packs, "sfb", "z"))
		helpers.assert_nil(Extensions.bound_source(packs, "sfb"))
		for _, args in ipairs({ { 1, "a" }, { packs, 1 }, { packs, "" }, { packs, "a", 1 }, { packs, "a", "" } }) do
			helpers.assert_contains(helpers.assert_throws(function()
				Extensions.bound_source(args[1], args[2], args[3])
			end), "bound_source")
		end
		local twice = { packs[1], packs[1] }
		helpers.assert_contains(helpers.assert_throws(function()
			Extensions.bound_source(twice, "sfb", "x")
		end), "sfb.x")
	end)

	helpers.it("restricts the packs to one bound category", function()
		helpers.assert_eq(Extensions.category_bindings(packs, "sfb"),
			{ { id = "e", name = "E", bound_files = { packs[1].bound_files[2] } } })
		helpers.assert_eq(Extensions.category_bindings(packs, "none"), {})
		for _, args in ipairs({ { 1, "a" }, { packs, 1 }, { packs, "" } }) do
			helpers.assert_contains(helpers.assert_throws(function()
				Extensions.category_bindings(args[1], args[2])
			end), "category bindings")
		end
	end)

	helpers.it("orders bound categories as the menu manifest does", function()
		local groups = { standard = { "sfbs_reduction", 7 }, ergopti = { "rolls" }, dynamic = { "sfbs_reduction" } }
		helpers.assert_eq(Extensions.menu_order({ "zz", "rolls", "aa", "sfbsreduction" }, groups),
			{ "sfbsreduction", "rolls", "zz", "aa" })
		helpers.assert_eq(Extensions.menu_order({ "rolls", "sfbs_reduction" }, groups),
			{ "sfbs_reduction", "rolls" })
		helpers.assert_eq(Extensions.menu_order({ "b", "a" }, nil), { "b", "a" })
		helpers.assert_eq(Extensions.menu_order({ "b", "a" }, { standard = 1, ergopti = { "a" } }), { "a", "b" })
	end)
end)
