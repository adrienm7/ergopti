--- tests/unit/hotstrings/engine/expander/registry/groups/test_group_refused_sources.lua

--- ==============================================================================
--- MODULE: Group Source Refusals
--- DESCRIPTION:
--- What the registry answers to a bound-section list of the wrong shape, to a
--- bound file it cannot read, and to a replacement that does not parse.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.worlds.registry_groups_world")

local function case(label, body)
	helpers.it(label, function() World.with(nil, body) end)
end

local function base(w)
	w.file("/bundled/a.toml", { "one" }, { one = { aa = "bb" } })
end

helpers.describe("bound sections: the list must be well formed", function()
	case("refuses every list that is not dense or names no section", function(w)
		base(w)
		local bad = {
			"text", { a = 1 }, { [1.5] = { path = "/b.toml", sections = { "one" } } },
			{ [0] = { path = "/b.toml", sections = { "one" } } }, { [2] = { path = "/b.toml", sections = { "one" } } },
			{ { path = "", sections = { "one" } } }, { { path = "/b.toml", sections = {} } },
			{ { path = "/b.toml", sections = { a = "one" } } }, { { path = "/b.toml", sections = { "" } } },
		}
		for index, sources in ipairs(bad) do
			helpers.assert_eq(w.groups.load_toml("a", "/bundled/a.toml", sources), false, "shape " .. index)
		end
		helpers.assert_eq(#w.parsed, 0, "nothing was read")
	end)

	case("names the bound file it cannot parse, and keeps the category", function(w)
		base(w)
		for _, broken in ipairs({ "throw", "partial" }) do
			w.files["/b.toml"] = broken == "throw" and "throw" or "partial"
			local before = w.logged("cannot parse the bound file '/b.toml': ")
			helpers.assert_eq(w.groups.load_toml("a", "/bundled/a.toml", { { path = "/b.toml", sections = { "one" } } }),
				true, broken)
			helpers.assert_eq(w.logged("cannot parse the bound file '/b.toml': "), before + 1, broken)
		end
	end)

	case("takes a bound section once, in the order the category declares", function(w)
		base(w)
		w.file("/b.toml", { "one", "two" }, { one = { cc = "dd" },
			two = { ee = "ff" } })
		helpers.assert_eq(w.groups.load_toml("a", "/bundled/a.toml",
			{ { path = "/b.toml", sections = { "one", "two" } } }), true)
		local names = {}
		for _, section in ipairs(w.state.groups.a.sections) do names[#names + 1] = section.name end
		helpers.assert_eq(table.concat(names, " "), "one two")
		helpers.assert_eq(w.live().cc.repl, "dd")
		helpers.assert_eq(w.live().aa, nil)
	end)
end)

helpers.describe("personal replacement and file origin refusals", function()
	case("refuses a replacement for an unknown, unbound or unparsable group", function(w)
		base(w)
		assert(w.groups.load_toml("a", "/bundled/a.toml"))
		local publish = function() return true end
		helpers.assert_eq(w.groups.replace_personal_source("zz", "/bundled/a.toml", "", publish), false)
		helpers.assert_eq(w.groups.replace_personal_source("a", "/bundled/a.toml", "", publish), false)
		helpers.assert_eq(w.groups.replace_personal_source("a", "/bundled/a.toml", "", nil), false)
		helpers.assert_eq(w.live().aa.repl, "bb")
	end)

	case("calls a file's origin unknown when the settings give no folder", function(w)
		for label, module in pairs({ number = 4, bare = {}, silent = { get_config_dir = function() return "" end } }) do
			package.loaded["settings.engine.paths"] = module
			helpers.assert_eq(w.groups.file_origin("/users/me/config/a.toml"), "origin unknown", label)
		end
	end)
end)
