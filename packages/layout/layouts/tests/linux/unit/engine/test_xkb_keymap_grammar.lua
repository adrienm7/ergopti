--- tests/unit/layouts/engine/test_xkb_keymap_grammar.lua

--- ==============================================================================
--- MODULE: XKB Keymap Parser, the edges of the grammar
--- DESCRIPTION:
--- Injection presses the keycode and the modifiers this parser answers, so an
--- entry it invents types the wrong character and one it loses is a character
--- the driver cannot type. Each case is a short keymap text at an edge the
--- AZERTY dump of the other suites never reaches: the bounds of the keycodes
--- and levels, alias chains and loops, the active group of a key that defines
--- few of them, and text that ends right where a token does.
--- ==============================================================================

local helpers = require("tests.helpers")

local Keymap = require("layouts.engine.xkb_keymap")

--- A keymap of the given keycodes and symbols bodies.
local function dump(codes, symbols)
	return 'xkb_keymap {\nxkb_keycodes "evdev" {' .. codes .. '};\nxkb_symbols "pc" {' .. symbols .. "};\n};"
end

--- The entries of a parse as « keycode:level=keysym » words in a fixed order.
local function words(entries)
	local out = {}
	for _, entry in ipairs(entries) do out[#out + 1] = entry.keycode .. ":" .. entry.level .. "=" .. entry.keysym end
	table.sort(out)
	return table.concat(out, " ")
end

helpers.describe("xkb_keymap: what the log says of a text", function()
	helpers.it("warns of each missing block and summarizes a parse", function()
		local logged = {}
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "warn", "debug" }) do
			logger[level] = function(tag) logged[#logged + 1] = level .. (tag ~= "" and "" or " without its module") end
		end
		local parser = helpers.load_module_with_dependency("layouts.engine.xkb_keymap", "core.logger.engine.shim", logger)
		parser.parse("nothing here")
		helpers.assert_eq(logged, { "warn", "warn", "debug" })
		logged = {}
		parser.parse(dump("<A> = 38;", "key <A> { [ a ] };"))
		helpers.assert_eq(logged, { "debug" })
	end)
end)

helpers.describe("xkb_keymap: levels and their modifiers", function()
	helpers.it("names the modifiers of the four levels a key press can reach", function()
		helpers.assert_eq(Keymap.LEVEL_MODIFIERS, { {}, { "shift" }, { "altgr" }, { "shift", "altgr" } })
	end)

	helpers.it("answers the fourth level and never the fifth, which no known modifier selects", function()
		local text = dump("<AD01> = 24;", "key <AD01> { [ a, A, ae, AE, Greek_alpha, Greek_ALPHA ] };")
		helpers.assert_eq(words(Keymap.parse(text)), "16:1=a 16:2=A 16:3=ae 16:4=AE")
	end)

	helpers.it("keeps the level of a keysym that follows an empty one", function()
		local text = dump("<AD01> = 24;", "key <AD01> { [ NoSymbol, A, , 0X0, b ] };")
		helpers.assert_eq(Keymap.parse_symbols(text).AD01, { false, "A", false, false, "b" })
		helpers.assert_eq(words(Keymap.parse(text)), "16:2=A")
	end)
end)

helpers.describe("xkb_keymap: the text of a block", function()
	local cases = {
		{ "reads a block closed by the last byte", 'xkb_symbols "s" {x}', "x" },
		{ "reads a block with an empty name", 'xkb_symbols "" { x };', " x " },
		{ "reads a block with no name", "xkb_symbols { x };", " x " },
		{ "passes braces that open and close before the block", "{ } } { xkb_symbols { x } }", " x " },
		{ "closes right after a nested block", "xkb_symbols { a {b}} {z}", " a {b}" },
		{ "answers the first block of that name", "xkb_symbols { x }; xkb_symbols { y };", " x " },
		{ "reads a body naming its own block", "xkb_symbols { xkb_symbols { y } z };", " xkb_symbols { y } z " },
		{ "refuses a closing brace before the opening one", "xkb_symbols } x", nil },
		{ "refuses a brace that ends an unfinished string", 'xkb_symbols { "a}', nil },
	}
	for _, case in ipairs(cases) do
		helpers.it(case[1], function() helpers.assert_eq(Keymap.block(case[2], "xkb_symbols"), case[3]) end)
	end
end)

helpers.describe("xkb_keymap: keycodes and aliases", function()
	helpers.it("answers no key for a text without the block", function()
		helpers.assert_eq(Keymap.parse_keycodes('xkb_symbols "s" { key <AD01> { [ a ] }; };'), {})
		helpers.assert_eq(Keymap.parse_keycodes('xkb_geometry "g" { <AD01> = 24; };'), {}, "another block holds no keycode")
		helpers.assert_eq(Keymap.parse_keycodes(nil), {})
	end)

	helpers.it("drops the codes the X11 protocol reserves, from the first evdev code on", function()
		helpers.assert_eq(Keymap.parse_keycodes(dump("<LOW> = 7; <ZERO> = 8; <ESC>=9;", "")), { ZERO = 0, ESC = 1 })
	end)

	-- The names keep their places in the text while the chain turns through them,
	-- so each one is in turn the farthest from the key, whichever is read first.
	helpers.it("follows nine chained aliases, whatever the order they are read in", function()
		for turn = 0, 8 do
			local lines, expected = { "<KEY> = 38;" }, { KEY = 30 }
			for index = 0, 8 do
				local target = (index + turn) % 9 < 8 and "A" .. (index + 1) % 9 or "KEY"
				lines[#lines + 1] = "alias <A" .. index .. "> = <" .. target .. ">;"
				expected["A" .. index] = 30
			end
			helpers.assert_eq(Keymap.parse_keycodes(dump(table.concat(lines, "\n"), "")), expected, "turn " .. turn)
		end
	end)

	helpers.it("answers no code for an alias of nothing or of itself", function()
		local codes = "<KEY> = 38; alias <LOST> = <NONE>; alias <ONE> = <TWO>; alias <TWO> = <ONE>;"
		helpers.assert_eq(Keymap.parse_keycodes(dump(codes, "")), { KEY = 30 })
	end)

	helpers.it("keeps the code a name has of its own over an alias of that name", function()
		local codes = "<KEY> = 38; <OTHER> = 40; alias <OTHER> = <KEY>;"
		helpers.assert_eq(Keymap.parse_keycodes(dump(codes, "")), { KEY = 30, OTHER = 32 })
	end)
end)

helpers.describe("xkb_keymap: key definitions", function()
	local cases = {
		{ "reads a definition ending in a quoted string", 'key <A> {[ a, A ],type="T"};', { A = { { "a", "A" } } } },
		{ "reads past an empty quoted string", 'key <A> { type="", [ a ] };', { A = { { "a" } } } },
		{ "reads past an empty quoted string between keys", 'name=""; key <A> { [ a ] };', { A = { { "a" } } } },
		{ "refuses a name that ends in key", "my_key <A> { [ z ] }; key2 <B> { [ z ] };", {} },
		{ "refuses a longer word at the very start of the block", "xkey <A> { [ z ] };", {} },
		{ "reads a key whose merge mode is written before it", "override key <A> { [ a ] };", { A = { { "a" } } } },
		{ "reads adjacent keys without a separator", "key <A> {[a]}key <B> {[b]}", { A = { { "a" } }, B = { { "b" } } } },
		{ "goes on after a key without a definition", "key <A>; key <B> { [ b ] };", { B = { { "b" } } } },
		{ "leaves out a key with no keysym list", 'key <A> { type="T" }; key <B> { [ b ] };', { B = { { "b" } } } },
		{ "never reads an action list as keysyms",
			"key <A> { [ a, A ], actions[Group1]= [ SetMods(modifiers=Shift,clearLocks), NoAction() ] };",
			{ A = { { "a", "A" } } } },
		{ "keeps the arguments of an item in one level", "key <A> { [ f(a,b), c ] };", { A = { { "f(a,b)", "c" } } } },
		{ "reads the empty level a last comma leaves", "key <A> {[a,B,]};", { A = { { "a", "B", false } } } },
		{ "counts the bare lists as groups in order", "key <A> { [ a ], [ b ], [ c ] };", { A = { { "a" }, { "b" }, { "c" } } } },
		{ "keeps an explicit group over a later bare list", "key <A> { symbols[Group1]= [ a ], [ z ] };", { A = { { "a" } } } },
		{ "reads a group index in lower case and with spaces", "key <A> { symbols [ group2 ] = [ b ] };", { A = { [2] = { "b" } } } },
		{ "ignores a group zero", "key <A> { symbols[0]= [ z ], symbols[1]= [ a ] };", { A = { { "a" } } } },
	}
	for _, case in ipairs(cases) do
		helpers.it(case[1], function() helpers.assert_eq(Keymap.parse_groups(dump("", case[2])), case[3]) end)
	end

	helpers.it("answers no key for a text without the block", function()
		helpers.assert_eq(Keymap.parse_groups("xkb_keycodes { <A> = 38; };"), {})
		helpers.assert_eq(Keymap.parse_groups('xkb_geometry "g" { key <A> { [ a ] }; };'), {}, "another block holds no keysym")
		helpers.assert_eq(Keymap.parse_symbols(nil), {})
	end)
end)

helpers.describe("xkb_keymap: the active group", function()
	local TEXT = dump("<A> = 38; <B> = 39; <C> = 40;",
		"key <A> { [ a1 ], [ a2 ], [ a3 ] }; key <B> { [ b1 ], [ b2 ] }; key <C> { symbols[Group2]= [ c2 ] }; key <D> { [ d1 ] };")

	-- <D> has no keycode, so nothing could press it: it is in no answer.
	helpers.it("answers for a group, a key with fewer of them wrapping", function()
		helpers.assert_eq(words(Keymap.parse(TEXT)), "30:1=a1 31:1=b1", "group 1 when none is named")
		helpers.assert_eq(words(Keymap.parse(TEXT, 2)), "30:1=a2 31:1=b2 32:1=c2")
		helpers.assert_eq(words(Keymap.parse(TEXT, 3)), "30:1=a3 31:1=b1", "<C> wraps to a group it leaves empty")
		helpers.assert_eq(words(Keymap.parse(TEXT, 4)), "30:1=a1 31:1=b2 32:1=c2")
	end)

	helpers.it("wraps past the last group, in whatever order a key names them", function()
		for _, order in ipairs({ { 1, 2, 3 }, { 1, 3, 2 }, { 2, 1, 3 }, { 2, 3, 1 }, { 3, 1, 2 }, { 3, 2, 1 } }) do
			local lists = {}
			for _, group in ipairs(order) do lists[#lists + 1] = "symbols[" .. group .. "]= [ a" .. group .. " ]" end
			local text = dump("<A> = 38;", "key <A> { " .. table.concat(lists, ", ") .. " };")
			for group = 4, 6 do
				helpers.assert_eq(words(Keymap.parse(text, group)), "30:1=a" .. (group - 3), table.concat(order, " "))
			end
		end
	end)

	helpers.it("refuses a group that is no positive integer, naming it", function()
		for _, group in ipairs({ 0, -1, 1.5, "1" }) do
			local ok, err = pcall(Keymap.parse, TEXT, group)
			helpers.assert_eq(ok, false, "group " .. tostring(group))
			helpers.assert_true(tostring(err):find("got " .. tostring(group), 1, true) ~= nil, tostring(err))
		end
	end)

	helpers.it("places that error at the caller, whose group it is", function()
		local _, err = pcall(function() local entries = Keymap.parse(TEXT, 0); return entries end)
		helpers.assert_true(tostring(err):find("test_xkb_keymap_grammar.lua", 1, true) ~= nil, tostring(err))
	end)

	helpers.it("names the groups the layout declares, in both spellings", function()
		local text = dump("", 'name[Group1]="French"; name [ GROUP2 ] = "English (US)"; name[3]=""; name[ 4 ]="Greek";')
		helpers.assert_eq(Keymap.group_names(text), { "French", "English (US)", "", "Greek" })
		helpers.assert_eq(Keymap.group_names('xkb_keycodes { name[1]="French"; };'), {}, "another block names no group")
	end)
end)
