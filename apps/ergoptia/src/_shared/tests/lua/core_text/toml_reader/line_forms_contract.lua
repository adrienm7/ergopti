--- _shared/tests/lua/core_text/toml_reader/line_forms_contract.lua

--- ==============================================================================
--- MODULE: TOML Reader Line Forms Contract
--- DESCRIPTION:
--- Fixes what one line of a hotstring file gives, field by field: the record of
--- an entry, the short forms a declared hotstring section accepts, the plain
--- `key = value` lines of the other sections and the inline tables of the
--- metadata. toml_entry_reader_contract.lua covers the common entry forms and
--- their cost; these cases cover the exact record and the edges of each value.
--- ==============================================================================

local M = {}

local Fixtures = require("tests.lua.core_text.toml_reader.fixtures")

-- Only a section `sections_order` lists accepts the short entry forms.
local HOTSTRING_PREAMBLE = '[_meta]\nsections_order = ["words"]\n[[words]]\n'
-- Long enough that one instruction a character would dwarf every fixed cost.
local LONG_RUN = 20000
local PLAIN_PREAMBLE = "[words]\n"
-- A line that misjudges its own end would swallow or refuse this one.
local NEXT_LINE = '\n"last" = { output = "kept" }\n'

--- Builds the complete record of a table-form entry.
--- @param trigger string Trigger of the entry.
--- @param fields table Fields that differ from an entry that only declares an output.
--- @return table record
local function record(trigger, fields)
	local result = {
		trigger = trigger, output = "", is_word = false, auto_expand = false, is_case_sensitive = false,
		is_case_sensitive_strict = false, final_result = false, template = false, enabled = true,
	}
	for key, value in pairs(fields) do result[key] = value end
	return result
end

--- Builds the complete record of a `"trigger" = "text"` entry.
--- @param trigger string
--- @param output string
--- @return table record
local function simple_record(trigger, output)
	return {
		trigger = trigger, output = output, is_word = true, auto_expand = false, is_case_sensitive = false,
		is_case_sensitive_strict = false, final_result = true,
	}
end

local LAST = record("last", { output = "kept" })

-- One line of a hotstring section and the exact record it gives.
local ENTRY_RECORDS = {
	{ '"a" = { output = "b" }', record("a", { output = "b" }) },
	{ '"a" = { output = "", is_word = true, auto_expand = true, is_case_sensitive = true, is_case_sensitive_strict = true, final_result = true, template = true, enabled = true }',
		record("a", { is_word = true, auto_expand = true, is_case_sensitive = true,
			is_case_sensitive_strict = true, final_result = true, template = true }) },
	{ '"a" = { output = "b", is_word = false, enabled = false, template = false }', record("a", { output = "b", enabled = false }) },
	-- An action may type nothing, and its fields are carried as written.
	{ '"a" = { action = "open" }', record("a", { action = "open" }) },
	{ '"a" = { action = "open", workflow = "w", erase_trigger = false, output = "t" }',
		record("a", { action = "open", workflow = "w", erase_trigger = false, output = "t" }) },
	{ '"a" = { action = false }', record("a", { action = false }) },
	{ '"a" = { output = "b", alternatives = ["c", "d"], pick = "menu" }',
		record("a", { output = "b", alternatives = { "c", "d" }, pick = "menu" }) },
	-- A field of the wrong type is not promoted to a valid one.
	{ '"a" = { output = "b", template = "yes", priority = "75", conflicts = "de" }', record("a", { output = "b" }) },
	-- Only a whole number in the range is a priority.
	{ '"a" = { output = "b", priority = -1.5 , conflicts = [] }', record("a", { output = "b", conflicts = {} }) },
	{ '"a" = { output = "b", priority = 12 , conflicts = [] }', record("a", { output = "b", priority = 12, conflicts = {} }) },
	{ '"a" = { output = "b", priority = 100 }', record("a", { output = "b", priority = 100 }) },
	{ '"a" = { output = "b", priority = 101 }', record("a", { output = "b" }) },
	-- That range is the priority's alone: another number is carried as written.
	{ '"a" = { output = "b", pick = 150 }', record("a", { output = "b", pick = 150 }) },
	{ '"a" = { priority = high, output = "b" }', record("a", { output = "b" }) },
	{ '"a" = { output = "b", priority = 5 ]', record("a", { output = "b" }) },
	-- A member with no value or an unknown shape ends the table without a refusal.
	{ '"a" = { output = "b", is_word }', record("a", { output = "b" }) },
	-- An array's strings may hold the characters that end an array or a member.
	{ '"a" = { conflicts = [ "d]" , "e,n" ,], output = "b" }', record("a", { output = "b", conflicts = { "d]", "e,n" } }) },
	-- Each value ends exactly where it is written, with no separator needed.
	{ '"a" = { conflicts = ["de"]is_word = true auto_expand = false output = "b"priority = 5}',
		record("a", { output = "b", conflicts = { "de" }, is_word = true, priority = 5 }) },
	{ '"a" = {is_word=true,auto_expand=false,output="b"}', record("a", { output = "b", is_word = true }) },
	{ '"a" = { template = falseis_word = true, enabled = truepriority = 5, output = "b" }',
		record("a", { output = "b", is_word = true, priority = 5 }) },
	-- A value that spans lines belongs to its entry, its comments left out.
	{ '"a" = { conflicts = [ # "xx",\n\t"de",\r\n\n\t# "yy",\n\t"en"# "zz"\n], output = "b" } # note',
		record("a", { output = "b", conflicts = { "de", "en" } }) },
	-- A triple-quoted text is the text between its quotes, over one line or more.
	{ '"a" = { output = """x "y" \\u00e9""", priority = 5 }', record("a", { output = 'x "y" é', priority = 5 }) },
	{ '"a" = { output = """""", is_word = true }', record("a", { is_word = true }) },
	{ '"a" = { output = """x"""""} priority = 5', record("a", { output = 'x""' }) },
	{ '"a" = { output = """\\"""x""" }', record("a", { output = '"""x' }) },
	{ '"a" = { output = """x\\\\""", pick = """""a"\\"""b""" }', record("a", { output = "x\\", pick = '""a""""b' }) },
	{ '"a" = { output = """\none # two\r\n[three]\n""", conflicts = ["""de"""] }',
		record("a", { output = "one # two\n[three]\n", conflicts = { "de" } }) },
	{ '"a" = { output = """one \\\n   two""" }', record("a", { output = "one two" }) },
	{ '"a" = """x""" # note', simple_record("a", "x") },
	{ 'x = """\nb\n"""', simple_record("x", "b\n") },
	-- The closing brace ends the entry: text after it is never a member.
	{ '"a" = { output = "b"} priority = 5', record("a", { output = "b" }) },
	{ '"a" = { output = "b\\\\"} priority = 5', record("a", { output = "b\\" }) },
	{ '"a" = { output = "b", conflicts = ["de"]} priority = 5', record("a", { output = "b", conflicts = { "de" } }) },
	{ '"a" = { output = "b", is_word = true} priority = 5', record("a", { output = "b", is_word = true }) },
	{ '"a" = { output = "b", is_word = false} priority = 5', record("a", { output = "b" }) },
	{ '"a" = { output = "b", priority = 7} is_word = true', record("a", { output = "b", priority = 7 }) },
	-- Escapes at each end of a string, and an empty trigger.
	{ '"\\"a\\\\" = { output = "\\\\\\"b\\"" }', record('"a\\', { output = '\\"b"' }) },
	{ '"" = { output = "b" }', record("", { output = "b" }) },
	-- The short forms of a declared hotstring section.
	{ 'x-_9Z={ output = "b" }', record("x-_9Z", { output = "b" }) },
	{ 'x = "b"', simple_record("x", "b") },
	{ '"a" = ""', simple_record("a", "") },
	{ '"a" = "b" # note', simple_record("a", "b") },
	-- A literal text may be empty, and a backslash before its end escapes nothing.
	{ '"a" = \'\'', simple_record("a", "") },
	{ '"a" = \'\'\'C:\\dir\\\'\'\'', simple_record("a", "C:\\dir\\") },
	{ '"a" = "b"# note', simple_record("a", "b") },
}

-- Lines of a hotstring section that refuse the whole document.
local REFUSED_ENTRIES = {
	'"a" = "b" x', '"a" = "b"x', '"a" = "b" "c"', '"a" = "b\\q"', '"a" = "\1"',
	'"a\\q" = { output = "b" }', '"a', 'word { output = "b" }', 'word', '"a"',
	'"a" = { output = "b", conflicts = [1] }', '"a" = { output = "b", conflicts = ["d\\q"] }',
	'"a" = { output = "b", conflicts = ["de", 1] }', '"a" = { output = "b", conflicts = [, "de"] }',
	-- Only the entry reader looks at the text of an empty trigger.
	'"" = "b\\q"', '"" = "b',
	'"a" = { output = """b\\q""" }', '"a" = """b""" x', '"a" = """b""""""', '"""a""" = { output = "b" }',
	'"a" = { output = "b", is_word = true, is_word = true }', '"a" = { output = "b", pick = "x\\q" }',
	-- The array comes first: the plain-value reader could not see the damage after it.
	'"a" = { conflicts = ["de"], output = "b", output = "c" }', '"a" = { conflicts = ["de"], output = "b", output }',
	'"a" = { conflicts = ["de"], output = "b\\q" }',
}

-- One line of a plain section, the key it gives and its value.
local PLAIN_VALUES = {
	{ 'k = "text"', "k", "text" },
	{ 'k = ""', "k", "" },
	{ '"a b" = "text"', "a b", "text" },
	{ '"a b" = 5', "a b", 5 },
	{ 'k = """x"y""" # note', "k", 'x"y' },
	{ 'k = """\n[x]\n"""', "k", "[x]\n" },
	{ 'k = { a = """x""", b = 1 }', "k", { a = "x", b = 1 } },
	{ 'Key_9 = -1.5', "Key_9", -1.5 },
	{ 'k=5', "k", 5 },
	{ 'k-9 = 5', "k-9", 5 },
	{ 'k-9 = "text"', "k-9", "text" },
	{ 'k = 5# note', "k", 5 },
	{ 'k = 57\t# note', "k", 57 },
	{ 'k = true', "k", true },
	{ 'k = true # note', "k", true },
	{ 'k = false # note', "k", false },
	-- Only braces make an entry of a quoted name.
	{ '"k" = 5 output = "b"', "k", 5 },
	{ 'k = {}', "k", {} },
	{ 'k = { a = "x", b = 1.5, c = true, d = false }', "k", { a = "x", b = 1.5, c = true, d = false } },
	{ 'k = {a="x",b=12,c=true,d=false}', "k", { a = "x", b = 12, c = true, d = false } },
	{ 'k = {a=false,b=true,pt-BR_9 = 12}', "k", { a = false, b = true, ["pt-BR_9"] = 12 } },
	{ 'k = {a=12}', "k", { a = 12 } },
	{ 'k = {a=true}', "k", { a = true } },
	{ 'k = {a=false}', "k", { a = false } },
	{ 'k = { a = "}", b = 12 }', "k", { a = "}", b = 12 } },
	{ 'k = { a = "x" } b = 1', "k", { a = "x" } },
	-- A table that spans lines is read whole, its comments left out.
	{ 'k = {\n a = 1, # }, a = 3\n b = "#"\n}', "k", { a = 1, b = "#" } },
	{ 'k = { # a = 3\n a = 1\n}', "k", { a = 1 } },
	-- A member written without a value is dropped, the others stay.
	{ 'k = { b = 1, a = }', "k", { b = 1 } },
	-- Lines that hold no readable value leave the section as it was.
	{ 'k = word', nil },
	-- The section's own list of entries is not a value a line may replace.
	{ 'entries = 5', nil },
	{ '"entries" = { a = 1 }', nil },
	{ 'k =', nil },
	{ 'k "text"', nil },
	{ 'k', nil },
	{ '= 5', nil },
	{ '"" = 5', nil },
	{ 'k = { "a" = 1 }', nil },
	{ 'k = { a 1 }', nil },
	{ 'k = { = 1 }', nil },
	{ 'k = { a = word }', nil },
	{ 'k = { a = word, b = 1 }', nil },
	{ 'k = { a = 1 b }', nil },
}

-- Lines of a plain section that refuse the whole document.
local REFUSED_PLAIN = {
	'k = "text\\q"', 'k = "text', '"k\\q" = 5', '"k" 5', '"k"',
	'k = """b\\q"""', 'k = { a = """b\\q""" }', 'k = { a = 1, a = 2 }', 'k = { a = "x\\q" }',
}

--- Pins the entries of a hotstring section.
--- @param helpers table The driver's test helpers.
local function register_entries(helpers)
	local Reader = require("core.text.engine.toml_codec.reader")

	helpers.describe("TOML reader line forms", function()
		helpers.it("(toml-reader-entries) gives the exact record of each entry form", function()
			for _, case in ipairs(ENTRY_RECORDS) do
				local document, committed = Reader.parse_text(HOTSTRING_PREAMBLE .. case[1] .. NEXT_LINE)
				helpers.assert_eq(committed, true, "accepted: " .. case[1])
				helpers.assert_eq(document.sections.words, { description = "", entries = { case[2], LAST } }, case[1])
			end
		end)

		helpers.it("(toml-reader-entries) refuses the whole document for a damaged entry", function()
			for _, line in ipairs(REFUSED_ENTRIES) do
				local document, committed = Reader.parse_text(HOTSTRING_PREAMBLE .. line .. NEXT_LINE)
				helpers.assert_eq(committed, false, "refused: " .. line)
				helpers.assert_eq(document, Fixtures.empty_document(), "a refusal gives no partial document: " .. line)
			end
		end)

		helpers.it("(toml-reader-entries) keeps the short forms to declared hotstring sections", function()
			-- The same three lines: values in a plain section, entries in a declared one.
			local lines = '"bbq" = "text"\npar = { output = "b" }\nk = "v"\n"a" = { output = "b" }\n'
			local plain = Reader.parse_text(PLAIN_PREAMBLE .. lines)
			helpers.assert_eq(plain.sections.words, {
				description = "", entries = { record("a", { output = "b" }) },
				bbq = "text", par = { output = "b" }, k = "v",
			}, "an undeclared section keeps plain values")
			local declared = Reader.parse_text(HOTSTRING_PREAMBLE .. lines)
			helpers.assert_eq(declared.sections.words, {
				description = "", entries = {
					simple_record("bbq", "text"), record("par", { output = "b" }),
					simple_record("k", "v"), record("a", { output = "b" }),
				},
			}, "a declared section reads each line as an entry")
		end)

		helpers.it("(toml-reader-entries) keeps a declared section's other values as plain values", function()
			local document, committed = Reader.parse_text(HOTSTRING_PREAMBLE .. 'k = 5\n= 5\né = 5\n"t" = { is_word = true }\n')
			helpers.assert_eq(committed, true)
			helpers.assert_eq(document.sections.words, { description = "", entries = {}, k = 5, t = { is_word = true } })
		end)
	end)
end

--- Pins the plain values, and the names one section may define.
--- @param helpers table The driver's test helpers.
local function register_plain_values(helpers)
	local Reader = require("core.text.engine.toml_codec.reader")

	helpers.describe("TOML reader line forms", function()
		helpers.it("(toml-reader-entries) gives the exact value of each plain line", function()
			for _, case in ipairs(PLAIN_VALUES) do
				local document, committed = Reader.parse_text(PLAIN_PREAMBLE .. case[1] .. NEXT_LINE)
				helpers.assert_eq(committed, true, "accepted: " .. case[1])
				local expected = { description = "", entries = { LAST } }
				if case[2] then expected[case[2]] = case[3] end
				helpers.assert_eq(document.sections.words, expected, case[1])
			end
		end)

		helpers.it("(toml-reader-entries) jumps over the characters of a long text", function()
			local Instructions = require("tests.lua.core.instruction_count")
			local run = ("x"):rep(LONG_RUN)
			for _, quote in ipairs({ '"', '"""' }) do
				-- A quote of the text itself: the run after it is searched for on its own.
				local text = (#quote > 1 and 'x"' or "") .. run
				local source = PLAIN_PREAMBLE .. "k = " .. quote .. text .. quote .. "\n"
				helpers.assert_eq(Reader.parse_text(source).sections.words.k, text)
				-- The codec keeps the text it just decoded: the second read costs the reader's own work.
				local cost = Instructions.of(function() Reader.parse_text(source) end)
				helpers.assert_true(cost < LONG_RUN, "less than one instruction a character: " .. cost)
			end
		end)

		helpers.it("(toml-reader-entries) refuses the whole document for a damaged plain value", function()
			for _, line in ipairs(REFUSED_PLAIN) do
				local document, committed = Reader.parse_text(PLAIN_PREAMBLE .. line .. NEXT_LINE)
				helpers.assert_eq(committed, false, "refused: " .. line)
				helpers.assert_eq(document, Fixtures.empty_document(), "a refusal gives no partial document: " .. line)
			end
		end)

		helpers.it("(toml-reader-entries) refuses one name defined twice in a section, never across sections", function()
			for _, lines in ipairs({
				'"a" = { output = "b" }\n"a" = { output = "c" }',
				'"a" = { output = "b" }\na = 5',
				'a = 5\n"a" = { output = "b" }',
				"a = 5\na = 5",
				-- A value that cannot be read still takes its name.
				"a = word\na = 5",
			}) do
				local document, committed = Reader.parse_text("[one]\n" .. lines .. "\n")
				helpers.assert_eq(committed, false, "two definitions: " .. lines)
				helpers.assert_eq(document, Fixtures.empty_document(), "neither definition is kept: " .. lines)
				local split, accepted = Reader.parse_text("[one]\n" .. lines:gsub("\n", "\n[two]\n") .. "\n")
				helpers.assert_eq(accepted, true, "one definition per section: " .. lines)
				helpers.assert_eq(split.sections_order, { "one", "two" })
			end
			local _, distinct = Reader.parse_text('[one]\na = 1\nb = 1\n"c" = { output = "d" }\n"d" = { output = "d" }\n')
			helpers.assert_eq(distinct, true, "distinct names share a section")
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	register_entries(helpers)
	register_plain_values(helpers)
end

return M
