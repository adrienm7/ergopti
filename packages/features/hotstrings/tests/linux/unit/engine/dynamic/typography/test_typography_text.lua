--- tests/unit/hotstrings/engine/dynamic/typography/test_typography_text.lua

--- ==============================================================================
--- MODULE: Typography Text Reading
--- DESCRIPTION:
--- The characters, words and lines the typography rules read: each answer is
--- pinned at its boundary (code point ranges, word separators, code words).
--- ==============================================================================

local helpers = require("tests.helpers")
local Typography = require("hotstrings.engine.dynamic.typography")
local Text = require("hotstrings.engine.dynamic.typography.text")
local Json = require("core.text.engine.json")

local NBSP, NNBSP = "\194\160", "\226\128\175"

local handle = assert(io.open(helpers.driver_root() .. "/../_shared/hotstrings/data/typography.json", "rb"))
local rules = Typography.compile(assert(Json.decode(handle:read("*a"))))
handle:close()

local fr = Typography.new(rules, { language = "fr", apostrophe = true, quotes = true,
	spaces = true, ellipsis = true, dashes = true })

local function chars_of(text) return (Text.split(text)) end

--- An engine whose only letters are one code point range.
local function only_letters(first, last)
	return { rules = { letters = {}, data = { letters = { { first, last } } } } }
end

helpers.describe("typography text: characters", function()
	helpers.it("splits a text into its code points and counts them", function()
		local chars, count = Text.split("aé€😀\0")
		helpers.assert_eq(count, 5)
		helpers.assert_eq(table.concat(chars, "|"), "a|é|€|😀|\0")
		helpers.assert_eq(select(2, Text.split("")), 0)
	end)

	helpers.it("knows a single typed character from a sequence", function()
		for _, char in ipairs({ "a", "é", "€", "😀" }) do helpers.assert_eq(Text.is_single(char), true, char) end
		for _, text in ipairs({ "", "ab", NNBSP .. "?", "a ", " a" }) do
			helpers.assert_eq(Text.is_single(text), false, text)
		end
	end)

	helpers.it("builds the set of the characters of a text", function()
		local set = Text.set_of("aé")
		helpers.assert_eq(set["a"], true)
		helpers.assert_eq(set["é"], true)
		helpers.assert_nil(set["b"])
	end)

	helpers.it("accepts the ten ASCII digits and nothing around them", function()
		helpers.assert_eq(Text.is_digit("0"), true)
		helpers.assert_eq(Text.is_digit("9"), true)
		for _, char in ipairs({ "/", ":", "a", "12", "", "٣" }) do
			helpers.assert_eq(Text.is_digit(char), false, char)
		end
		helpers.assert_eq(Text.is_digit(nil), false)
	end)

	helpers.it("reads the exact code point of every UTF-8 length", function()
		local points = {
			{ "\0", 0 }, { "A", 65 }, { "\127", 127 }, { "\194\128", 128 }, { "é", 233 }, { "\223\191", 2047 },
			{ "\224\160\128", 2048 }, { "€", 8364 }, { "\239\191\191", 65535 },
			{ "\240\144\128\128", 65536 }, { "😀", 128512 },
		}
		for _, point in ipairs(points) do
			local char, code = point[1], point[2]
			helpers.assert_eq(Text.is_letter(only_letters(code, code), char), true, "U+" .. code)
			helpers.assert_eq(Text.is_letter(only_letters(code + 1, code + 9), char), false, "above " .. code)
			helpers.assert_eq(Text.is_letter(only_letters(code - 9, code - 1), char), false, "below " .. code)
		end
	end)

	helpers.it("answers the same for a letter asked twice, and no for nothing", function()
		local self = only_letters(65, 90)
		helpers.assert_eq(Text.is_letter(self, "A"), true)
		helpers.assert_eq(Text.is_letter(self, "A"), true)
		helpers.assert_eq(Text.is_letter(self, "a"), false)
		helpers.assert_eq(Text.is_letter(self, "a"), false)
		helpers.assert_eq(Text.is_letter(self, nil), false)
	end)

	helpers.it("lets a letter, a digit or an underscore end a name", function()
		for _, char in ipairs({ "a", "é", "7", "_" }) do helpers.assert_eq(Text.ends_name(fr, char), true, char) end
		for _, char in ipairs({ "-", " ", ".", "(" }) do helpers.assert_eq(Text.ends_name(fr, char), false, char) end
	end)
end)

helpers.describe("typography text: words and lines", function()
	helpers.it("finds where the letters ending at a place start", function()
		helpers.assert_eq(Text.letters_start(fr, chars_of("ab cd"), 5), 4)
		helpers.assert_eq(Text.letters_start(fr, chars_of("abcd"), 4), 1)
		helpers.assert_eq(Text.letters_start(fr, chars_of("ab4"), 3), 4)
		helpers.assert_eq(Text.letters_start(fr, chars_of("x1cd"), 4), 3)
	end)

	helpers.it("separates words at every kind of space and line break", function()
		for _, space in ipairs({ " ", "\t", "\n", "\r", NBSP, NNBSP }) do
			helpers.assert_eq(Text.word_start(fr, chars_of("ab" .. space .. "cd"), 5), 4, "#" .. space:byte(1))
		end
		helpers.assert_eq(Text.word_start(fr, chars_of("ab-cd"), 5), 1)
		helpers.assert_eq(Text.word_start(fr, chars_of("ab "), 3), 4)
	end)

	helpers.it("tells a path, an address, a call or a file name from a word", function()
		local function is_code(text, first, last)
			local chars, count = Text.split(text)
			return Text.is_code_word(fr, chars, first or 1, last or count)
		end
		for _, text in ipairs({ "a/b", "/usr", "me@x", "x_y", "f(", "a.b", "3.5", "x(1" }) do
			helpers.assert_eq(is_code(text), true, text)
		end
		for _, text in ipairs({ "mot", "(mot", "fin.", ".net", "-.b", "a.-", "-(", "a-b" }) do
			helpers.assert_eq(is_code(text), false, text)
		end
		-- The dot of a word ending there does not look past its end.
		helpers.assert_eq(is_code("a.b", 1, 2), false)
		-- The word starts at the parenthesis or the dot: what precedes is another word.
		helpers.assert_eq(is_code("a(", 2, 2), false)
		helpers.assert_eq(is_code("a.b", 2, 3), false)
	end)

	helpers.it("finds where the current line starts", function()
		helpers.assert_eq(Text.line_start(chars_of("ab\ncd"), 5), 4)
		helpers.assert_eq(Text.line_start(chars_of("ab\rcd"), 5), 4)
		helpers.assert_eq(Text.line_start(chars_of("abcd"), 4), 1)
		helpers.assert_eq(Text.line_start(chars_of("ab\n"), 3), 4)
	end)

	helpers.it("sees the beginning of a text until it fills the context", function()
		local limit = rules.data.context_chars
		helpers.assert_eq(Text.is_truncated(fr, limit - 1), false)
		helpers.assert_eq(Text.is_truncated(fr, limit), true)
		helpers.assert_eq(Text.is_truncated(fr, limit + 1), true)
	end)
end)

helpers.describe("typography text: the sides of the quotes", function()
	helpers.it("puts each quote of a language on its own side", function()
		local opening, closing = Text.quote_sides(rules, rules.data.languages.de)
		for _, char in ipairs({ "„", "‚" }) do
			helpers.assert_eq(opening[char], true, char)
			helpers.assert_nil(closing[char], char)
		end
		for _, char in ipairs({ "“", "‘" }) do
			helpers.assert_nil(opening[char], char)
			helpers.assert_eq(closing[char], true, char)
		end
		helpers.assert_eq(opening["("], true)
		helpers.assert_eq(closing[")"], true)
		helpers.assert_eq(rules.before_opening["“"], true, "the shared data is left alone")
	end)

	helpers.it("counts a mark that opens and closes as a closing one", function()
		local opening, closing = Text.quote_sides(rules, rules.data.languages.sv)
		helpers.assert_nil(opening["”"])
		helpers.assert_eq(closing["”"], true)
	end)

	helpers.it("lets a quotation start after a space, a break or an opener", function()
		for _, prev in ipairs({ " ", "\t", "\n", "\r", NBSP, NNBSP, "(", "«", "—" }) do
			helpers.assert_eq(Text.opens_word(fr, prev, false), true, "#" .. prev:byte(1))
		end
		for _, prev in ipairs({ "a", "1", ".", "»" }) do
			helpers.assert_eq(Text.opens_word(fr, prev, true), false, prev)
		end
		helpers.assert_eq(Text.opens_word(fr, nil, true), true)
		helpers.assert_eq(Text.opens_word(fr, nil, false), false)
	end)

	helpers.it("closes after a letter, a digit or closing punctuation", function()
		for _, prev in ipairs({ "a", "é", "0", ".", "»", "”" }) do
			helpers.assert_eq(Text.closes_after(fr, prev), true, prev)
		end
		for _, prev in ipairs({ " ", "«", "-", "(" }) do
			helpers.assert_eq(Text.closes_after(fr, prev), false, prev)
		end
		helpers.assert_eq(Text.closes_after(fr, nil), false)
	end)
end)
