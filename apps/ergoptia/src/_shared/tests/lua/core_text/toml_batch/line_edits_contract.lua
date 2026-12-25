--- _shared/tests/lua/core_text/toml_batch/line_edits_contract.lua

--- ==============================================================================
--- MODULE: TOML Line Edits Contract
--- DESCRIPTION:
--- Where planned edits land in a document: replaced, removed and added lines, and
--- the new tables that go to the end, or above a list that ends the file and must
--- keep its bytes. Every untouched line keeps its own bytes and line ending.
--- ==============================================================================

local M = {}

local LINE_EDITS = "core.text.engine.toml_codec.line_edits"
local SCANNER = "core.text.engine.toml_codec.record_scanner"
local MARK = "\239\187\191"
local NEW = { { section = "n", rows = { "k = 1\n", "l = 2\n" } }, { section = "o.p", rows = {} } }
local LIST = { "a", "list" }

-- Rows of (label, source, edits, document).
local LINES = {
	{ "no edit", "x = 1\r\n\n# c\ny = 2", {}, "x = 1\r\n\n# c\ny = 2" },
	{ "an empty document", "", {}, "" },
	{ "a replaced line brings its own ending", "x = 1\r\ny = 2\r\n", { replaced = { [1] = "x = 3\n" } }, "x = 3\ny = 2\r\n" },
	{ "a removed line", "x = 1\ny = 2\n", { removed = { [1] = true } }, "y = 2\n" },
	{ "a replacement wins over a removal", "x = [\n1]\ny = 2\n", { replaced = { [1] = "x = 3\n" }, removed = { [1] = true, [2] = true } }, "x = 3\ny = 2\n" },
	{ "lines added below one", "[a]\nx = 1\n", { added = { [1] = { "y = 2\n", "z = 3\n" } } }, "[a]\ny = 2\nz = 3\nx = 1\n" },
	{ "lines added below a removed one", "x = 1\ny = 2\n", { removed = { [1] = true }, added = { [1] = { "z = 3\n" } } }, "z = 3\ny = 2\n" },
	{ "lines added below a last line without an ending", "[a]", { added = { [1] = { "y = 2\n" } } }, "[a]\ny = 2\n" },
	{ "new tables at the end", "x = 1\n", { tables = NEW }, "x = 1\n\n[n]\nk = 1\nl = 2\n\n[o.p]\n" },
	{ "new tables in an empty document", "", { tables = NEW }, "\n[n]\nk = 1\nl = 2\n\n[o.p]\n" },
}

local TABLES = "[n]\nk = 1\nl = 2\n\n[o.p]\n"

-- Rows of (label, source, document) with new tables and a list at a.list.
local LISTS = {
	{ "above a list that ends the document", "x = 1\n[[a.list]]\ny = 1", "x = 1\n\n" .. TABLES .. "\n[[a.list]]\ny = 1" },
	{ "one blank line is enough", "x = 1\n \t\n[[a.list]]\n", "x = 1\n \t\n" .. TABLES .. "\n[[a.list]]\n" },
	{ "above its first element", "[z]\n[[a.list]]\n[[a.list]]\n", "[z]\n\n" .. TABLES .. "\n[[a.list]]\n[[a.list]]\n" },
	{ "a table inside the list belongs to it", "[z]\n[[a.list]]\n[a.list.b]\n", "[z]\n\n" .. TABLES .. "\n[[a.list]]\n[a.list.b]\n" },
	{ "above its last run of elements", "[[a.list]]\n[z]\n[[a.list]]\n", "[[a.list]]\n[z]\n\n" .. TABLES .. "\n[[a.list]]\n" },
	{ "above its comments", "x = 1\n\n # c\n#d\n[[a.list]]\n", "x = 1\n\n" .. TABLES .. "\n # c\n#d\n[[a.list]]\n" },
	{ "above a comment on the first line", "# c\n[[a.list]]\n", TABLES .. "\n# c\n[[a.list]]\n" },
	{ "a comment further up stays", "# c\n\n[[a.list]]\n", "# c\n\n" .. TABLES .. "\n[[a.list]]\n" },
	{ "a comment line inside a value is no comment", "x = [\n1,\n# c\n]\n[[a.list]]\n", "x = [\n1,\n# c\n]\n\n" .. TABLES .. "\n[[a.list]]\n" },
	{ "a value that ends like a comment", 'x = """\n# c"""\n[[a.list]]\n', 'x = """\n# c"""\n\n' .. TABLES .. "\n[[a.list]]\n" },
	{ "a list on the first line", "[[a.list]]\n", TABLES .. "\n[[a.list]]\n" },
	{ "a marked first line", MARK .. "[[a.list]]\n", MARK .. TABLES .. "\n[[a.list]]\n" },
	{ "another table ends the document", "[[a.list]]\n[z]\n", "[[a.list]]\n[z]\n\n" .. TABLES },
	{ "a parent of the list ends the document", "[[a.list]]\n[a]\n", "[[a.list]]\n[a]\n\n" .. TABLES },
	{ "a list of another case", "[[a.List]]\n", "[[a.List]]\n\n" .. TABLES },
	{ "a header no path can be read from", "[[a.list]]\n[q\r]\n", "[[a.list]]\n[q\r]\n\n" .. TABLES },
	{ "no header at all", "x = 1\n", "x = 1\n\n" .. TABLES },
}

--- Scans a source as the batch writer does and applies edits to it.
local function apply(source, edits)
	local scan = assert(require(SCANNER).scan_records(source, { quoted_headers = true }))
	return require(LINE_EDITS).apply(scan, { replaced = edits.replaced or {}, removed = edits.removed or {},
		added = edits.added or {}, tables = edits.tables or {}, list_path = edits.list_path, eol = edits.eol or "\n" })
end

--- Registers the contract.
--- @param helpers table Driver test API.
function M.register(helpers)
	local it, eq = helpers.it, helpers.assert_eq
	helpers.describe("toml line edits: where planned lines land", function()
		it("line edits change the planned lines only", function()
			for _, case in ipairs(LINES) do eq(apply(case[2], case[3]), case[4], case[1]) end
		end)

		it("line edits keep new tables out of a list that ends the document", function()
			for _, case in ipairs(LISTS) do
				eq(apply(case[2], { tables = NEW, list_path = LIST }), case[3], case[1])
			end
			eq(apply("[[a.list]]\n", { tables = NEW }), "[[a.list]]\n\n" .. TABLES, "a list nobody protects is an ordinary table")
			eq(apply("# c\n[[a.list]]\n", { list_path = LIST }), "# c\n[[a.list]]\n", "nothing moves without a new table")
			eq(apply("[z]\nx = 1\n# c\n[[a.list]]\ny = 1\n", { tables = NEW, list_path = LIST, removed = { [2] = true },
				added = { [1] = { "w = 1\n" } }, replaced = { [5] = "y = 2\n" } }),
				"[z]\nw = 1\n\n" .. TABLES .. "\n# c\n[[a.list]]\ny = 2\n", "other edits of the same document hold")
		end)

		it("(toml-line-breaks) line edits end what they add with the given break", function()
			local new = { { section = "n", rows = { "k = 1\r\n" } } }
			for _, case in ipairs({
				{ "[z]\r\nx = 1", "[z]\r\nx = 1\r\n[n]\r\nk = 1\r\n", nil },
				{ "[z]\r\n[[a.list]]\r\n", "[z]\r\n\r\n[n]\r\nk = 1\r\n\r\n[[a.list]]\r\n", LIST },
				{ "[[a.list]]\r\n", "[n]\r\nk = 1\r\n\r\n[[a.list]]\r\n", LIST },
			}) do eq(apply(case[1], { tables = new, list_path = case[3], eol = "\r\n" }), case[2]) end
			eq(apply("[z]", { added = { [1] = { "x = 1\r\n" } }, eol = "\r\n" }), "[z]\r\nx = 1\r\n")
		end)
	end)
end

return M
