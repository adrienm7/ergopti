--- tests/unit/hotstrings/engine/dynamic/typography/test_typography_code.lua

--- ==============================================================================
--- MODULE: Typography Code Context
--- DESCRIPTION:
--- What tells code from prose before the caret: open quotes and braces, a
--- fence, a marked line, a call, a string literal and a straight quotation.
--- ==============================================================================

local helpers = require("tests.helpers")
local Typography = require("hotstrings.engine.dynamic.typography")
local Text = require("hotstrings.engine.dynamic.typography.text")
local Code = require("hotstrings.engine.dynamic.typography.code")
local Json = require("core.text.engine.json")

local handle = assert(io.open(helpers.driver_root() .. "/../_shared/hotstrings/data/typography.json", "rb"))
local rules = Typography.compile(assert(Json.decode(handle:read("*a"))))
handle:close()

local LIMIT = rules.data.context_chars

local function engine(language, quotes)
	return Typography.new(rules, { language = language or "fr", apostrophe = true, quotes = quotes ~= false,
		spaces = true, ellipsis = true, dashes = true })
end

local function open_quotes(text, self)
	local chars, count = Text.split(text)
	local open = Code.open_quotes(self or engine(), chars, count)
	return table.concat({ tostring(open.outer), tostring(open.outer_on_line), open.inner,
		tostring(open.straight), tostring(open.straight_on_line) }, " ")
end

local function braces(text, self)
	local chars, count = Text.split(text)
	return Code.open_braces(self or engine(), chars, count)
end

local function is_code(text, start_known, self)
	local chars, count = Text.split(text)
	if start_known == nil then start_known = true end
	return Code.is_code(self or engine(), text, chars, count, start_known) == true
end

local function closes_straight(text)
	local chars, count = Text.split(text)
	return Code.closes_straight_quote(engine(), chars, count)
end

--- A text that fills the context and ends with `tail`.
local function long(tail)
	return string.rep("a ", LIMIT) .. tail
end

helpers.describe("typography code: open quotes", function()
	helpers.it("follows the outer quotes of the language and their line", function()
		helpers.assert_eq(open_quotes("mot"), "false false 0 false false")
		helpers.assert_eq(open_quotes("« a"), "true true 0 false false")
		helpers.assert_eq(open_quotes("« a »"), "false false 0 false false")
		helpers.assert_eq(open_quotes("« a\nb"), "true false 0 false false")
		helpers.assert_eq(open_quotes("« a\rb"), "true false 0 false false")
	end)

	helpers.it("counts the inner quotes of the line, never below zero", function()
		helpers.assert_eq(open_quotes("“a"), "false false 1 false false")
		helpers.assert_eq(open_quotes("“a“b"), "false false 2 false false")
		helpers.assert_eq(open_quotes("“a”"), "false false 0 false false")
		helpers.assert_eq(open_quotes("””“"), "false false 1 false false")
		helpers.assert_eq(open_quotes("“a\nb"), "false false 0 false false")
	end)

	helpers.it("follows a straight quotation on the line, an inch mark apart", function()
		helpers.assert_eq(open_quotes('"a'), "false false 0 true true")
		helpers.assert_eq(open_quotes('"a"'), "false false 0 false true")
		helpers.assert_eq(open_quotes('"5"'), "false false 0 false true")
		helpers.assert_eq(open_quotes('12"'), "false false 0 false false")
		helpers.assert_eq(open_quotes('a"'), "false false 0 false false")
		helpers.assert_eq(open_quotes('"a\nb'), "false false 0 false false")
	end)

	helpers.it("reads a quote that both opens and closes by its place", function()
		helpers.assert_eq(open_quotes("a ”b", engine("sv")), "true true 0 false false")
		helpers.assert_eq(open_quotes("”b", engine("sv")), "true true 0 false false")
		helpers.assert_eq(open_quotes("a ”b”", engine("sv")), "false false 0 false false")
		helpers.assert_eq(open_quotes("„a“", engine("de")), "false false 0 false false")
	end)

	helpers.it("remembers the quotation of a text longer than the context", function()
		local self = engine()
		self.quote_open, self.quote_open_on_line = true, true
		helpers.assert_eq(open_quotes(long("b"), self), "true true 0 false false")
		helpers.assert_eq(open_quotes("b", self), "false false 0 false false")
		self.quote_open_on_line = false
		helpers.assert_eq(open_quotes(long("b"), self), "true false 0 false false")
		self.quote_open, self.quote_open_on_line = false, true
		helpers.assert_eq(open_quotes(long("b"), self), "false false 0 false false")
	end)
end)

helpers.describe("typography code: braces", function()
	helpers.it("counts the braces still open, smileys apart", function()
		helpers.assert_eq(braces("a{"), 1)
		helpers.assert_eq(braces("{a{"), 2)
		helpers.assert_eq(braces("{}"), 0)
		helpers.assert_eq(braces("}{"), 1)
		helpers.assert_eq(braces("{{}"), 1)
		helpers.assert_eq(braces(":{"), 0)
		helpers.assert_eq(braces(";{"), 0)
		helpers.assert_eq(braces("{ :}"), 1)
		helpers.assert_eq(braces("{ ;}"), 1)
	end)

	helpers.it("counts on from memory once the beginning is out of sight", function()
		local self = engine()
		self.braces = 2
		helpers.assert_eq(braces(long("{"), self), 3)
		helpers.assert_eq(braces(long("}"), self), 1)
		self.braces = 0
		helpers.assert_eq(braces(long("}"), self), 0)
	end)

	helpers.it("treats an open brace as code, from memory for a long text", function()
		helpers.assert_eq(is_code("{ mot"), true)
		helpers.assert_eq(is_code("{} mot"), false)
		local self = engine()
		self.braces = 1
		helpers.assert_eq(is_code(long("mot"), true, self), true)
		self.braces = 0
		helpers.assert_eq(is_code("{ " .. long("mot"), true, self), false)
	end)
end)

helpers.describe("typography code: fences, markers and calls", function()
	helpers.it("treats an open fence as code until it is closed", function()
		helpers.assert_eq(is_code("```\nmot"), true)
		helpers.assert_eq(is_code("```\n```\nmot"), false)
		helpers.assert_eq(is_code("``````\nmot"), false)
		helpers.assert_eq(is_code("`````\nmot"), true)
		helpers.assert_eq(is_code("``\nmot"), false)
	end)

	helpers.it("treats a formula as code only when its line start is known", function()
		helpers.assert_eq(is_code("=SOMME", true), true)
		helpers.assert_eq(is_code("  =a", true), true)
		helpers.assert_eq(is_code("\t=a", true), true)
		helpers.assert_eq(is_code("=SOMME", false), false)
		helpers.assert_eq(is_code("a\n=b", false), true)
		helpers.assert_eq(is_code("a=b"), false)
	end)

	helpers.it("treats every line marker as code on the current line only", function()
		for _, marker in ipairs(rules.data.code.line_markers) do
			helpers.assert_eq(is_code("a " .. marker .. " b"), true, marker)
		end
		helpers.assert_eq(is_code("a == b\nmot"), false)
	end)

	helpers.it("treats the parentheses of a call as code", function()
		for _, text in ipairs({ "f(x", "_(x", "3(x", "a.f( x", "f((x", "(f(x", "f(a) g(x", ")f(x", "a\nf(x" }) do
			helpers.assert_eq(is_code(text), true, text)
		end
		for _, text in ipairs({ "(x", "f (x", "f(a) mot", ")(x", "f(x) (y", "f(\nmot", "))(x" }) do
			helpers.assert_eq(is_code(text), false, text)
		end
	end)

	helpers.it("treats a straight quotation as code only when quotes are converted", function()
		helpers.assert_eq(is_code('"abc'), true)
		helpers.assert_eq(is_code('"abc"'), false)
		helpers.assert_eq(is_code('"abc', true, engine("fr", false)), false)
	end)
end)

helpers.describe("typography code: literals and straight quotes", function()
	helpers.it("knows the prefix of a string literal", function()
		local function is_prefix(text)
			local chars, count = Text.split(text)
			return Code.is_string_prefix(engine(), chars, count)
		end
		for _, text in ipairs({ "f", "F", "rb", "x=br", "( u", "l'f" }) do
			helpers.assert_eq(is_prefix(text), true, text)
		end
		for _, text in ipairs({ "x", "elf", "l’f", "" }) do helpers.assert_eq(is_prefix(text), false, text) end
	end)

	helpers.it("closes a single quotation left straight", function()
		for _, text in ipairs({ "'mot", "say 'mot", "f'abc", "'a", "'.", "' ab", "a\n'mot" }) do
			helpers.assert_eq(closes_straight(text), true, text)
		end
		for _, text in ipairs({ "mot", "'mot' et", "5'ab", "l'abc", "'mot\net ab", "'ab' cd" }) do
			helpers.assert_eq(closes_straight(text), false, text)
		end
	end)

	helpers.it("reads one letter after a space as an elision", function()
		helpers.assert_eq(closes_straight("'tain, j"), false)
		helpers.assert_eq(closes_straight("' a"), false)
		helpers.assert_eq(closes_straight("'tain, ja"), true)
		helpers.assert_eq(closes_straight("'tain,-j"), true)
	end)
end)

helpers.describe("typography code: edges", function()
	helpers.it("lowers the inner count by one", function()
		helpers.assert_eq(open_quotes("“a“b”"), "false false 1 false false")
	end)

	helpers.it("counts fences in pairs, without overlapping them", function()
		helpers.assert_eq(is_code("```\n```\n```\nmot"), true)
		helpers.assert_eq(is_code("````\nmot"), true)
	end)

	helpers.it("reads a formula after an empty first line and a marker at a line start", function()
		helpers.assert_eq(is_code("\n=a", false), true)
		helpers.assert_eq(is_code("->b", false), true)
	end)
end)
