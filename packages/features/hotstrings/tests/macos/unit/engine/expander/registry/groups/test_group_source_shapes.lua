--- tests/unit/hotstrings/engine/expander/registry/groups/test_group_source_shapes.lua

--- ==============================================================================
--- MODULE: Group Source Shapes
--- DESCRIPTION:
--- What the group loaders answer to a missing callback, to a file or a bound
--- file of an unexpected shape, to a template this driver cannot play and to a
--- replacement that does not parse.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.worlds.registry_groups_world")

local PATH = "/bundled/a.toml"
local PERSONAL = "personal-file:6d696e652e746f6d6c"

local function case(label, body)
	helpers.it(label, function() World.with(nil, body) end)
end

local function base(w)
	w.file(PATH, { "one" }, { one = { aa = "bb" } })
end

--- A file whose one section lists `entries` (the list format).
local function listed(w, entries)
	w.file(PATH, { "one" }, { one = { entries = entries } })
end

--- Makes the TOML reader answer `data, committed` for one path.
local function reads(path, data, committed)
	local reader = package.loaded["core.text.engine.toml.reader"]
	local parse = reader.parse
	reader.parse = function(asked)
		if asked == path then return data, committed end
		return parse(asked)
	end
end

helpers.describe("group loaders: a section list of the wrong shape", function()
	case("refuses holes hidden behind a stray key, before reading anything", function(w)
		base(w)
		-- Written as constructors: each then reports a length equal to its entry count.
		local lists = {
			name = { "one", nil, "three", x = "two" },
			fraction = { "one", nil, "three", [1.5] = "two" },
			zero = { "one", nil, "three", [0] = "two" },
			past_the_end = { "one", nil, "three", [10] = "two" },
		}
		for label, sections in pairs(lists) do
			helpers.assert_eq(w.groups.load_toml("a", PATH, { { path = "/b.toml", sections = sections } }),
				false, label)
		end
		helpers.assert_eq(#w.parsed, 0)
	end)

	case("loads the text keys of a section and ignores the others", function(w)
		w.file(PATH, { "one" }, { one = { aa = "bb", [1] = "stray" } })
		helpers.assert_eq(w.groups.load_toml("a", PATH), true)
		helpers.assert_eq(w.live().aa.repl, "bb")
	end)
end)

helpers.describe("group loaders: what a reader hands back", function()
	case("refuses a main file that is no committed table", function(w)
		base(w)
		for label, answer in pairs({ text = { "junk", true }, uncommitted = { { sections = {} }, false } }) do
			reads(PATH, answer[1], answer[2])
			local before = w.logged("Failed to parse TOML '" .. PATH .. "'")
			helpers.assert_eq(w.groups.load_toml("a", PATH), false, label)
			helpers.assert_eq(w.logged("Failed to parse TOML '" .. PATH .. "'"), before + 1, label)
		end
	end)

	case("keeps the category beside a bound file that is no committed table", function(w)
		base(w)
		w.files["/b.toml"] = "partial" -- present but broken: a missing one is refused
		local answers = { text = { "junk", true }, uncommitted = { { sections = { one = { cc = "dd" } } }, false } }
		for label, answer in pairs(answers) do
			reads("/b.toml", answer[1], answer[2])
			local before = w.logged("cannot parse the bound file '/b.toml'")
			helpers.assert_eq(w.groups.load_toml("a", PATH, { { path = "/b.toml", sections = { "one" } } }),
				true, label)
			helpers.assert_eq(w.logged("cannot parse the bound file '/b.toml'"), before + 1, label)
		end
	end)

	case("names the section a bound file lacks", function(w)
		base(w)
		w.file("/b.toml", { "one" }, { one = { cc = "dd" } })
		helpers.assert_eq(w.groups.load_toml("a", PATH, { { path = "/b.toml", sections = { "two" } } }), false)
		helpers.assert_eq(w.logged("the bound file '/b.toml' carries no section 'two'"), 1)
	end)

	case("lists a section two bound files supply once", function(w)
		base(w)
		w.file("/b.toml", { "new" }, { new = { cc = "dd" } })
		w.file("/c.toml", { "new" }, { new = { ee = "ff" } })
		helpers.assert_eq(w.groups.load_toml("a", PATH, { { path = "/b.toml", sections = { "new" } },
			{ path = "/c.toml", sections = { "new" } } }), true)
		local names = {}
		for _, section in ipairs(w.state.groups.a.sections) do names[#names + 1] = section.name end
		helpers.assert_eq(table.concat(names, " "), "one new")
	end)
end)

helpers.describe("group loaders: templates this driver cannot play", function()
	local refused = {
		["a key macOS has no name for"] = "A{key:f21}",
		["a variable macOS does not offer"] = "A{click}",
	}
	for label, output in pairs(refused) do
		case("skips " .. label, function(w)
			listed(w, { { trigger = "aaa", output = output, template = true }, { trigger = "bbb", output = "B" } })
			helpers.assert_eq(w.groups.load_toml("a", PATH), true)
			helpers.assert_nil(w.live().aaa)
			helpers.assert_eq(w.live().bbb.repl, "B")
			helpers.assert_eq(w.logged("A template hotstring of"), 1)
		end)
	end

	case("keeps the rest of a file whose template entry has no output", function(w)
		listed(w, { { trigger = "aaa", template = true }, { trigger = "bbb", output = "B" } })
		helpers.assert_eq(w.groups.load_toml("a", PATH), true)
		helpers.assert_eq(w.live().bbb.repl, "B")
	end)
end)

helpers.describe("group owner: wiring and replacement", function()
	helpers.it("refuses to start with a single callback missing", function()
		World.with({ uninitialized = true }, function(w)
			local callbacks = {}
			for _, name in ipairs({ "add", "sort_mappings", "is_section_enabled", "resolve_priority",
				"rebuild_lookup", "rebuild_tail_indexes" }) do callbacks[name] = function() end end
			helpers.assert_eq(w.groups.init(w.state, callbacks), false)
			helpers.assert_eq(w.logged("missing callback(s) drop_classify_cache"), 1)
		end)
	end)

	case("loads over a state that sizes no word timeout", function(w)
		base(w)
		w.state.recompute_word_timeout = nil
		helpers.assert_eq(w.groups.load_toml("a", PATH), true)
		helpers.assert_eq(w.live().aa.repl, "bb")
	end)

	case("turns a replacement down without touching the registry", function(w)
		listed(w, { { trigger = "old", output = "OLD" } })
		assert(w.groups.load_toml(PERSONAL, PATH, nil, { id = PERSONAL, components = { "mine.toml" }, label = "mine" }))
		local token = w.groups.publication_token()
		helpers.assert_eq(w.groups.replace_personal_source(PERSONAL, PATH, "[[one]\nbroken = ", print), false)
		helpers.assert_eq(w.groups.replace_personal_source(PERSONAL, "/elsewhere", "", print), false)
		helpers.assert_eq(w.groups.publication_token(), token)
		helpers.assert_eq(w.logged("rolled back"), 0)
	end)

	case("turns down the text of a personal source that was never registered", function(w)
		local source = { id = PERSONAL, components = { "mine.toml" }, label = "mine" }
		helpers.assert_eq(w.groups.load_toml(PERSONAL, PATH, nil, source, ""), false)
		helpers.assert_nil(w.state.groups[PERSONAL])
	end)
end)
