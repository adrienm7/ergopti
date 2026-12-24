--- _shared/tests/lua/core_text/toml_batch_shapes_contract.lua

--- ==============================================================================
--- MODULE: TOML Batch Shapes Contract
--- DESCRIPTION:
--- The exact document a prepared batch yields for every place a setting can live:
--- under its header, on a quoted line, on a dotted line, inside an inline table,
--- held by table headers, or nowhere yet. Whole documents are compared, so a lost
--- comment, line ending or neighbour fails as surely as a wrong value.
---
--- FEATURES & RATIONALE:
--- 1. Cases are rows of (label, source, updates, expected). An expected `KEPT`
---    means the file keeps its exact bytes, the promise made to a user whose
---    setting already holds the requested value.
--- 2. Numbers get their own table: a double cannot tell some large integers apart
---    and zero equality hides a sign, so equality of values is not enough there.
--- 3. The row builders and the prepare step are exported for the refusals
---    contract, which feeds the same writer the batches it must turn down.
--- ==============================================================================

local M = {}

local WRITER = "core.text.engine.toml_codec.writer"
local LEAF_ROWS = "core.text.engine.toml_codec.leaf_rows"
local Fixture = require("tests.lua.core_text.toml_writer_publication_contract")
local pack = Fixture.pack
-- LuaJIT holds every number as a double; Lua 5.4 also has exact integers.
local HAS_INTEGERS = math.type ~= nil
-- A source literal can lose its zero sign on some LuaJIT builds.
local NEGATIVE_ZERO = tonumber("-0.0")
local KEPT = {}





-- =======================================
-- =======================================
-- ======= 1/ Rows and Preparation =======
-- =======================================
-- =======================================

--- A row setting one value.
function M.set(section, key, value)
	return { section = section, key = key, value = value }
end

--- A row deleting one key.
function M.del(section, key)
	return { section = section, key = key, delete = true }
end

--- A row whose key is one literal segment, dots included.
function M.literal(section, key, value)
	return { section = section, key = key, value = value, literal_key = true }
end

--- Prepares a batch against in-memory bytes; a preparation never publishes.
--- @param writer table The writer under test.
--- @param source string|nil Bytes of the file; nil means it is absent.
--- @param rows table Update rows.
--- @param options table|nil path, expected (source precondition), on_error.
--- @return table result Packed return values.
function M.prepare(writer, source, rows, options)
	options = options or {}
	return pack(writer.prepare_batch(options.path or "/controlled/batch.toml", rows, {
		read_with_status = function()
			if source == nil then return nil, "absent" end
			return source, "ok"
		end,
		write = function() error("a preparation never publishes") end,
	}, options.expected, options.on_error))
end

local set, del, literal, prepare = M.set, M.del, M.literal, M.prepare

--- Checks a table of (label, source, updates, expected document).
local function check(helpers, writer, cases, options)
	for _, case in ipairs(cases) do
		local label, source, rows, expected = case[1], case[2], case[3], case[4]
		if expected == KEPT then expected = source end
		local result = prepare(writer, source, rows, options)
		helpers.assert_eq(result, { count = 4, true, nil, expected, { status = source and "ok" or "absent", content = source or "" } },
			label)
	end
end





-- =======================================
-- =======================================
-- ======= 2/ Lines Under a Header =======
-- =======================================
-- =======================================

local function register_lines(helpers)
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





-- ===============================
-- ===============================
-- ======= 3/ Dotted Lines =======
-- ===============================
-- ===============================

local function register_dotted(helpers)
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





-- ================================
-- ================================
-- ======= 4/ Inline Tables =======
-- ================================
-- ================================

local function register_inline(helpers)
	local it, Writer = helpers.it, require(WRITER)

	it("batch shapes edit one member of an inline table", function()
		check(helpers, Writer, {
			{ "at the root", "a = { x = 1 , y = 2 } # own\n", { set("a", "y", 3) }, "a = { x = 1 , y = 3 } # own\n" },
			{ "under a header", "[p]\n\ta = { x = 1 , y = 2 } # own\r\n", { set("p.a", "x", 3) }, "[p]\n\ta = { x = 3 , y = 2 } # own\r\n" },
			{ "removed", "a={x=1,y=2,z=3}\n", { del("a", "y") }, "a={x=1,z=3}\n" },
			{ "an emptied table stays", "a={ x=1 }\n", { del("a", "x") }, "a={}\n" },
			{ "nested", "a={b={x=1,y=2},z=3}\n", { set("a.b", "x", 4), set("a", "z", 5) }, "a={b={x=4,y=2},z=5}\n" },
			{ "nested, by a dotted member", "a={b.x=1,b.y=2}\n", { set("a.b", "y", 4) }, "a={b.x=1,b.y=4}\n" },
			{ "nested below a dotted member", "a={b.c={x=1}}\n", { set("a.b.c", "x", 4) }, "a={b.c={x=4}}\n" },
			{ "a root table of another case is another table", "A={x=1}\n", { set("a", "x", "s") }, 'A={x=1}\n\n[a]\nx = "s"\n' },
			{ "a quoted line under a header is no root table", '[p]\n"a"={x=1}\n', { set("a", "x", 2) }, '[p]\n"a"={x=1}\n\n[a]\nx = 2\n' },
			{ "nor a second one", 'a={x=1}\n[p]\n"a"={x=1}\n', { set("a", "x", 2) }, 'a={x=2}\n[p]\n"a"={x=1}\n' },
			{ "a dotted line's member already right", "a.b={n=0x05}\n", { set("a.b", "n", 5) }, KEPT },
			{ "a deeper header holds the inline table", "[p.q]\na={x=1}\n", { set("p.q.a", "x", 4) }, "[p.q]\na={x=4}\n" },
			{ "unchanged", "a={ x = 1 , y = 0x10 }\n", { set("a", "x", 1), set("a", "y", 16) }, KEPT },
			{ "one of two unchanged", 'a={ x = "s" , y = 0x10 }\n', { set("a", "x", "t"), set("a", "y", 16) }, 'a={ x = "t" , y = 0x10 }\n' },
			{ "the first line keeps its mark", "\239\187\191a={x=1}\n", { set("a", "x", 2) }, "\239\187\191a={x=2}\n" },
			{ "the last line gets no line ending", "a={x=1}", { set("a", "x", 2) }, "a={x=2}" },
			{ "a member that is absent needs no removal", "a={x=1}\n", { del("a", "y"), del("a.b", "z") }, KEPT },
			{ "the whole table replaced on its own line", "[p]\na = {x=1}\n", { set("p", "a", "s") }, '[p]\na = "s"\n' },
			{ "a neighbour of another case under the same table", "[p]\nb={x=1}\na={x=1}\n", { set("p.a", "x", 2) }, "[p]\nb={x=1}\na={x=2}\n" },
		})
	end)

	it("batch shapes add members to an inline table in key order", function()
		check(helpers, Writer, {
			{ "after the members it has", "a={x=1}\n", { set("a", "z", 3), set("a", "y", 2) }, "a={x=1,y = 2,z = 3}\n" },
			{ "into an empty table, its spaces kept", "a={ } # own\n", { set("a", "y", "s") }, 'a={ y = "s"} # own\n' },
			{ "into a nested table", "[p]\na={b={x=1},c=2}\n", { set("p.a.b", "y", false) }, "[p]\na={b={x=1,y = false},c=2}\n" },
			{ "quoted when needed", "a={x=1}\n", { set("a", "y z", 2) }, 'a={x=1,"y z" = 2}\n' },
			{ "with a change and a removal", "a={x=1,y=2,w=3}\n", { set("a", "x", 4), del("a", "y"), set("a", "z", 5) }, "a={x=4,w=3,z = 5}\n" },
			{ "in place of the last one removed", "a={ x=1 }\n", { del("a", "x"), set("a", "z", 5) }, "a={z = 5}\n" },
		})
	end)
end





-- ===============================================
-- ===============================================
-- ======= 5/ Values Held by Table Headers =======
-- ===============================================
-- ===============================================

local function register_headers(helpers)
	local it, Writer = helpers.it, require(WRITER)

	it("batch shapes replace a value its table headers hold", function()
		local nested = "# top\n[a.b]\n# own\nx = [\n1]\n\n[c]\nz = 1\n[a.b.d]\ny = 2\n"
		check(helpers, Writer, {
			{ "every header and assignment goes, comments stay", nested, { set("a", "b", "s") }, '# top\n# own\n\n[c]\nz = 1\n\n[a]\nb = "s"\n' },
			{ "removed", nested, { del("a", "b") }, "# top\n# own\n\n[c]\nz = 1\n" },
			{ "the parent has a header", "[a]\nz = 1\n[a.b]\nx = 1\n", { set("a", "b", { y = 1 }) }, "[a]\nb = { y = 1 }\nz = 1\n" },
			{ "an array of tables", "[a]\nz = 1\n[[a.b]]\nx = 1\n[[a.b]]\nx = 2\n", { set("a", "b", 5) }, "[a]\nb = 5\nz = 1\n" },
			{ "a table of another case is another value", "[a]\n[a.B]\nx = 1\n", { set("a", "b", "s") }, '[a]\nb = "s"\n[a.B]\nx = 1\n' },
			{ "its twin of another case stays", "[a.b]\nx = 1\n[a.B]\ny = 1\n", { set("a", "b", "s") }, '[a.B]\ny = 1\n\n[a]\nb = "s"\n' },
			{ "with a deeper row elsewhere", "[a.b]\nx = 1\n", { set("a", "b", "s"), set("q.r.s", "y", 1) }, '\n[a]\nb = "s"\n\n[q.r.s]\ny = 1\n' },
			{ "equal", "[a.b]\nx = 1 # own\n[a.b.d]\ny = \"s\"\n", { set("a", "b", { x = 1, d = { y = "s" } }) }, KEPT },
			{ "an equal empty table", "[a.b]\n# own\n", { set("a", "b", {}) }, KEPT },
			{ "the source holds more", "[a.b]\nx = 1\ny = 2\n", { set("a", "b", { x = 1 }) }, "\n[a]\nb = { x = 1 }\n" },
			{ "the source holds less", "[a.b]\nx = 1\n", { set("a", "b", { x = 1, y = 2 }) }, "\n[a]\nb = { x = 1, y = 2 }\n" },
			{ "another kind of member", "[a.b]\nx = 1\n", { set("a", "b", { x = "1" }) }, '\n[a]\nb = { x = "1" }\n' },
			{ "another nested member", "[a.b.d]\nx = 1\n", { set("a", "b", { d = { x = 2 } }) }, "\n[a]\nb = { d = { x = 2 } }\n" },
		})
	end)
end





-- ==========================
-- ==========================
-- ======= 6/ Numbers =======
-- ==========================
-- ==========================

local function register_numbers(helpers)
	local it, eq, Writer = helpers.it, helpers.assert_eq, require(WRITER)
	-- The three places whose unchanged value keeps its own spelling.
	local HOLDERS = {
		{ "inline", "a={n=%s}\n", "a={n=%s}\n" },
		{ "root dotted", "a.n=%s\n", "a.n = %s\n" },
		{ "section dotted", "[p]\na.n=%s\n", "[p]\na.n = %s\n", "p.a" },
	}

	--- Checks (spelling in the file, requested number, new spelling or nil when kept).
	local function numbers(cases)
		for _, holder in ipairs(HOLDERS) do
			for _, case in ipairs(cases) do
				local source = holder[2]:format(case[1])
				local expected = case[3] and holder[3]:format(case[3]) or source
				eq(prepare(Writer, source, { set(holder[4] or "a", "n", case[2]) })[3], expected,
					holder[1] .. " " .. case[1] .. " -> " .. tostring(case[2]))
			end
		end
	end

	it("batch shapes keep a number's own spelling only while it is the same number", function()
		numbers({
			{ "1_000", 1000 }, { "+7", 7 }, { "0x1F", 31 }, { "0o17", 15 }, { "0b11", 3 }, { "1e2", 100 }, { "2.50", 2.5 },
			{ "7", 8, "8" }, { "0", 0 }, { "0x0", 0 }, { "0.0", 0 }, { "-0.0", NEGATIVE_ZERO },
			{ "-0.0", 0, "0" }, { "0", NEGATIVE_ZERO, "-0.0" },
		})
	end)

	it("batch shapes compare the digits of an integer a double cannot prove", function()
		numbers({
			-- The last integers a double still tells apart keep any spelling.
			{ "0x1FFFFFFFFFFFFF", 9007199254740991 }, { "-9_007_199_254_740_991", -9007199254740991 },
			-- From two to the fifty-third on, only the same decimal digits do.
			{ "0x20000000000000", 9007199254740992, "9007199254740992" }, { "0x2000000000000E", 9007199254741006, "9007199254741006" },
			{ "0o400000000000000000", 9007199254740992, "9007199254740992" },
			{ "9007199254740992", 9007199254740992 }, { "+9_007_199_254_740_992", 9007199254740992 },
			{ "-9_007_199_254_740_992", -9007199254740992 },
			-- Neighbours that read back as one double are told apart by their digits.
			{ "9_223_372_036_854_775_808", 2 ^ 63 }, { "9223372036854775809", 2 ^ 63, "9.223372036854776e+18" },
			{ "-9223372036854775809", -2 ^ 63, "-9.223372036854776e+18" },
			-- A fraction or an exponent always names a double.
			{ "9007199254740992.0", 9007199254740992 }, { "9.007199254740992e15", 9007199254740992 }, { "9007199254740992E0", 9007199254740992 },
		})
		if HAS_INTEGERS then
			numbers({ { "9007199254740993", 9007199254740993 }, { "9_007_199_254_740_993", 9007199254740992, "9007199254740992" } })
		else
			-- The request itself is already rounded there, so the file must follow it.
			numbers({ { "9007199254740993", 9007199254740992, "9007199254740992" }, { "-9007199254740993", -9007199254740992, "-9007199254740992" } })
		end
	end)

	it("batch shapes write a number wherever they write text", function()
		-- Text and numbers take the same place under a header of another case.
		for _, value in ipairs({ { "s", '"s"' }, { 2, "2" }, { NEGATIVE_ZERO, "-0.0" }, { 2 ^ 53, "9007199254740992" } }) do
			local given, written = value[1], value[2]
			check(helpers, Writer, {
				{ "a new key", "[A]\nk = 1\n", { set("a", "x", given) }, "[A]\nx = " .. written .. "\nk = 1\n" },
				{ "a changed key", "[A.B]\nk = 1\n", { set("a.b", "k", given) }, "[A.B]\nk = " .. written .. "\n" },
				{ "a key of another case", "[A]\nK = 1\n", { set("a", "k", given) }, "[A]\nk = " .. written .. "\n" },
				{ "a changed quoted key", '[A]\n"k" = 1\n', { set("a", "k", given) }, "[A]\nk = " .. written .. "\n" },
				{ "a table of its own beside a twin of its parent", "[A.c]\nk = 1\n", { set("a.b", "x", given) }, "[A.c]\nk = 1\n\n[a.b]\nx = " .. written .. "\n" },
				{ "a dotted key", "[a]\n", { set("a", "x.y", given) }, "[a]\nx.y = " .. written .. "\n" },
				{ "a dotted key under a header of another case", "[A]\n", { set("a", "x.y.z", given) }, "[A]\nx.y.z = " .. written .. "\n" },
				{ "a dotted key of a new table", "", { set("a", "x.y", given) }, "\n[a]\nx.y = " .. written .. "\n" },
				{ "a literal dot", "[a]\n", { literal("a", "x.y", given) }, '[a]\n"x.y" = ' .. written .. "\n" },
				{ "a dot in a key that needs quotes", "[a]\n", { set("a", "x y.z", given) }, '[a]\n"x y.z" = ' .. written .. "\n" },
				{ "two spellings of one table", "[a]\n", { set("a", "x", given), set("A", "y", given) }, "[a]\nx = " .. written .. "\ny = " .. written .. "\n" },
			})
		end
	end)

	it("batch shapes accept a dotted number beside the dotted lines of its table", function()
		local text = prepare(Writer, "[p]\na.x = 1\n", { set("p.a", "y.z", "2") })[3]
		eq(prepare(Writer, "[p]\na.x = 1\n", { set("p.a", "y.z", 2) })[3], (text:gsub('"2"', "2")), "the number takes the place of the text")
	end)

	it("batch shapes write a number with the digits that read back as itself", function()
		check(helpers, Writer, {
			{ "under a header", "[a]\nn=1\n", { set("a", "n", 0.1 + 0.2) }, "[a]\nn = 0.30000000000000004\n" },
			{ "a new key", "[a]\n", { set("a", "n", 0.1 + 0.2) }, "[a]\nn = 0.30000000000000004\n" },
			{ "a signed zero", "[a]\nn=1\n", { set("a", "n", NEGATIVE_ZERO) }, "[a]\nn = -0.0\n" },
			{ "a new table", "", { set("a", "n", 0.1 + 0.2) }, "\n[a]\nn = 0.30000000000000004\n" },
		})
	end)
end





-- ======================================
-- ======================================
-- ======= 7/ Registered Policies =======
-- ======================================
-- ======================================

local function register_models(helpers)
	local it, eq, Writer = helpers.it, helpers.assert_eq, require(WRITER)
	local Records = require("core.text.engine.toml_codec.record_list")
	local LeafRows = require(LEAF_ROWS)
	local PATH = "/controlled/batch.toml"

	it("batch shapes edit the saved model list beside ordinary rows", function()
		check(helpers, Writer, {
			{ "a row inside the list's name without the list", "", { set("llm.models.user_models", "x", 1) }, "\n[llm.models.user_models]\nx = 1\n" },
		})
		local list = '[llm.models]\nsize = 1\n[[llm.models.user_models]]\nbackend = "b"\nname = "n" # mine\n'
		local array = '[llm.models]\nuser_models = [{ backend = "b", name = "n", more = 1 }] # mine\n'
		for _, case in ipairs({
			{ "one more record", list, { { backend = "b", name = "n" }, { backend = "c", name = "m" } }, { set("llm.models", "size", 2) },
				'[llm.models]\nsize = 2\n[[llm.models.user_models]]\nbackend = "b"\nname = "n" # mine\n'
					.. '[[llm.models.user_models]]\nbackend = "c"\nname = "m"\n' },
			{ "no record left", list .. "[z]\n", {}, { set("llm", "on", true), set("llm.models", "size", 2) },
				"[llm.models]\nsize = 2\n[z]\n\n[llm]\non = true\n" },
			{ "a list of the same name elsewhere", array, {}, { set("other.models", "user_models", 1), set("llm.other", "user_models", 1) },
				"[llm.models]\nuser_models = [] # mine\n\n[llm.other]\nuser_models = 1\n\n[other.models]\nuser_models = 1\n" },
			{ "an array on one line", array, {}, { set("llm.models", "size", 2) }, "[llm.models]\nsize = 2\nuser_models = [] # mine\n" },
		}) do
			local rows = { assert(Records.prepare(case[2], case[3], PATH)) }
			for _, row in ipairs(case[4]) do rows[#rows + 1] = row end
			local result = prepare(Writer, case[2], rows)
			eq({ result[1], tostring(result[2]), result[3] }, { true, "nil", case[5] }, case[1])
		end
	end)

	it("batch shapes add a table above a saved model list that ends the file", function()
		local record = '[[llm.models.user_models]]\nbackend = "b"\nname = "n" # mine'
		local other = '[[llm.models.user_models]]\nbackend = "c"\nname = "m"\n'
		local same, more = { { backend = "b", name = "n" } }, { { backend = "b", name = "n" }, { backend = "c", name = "m" } }
		local mark = "\239\187\191"
		for _, case in ipairs({
			{ "the list unchanged", "[z]\nk = 1\n\n" .. record .. "\n", same, "[z]\nk = 1\n\n[a]\nx = 1\n\n" .. record .. "\n" },
			{ "one more record", "[z]\nk = 1\n" .. record .. "\n", more, "[z]\nk = 1\n\n[a]\nx = 1\n\n" .. record .. "\n" .. other },
			{ "no record left", "[z]\nk = 1\n" .. record .. "\n", {}, "[z]\nk = 1\n\n[a]\nx = 1\n\n" },
			{ "no line ending at the end", "[z]\n" .. record, same, "[z]\n\n[a]\nx = 1\n\n" .. record },
			{ "the comment of the list stays with it", "[z]\nk = 1\n\n# my models\n# two lines\n" .. record .. "\n", same,
				"[z]\nk = 1\n\n[a]\nx = 1\n\n# my models\n# two lines\n" .. record .. "\n" },
			{ "a comment on the first line", "# mine\n" .. record .. "\n", same, "[a]\nx = 1\n\n# mine\n" .. record .. "\n" },
			{ "a value that looks like a comment is none", '[z]\nk = """\n# text"""\n' .. record .. "\n", same,
				'[z]\nk = """\n# text"""\n\n[a]\nx = 1\n\n' .. record .. "\n" },
			{ "the list alone in the file", record .. "\n", same, "[a]\nx = 1\n\n" .. record .. "\n" },
			{ "the first line keeps its mark", mark .. record .. "\n", same, mark .. "[a]\nx = 1\n\n" .. record .. "\n" },
			{ "several records", "[z]\n" .. record .. "\n" .. other, more, "[z]\n\n[a]\nx = 1\n\n" .. record .. "\n" .. other },
			{ "a list in two places", record .. "\n[z]\n" .. other, more, record .. "\n[z]\n\n[a]\nx = 1\n\n" .. other },
			{ "a record with a table of its own", "[z]\n" .. record .. "\n[llm.models.user_models.more]\nv = 1\n",
				false, "[z]\n\n[a]\nx = 1\n\n" .. record .. "\n[llm.models.user_models.more]\nv = 1\n" },
			{ "another table after the list", record .. "\n[z]\n", same, record .. "\n[z]\n\n[a]\nx = 1\n" },
		}) do
			local desired = case[3] or LeafRows.clone_value(LeafRows.decode_source(case[2]).llm.models.user_models)
			local result = prepare(Writer, case[2], { assert(Records.prepare(case[2], desired, PATH)), set("a", "x", 1) })
			eq({ result[1], tostring(result[2]), result[3] }, { true, "nil", case[4] }, case[1])
		end
		eq(prepare(Writer, record .. "\n", { set("a", "x", 1) })[3], record .. "\n\n[a]\nx = 1\n", "a save that leaves the list alone still appends")
		-- Every new table goes there, in the usual order.
		local source = record .. "\n"
		eq(prepare(Writer, source, { assert(Records.prepare(source, same, PATH)), set("b", "x", 1), set("a", "y", 2) })[3],
			"[a]\ny = 2\n\n[b]\nx = 1\n\n" .. source)
	end)

	it("batch shapes restore a removed model into a file left absent", function()
		local path = "/controlled/restored.toml"
		local source = '[[llm.models.user_models]]\nbackend = "b"\nname = "n"\n'
		local kept = LeafRows.clone_value(LeafRows.decode_source(source).llm.models.user_models)
		local removal = assert(Records.prepare(source, {}, path))
		eq(prepare(Writer, source, { removal }, { path = path })[3], "")
		Records.acknowledge(removal, "")
		eq(prepare(Writer, nil, { assert(Records.prepare("", kept, path)) }, { path = path })[3], source)
	end)

	it("batch shapes store the model list even when the manifest calls it neutral", function()
		local source = '[llm.models]\nuser_models = [{ backend = "b", name = "n" }]\n'
		Fixture.with_writer({}, function(writer)
			writer.set_sparse_defaults("/virtual/config.toml", {
				has_default = function() return true end,
				sparse_operation = function() error("a saved model list is no manifest value") end,
			})
			local row = assert(Records.prepare(source, {}, "/virtual/config.toml"))
			eq(prepare(writer, source, { row }, { path = "/virtual/config.toml" })[3], "[llm.models]\nuser_models = []\n")
		end)
	end)
end

local function register_policies(helpers)
	local it, eq = helpers.it, helpers.assert_eq
	local PATH = "/virtual/config.toml"

	it("batch shapes add the rows a created file must carry", function()
		Fixture.with_writer({}, function(writer)
			writer.set_create_rows(PATH, { set("_meta", "v", 3), set("s", "k", "seed") })
			check(helpers, writer, {
				{ "an absent file gets every row before the batch's own", nil, { set("a", "x", 1), set("_meta", "w", 2) },
					'\n[_meta]\nv = 3\nw = 2\n\n[a]\nx = 1\n\n[s]\nk = "seed"\n' },
				{ "the batch's own value wins", nil, { set("S", "K", "mine") }, '\n[S]\nK = "mine"\n\n[_meta]\nv = 3\n' },
				{ "a deletion in the batch wins", nil, { del("s", "k") }, "\n[_meta]\nv = 3\n" },
				{ "a file with other keys gains the missing ones only", '[_meta]\nw = 2\n[s]\nk = "own"\n', { set("a", "x", 1) },
					'[_meta]\nv = 3\nw = 2\n[s]\nk = "own"\n\n[a]\nx = 1\n' },
				{ "beside a change of the same table", "[_meta]\nw = 1\n[s]\nk = 1\n", { set("_meta", "w", 2) }, "[_meta]\nv = 3\nw = 2\n[s]\nk = 1\n" },
				{ "a held false is a value", "[_meta]\nv = false\n[s]\nk = false\n", {}, KEPT },
				{ "a scalar in place of the table is left alone", "_meta = 1\ns = 2\n", {}, KEPT },
				{ "an empty file is not an absent one", "", {}, '\n[_meta]\nv = 3\n\n[s]\nk = "seed"\n' },
			}, { path = PATH })
			check(helpers, writer, { { "another destination has no such rows", nil, { set("a", "x", 1) }, "\n[a]\nx = 1\n" } })
			writer.set_create_rows(PATH, { set("deep.er", "k", 1) })
			check(helpers, writer, {
				{ "the table is found segment by segment", "[deep.er]\nk = 2\n", {}, KEPT },
				{ "a table on the way lacks the last segment", "[deep]\nx = 1\n", {}, "[deep]\nx = 1\n\n[deep.er]\nk = 1\n" },
				{ "an inline table gains the missing key", "deep = { er = { x = 1 } }\n", {}, "deep = { er = { x = 1 ,k = 1} }\n" },
			}, { path = PATH })
			writer.set_create_rows(PATH, { set("ext:p.q.r", "k", 1) })
			check(helpers, writer, { { "none of the table's path exists", "[z]\n", {}, '[z]\n\n["ext:p".q.r]\nk = 1\n' } }, { path = PATH })
			writer.set_create_rows(PATH, { set("a..b", "k", 1) })
			eq(prepare(writer, "", {}, { path = PATH }), { count = 4, false, "invalid creation seed section" }, "a row that names no table")
		end)
	end)

	it("batch shapes store a neutral value as an absence", function()
		local asked = {}
		local defaults = {
			has_default = function(path) asked[#asked + 1] = tostring(path); return path == "a.b.x" or path == "a.b.c" end,
			sparse_operation = function(path, value)
				if value == false then return { section = "a.b", key = path:match("[^.]+$"), delete = true } end
				return { section = "a.b", key = path:match("[^.]+$"), value = value }
			end,
		}
		Fixture.with_writer({}, function(writer)
			writer.set_sparse_defaults(PATH, defaults)
			local source = "[a.b]\nx = true\ny = true\n"
			check(helpers, writer, {
				{ "the neutral value removes the key", source, { set("a.b", "x", false) }, "[a.b]\ny = true\n" },
				{ "another value is stored", source, { set("a.b", "x", 5) }, "[a.b]\nx = 5\ny = true\n" },
				{ "a key without a default is stored", source, { set("a.b", "y", false) }, "[a.b]\nx = true\ny = false\n" },
			}, { path = PATH })
			eq(asked, { "a.b.x", "a.b.x", "a.b.y" }, "the default is looked up by its dotted name")
			asked = {}
			check(helpers, writer, {
				{ "a deletion asks for no default", source, { del("a.b", "x") }, "[a.b]\ny = true\n" },
				{ "a literal dot names no nested default", "[a]\n", { literal("a", "b.x", false) }, '[a]\n"b.x" = false\n' },
				{ "nor does a leading one", "[a]\n", { literal("a", ".x", false) }, '[a]\n".x" = false\n' },
				{ "nor a segment that starts with one", "", { set('".b"', "x", false) }, '\n[".b"]\nx = false\n' },
				{ "nor a dotted key planned from the file", '[a]\n"b.x" = true\n',
					require(LEAF_ROWS).prepare('[a]\n"b.x" = true\n', { { path = { "a", "b.x" }, value = false } }), '[a]\n"b.x" = false\n' },
				{ "a dotted segment names no nested default", "", { set('"a.b"', "x", false) }, '\n["a.b"]\nx = false\n' },
			}, { path = PATH })
			writer.set_sparse_defaults(PATH .. ".other", { has_default = function() return true end,
				sparse_operation = function() return { section = "a..b", key = "x", value = 1 } end })
			eq(prepare(writer, "", { set("a", "x", 1) }, { path = PATH .. ".other" }),
				{ count = 4, false, "Invalid update row at index 1: section is not a valid table path" }, "an operation must name a table")
			eq(asked, {}, "an identity the manifest cannot spell is never looked up")
			check(helpers, writer, { { "a semantic dot is looked up", "[a]\n", { set("a", "b.z", "s") }, '[a]\nb.z = "s"\n' } }, { path = PATH })
			eq(asked, { "a.b.z" })
			local twins = "[a]\nx = 1\n[a.b]\nx = true\n"
			check(helpers, writer, {
				{ "the neutral value of a dotted key removes that key, not its namesake", twins, { set("a", "b.x", false) }, "[a]\nx = 1\n[a.b]\n" },
				{ "another value of a dotted key is stored there", twins, { set("a", "b.x", 5) }, "[a]\nx = 1\n[a.b]\nx = 5\n" },
			}, { path = PATH })
			check(helpers, writer, {
				{ "a literal key without a dot has its default", source, { literal("a.b", "x", false) }, "[a.b]\ny = true\n" },
			}, { path = PATH })
			check(helpers, writer, { { "another destination keeps its explicit false", source, { set("a.b", "x", false) },
				"[a.b]\nx = false\ny = true\n" } })
		end)
	end)

	it("batch shapes store a neutral value the user chose on purpose", function()
		local Assignment = require("shortcuts.engine.assignment")
		local Keys = require("settings.engine.keys")
		Fixture.with_writer({}, function(writer)
			writer.set_sparse_defaults(PATH, {
				has_default = function() return true end,
				sparse_operation = function(path) return { section = path:match("^(.*)%."), key = path:match("[^.]+$"), delete = true } end,
			})
			local shortcut = set(Keys.KEY.SHORTCUTS_KEYBOARD, "k", "none")
			eq(prepare(writer, "", { shortcut }, { path = PATH })[3], "", "the neutral shortcut is an absence")
			shortcut.intent = Assignment.INTENT
			eq(prepare(writer, "", { shortcut }, { path = PATH })[3], "\n[" .. Keys.KEY.SHORTCUTS_KEYBOARD .. ']\nk = "none"\n',
				"an assignment the user made is written")
			local id = require("hotstrings.engine.catalogue.personal_files").describe({ "mine.toml" }).id
			local group = set("hotstrings.groups", id, true)
			eq(prepare(writer, "", { group }, { path = PATH })[3], "", "the neutral group is an absence")
			group.personal_choice = true
			eq(prepare(writer, "", { group }, { path = PATH })[3], '\n[hotstrings.groups]\n"' .. id .. '" = true\n',
				"a group the user turned on is written")
		end)
	end)

	it("batch shapes keep the shape of rows planned from the same bytes", function()
		local LeafRows, Writer = require(LEAF_ROWS), require(WRITER)
		local source = '[a]\nt={e=[],x=1e2}\n"p.q"=1\n[b]\nd.x=1e2\n'
		local function planned(...)
			return LeafRows.prepare(source, { ... })
		end
		check(helpers, Writer, {
			{ "an empty array stays an array", source, planned({ path = { "a", "t", "y" }, value = 2 }),
				'[a]\nt = { e = [], x = 1e2, y = 2 }\n"p.q"=1\n[b]\nd.x=1e2\n' },
			{ "a planned dot is literal", source, planned({ path = { "a", "p.q" }, value = 2 }),
				'[a]\nt={e=[],x=1e2}\n"p.q" = 2\n[b]\nd.x=1e2\n' },
			{ "a planned scalar of a dotted line", source, planned({ path = { "b", "d", "x" }, value = 5 }),
				'[a]\nt={e=[],x=1e2}\n"p.q"=1\n[b]\nd.x = 5\n' },
			{ "a planned row of an absent file", nil, LeafRows.prepare("", { { path = { "a", "x" }, value = { 1 } } }), "\n[a]\nx = [1]\n" },
			{ "a planned removal", source, planned({ path = { "b", "d", "x" }, delete = true }), '[a]\nt={e=[],x=1e2}\n"p.q"=1\n[b]\n' },
		})
		--- One planned value over a source it was read from.
		local function replan(text, path, value)
			return prepare(Writer, text, LeafRows.prepare(text, { { path = path, value = value } }))
		end
		-- An equal value keeps its spelling, unless the plan holds another shape.
		local float_zero = HAS_INTEGERS and "0.0" or nil
		for _, case in ipairs({
			{ "an inline member", "a={x=0x1F}\n", 31, "a={x=0x1F}\n" }, { "a dotted line", "a.x=0x1F\n", 31, "a.x=0x1F\n" },
			{ "a zero of another type, inline", "a={x=0}\n", 0.0, "a={x=" .. (float_zero or "0") .. "}\n" },
			{ "a zero of another type, dotted", "a.x=0\n", 0.0, float_zero and "a.x = 0.0\n" or "a.x=0\n" },
		}) do
			helpers.assert_eq(replan(case[2], { "a", "x" }, case[3])[3], case[4], case[1])
		end
		local held = "[a.b]\ne = [] # own\n"
		local value = LeafRows.clone_value(LeafRows.decode_source(held).a.b)
		helpers.assert_eq(replan(held, { "a", "b" }, value)[3], held, "the same table with the same shape")
		helpers.assert_eq(replan(held, { "a", "b" }, { e = {} })[3], "\n[a]\nb = { e = {  } }\n", "an empty list is not an empty table")
	end)
end





-- ===============================
-- ===============================
-- ======= 8/ Registration =======
-- ===============================
-- ===============================

--- Registers the contract.
--- @param helpers table Driver test API.
function M.register(helpers)
	helpers.describe("toml batch shapes: the document a batch yields", function()
		register_lines(helpers)
		register_dotted(helpers)
		register_inline(helpers)
		register_headers(helpers)
		register_numbers(helpers)
		register_policies(helpers)
		register_models(helpers)
	end)
end

return M
