--- tests/unit/shortcuts/engine/text_actions/wrap/test_wrap_pair_catalogue.lua

--- ==============================================================================
--- MODULE: Wrap Pair Catalogue Loading And Active Pairs
--- DESCRIPTION:
--- The shared wrap-symbol file in every shape it can be found in, the built-in
--- fallback when it cannot be used, and the active table built from the user's
--- switches and custom pairs.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")

local logged = World.logged
local DELIMITERS = "menu.shortcuts.wrap_group_delimiters"
local QUOTES = "menu.shortcuts.wrap_group_quotes"

local FALLBACK = {
	{ i18n = DELIMITERS, default_enabled = true, pairs = {
		{ left = "(", right = ")" }, { left = "[", right = "]" },
		{ left = "{", right = "}" }, { left = "<", right = ">" } } },
	{ i18n = QUOTES, default_enabled = true, pairs = {
		{ left = '"', right = '"' }, { left = "'", right = "'" } } },
}

--- Runs a scenario with the module loaded against one catalogue file content.
local function with_catalogue(content, callback)
	local path = os.tmpname()
	local handle = assert(io.open(path, "wb"))
	handle:write(content)
	handle:close()
	local ok, failure = pcall(World.run, { shared_path = path }, callback)
	os.remove(path)
	if not ok then error(failure, 0) end
end

local function assert_fallback(world)
	helpers.assert_eq(world.text.WRAP_GROUPS, FALLBACK)
	helpers.assert_true(logged(world, "warn", "using emergency fallback"))
	helpers.assert_eq(world.text.DEFAULT_WRAP_PAIRS[">"], { left = "<", right = ">" })
end

local UNUSABLE = {
	{ name = "an empty path", options = { shared_path = "" } },
	{ name = "a missing file", options = { shared_path = "/nonexistent/wrap_symbols.json" } },
	{ name = "no path", options = {} },
}
local BROKEN = {
	{ name = "an empty file", content = "" },
	{ name = "a broken file", content = "{ not json" },
	{ name = "a document that is no object", content = "[1]" },
	{ name = "groups that are not a list", content = '{"groups": "none"}' },
	{ name = "an empty list of groups", content = '{"groups": []}' },
	{ name = "groups without pairs", content = '{"groups": [3, {}, {"pairs": 2}, [], ["a"]]}' },
}

helpers.describe("wrap catalogue: the emergency fallback", function()
	for _, case in ipairs(UNUSABLE) do
		helpers.it("serves the fallback for " .. case.name, function()
			World.run(case.options, assert_fallback)
		end)
	end
	for _, case in ipairs(BROKEN) do
		helpers.it("serves the fallback for " .. case.name, function()
			with_catalogue(case.content, assert_fallback)
		end)
	end
end)

local ONE_GROUP = '{"groups": [{"i18n": "k", "default_enabled": false, "pairs": ['
	.. '{"left": "a", "right": "b", "show_codepoint": true}, "junk", {"left": "", "right": "x"},'
	.. ' {"left": "y", "right": ""}, {"left": 1, "right": "z"}, {"left": "w"}]}]}'

helpers.describe("wrap catalogue: the shared file", function()
	for _, case in ipairs({ { name = "a plain file", prefix = "" },
		{ name = "a file with a byte-order mark", prefix = "\239\187\191" } }) do
		helpers.it("loads " .. case.name, function()
			with_catalogue(case.prefix .. ONE_GROUP, function(world)
				local groups = world.text.WRAP_GROUPS
				helpers.assert_eq(#groups, 1)
				helpers.assert_eq(groups[1].i18n, "k")
				helpers.assert_eq(groups[1].pairs[1],
					{ left = "a", right = "b", enabled_by_default = false, show_codepoint = true })
				helpers.assert_eq(groups[1].pairs[2], "junk")
				helpers.assert_eq(groups[1].pairs[6].show_codepoint, false)
				helpers.assert_eq(world.text.WRAP_PAIRS, { a = { left = "a", right = "b" },
					b = { left = "a", right = "b" } })
				helpers.assert_true(logged(world, "info", "ready: 1 group(s), 2 lookup key(s)"))
				helpers.assert_eq(logged(world, "warn", "fallback"), false)
				helpers.assert_eq(world.text.DEFAULT_WRAP_PAIRS, {})
			end)
		end)
	end

	helpers.it("accepts the older bare arrays of pairs", function()
		with_catalogue('{"groups": [[{"left": "a", "right": "b"}], [{"left": "c", "right": "c"}]]}',
			function(world)
				local groups = world.text.WRAP_GROUPS
				helpers.assert_eq(#groups, 2)
				helpers.assert_eq(groups[1], { pairs = { { left = "a", right = "b" } } })
				helpers.assert_eq(groups[2].pairs, { { left = "c", right = "c" } })
				helpers.assert_eq(world.text.WRAP_PAIRS.c, { left = "c", right = "c" })
			end)
	end)

	helpers.it("reports a catalogue that wraps nothing", function()
		with_catalogue('{"groups": [{"pairs": [{"left": "", "right": ""}]}]}', function(world)
			helpers.assert_true(logged(world, "error", "Wrap catalogue is EMPTY"))
			helpers.assert_eq(logged(world, "info", "Wrap catalogue ready"), false)
		end)
	end)

	helpers.it("lists only the pairs made of two strings", function()
		with_catalogue(ONE_GROUP, function(world)
			helpers.assert_eq(world.text.wrap_pair_list(), {
				{ left = "a", right = "b" }, { left = "", right = "x" }, { left = "y", right = "" },
			})
		end)
	end)
end)

helpers.describe("wrap catalogue: the active pairs", function()
	local CUSTOM = {
		{ left = "%", right = "§" }, { left = "|" }, { left = "~", right = "" },
		{ left = "", right = "q" }, { right = "r" }, { left = 5, right = "s" }, "junk",
	}

	helpers.it("registers a custom pair from both delimiters, or one when symmetric", function()
		World.run(nil, function(world)
			local active = world.text.build_active_wrap_pairs({}, CUSTOM)
			helpers.assert_eq(active["%"], { left = "%", right = "§" })
			helpers.assert_eq(active["§"], { left = "%", right = "§" })
			helpers.assert_eq(active["|"], { left = "|", right = "|" })
			helpers.assert_eq(active["~"], { left = "~", right = "~" })
			helpers.assert_eq(active["q"], nil)
			helpers.assert_eq(active["r"], nil)
			helpers.assert_eq(active["s"], nil)
			helpers.assert_eq(active[5], nil)
			helpers.assert_eq(active[""], nil)
		end)
	end)

	helpers.it("answers the whole table for no typed character", function()
		World.run(nil, function(world)
			helpers.assert_eq(world.text.active_wrap_pairs_for(nil, {}, nil)["("],
				{ left = "(", right = ")" })
		end)
	end)

	helpers.it("builds the table for either delimiter of a custom pair", function()
		World.run(nil, function(world)
			local custom = { "junk", { left = "%", right = "§" } }
			for _, typed in ipairs({ "%", "§" }) do
				helpers.assert_eq(world.text.active_wrap_pairs_for(typed, {}, custom)[typed],
					{ left = "%", right = "§" })
			end
			helpers.assert_eq(world.text.active_wrap_pairs_for("z", {}, custom), {})
			helpers.assert_eq(world.text.active_wrap_pairs_for("z", {}, nil), {})
		end)
	end)

	helpers.it("lists the pairs in catalogue order", function()
		World.run(nil, function(world)
			local list = world.text.wrap_pair_list()
			helpers.assert_eq(#list, 6)
			helpers.assert_eq(list[1], { left = "(", right = ")" })
			helpers.assert_eq(list[6], { left = "'", right = "'" })
		end)
	end)
end)
