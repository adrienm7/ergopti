--- tests/unit/hotstrings/engine/dynamic/typography/test_typography_engine.lua

--- ==============================================================================
--- MODULE: Typography Engine Memory
--- DESCRIPTION:
--- The compiled data, and what the engine remembers: the text a pause forgot,
--- an undone place, a provisional conversion, the open quotes and braces.
--- ==============================================================================

local helpers = require("tests.helpers")
local Typography = require("hotstrings.engine.dynamic.typography")
local Json = require("core.text.engine.json")

local handle = assert(io.open(helpers.driver_root() .. "/../_shared/hotstrings/data/typography.json", "rb"))
local raw = handle:read("*a")
handle:close()
local rules = Typography.compile(assert(Json.decode(raw)))

local S = rules.data.languages.fr.quote_space
local Q = rules.data.languages.fr.sign_spaces["?"]
local OPEN, CLOSE = "«" .. S, S .. "»"

local function engine(language)
	return Typography.new(rules, { language = language or "fr", apostrophe = true, quotes = true,
		spaces = true, ellipsis = true, dashes = true })
end

local function typed(self, char, before)
	return self:typed(char, before, before == "", true)
end

local function refusal(data)
	local ok, failure = pcall(Typography.compile, data)
	helpers.assert_eq(ok, false)
	return tostring(failure)
end

helpers.describe("typography engine: the compiled data", function()
	helpers.it("refuses data without its two tables", function()
		for _, data in ipairs({ "x", { code = {} }, { languages = {} }, { languages = {}, code = "x" } }) do
			helpers.assert_contains(refusal(data), "malformed data")
		end
		helpers.assert_contains(refusal(nil), "malformed data")
	end)

	helpers.it("names the list the data lacks", function()
		for _, name in ipairs({ "no_break", "signs", "before_opening", "before_closing", "sentence_ends",
			"before_spaced_sign", "before_glued_sign" }) do
			local data = Json.decode(raw)
			data[name] = nil
			helpers.assert_contains(refusal(data), "the data lacks " .. name)
		end
		for _, name in ipairs({ "word_chars", "after_apostrophe", "after_ellipsis", "spread_openers",
			"string_prefixes", "url_schemes" }) do
			local data = Json.decode(raw)
			data.code[name] = nil
			helpers.assert_contains(refusal(data), "the data lacks code." .. name)
		end
	end)

	helpers.it("refuses a language the data does not hold", function()
		local ok, failure = pcall(Typography.new, rules, { language = "xx" })
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(failure), "unknown language xx")
	end)

	helpers.it("starts with no memory", function()
		local self = engine()
		helpers.assert_eq(self.held, "")
		helpers.assert_eq(self.held_is_fresh, false)
		helpers.assert_eq(self.spaced_quote, false)
		helpers.assert_eq(self.quote_open, false)
		helpers.assert_eq(self.quote_open_on_line, false)
		helpers.assert_eq(self.braces, 0)
	end)
end)

helpers.describe("typography engine: what a pause forgets", function()
	helpers.it("keeps the last characters the context holds", function()
		local self = engine()
		local limit = rules.data.context_chars
		self:hold("Z" .. string.rep("é", limit - 1))
		helpers.assert_eq(self.held, "Z" .. string.rep("é", limit - 1))
		self:hold("Y")
		helpers.assert_eq(self.held, string.rep("é", limit - 1) .. "Y")
	end)

	helpers.it("finds the opening quote after one pause, not after a second", function()
		local self = engine()
		self:hold(OPEN .. "mot")
		helpers.assert_nil(typed(self, "a", ""))
		helpers.assert_eq(typed(self, '"', "a").insert, CLOSE)
		self = engine()
		self:hold(OPEN .. "mot")
		helpers.assert_nil(typed(self, "a", ""))
		helpers.assert_nil(typed(self, "b", ""))
		helpers.assert_eq(self.held, "")
		helpers.assert_eq(typed(self, '"', "ab"), nil)
	end)

	helpers.it("stops adding the held text once the buffer fills the context", function()
		local limit = rules.data.context_chars
		local self = engine()
		self:hold('"x ')
		local short = string.rep("a ", limit / 2 - 1) .. "m"
		helpers.assert_nil(typed(self, "?", short), "the straight quotation held is code")
		helpers.assert_eq(typed(self, "?", short .. "o").insert, Q .. "?")
	end)

	helpers.it("remembers an edit that reached into the held text", function()
		local self = engine()
		self:hold("a --")
		helpers.assert_eq(typed(self, " ", "").insert, "— ")
		helpers.assert_eq(self.held, "a ")
		self = engine()
		self:hold("x ")
		helpers.assert_eq(self:typed(" ", "--", false, true).insert, "— ")
		helpers.assert_eq(self.held, "x ")
	end)

	helpers.it("accepts the buffer as a function or a text", function()
		local self = engine()
		helpers.assert_eq(self:typed("?", function() return "mot" end, false, true).insert, Q .. "?")
		helpers.assert_eq(typed(engine(), "?", "mot").insert, Q .. "?")
	end)
end)

helpers.describe("typography engine: provisional conversions", function()
	helpers.it("forgets the conversion when a key types several characters", function()
		local self = engine()
		typed(self, "?", "mot")
		helpers.assert_nil(typed(self, "ab", "mot" .. Q .. "?"))
		helpers.assert_nil(typed(self, "a", "mot" .. Q .. "?ab"))
	end)

	helpers.it("forgets the conversion when the text no longer ends with it", function()
		local self = engine()
		typed(self, "?", "mot")
		helpers.assert_nil(typed(self, "a", "autre chose"))
	end)

	helpers.it("gives the typed text back as an edit Backspace does not undo", function()
		local self = engine()
		typed(self, "?", "mot")
		local edit = typed(self, "a", "mot" .. Q .. "?")
		helpers.assert_eq(edit.kind, "restore")
		helpers.assert_eq(edit.erase, Q .. "?a")
		helpers.assert_eq(edit.insert, "?a")
		helpers.assert_eq(edit.undoable, false)
	end)

	helpers.it("drops a conversion it then finds to be code", function()
		local self = engine()
		helpers.assert_nil(typed(self, "?", "a == b"))
		helpers.assert_nil(self.provisional)
	end)
end)

helpers.describe("typography engine: quotes and braces", function()
	helpers.it("remembers whether a quotation was opened or closed", function()
		local self = engine()
		typed(self, '"', "x ")
		helpers.assert_eq(self.quote_open, true)
		helpers.assert_eq(self.quote_open_on_line, true)
		typed(self, "\n", "x " .. OPEN)
		helpers.assert_eq(self.quote_open, true)
		helpers.assert_eq(self.quote_open_on_line, false)
		self.spaced_quote = true
		helpers.assert_eq(typed(self, '"', OPEN .. "mot").insert, CLOSE)
		helpers.assert_eq(self.quote_open, false)
		helpers.assert_eq(self.quote_open_on_line, false)
		helpers.assert_eq(self.spaced_quote, false)
	end)

	helpers.it("keeps the typing habit through an inner quote", function()
		local self = engine()
		self.spaced_quote = true
		self.quote_open, self.quote_open_on_line = true, true
		helpers.assert_eq(typed(self, '"', OPEN .. "a (").insert, "“")
		helpers.assert_eq(self.spaced_quote, true)
	end)

	helpers.it("keeps the quote state through an edit that is no quotation", function()
		local self = engine()
		self.quote_open, self.spaced_quote = true, true
		helpers.assert_eq(typed(self, ".", "a..").insert, "…")
		helpers.assert_eq(self.quote_open, true)
		helpers.assert_eq(self.spaced_quote, true)
	end)

	helpers.it("restores the quote state when the quotes are given back", function()
		local self = engine()
		typed(self, '"', "")
		helpers.assert_eq(typed(self, '"', OPEN).kind, "restore")
		helpers.assert_eq(self.quote_open, false)
		helpers.assert_eq(self.quote_open_on_line, false)
		self = engine("he")
		typed(self, '"', "")
		typed(self, "a", "”")
		typed(self, '"', "”a")
		helpers.assert_eq(typed(self, "b", "”a”").kind, "restore")
		helpers.assert_eq(self.quote_open, true)
		helpers.assert_eq(self.quote_open_on_line, true)
	end)

	helpers.it("counts the braces typed", function()
		local self = engine()
		helpers.assert_nil(typed(self, "{", "a "))
		helpers.assert_eq(self.braces, 1)
		helpers.assert_nil(typed(self, "}", "a {"))
		helpers.assert_eq(self.braces, 0)
	end)

	helpers.it("forgets everything when the caret moves", function()
		local self = engine()
		self:hold("{ ")
		typed(self, "{", "a")
		self.quote_open, self.quote_open_on_line, self.spaced_quote = true, true, true
		self:forget()
		helpers.assert_eq(self.held, "")
		helpers.assert_eq(self.braces, 0)
		helpers.assert_eq(self.quote_open, false)
		helpers.assert_eq(self.quote_open_on_line, false)
		helpers.assert_eq(self.spaced_quote, false)
	end)
end)

helpers.describe("typography engine: an undone place", function()
	--- An engine whose conversion of `?` after `before` was undone.
	local function undone(before)
		local self = engine()
		self:undone(typed(self, "?", before).erase)
		return self
	end

	helpers.it("leaves the place alone once the edit was undone", function()
		local self = undone("mot")
		helpers.assert_nil(typed(self, "?", "mot"))
		helpers.assert_nil(self.provisional)
		helpers.assert_eq(typed(self, "?", "autre").insert, Q .. "?")
	end)

	helpers.it("only remembers an undo of the last edit", function()
		local self = engine()
		typed(self, "?", "mot")
		self:undone("something else")
		helpers.assert_eq(typed(self, "?", "mot").insert, Q .. "?")
		self = engine()
		typed(self, "?", "mot")
		typed(self, "x", "mot")
		self:undone("?")
		helpers.assert_eq(typed(self, "?", "mot").insert, Q .. "?")
		engine():undone("?")
	end)

	helpers.it("applies further on in the same text", function()
		local self = undone("mot")
		helpers.assert_eq(typed(self, "?", "mot? et").insert, Q .. "?")
		self = engine()
		self:undone(typed(self, "'", "l").erase)
		helpers.assert_eq(typed(self, "«", "l'").insert, OPEN)
	end)

	helpers.it("tells a short beginning from the same words further on", function()
		helpers.assert_eq(typed(undone("mot"), "?", "le mot").insert, Q .. "?")
		local short = "a" .. string.rep(" b", 15)
		helpers.assert_eq(#short, 31)
		helpers.assert_eq(typed(undone(short), "?", "x " .. short).insert, Q .. "?")
		local full = "ab" .. string.rep(" b", 15)
		helpers.assert_eq(#full, 32)
		helpers.assert_nil(typed(undone(full), "?", "x " .. full))
	end)

	helpers.it("recognizes a long place by its last 32 characters", function()
		local tail = "cd" .. string.rep(" e", 15)
		helpers.assert_nil(typed(undone("zzz " .. tail), "?", "yyy " .. tail))
		helpers.assert_eq(typed(undone("zzz " .. tail), "?", "zzz Xd" .. tail:sub(3)).insert, Q .. "?")
	end)

	helpers.it("guards the latest of two identical places", function()
		local place = "cd" .. string.rep(" e", 15)
		local self = undone(place)
		helpers.assert_nil(typed(self, "?", place .. "? " .. place))
	end)
end)

helpers.describe("typography engine: the edges of an undone place", function()
	--- An engine whose conversion of `?` after `before` was undone.
	local function undone(before)
		local self = engine()
		self:undone(typed(self, "?", before).erase)
		return self
	end

	helpers.it("reads the undone text literally", function()
		helpers.assert_nil(typed(undone("a (100% b"), "?", "a (100% b"))
	end)

	helpers.it("tells a short beginning one character further", function()
		helpers.assert_eq(typed(undone("mot"), "?", "xmot").insert, Q .. "?")
	end)

	helpers.it("looks no further back than 32 characters", function()
		local tail = "cd" .. string.rep(" e", 15)
		helpers.assert_nil(typed(undone("zzz " .. tail), "?", "zzzQ" .. tail))
	end)

	helpers.it("forgets the undone place and the pending conversion", function()
		local self = undone("mot")
		self:forget()
		helpers.assert_eq(typed(self, "?", "mot").insert, Q .. "?")
		self:forget()
		helpers.assert_nil(typed(self, "a", "mot" .. Q .. "?"))
		self = engine()
		local edit = typed(self, "?", "mot")
		self:forget()
		self:undone(edit.erase)
		helpers.assert_eq(typed(self, "?", "mot").insert, Q .. "?")
	end)
end)

helpers.describe("typography engine: a closing mark typed by hand", function()
	-- Longer than the text the engine reads, on one line: only its memory is left.
	local long = string.rep("a", rules.data.context_chars + 1) .. " "

	helpers.it("closes the quotation it remembers past a long text", function()
		for _, before_mark in ipairs({ "mot ", "mot" .. S }) do
			local self = engine()
			typed(self, '"', "")
			typed(self, "»", "« " .. before_mark)
			local edit = typed(self, '"', long)
			helpers.assert_eq(edit and edit.insert, OPEN)
		end
	end)

	helpers.it("still knows an unclosed quotation past a long text", function()
		local self = engine()
		typed(self, '"', "")
		local edit = typed(self, '"', long)
		helpers.assert_eq(edit and edit.insert, rules.data.languages.fr.inner_open)
	end)
end)

--- Text long enough that its beginning, and any quotation opened there, is no
--- longer seen: only the engine's memory tells that one is open.
local function scrolled(tail)
	return string.rep("a ", rules.data.context_chars / 2) .. tail
end

--- An engine that opened a quotation itself, further back than the context.
local function quoting(language)
	local self = engine(language)
	typed(self, '"', "x ")
	return self
end

helpers.describe("typography engine: a quotation longer than the context", function()
	helpers.it("ends when its closing mark is typed by hand", function()
		local self = quoting("es")
		helpers.assert_eq(typed(self, '"', scrolled("mot")).insert, "»")
		self = quoting("es")
		helpers.assert_nil(typed(self, "»", scrolled("mot")))
		helpers.assert_nil(typed(self, '"', scrolled("mot")))
	end)

	helpers.it("stays open when another conversion is taken back", function()
		local self = quoting()
		typed(self, "?", scrolled("mot"))
		helpers.assert_eq(typed(self, "a", scrolled("mot" .. Q .. "?")).kind, "restore")
		helpers.assert_eq(typed(self, '"', scrolled("mot?a")).insert, CLOSE)
	end)

	helpers.it("does not nest a quote typed after a carriage return", function()
		local self = quoting()
		helpers.assert_nil(typed(self, "\r", "x " .. OPEN .. "mot"))
		helpers.assert_eq(typed(self, '"', scrolled("")).insert, OPEN)
	end)
end)

helpers.describe("typography engine: what an undo restored", function()
	helpers.it("is forgotten when Backspace gave something else back first", function()
		local self = engine()
		local edit = typed(self, "?", "mot")
		self:undone("zz")
		self:undone(edit.erase)
		helpers.assert_eq(typed(self, "?", "mot").insert, edit.insert)
	end)

	helpers.it("is left alone when the user deletes it and types it again", function()
		local self = engine()
		local edit = typed(self, '"', "")
		self:undone(edit.erase)
		helpers.assert_nil(typed(self, "a", '"'))
		helpers.assert_nil(typed(self, '"', ""))
	end)
end)

helpers.describe("typography engine: the spaces typed by habit", function()
	helpers.it("survive a closing guillemet typed by hand", function()
		local self = engine()
		typed(self, '"', "")
		helpers.assert_eq(typed(self, " ", OPEN).insert, S)
		typed(self, "»", OPEN .. "mot ")
		local edit = typed(self, '"', OPEN .. "mot" .. CLOSE .. " «" .. S .. "autre ")
		helpers.assert_eq(edit.erase, ' "')
		helpers.assert_eq(edit.insert, CLOSE)
	end)

	helpers.it("are learned from an ordinary space only", function()
		local self = engine()
		typed(self, '"', "")
		helpers.assert_eq(typed(self, S, OPEN).insert, S)
		helpers.assert_eq(typed(self, '"', OPEN .. "mot ").insert, "“")
	end)

	helpers.it("are a French habit: an English space after a quote is kept", function()
		helpers.assert_nil(typed(engine("en"), " ", "“" .. S))
	end)
end)

helpers.describe("typography engine: what each language converts", function()
	helpers.it("names an inner quote and a guillemet's space by their kind", function()
		local opened = typed(engine("cs"), '"', "„a ")
		helpers.assert_eq(opened.insert, "‚")
		helpers.assert_eq(opened.kind, "quotes")
		local closed = typed(engine("pl"), '"', "„a «b")
		helpers.assert_eq(closed.insert, "»")
		helpers.assert_eq(closed.kind, "quotes")
		for _, before in ipairs({ "mot", "mot " }) do
			helpers.assert_eq(typed(engine(), "»", before).kind, "spaces", before)
		end
	end)

	helpers.it("leaves a quote mark typed as such where it takes no space", function()
		helpers.assert_nil(typed(engine("pl"), "„", ""))
	end)

	helpers.it("quotes after a suffix and a no-break space, which is prose", function()
		helpers.assert_eq(typed(engine(), '"', "le suffixe -eur" .. S).insert, OPEN)
	end)

	helpers.it("leaves a fence of four backticks as code", function()
		helpers.assert_nil(typed(engine(), "'", "````\nl"))
		helpers.assert_eq(typed(engine(), "'", "l").insert, "’")
	end)

	helpers.it("sets an apostrophe after a quotation left straight and closed", function()
		helpers.assert_eq(typed(engine(), "'", "le 'a ' mot").insert, "’")
	end)

	helpers.it("points an unknown language at the line that asked for it", function()
		local asked
		local ok, failure = pcall(function()
			asked = debug.getinfo(1, "l").currentline + 1
			local made = Typography.new(rules, { language = "xx" })
			return made
		end)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(failure), "test_typography_engine.lua:" .. asked .. ":")
	end)
end)
