--- _shared/tests/lua/core_text/toml_batch/lines_contract.lua

--- ==============================================================================
--- MODULE: TOML Batch Lines Contract
--- DESCRIPTION:
--- The document a batch yields when settings live on plain or quoted lines under a
--- header, on dotted lines, or nowhere yet. Whole documents are compared, so a lost
--- comment, line ending or neighbour fails as surely as a wrong value.
--- ==============================================================================

local M = {}

local WRITER = "core.text.engine.toml_codec.writer"
local Rows = require("tests.lua.core_text.toml_batch.rows")
local set, del, literal, prepare, check, KEPT = Rows.set, Rows.del, Rows.literal, Rows.prepare, Rows.check, Rows.KEPT

local function register_edits(helpers)
	local it, Writer = helpers.it, require(WRITER)

	it("batch shapes edit the line that holds a key and nothing else", function()
		check(helpers, Writer, {
			{ "a value is replaced", "[a]\nx = 1\ny = 2\n", { set("a", "y", 3) }, "[a]\nx = 1\ny = 3\n" },
			{ "a line is removed", "[a]\nx = 1\ny = 2\n", { del("a", "x") }, "[a]\ny = 2\n" },
			{ "every kind of value", "[a]\nx = 1\n", { set("a", "x", { "s", true, { k = 2 } }) }, '[a]\nx = ["s", true, { k = 2 }]\n' },
			{ "a value over several lines goes as a whole", "[a]\nx = [\n1,\n2]\ny = 2\n", { set("a", "x", "t") }, '[a]\nx = "t"\ny = 2\n' },
			{ "a deleted value over several lines", "[a]\nx = [\n1,\n2]\ny = 2\n", { del("a", "x") }, "[a]\ny = 2\n" },
			{ "the line ending of the last physical line stays", "[a]\r\nx = 1\r\ny = [\r\n2]\r\n", { set("a", "x", 5), set("a", "y", 6) },
				"[a]\r\nx = 5\r\ny = 6\r\n" },
			{ "a file without a final line ending gets none", "[a]\nx = 1", { set("a", "x", 2) }, "[a]\nx = 2" },
			{ "the requested spelling of a key wins", "[a]\nX = 1\n", { set("a", "x", 2) }, "[a]\nx = 2\n" },
			{ "case of a section is not significant", "[A]\nx = 1\n", { set("a", "x", "s") }, '[A]\nx = "s"\n' },
			{ "a quoted line keeps a bare key bare", '[a]\n"x" = 1\n', { set("a", "x", 2) }, "[a]\nx = 2\n" },
			{ "a key outside the bare alphabet is quoted", '[a]\n"x y" = 1\n', { set("a", "x y", 2) }, '[a]\n"x y" = 2\n' },
			{ "a quoted dot is one literal key", '[a]\n"x.y" = 1\nx.y = 2\n', { literal("a", "x.y", 3) }, '[a]\n"x.y" = 3\nx.y = 2\n' },
			{ "a key the source lacks needs no removal", "[a]\nx = 1\n", { del("a", "y"), del("b", "y") }, KEPT },
			{ "an empty batch", "[a]\nx = 1\n", {}, KEPT },
			{ "an unrelated twin table is left alone", "[A]\nx = 1\n[a]\ny = 1\n[b]\nz = 1\n", { set("b", "z", 2) },
				"[A]\nx = 1\n[a]\ny = 1\n[b]\nz = 2\n" },
			{ "infinity is not a finite number to verify", "[a]\nx = 1\n", { set("a", "x", math.huge) }, "[a]\nx = +inf\n" },
			{ "negative infinity", "[a]\nx = 1\n", { set("a", "x", -math.huge) }, "[a]\nx = -inf\n" },
			{ "not a number", "[a]\nx = 1\n", { set("a", "x", 0 / 0) }, "[a]\nx = nan\n" },
			{ "a UTF-8 mark before the first header", "\239\187\191[a]\nx = 1\n", { set("a", "x", 2) }, "\239\187\191[a]\nx = 2\n" },
		})
	end)
end

local function register_additions(helpers)
	local it, Writer = helpers.it, require(WRITER)

	it("batch shapes add a key where its table already is", function()
		check(helpers, Writer, {
			{ "below its header", "[a]\nx = 1\n[b]\n", { set("a", "y", 2), set("a", "z", 3) }, "[a]\ny = 2\nz = 3\nx = 1\n[b]\n" },
			{ "a header without a line ending", "[a]", { set("a", "y", 2) }, "[a]\ny = 2\n" },
			{ "each table its own keys", "[a]\n[b]\n", { set("b", "y", 2), set("a", "z", 3) }, "[a]\nz = 3\n[b]\ny = 2\n" },
			{ "a header of another case", "[A]\n", { set("a", "y", "s") }, '[A]\ny = "s"\n' },
			{ "two spellings of one table share its header", "[a]\nk = 1\n", { set("a", "x", "one"), set("A", "y", "two"), set("a", "z", true) },
				'[a]\nx = "one"\nz = true\ny = "two"\nk = 1\n' },
			{ "whichever spelling comes first", "[a]\n", { set("A", "y", "two"), set("a", "x", "one") }, '[a]\ny = "two"\nx = "one"\n' },
			{ "a key outside the bare alphabet", "[a]\n", { set("a", "\195\169", 1) }, '[a]\n"\195\169" = 1\n' },
			{ "a literal dot is quoted", "[a]\n", { literal("a", "y.z", 1) }, '[a]\n"y.z" = 1\n' },
			{ "a semantic dot stays bare", "[a]\n", { set("a", "y.z", "s") }, '[a]\ny.z = "s"\n' },
			{ "a new table at the end, one per section, sorted", "k = 1\n", { set("c", "y", 1), set("b", "z", 2), set("c", "w", 3) },
				"k = 1\n\n[b]\nz = 2\n\n[c]\ny = 1\nw = 3\n" },
			{ "a new table with a literal dot and a quoted key", "", { literal("a", "y.z", 1), set("a", "p q", 2) }, '\n[a]\n"y.z" = 1\n"p q" = 2\n' },
			{ "a colon identity is quoted in its header", "", { set("ext:p", "y", 1) }, '\n["ext:p"]\ny = 1\n' },
			{ "an absent file", nil, { set("a", "y", 1), del("a", "x") }, "\n[a]\ny = 1\n" },
			{ "a table below it does not hold its keys", "[a.b.c]\nx = 1\n", { set("a.b", "n", 3) }, "[a.b.c]\nx = 1\n\n[a.b]\nn = 3\n" },
			{ "past quoted keys and lines that assign nothing", '"q" = 1\nnote\n[p]\n"r" = 1\n', { set("z", "x", 1) },
				'"q" = 1\nnote\n[p]\n"r" = 1\n\n[z]\nx = 1\n' },
			{ "beside an array of tables", "[[a.b]]\nx = 1\n", { set("a", "y", 2) }, "[[a.b]]\nx = 1\n\n[a]\ny = 2\n" },
			{ "a sibling of an array of tables", "[[a.b]]\nx = 1\n", { set("a.c", "y", 2), set("c.b", "z", 3) },
				"[[a.b]]\nx = 1\n\n[a.c]\ny = 2\n\n[c.b]\nz = 3\n" },
		})
	end)
end

local function register_dotted_edits(helpers)
	local it, Writer = helpers.it, require(WRITER)

	it("batch shapes edit a dotted line through its own full path", function()
		check(helpers, Writer, {
			{ "at the root", "a.b.x = 1 # own\nz = 2\n", { set("a.b", "x", 3) }, "a.b.x = 3\nz = 2\n" },
			{ "at the root, another kind of scalar", "a.x = 1\n", { set("a", "x", "s") }, 'a.x = "s"\n' },
			{ "at the root, over several lines", 'a.x = """one\ntwo"""\nz = 2\n', { set("a", "x", true) }, "a.x = true\nz = 2\n" },
			{ "at the root, a switch", "a.x = false\n", { set("a", "x", true) }, "a.x = true\n" },
			{ "under a header, a switch", "[p]\na.x = false\n", { set("p.a", "x", true) }, "[p]\na.x = true\n" },
			{ "with a deeper row elsewhere", "a.x = 1\n", { set("a", "x", 2), set("q.r.s", "y", 3) }, "a.x = 2\n\n[q.r.s]\ny = 3\n" },
			{ "a quoted line under a header is no root path", '[p]\n"a".x = 1\n', { set("a", "x", 2) }, '[p]\n"a".x = 1\n\n[a]\nx = 2\n' },
			{ "a quoted line under a header is no second owner", 'a.x = 1\n[p]\n"a".x = 1\n', { set("a", "x", 2) }, 'a.x = 2\n[p]\n"a".x = 1\n' },
			{ "at the root, removed", "a.x = 1\na.y = 2\n", { del("a", "x") }, "a.y = 2\n" },
			{ "at the root, unchanged", "a.x  =  1 # own\n", { set("a", "x", 1) }, KEPT },
			{ "at the root, unchanged text", 'a.x  =  "s"\n', { set("a", "x", "s") }, KEPT },
			{ "at the root, unchanged false", "a.x  =  false\n", { set("a", "x", false) }, KEPT },
			{ "at the root, the case of a neighbour differs", "A.x = 1\na.x = 2\na.X = 3\n", { set("a", "x", 4) }, "A.x = 1\na.x = 4\na.X = 3\n" },
			{ "the source spelling of the key stays", '"a"."x" = 1\n', { set("a", "x", 2) }, '"a"."x" = 2\n' },
			{ "the mark of the first line stays with a value", "\239\187\191a.x = 1\n", { set("a", "x", 2) }, "\239\187\191a.x = 2\n" },
			{ "the mark of the first line stays without one", "\239\187\191a.x = 1\nb.x = 1\n", { del("a", "x") }, "\239\187\191b.x = 1\n" },
			{ "under a header", "[p]\na.x = 1\nz = 2\n", { set("p.a", "x", 3) }, "[p]\na.x = 3\nz = 2\n" },
			{ "under a header, removed", "[p]\na.x = 1\nz = 2\n", { del("p.a", "x") }, "[p]\nz = 2\n" },
			{ "under a header, unchanged", "[p]\na.x  =  1 # own\n", { set("p.a", "x", 1) }, KEPT },
			{ "under a deeper header", "[p.q]\na.b.x = 1\n", { set("p.q.a.b", "x", 3) }, "[p.q]\na.b.x = 3\n" },
			{ "the last line without a line ending", "[p]\na.x = 1", { set("p.a", "x", 3) }, "[p]\na.x = 3" },
		})
	end)
end

local function register_dotted_additions(helpers)
	local it, Writer = helpers.it, require(WRITER)

	it("batch shapes let a new key join the dotted siblings of its table", function()
		check(helpers, Writer, {
			{ "under a header, after the last sibling", "[p]\na.x = 1\nz = 1\na.y = [\n2]\nw = 2\n", { set("p.a", "n", 3), set("p.a", "m", 4) },
				"[p]\na.x = 1\nz = 1\na.y = [\n2]\na.n = 3\na.m = 4\nw = 2\n" },
			{ "at the root", "a.x = 1\nz = 1\n", { set("a", "n", 3) }, "a.x = 1\na.n = 3\nz = 1\n" },
			{ "relative to a deeper header", "[p.q]\na.b.x = 1\n", { set("p.q.a.b", "n", 3) }, "[p.q]\na.b.x = 1\na.b.n = 3\n" },
			{ "a parent table of the siblings", "a.b.x = 1\n", { set("a", "n", 3) }, "a.b.x = 1\na.n = 3\n" },
			{ "a line without a line ending", "[p]\na.x = 1", { set("p.a", "n", 3) }, "[p]\na.x = 1\na.n = 3\n" },
			{ "a key outside the bare alphabet", "[p]\na.x = 1\n", { set("p.a", "n m", 3) }, '[p]\na.x = 1\na."n m" = 3\n' },
			{ "a key of the parent goes below the header", "[p]\na.x = 1", { set("p.a", "n", 3), set("p", "z", 4) },
				"[p]\nz = 4\na.x = 1\na.n = 3\n" },
			{ "a header and a dotted line on their last lines", "[p]\na.x = 1\n[q]", { set("p.a", "n", 3), set("q", "z", 4) },
				"[p]\na.x = 1\na.n = 3\n[q]\nz = 4\n" },
			{ "beside a kept sibling when another goes", "[p]\na.x = 1\na.y = 2\n", { del("p.a", "y"), set("p.a", "n", 3) }, "[p]\na.x = 1\na.n = 3\n" },
			{ "no sibling is left", "[p]\na.x = 1\n", { del("p.a", "x"), set("p.a", "n", 3) }, "[p]\n\n[p.a]\nn = 3\n" },
			{ "another table's dotted lines are not siblings", "[p]\nb.x = 1\n", { set("p.a", "n", 3) }, "[p]\nb.x = 1\n\n[p.a]\nn = 3\n" },
			{ "a sibling of another case is another table", "[p]\nA.x = 1\n", { set("p.a", "n", 3) }, "[p]\nA.x = 1\n\n[p.a]\nn = 3\n" },
			{ "a dotted line of an array element is no root path", "[[p]]\na.x = 1\n", { set("a", "n", 3) }, "[[p]]\na.x = 1\n\n[a]\nn = 3\n" },
			-- A lone carriage return ends a line for the scanner, not the assignment.
			{ "a line that names the table is no sibling", "a = \r1\n", { set("a", "x", 2) }, "a = \r1\n\n[a]\nx = 2\n" },
			{ "the table itself has a header", "[p]\nb.x = 1\n[p.a]\n", { set("p.a", "n", 3) }, "[p]\nb.x = 1\n[p.a]\nn = 3\n" },
		})
		-- Two tables may share the last sibling line. Their lines follow the batch,
		-- so the same save always yields the same bytes.
		local rows = { set("a", "n", 3), set("a.b", "m", 4), set("a.b.c", "l", 5) }
		local written = { "a.n = 3\n", "a.b.m = 4\n", "a.b.c.l = 5\n" }
		for _, order in ipairs({ { 1, 2, 3 }, { 1, 3, 2 }, { 2, 1, 3 }, { 2, 3, 1 }, { 3, 1, 2 }, { 3, 2, 1 } }) do
			local batch, expected = {}, "a.b.c.x = 1\n"
			for index, choice in ipairs(order) do
				batch[index] = rows[choice]
				expected = expected .. written[choice]
			end
			helpers.assert_eq(prepare(Writer, "a.b.c.x = 1\n", batch)[3], expected, "batch order " .. table.concat(order, " "))
		end
	end)
end

--- Registers the contract.
--- @param helpers table Driver test API.
function M.register(helpers)
	helpers.describe("toml batch lines: settings under a header or on a dotted line", function()
		register_edits(helpers)
		register_additions(helpers)
		register_dotted_edits(helpers)
		register_dotted_additions(helpers)
	end)
end

return M
