--- tests/unit/core/text/toml/test_record_editor_boundaries.lua

--- ==============================================================================
--- MODULE: TOML Record Editor Boundaries
--- DESCRIPTION:
--- Exact output bytes for every branch of the record editor: which table and
--- which record are touched, what a duplicate, a multiline value or a header
--- comment does, where a missing field is inserted and with which line ending,
--- and each refusal. The file patched is the user's own, so one byte too many
--- or a neighbour table edited is lost user data.
--- ==============================================================================

local helpers = require("tests.helpers")
local Editor = require("core.text.engine.toml.record_editor")

--- Runs a table of { name, source, value, expected, options, header, field }.
local function cases(list)
	for _, case in ipairs(list) do
		helpers.it(case[1], function()
			local patched, detail = Editor.patch_table_field(case[2], case.header or "[t]", case.field or "f",
				case[3], case.options)
			helpers.assert_nil(detail)
			helpers.assert_eq(patched, case[4])
		end)
	end
end

local REMOVE = { remove_empty_section = true }

helpers.describe("record editor: which record", function()
	cases({
		{ "replaces only in the target table", "[u]\nf = 1\n[t]\nf = 2\n[v]\nf = 3\n", "9",
			"[u]\nf = 1\n[t]\nf = 9\n[v]\nf = 3\n" },
		{ "leaves a field before any table", "f = 1\n[t]\nf = 2\n", "9", "f = 1\n[t]\nf = 9\n" },
		{ "uses only the first occurrence of the table", "[t]\nf = 1\n[u]\n[t]\nf = 2\n", "9",
			"[t]\nf = 9\n[u]\n[t]\nf = 2\n" },
		{ "does not take an array of tables for a table", "[[t]]\nf = 1\n[t]\nf = 2\n", "9",
			"[[t]]\nf = 1\n[t]\nf = 9\n" },
		{ "does not take a longer path", "[t.a]\nf = 1\n[t]\nf = 2\n", "9", "[t.a]\nf = 1\n[t]\nf = 9\n" },
		{ "does not take a shorter path", "[a]\nf = 1\n[a.t]\nf = 2\n", "9",
			"[a]\nf = 1\n[a.t]\nf = 9\n", header = "[a.t]" },
		{ "compares every segment", "[a.x]\nf = 1\n[a.t]\nf = 2\n", "9",
			"[a.x]\nf = 1\n[a.t]\nf = 9\n", header = "[a.t]" },
		{ "does not take a dotted or another key", "[t]\nf.x = 1\ng = 2\n", "9", "[t]\nf = 9\nf.x = 1\ng = 2\n" },
		{ "finds an indented record", "  [t]  \n  f = 1\n", "9", "  [t]  \nf = 9\n" },
		{ "collapses duplicates onto the first", "[t]\nf = 1\ng = 0\nf = 2\nh = 0\nf = [\n3,\n]\n", "9",
			"[t]\nf = 9\ng = 0\nh = 0\n" },
		{ "removes every duplicate", "[t]\nf = 1\ng = 0\nf = 2\n", nil, "[t]\ng = 0\n" },
		{ "reads a header-like line inside an array as data", "[t]\ng = [\n[u]\n]\nf = 1\n", "9",
			"[t]\ng = [\n[u]\n]\nf = 9\n" },
		{ "reads a field-like line inside a multiline string as data",
			"[t]\ng = \"\"\"\nf = 1\n\"\"\"\nf = 2\n", "9", "[t]\ng = \"\"\"\nf = 1\n\"\"\"\nf = 9\n" },
		{ "replaces a whole multiline string", "[t]\nf = \"\"\"\n[u]\nx\n\"\"\"\ng = 1\n", "9",
			"[t]\nf = 9\ng = 1\n" },
		{ "reads the table after a line that assigns nothing", "junk {\n[t]\njunk # g = [\nf = 1\n", "9",
			"junk {\n[t]\njunk # g = [\nf = 9\n" },
		{ "reads a bracket inside a bare value as its text (bare-value-bracket)", "[u]\ng = 1 [\nh = a{\n[t]\nf = 1\n", "9",
			"[u]\ng = 1 [\nh = a{\n[t]\nf = 9\n" },
		{ "does not extend a field over the next multiline value", "[t]\nf = 1\ng = [\n2,\n]\n", "9",
			"[t]\nf = 9\ng = [\n2,\n]\n" },
	})
end)

helpers.describe("record editor: comments on a replaced record", function()
	cases({
		{ "keeps a comment with no space before it", "[t]\nf = 1#c\n", "9", "[t]\nf = 9#c\n" },
		{ "keeps the tabs and spaces before it", "[t]\nf = 1 \t# c\n", "9", "[t]\nf = 9 \t# c\n" },
		{ "ignores a hash inside a string", "[t]\nf = \"a # b\"\n", "9", "[t]\nf = 9\n" },
		{ "drops a comment inside a multiline record, keeps the last one",
			"[t]\nf = [ # one\n1, # two\n] # last\n", "9", "[t]\nf = 9 # last\n" },
		{ "keeps the line ending of the last physical line", "[t]\nf = [\n1,\r\n]\r\ng = 2\n", "9",
			"[t]\nf = 9\r\ng = 2\n" },
	})
end)

helpers.describe("record editor: line endings", function()
	cases({
		{ "handles carriage returns alone", "[t]\rf = 1\rg = 2\r", "9", "[t]\rf = 9\rg = 2\r" },
		{ "handles a carriage return before a later line feed", "[t]\rf = 1\ng = 2", "9", "[t]\rf = 9\ng = 2" },
		{ "handles a line feed before a later carriage return", "[t]\nf = 1\rg = 2", "9", "[t]\nf = 9\rg = 2" },
		{ "inserts under the header with its ending", "[t]\r\ng = 2\n", "9", "[t]\r\nf = 9\r\ng = 2\n" },
		{ "takes the ending before an unterminated header", "a = 1\r[t]", "9", "a = 1\r[t]\rf = 9" },
		{ "takes the nearest preceding ending", "a = 1\r\nb = 1\r[t]", "9", "a = 1\r\nb = 1\r[t]\rf = 9" },
	})
end)

helpers.describe("record editor: appending a missing table", function()
	cases({
		{ "into an empty file", "", "9", "[t]\nf = 9" },
		{ "after an unterminated line", "a = 1", "9", "a = 1\n\n[t]\nf = 9" },
		{ "after a terminated line", "a = 1\n", "9", "a = 1\n\n[t]\nf = 9\n" },
		{ "after a blank line without a second one", "a = 1\n\n", "9", "a = 1\n\n[t]\nf = 9\n" },
		{ "with the last ending used", "a = 1\nb = 2\r\n", "9", "a = 1\nb = 2\r\n\r\n[t]\r\nf = 9\r\n" },
		{ "not at all for a removal", "a = 1\n", nil, "a = 1\n" },
	})
end)

helpers.describe("record editor: removing an emptied table", function()
	cases({
		{ "drops the header of the last table", "[t]\nf = 1\n", nil, "", options = REMOVE },
		{ "keeps it when another value remains", "[t]\nf = 1\ng = 2\n", nil, "[t]\ng = 2\n", options = REMOVE },
		{ "keeps it when a value follows a comment", "[t]\nf = 1\n# c\n\ng = 2\n", nil,
			"[t]\n# c\n\ng = 2\n", options = REMOVE },
		{ "drops it when only comments and blanks remain before the next table",
			"[t]\n# c\n\nf = 1\n[u]\ng = 2\n", nil, "# c\n\n[u]\ng = 2\n", options = REMOVE },
		{ "drops the target header, not the first line", "a = 1\n[t]\nf = 1\n", nil, "a = 1\n", options = REMOVE },
		{ "keeps it without the option", "[t]\nf = 1\n", nil, "[t]\n" },
		{ "keeps it when the option is not exactly true", "[t]\nf = 1\n", nil, "[t]\n",
			options = { remove_empty_section = "yes" } },
		{ "keeps it on a replacement", "[t]\nf = 1\n", "9", "[t]\nf = 9\n", options = REMOVE },
	})
end)

helpers.describe("record editor: refusals", function()
	helpers.it("refuses an unterminated record", function()
		for _, source in ipairs({ "[t]\nf = [\n1,\n", "[t]\nf = \"\"\"\nx\n", "g = {\n" }) do
			local patched, detail = Editor.patch_table_field(source, "[t]", "f", "9")
			helpers.assert_nil(patched)
			helpers.assert_eq(detail, "unterminated TOML assignment")
		end
	end)

	helpers.it("refuses each invalid argument", function()
		local invalid = {
			{ 1, "[t]", "f", "9" }, { "", 1, "f", "9" }, { "", "[t]", 1, "9" }, { "", "[t]", "", "9" },
			{ "", "[t]", "f", 9 }, { "", "[t]", "f", false },
		}
		for index, args in ipairs(invalid) do
			local patched, detail = Editor.patch_table_field(args[1], args[2], args[3], args[4])
			helpers.assert_nil(patched, "case " .. index)
			helpers.assert_eq(detail, "invalid TOML patch arguments", "case " .. index)
		end
	end)

	helpers.it("reports the continuation state line by line", function()
		local depth, quote = Editor.advance_continuation("a = [", 0, nil)
		helpers.assert_eq(depth, 1)
		helpers.assert_nil(quote)
		depth, quote = Editor.advance_continuation("\"\"\"", depth, quote)
		helpers.assert_eq(depth, 1)
		helpers.assert_eq(quote, "\"\"\"")
		depth, quote = Editor.advance_continuation("\"\"\" ]", depth, quote)
		helpers.assert_eq(depth, 0)
		helpers.assert_nil(quote)
	end)
end)

helpers.describe("record editor: unusual headers and endings", function()
	cases({
		{ "keeps a last line of one byte without an ending", "[t]\nf = 1\nx", "9", "[t]\nf = 9\nx" },
		{ "keeps a one-byte source", "x", "9", "x\n\n[t]\nf = 9" },
		{ "does not take a table for an array of tables", "[t]\nf = 1\n", "9",
			"[t]\nf = 1\n\n[[t]]\nf = 9\n", header = "[[t]]" },
		{ "passes over a malformed header", "[oops\n[t]\nf = 1\n", "9", "[oops\n[t]\nf = 9\n" },
		{ "appends a malformed target header as given", "[t]\nf = 1\n", "9", "[t]\nf = 1\n\noops\nf = 9\n",
			header = "oops" },
	})
end)

return true
