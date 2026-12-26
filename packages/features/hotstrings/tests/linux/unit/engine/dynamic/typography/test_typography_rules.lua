--- tests/unit/hotstrings/engine/dynamic/typography/test_typography_rules.lua

--- ==============================================================================
--- MODULE: Typography Rules While Typing
--- DESCRIPTION:
--- What each concerned character does on screen at its boundaries, and what the
--- next character does to a conversion that was only provisional.
--- ==============================================================================

local helpers = require("tests.helpers")
local Typography = require("hotstrings.engine.dynamic.typography")
local Replay = require("tests.lua.hotstrings.typography.typography_replay")
local Json = require("core.text.engine.json")

local handle = assert(io.open(helpers.driver_root() .. "/../_shared/hotstrings/data/typography.json", "rb"))
local rules = Typography.compile(assert(Json.decode(handle:read("*a"))))
handle:close()

local S = rules.data.languages.fr.quote_space
local Q = rules.data.languages.fr.sign_spaces["?"]
local C = rules.data.languages.fr.sign_spaces[":"]
local OPEN, CLOSE = "«" .. S, S .. "»"

local function screen(typed, changes)
	return (Replay.run(Typography, rules, typed, changes))
end

local function trace(typed, changes)
	local _, edits = Replay.run(Typography, rules, typed, changes)
	return table.concat(edits, ";")
end

--- Asserts the screen of each { typed, shown } pair.
local function shows(pairs_list, changes)
	for _, pair in ipairs(pairs_list) do
		helpers.assert_eq(screen(pair[1], changes), pair[2], pair[1])
	end
end

local EN, SV, JA, HE = { language = "en" }, { language = "sv" }, { language = "ja" }, { language = "he" }

helpers.describe("typography rules: apostrophes", function()
	helpers.it("waits at a word start, then reads the next character", function()
		shows({ { "'9", "’9" }, { "'a", "'a" }, { "' x", "' x" }, { "['9", "[’9" } })
		shows({ { "'a", "‘a" }, { "x 'a", "x ‘a" }, { "'9", "’9" }, { "['a", "[‘a" }, { "'?", "'?" } }, EN)
		helpers.assert_eq(trace("'9"), "apostrophe|'9|’9")
		helpers.assert_eq(trace("'a", EN), "apostrophe|'a|‘a")
	end)

	helpers.it("converts after a word and leaves code and literals alone", function()
		shows({ { "l'", "l’" }, { "l'a", "l’a" }, { "f'", "f'" }, { "a/b'", "a/b'" }, { "5'", "5'" },
			{ "'mot'", "'mot'" }, { "!'", "!'" } })
		helpers.assert_eq(trace("l'"), "apostrophe|'|’")
	end)

	helpers.it("gives the straight mark back before what only code follows with", function()
		for follower in rules.data.code.after_apostrophe:gmatch(".") do
			helpers.assert_eq(screen("l'" .. follower), "l'" .. follower, follower)
		end
		helpers.assert_eq(trace("l'("), "apostrophe|'|’;restore|’(|'(")
	end)
end)

helpers.describe("typography rules: ellipsis", function()
	helpers.it("makes three dots one mark", function()
		shows({ { "a...", "a…" }, { "...", "…" }, { "a..b", "a..b" }, { "a/b...", "a/b..." },
			{ "[...", "[…" }, { "[x...", "[x…" }, { "(x)...", "(x)…" }, { "a ...", "a …" }, { "x.a..", "x.a.." } })
		helpers.assert_eq(trace("a..."), "ellipsis|...|…")
	end)

	helpers.it("leaves a fourth dot and the rows of dots alone", function()
		local engine = Typography.new(rules, { language = "fr", ellipsis = true })
		helpers.assert_nil(engine:typed(".", "a...", false, true))
		helpers.assert_nil(engine:typed(".", ".a.", false, true))
		helpers.assert_eq(engine:typed(".", "a..", false, true).insert, "…")
	end)

	helpers.it("takes the mark back before a fourth dot or a path", function()
		shows({ { "a....", "a...." }, { "a.../", "a.../" }, { "a...\\", "a...\\" }, { "3...4", "3...4" },
			{ "a...4", "a…4" }, { "3...a", "3…a" }, { "a...b", "a…b" } })
	end)

	helpers.it("keeps the three dots of a spread", function()
		shows({ { "(...a", "(...a" }, { "[...a", "[...a" }, { "x, ...a", "x, ...a" }, { ",...a", ",...a" },
			{ "x ...a", "x …a" }, { "x ,x ...a", "x ,x …a" }, { "(...)", "(…)" }, { "x, ...1", "x, …1" } })
	end)
end)

helpers.describe("typography rules: punctuation signs", function()
	helpers.it("gives a glued sign its space and a typed space its no-break one", function()
		shows({ { "mot?", "mot" .. Q .. "?" }, { "mot ?", "mot" .. Q .. "?" }, { "5 ?", "5" .. Q .. "?" },
			{ ") ?", ")" .. Q .. "?" }, { "mot »?", "mot" .. CLOSE .. Q .. "?" }, { "é?", "é" .. Q .. "?" },
			{ "12?", "12" .. Q .. "?" }, { "a1:", "a1" .. C .. ":" }, { "ab:", "ab" .. C .. ":" },
			{ "é:", "é" .. C .. ":" }, { "c?", "c" .. Q .. "?" }, { "):", ")" .. C .. ":" } })
		helpers.assert_eq(trace("mot ?"), "spaces| ?|" .. Q .. "?")
		helpers.assert_eq(trace("mot?"), "spaces|?|" .. Q .. "?")
	end)

	helpers.it("leaves a sign alone where it is no punctuation", function()
		shows({ { " ?", " ?" }, { "?", "?" }, { "( ?", "( ?" }, { "]:", "]:" }, { "c:", "c:" }, { "a::", "a::" }, { "a:b:", "a:b:" },
			{ "12:", "12:" }, { "x http:", "x http:" }, { "HTTP:", "HTTP:" }, { "a/b?", "a/b?" }, { "mot-?", "mot-?" } })
	end)

	helpers.it("waits for the next character before keeping the conversion", function()
		shows({ { "mot?a", "mot?a" }, { "mot ?a", "mot ?a" }, { "mot? ", "mot" .. Q .. "? " },
			{ "mot?\t", "mot" .. Q .. "?\t" }, { "mot?\n", "mot" .. Q .. "?\n" }, { "mot?\r", "mot" .. Q .. "?\r" },
			{ "mot?\194\160", "mot" .. Q .. "?\194\160" }, { "mot??", "mot" .. Q .. "??" }, { "mot??a", "mot??a" },
			{ "mot?!)a", "mot?!)a" }, { "mot?? ", "mot" .. Q .. "?? " }, { "mot;)", "mot;)" } })
		helpers.assert_eq(trace("mot?a"), "spaces|?|" .. Q .. "?;restore|" .. Q .. "?a|?a")
	end)
end)

helpers.describe("typography rules: guillemets and dashes", function()
	helpers.it("spaces a guillemet typed as such", function()
		shows({ { "«", OPEN }, { "mot »", "mot" .. CLOSE }, { "mot»", "mot" .. CLOSE }, { "»", "»" },
			{ "mot" .. S .. "»", "mot" .. CLOSE }, { "mot\n»", "mot\n»" } })
		shows({ { "«mot»", "«mot»" } }, { language = "es" })
	end)

	helpers.it("does not double the space typed after an opening quote", function()
		shows({ { "« a", OPEN .. "a" }, { "«" .. S .. "a", OPEN .. "a" }, { "a" .. S .. " ", "a" .. S .. " " } })
		shows({ { "« a", OPEN .. "a" } }, { quotes = false })
		helpers.assert_eq(trace("« "), "spaces|«|" .. OPEN .. ";spaces|" .. S .. " |" .. S)
		local bare = { language = "fr", spaces = false, quotes = false }
		local engine = Typography.new(rules, bare)
		helpers.assert_nil(engine:typed(" ", OPEN, false, true))
		local quoting = Typography.new(rules, { language = "fr", quotes = true })
		helpers.assert_eq(quoting:typed(" ", OPEN, false, true).erase, S .. " ")
		local german = Typography.new(rules, { language = "de", spaces = true, quotes = true })
		helpers.assert_nil(german:typed(" ", OPEN, false, true))
	end)

	helpers.it("turns two hyphens standing alone into a dash", function()
		shows({ { "a -- ", "a — " }, { "-- ", "— " }, { "a\n-- ", "a\n— " }, { "a-- ", "a-- " }, { "- ", "- " },
			{ "a - ", "a - " }, { " ", " " } })
		shows({ { "a -- ", "a -- " } }, { dashes = false })
		helpers.assert_eq(trace("a -- "), "dashes|-- |— ")
		local engine = Typography.new(rules, { language = "fr", dashes = true })
		helpers.assert_nil(engine:typed(" ", "--", false, false), "the line start is unknown")
		helpers.assert_eq(engine:typed(" ", "--", false, true).insert, "— ")
	end)

	helpers.it("spaces a sign its space confirms after a number", function()
		shows({ { "étape 1: ", "étape 1" .. C .. ": " }, { "c: ", "c: " }, { "a ( : ", "a ( : " } })
		shows({ { "étape 1: ", "étape 1: " } }, { spaces = false })
		helpers.assert_eq(trace("1: "), "spaces|: |" .. C .. ": ")
		shows({ { "1: ", "1: " } }, { language = "de" })
	end)
end)

helpers.describe("typography rules: double quotes", function()
	helpers.it("opens and closes by what precedes", function()
		shows({ { '"', OPEN }, { '"a"', OPEN .. "a" .. CLOSE }, { '""', '""' }, { '"a "', OPEN .. "a “" },
			{ '"a "b"', OPEN .. "a “b”" }, { '"a "b" c"', OPEN .. "a “b” c" .. CLOSE }, { 'x "', "x " .. OPEN },
			{ '12"', '12"' } })
		helpers.assert_eq(trace('"a"'), 'quotes|"|' .. OPEN .. ';quotes|"|' .. CLOSE)
		helpers.assert_eq(trace('""'), 'quotes|"|' .. OPEN .. ';restore|' .. OPEN .. '"|""')
	end)

	helpers.it("leaves the quotes of code straight", function()
		shows({ { 'f("', 'f("' }, { 'git -m "', 'git -m "' }, { '--msg "', '--msg "' }, { '("', "(" .. OPEN },
			{ 'git -m  "', 'git -m  "' }, { '--msg   "', '--msg   "' },
			{ 'a-m "', "a-m " .. OPEN }, { '- "', "- " .. OPEN }, { '-1 "', "-1 " .. OPEN } })
	end)

	helpers.it("does not open an inner quote twice", function()
		shows({ { '"a “ "', OPEN .. 'a “ "' } })
		shows({ { '"a "', "“a “" } }, EN)
	end)

	helpers.it("closes over single quotes left straight", function()
		shows({ { '"a \'b\'"', OPEN .. "a 'b'" .. CLOSE } })
		shows({ { '"a -"', "“a -\"" } }, EN)
		local engine = Typography.new(rules, { language = "fr", quotes = true })
		helpers.assert_nil(engine:typed('"', "x '", false, true))
		helpers.assert_nil(engine:typed('"', 'say "x ', false, true), "a straight quotation stays straight")
	end)
end)

helpers.describe("typography rules: quoting habits and scripts", function()
	helpers.it("closes a quotation whose author types the inner space", function()
		shows({ { '" mot "', OPEN .. "mot" .. CLOSE }, { '" mot.\nfin. "', OPEN .. "mot.\nfin." .. CLOSE },
			{ '" mot\nfin "', OPEN .. "mot\nfin " .. OPEN }, { '" mot. "', OPEN .. "mot." .. CLOSE } })
		shows({ { '"a "', OPEN .. "a “" } })
	end)

	helpers.it("opens glued to the text in a script written without spaces", function()
		shows({ { '彼"', "彼「" }, { 'あ"', "あ「" }, { 'é"', 'é"' }, { '€"', '€"' }, { '"', "「" },
			{ 'あ"い"', "あ「い」" }, { '彼"は"と', "彼「は」と" } }, JA)
		shows({ { 'あ"', 'あ"' } })
	end)

	helpers.it("takes a Hebrew closing mark back when the word goes on", function()
		shows({ { '"כן"', "”כן”" }, { '"כן"ה', '”כן"ה' }, { '"כן" ', "”כן” " } }, HE)
		shows({ { 'x ”a"', "x ”a”" } }, SV)
		helpers.assert_eq(trace('"a"b', HE), 'quotes|"|”;quotes|"|”;restore|”b|"b')
	end)
end)

helpers.describe("typography rules: words and no-break spaces", function()
	helpers.it("keeps the dots of a path", function()
		shows({ { "/x...", "/x..." }, { "[/x...", "[/x..." } })
	end)

	helpers.it("keeps a no-break space typed away from the opening quote", function()
		local engine = Typography.new(rules, { language = "fr", spaces = true })
		helpers.assert_nil(engine:typed(S, "«x", false, true))
	end)
end)

helpers.describe("typography rules: what each switch owns", function()
	helpers.it("converts nothing for a switch that is off", function()
		shows({ { "l'", "l'" } }, { apostrophe = false })
		shows({ { '"a', '"a' } }, { quotes = false })
		shows({ { "a...", "a..." } }, { ellipsis = false })
		shows({ { "mot ? «a»", "mot ? «a»" } }, { spaces = false })
	end)
end)
