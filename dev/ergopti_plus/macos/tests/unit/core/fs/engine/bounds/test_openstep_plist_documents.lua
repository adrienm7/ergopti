--- tests/unit/core/fs/engine/bounds/test_openstep_plist_documents.lua

--- ==============================================================================
--- MODULE: OpenStep Property List Documents
--- DESCRIPTION:
--- The exact value of every escape, character class and container the reader
--- accepts, and the exact fault position of every document it refuses.
---
--- WHY: the enabled input sources are read through this parser at boot. A wrong
--- byte in a layout name makes the driver believe the layout is not installed,
--- and a partial value reads as "this source is disabled".
--- ==============================================================================

local helpers = require("tests.helpers")
local Plist = require("core.fs.engine.openstep_plist")

--- Declares one case per { document, value } pair.
local function decodes(cases)
	for _, case in ipairs(cases) do
		helpers.it("decodes " .. case[1]:gsub("\n", "\\n"), function()
			local value, err = Plist.decode(case[1])
			helpers.assert_nil(err)
			helpers.assert_eq(value, case[2])
		end)
	end
end

--- Declares one case per { document, error } pair.
local function refuses(cases)
	for _, case in ipairs(cases) do
		helpers.it("refuses " .. tostring(case[1]):gsub("\n", "\\n"), function()
			local value, err = Plist.decode(case[1])
			helpers.assert_nil(value)
			helpers.assert_eq(err, case[2])
		end)
	end
end





-- ==========================
-- ==========================
-- ======= 1/ Scalars =======
-- ==========================
-- ==========================

helpers.describe("openstep scalars", function()
	decodes({
		{ "aZ09_$+/:.-", "aZ09_$+/:.-" },
		{ " \n\tabc \n", "abc" },
		{ '""', "" },
		{ '" a = (b); "', " a = (b); " },
		{ [["\a\b\f\n\r\t\v\"\\\'"]], "\a\b\f\n\r\t\v\"\\'" },
		{ [["\0\7\12\177\1234\78"]], "\0\7\n\127S4\0078" },
		{ [["\U0"]], "\0" }, { [["\U41"]], "A" }, { [["\U7f"]], "\u{7F}" }, { [["\U80"]], "\u{80}" },
		{ [["\U3a9"]], "\u{3A9}" }, { [["\U07FF"]], "\u{7FF}" }, { [["\U0800"]], "\u{800}" },
		{ [["\U20ac"]], "\u{20AC}" }, { [["\Ud7ff"]], "\u{D7FF}" }, { [["\Ue000"]], "\u{E000}" },
		{ [["\Uffff"]], "\u{FFFF}" }, { [["\U00e75"]], "\u{E7}5" }, { [["\U41g"]], "Ag" },
		{ [["\Ud800\Udc00"]], "\u{10000}" }, { [["\Ud808\Udf45x"]], "\u{12345}x" },
		{ [["\Ud8bf\Udfff"]], "\u{3FFFF}" }, { [["\Ud8c0\Udc00"]], "\u{40000}" },
		{ [["\Udbff\Udfff"]], "\u{10FFFF}" }, { [["\Ud83d\Ude00\Ud83d\Ude01"]], "\u{1F600}\u{1F601}" },
		{ "<>", "" }, { "<41 4a\n6F>", "AJo" }, { "<ff00>", "\255\0" },
	})

	refuses({
		{ "@", "unexpected character at 1" }, { "  é", "unexpected character at 3" }, { ")", "unexpected character at 1" },
		{ 'x"y"', "trailing content at 2" }, { "a b", "trailing content at 2" }, { '"a" b', "trailing content at 4" },
		{ ' "ab', "unterminated string at 2" }, { [["a\]], "unknown escape at 3" },
		{ [["a\q"]], "unknown escape at 3" }, { [["\8"]], "unknown escape at 2" },
		{ [["\Ug"]], "invalid \\U escape at 2" },
		{ [["\200"]], "non-ASCII octal escape at 2" }, { [["\777"]], "non-ASCII octal escape at 2" },
		{ [["\Ud83d"]], "unpaired surrogate at 8" }, { [["\Ud83dx\Ude00"]], "unpaired surrogate at 8" },
		{ [["\Ud83d\n\Ude00"]], "unpaired surrogate at 8" }, { [["\Ud83d\Ud83d\Ude00"]], "unpaired surrogate at 14" },
		{ [["\Ud83d\U0041\Ude00"]], "unpaired surrogate at 14" }, { [["\Udbff\U0041"]], "unpaired surrogate at 14" },
		{ [["\Ud800\U0041"]], "unpaired surrogate at 14" },
		{ [["\Udc00"]], "unpaired surrogate at 8" }, { [["\Udfff"]], "unpaired surrogate at 8" },
		{ " <41", "unterminated data at 2" }, { "<4>", "invalid data at 1" }, { " <4g>", "invalid data at 2" },
		{ "<41>x", "trailing content at 5" },
	})

	-- An octal escape between the two halves used to join them around it.
	refuses({ { [["\Ud83d\101\Ude00"]], "unpaired surrogate at 8" } })
end)





-- =============================
-- =============================
-- ======= 2/ Containers =======
-- =============================
-- =============================

helpers.describe("openstep containers", function()
	decodes({
		{ "()", {} }, { "( )", {} }, { "{}", {} }, { "{ }", {} },
		{ "(a)", { "a" } }, { "(a,)", { "a" } }, { "( a , \"b\" , <43> , )", { "a", "b", "C" } },
		{ "((a),(b,c),{})", { { "a" }, { "b", "c" }, {} } },
		{ "{a=b;}", { a = "b" } }, { "{ \"a b\" = ( 1 ) ; c = { d = e; } ; }", { ["a b"] = { "1" }, c = { d = "e" } } },
		{ "{a=1;a=2;}", { a = "2" } },
	})

	refuses({
		{ "(", "unexpected end at 2" }, { "(a", "expected , or ) at 3" }, { "(a b)", "expected , or ) at 4" },
		{ "(a;", "expected , or ) at 3" }, { "(,)", "unexpected character at 2" }, { "(a,,b)", "unexpected character at 4" },
		{ "(a,", "unexpected end at 4" }, { "(a) )", "trailing content at 4" },
		{ "{", "unexpected end at 2" }, { "{ a }", "expected = at 5" }, { "{a=}", "unexpected character at 4" },
		{ "{a = b}", "expected ; at 7" }, { "{(a)=b;}", "non-string key at 2" }, { "{ {} = b;}", "non-string key at 3" },
		{ " {a=b; ", "unterminated dictionary at 2" }, { "{a=b;} x", "trailing content at 7" },
		{ "({a=b;}, \"c", "unterminated string at 10" },
	})
end)





-- ====================================
-- ====================================
-- ======= 3/ Document Identity =======
-- ====================================
-- ====================================

helpers.describe("openstep document identity", function()
	refuses({ { "", "empty document" }, { " \n\t", "empty document" }, { false, "document is not a string" },
		{ 42, "document is not a string" } })

	helpers.it("tells an array from a dictionary at every depth", function()
		local value = Plist.decode("(() , {}, { a = (); b = {}; })")
		helpers.assert_eq(Plist.is_array(value), true)
		helpers.assert_eq(Plist.is_array(value[1]), true)
		helpers.assert_eq(Plist.is_array(value[2]), false)
		helpers.assert_eq(Plist.is_array(value[3].a), true)
		helpers.assert_eq(Plist.is_array(value[3].b), false)
	end)

	helpers.it("recognises only the arrays it decoded", function()
		for _, foreign in ipairs({ {}, { "a" }, "()", 1, true }) do helpers.assert_eq(Plist.is_array(foreign), false) end
		helpers.assert_eq(Plist.is_array(nil), false)
	end)

	helpers.it("does not keep a decoded document alive", function()
		local held = setmetatable({ Plist.decode("(a, b)") }, { __mode = "v" })
		collectgarbage()
		collectgarbage()
		helpers.assert_nil(held[1])
	end)
end)

return true
