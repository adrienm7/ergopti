--- _shared/tests/lua/core_text/toml_batch/sources_contract.lua

--- ==============================================================================
--- MODULE: TOML Batch Sources Contract
--- DESCRIPTION:
--- The documents a batch cannot be applied to, with the exact reason. A refusal
--- without its reason leaves a user with "not saved"; a case twin is also named to
--- the user, so the named setting is part of the case.
--- ==============================================================================

local M = {}

local WRITER = "core.text.engine.toml_codec.writer"
local Fixture = require("tests.lua.core_text.toml_writer.fixture")
local Rows = require("tests.lua.core_text.toml_batch.rows")
local set, del, literal, prepare, refused = Rows.set, Rows.del, Rows.literal, Rows.prepare, Rows.refused
local pack = Fixture.pack
local PATH = Fixture.TARGET
local AMBIGUOUS_DOCUMENT = "the batch cannot address the destination without ambiguous TOML keys"
local INVALID_SOURCE = "the existing destination is not valid TOML"
local ARRAY_ELEMENT = "the batch cannot address an array-of-table element"
local INLINE_OVERLAP = "the batch replaces an inline parent and its child"
local NO_INLINE_PARENT = "the inline scalar has no exact existing parent"

--- The refusal of a key held where no line of its own can be edited.
local function held_elsewhere(path, section)
	return "the batch cannot address " .. path .. ": an inline table or a root-level entry holds it; write it under a ["
		.. section .. "] header"
end

--- The refusal of a batch that replaces a value and writes inside it.
local function replaced_and_inside(outer, inner)
	return "the batch replaces " .. outer .. " and also writes " .. inner .. " inside it"
end

local function register_stale(helpers)
	local it, eq, Writer = helpers.it, helpers.assert_eq, require(WRITER)

	it("batch refusals keep a file that cannot be read or has changed", function()
		local reported = {}
		eq(pack(Writer.prepare_batch("/p", { set("a", "x", 1) }, { read_with_status = function() return nil, "error", "locked" end }, nil,
			function(...) reported[#reported + 1] = pack(...) end)), refused("locked"))
		eq(reported, { { count = 1, "read" } })
		local CHANGED = "source changed before preparing the batch"
		for index, case in ipairs({
			{ "[a]\n", { status = "ok", content = "[b]\n" } }, { "[a]\n", { status = "absent" } }, { nil, { status = "ok", content = "" } },
			{ "[a]\n", "ok" }, { "[a]\n", true }, { "[a]\n", { content = "[a]\n" } },
		}) do
			eq(prepare(Writer, case[1], { set("a", "x", 1) }, { expected = case[2] }), refused(CHANGED), "stale " .. index)
		end
		eq(prepare(Writer, "[a]\n", { set("a", "x", 1) }, { expected = { status = "ok", content = "[a]\n" } })[3], "[a]\nx = 1\n")
		eq(prepare(Writer, nil, { set("a", "x", 1) }, { expected = { status = "absent" } })[3], "\n[a]\nx = 1\n")
		eq(prepare(Writer, nil, { set("a", "x", 1) }, { expected = { status = "absent", content = "[a]\n" } })[1], true, "an absent file has no bytes to compare")
	end)
end

local function register_documents(helpers)
	local it, eq, Writer = helpers.it, helpers.assert_eq, require(WRITER)

	it("batch refusals name why a document cannot take the batch", function()
		local X = { set("a", "x", 2) }
		for _, case in ipairs({
			{ "a value that never closes", "[a]\nx = [1\n", X, INVALID_SOURCE },
			{ "a missing value", "[a]\nx =\n", X, INVALID_SOURCE },
			{ "a repeated key", '[a]\nx = 1\n"x" = 2\n', X, INVALID_SOURCE },
			{ "an element of an array of tables", "[[a]]\nx = 1\n", X, ARRAY_ELEMENT },
			{ "an element of another case", "[[A]]\nx = 1\n", X, ARRAY_ELEMENT },
			{ "a table below an element", "[[a]]\n[a.b]\nx = 1\n", { set("a.b", "x", 2) }, ARRAY_ELEMENT },
			{ "a new table below an element", "[[a.b]]\nx = 1\n", { set("c", "x", 1), set("a.b.c", "x", 2) }, ARRAY_ELEMENT },
			{ "a scalar where a table is needed", "a = 1\n", X, AMBIGUOUS_DOCUMENT },
			{ "a list where a table is needed", "a = [{ x = 1 }]\n", X, AMBIGUOUS_DOCUMENT },
			{ "a table inside an inline scalar", "a = { x = 1 }\n", { set("a.x", "y", 3) }, AMBIGUOUS_DOCUMENT },
			{ "a table inside an inline list", "a = { x = [1] }\n", { set("a.x", "y", 3) }, AMBIGUOUS_DOCUMENT },
			{ "a missing table on the way", "a = { x = 1 }\n", { set("a.b", "y", 3) }, AMBIGUOUS_DOCUMENT },
			{ "a dotted key inside an inline table", "a = { x = 1 }\n", { set("a", "y.z", "s") }, AMBIGUOUS_DOCUMENT },
			{ "an empty part in a dotted key", "[a]\n", { set("a", "x..y", 2) }, AMBIGUOUS_DOCUMENT },
			{ "a new table inside an inline table", "a = { x = 1 }\n", { set("a", "y", { 1 }) }, AMBIGUOUS_DOCUMENT },
			{ "a new infinity inside an inline table", "a = { x = 1 }\n", { set("a", "y", math.huge) }, AMBIGUOUS_DOCUMENT },
			{ "no number inside an inline table", "a = { x = 1 }\n", { set("a", "y", 0 / 0) }, AMBIGUOUS_DOCUMENT },
			{ "a member whose twin exists", "a = { X = 1 }\n", X, AMBIGUOUS_DOCUMENT },
			{ "a member below a dotted one", "[a]\nc = { n.o = 1 }\n", { set("a.c.n", "x", 2) }, NO_INLINE_PARENT },
			{ "another kind of member", "a = { x = 1 }\n", { set("a", "x", "s") }, held_elsewhere("a.x", "a") },
			{ "a member becoming a list", "a = { x = 1 }\n", { set("a", "x", { 1 }) }, held_elsewhere("a.x", "a") },
			{ "a member becoming infinite", "a = { x = 1 }\n", { set("a", "x", math.huge) }, held_elsewhere("a.x", "a") },
			{ "a member becoming no number", "a = { x = 1 }\n", { set("a", "x", 0 / 0) }, held_elsewhere("a.x", "a") },
			{ "an infinite member", "a = { x = inf }\n", { del("a", "x") }, held_elsewhere("a.x", "a") },
			{ "a member that is no number", "a = { x = nan }\n", { del("a", "x") }, held_elsewhere("a.x", "a") },
			{ "a list member", "a = { x = [1] }\n", { del("a", "x") }, held_elsewhere("a.x", "a") },
			{ "a table member", "a = { x = { y = 1 } }\n", { del("a", "x") }, held_elsewhere("a.x", "a") },
			{ "a list on a root dotted line", "a.x = [1]\n", X, held_elsewhere("a.x", "a") },
			{ "a root dotted line becoming a list", "a.x = 1\n", { set("a", "x", { 1 }) }, held_elsewhere("a.x", "a") },
			{ "a root dotted line becoming infinite", "a.x = 1\n", { set("a", "x", -math.huge) }, held_elsewhere("a.x", "a") },
			{ "a root dotted line becoming no number", "a.x = 1\n", { set("a", "x", 0 / 0) }, held_elsewhere("a.x", "a") },
			{ "an infinite root dotted line", "a.x = inf\n", { del("a", "x") }, held_elsewhere("a.x", "a") },
			{ "a root dotted line that is no number", "a.x = nan\n", { del("a", "x") }, held_elsewhere("a.x", "a") },
			{ "another kind on a section dotted line", "[p]\na.x = 1\n", { set("p.a", "x", "s") }, held_elsewhere("p.a.x", "p.a") },
			{ "a table its dotted lines spell", "[a]\nb.c = 1\n", { set("a", "b", "s") }, held_elsewhere("a.b", "a") },
			{ "a quoted dot without the literal request", '[a]\n"b.c" = 1\n', { set("a", "b.c", 2) }, held_elsewhere('a."b.c"', "a") },
			{ "a quoted leading dot without the literal request", '[a]\n".b" = 1\n', { set("a", ".b", 2) }, held_elsewhere('a.".b"', "a") },
			{ "an inline table on a root dotted line", "a.b = { x = 1 }\n", { set("a.b", "x", 2) }, held_elsewhere("a.b.x", "a.b") },
			{ "an inline table on a section dotted line", "[p]\nq.a = { x = 1 }\n", { set("p.q.a", "x", 2) }, held_elsewhere("p.q.a.x", "p.q.a") },
			{ "an inline table on a quoted line", '[p]\n"a" = { x = 1 }\n', { set("p.a", "x", 2) }, held_elsewhere("p.a.x", "p.a") },
			{ "digits a double cannot prove", "a.b = { x = 0x20000000000000 }\n", { set("a.b", "x", 2 ^ 53) }, held_elsewhere("a.b.x", "a.b") },
			{ "a leading dot at the root", 'a.".x" = 1\n', { literal("a", ".x", 2) }, held_elsewhere('a.".x"', "a") },
			{ "a literal dot at the root", 'a."b.c" = 1\n', { literal("a", "b.c", 2) }, held_elsewhere('a."b.c"', "a") },
		}) do
			eq(prepare(Writer, case[2], case[3]), refused(case[4]), case[1])
		end
	end)
end

local function register_overlaps(helpers)
	local it, eq, Writer = helpers.it, helpers.assert_eq, require(WRITER)

	it("batch refusals name the two rows that fight for one value", function()
		for _, case in ipairs({
			{ "an inline parent and its member", "[a]\nc={n={x=1}}\n", { set("a.c.n", "x", 2), set("a.c", "n", { x = 3 }) }, INLINE_OVERLAP },
			{ "the member second", "[a]\nc={n={x=1}}\n", { set("a.c", "n", { x = 3 }), set("a.c.n", "x", 2) }, INLINE_OVERLAP },
			{ "in another case", "[a]\nc={x=1}\n", { set("a.c", "x", 2), set("a.c.X", "y", 3) }, INLINE_OVERLAP },
			{ "the parent in another case", "a={n={x=1}}\n", { set("a.n", "x", 2), set("a", "N", { 1 }) }, INLINE_OVERLAP },
			{ "a new member and its own member", "[a]\nc={}\n", { set("a.c", "x", 2), set("a.c.x", "y", 3) }, INLINE_OVERLAP },
			{ "a root dotted value", "a.x=1\n", { set("a", "x", 2), set("a.x", "y", 3) }, replaced_and_inside("a.x", "a.x.y") },
			{ "a root dotted value in another case", "a.x=1\n", { set("a.X.z", "y", 3), del("a", "x") }, replaced_and_inside("a.x", "a.X.z.y") },
			{ "a section dotted value", "[p]\na.x=1\n", { set("p.a", "x", 2), set("p.a.x", "y", 3) }, replaced_and_inside("p.a.x", "p.a.x.y") },
			{ "a value under its header", "[a.b]\nx=1\n", { set("a", "b", 1), set("a.b", "x", 2) }, replaced_and_inside("a.b", "a.b.x") },
			{ "a value under its header in another case", "[a.b]\nx=1\n", { set("a.B.c", "x", 2), del("a", "b") }, replaced_and_inside("a.b", "a.B.c.x") },
		}) do
			eq(prepare(Writer, case[2], case[3]), refused(case[4]), case[1])
		end
	end)
end

local function register_twins(helpers)
	local it, eq = helpers.it, helpers.assert_eq

	it("batch refusals name the setting a case twin makes ambiguous", function()
		local TABLE, KEY = "ambiguous batch table identity", "ambiguous batch key identity"
		local INLINE, SECTION = "ambiguous inline scalar case identity", "ambiguous section scalar case identity"
		local notices = {}
		Fixture.with_writer({ text = { ["dialog.config_save.case_twin"] = "{1}" } }, function(writer)
			writer.set_case_twin_reporter(function(message) notices[#notices + 1] = message end)
			local function refusal(source, rows)
				notices = {}
				return pack(writer.prepare_batch(PATH, rows, { read_with_status = function() return source, "ok" end }, nil, nil, function() end))
			end
			local X = { set("a", "x", 3) }
			for _, case in ipairs({
				{ "[A]\nx=1\n[a]\ny=1\n", X, TABLE, "a" }, { "[a]\n[A]\n", X, TABLE, "A" },
				{ "[a]\nx=1\nX=2\n", X, KEY, "a.X" }, { '[a]\nX=1\n"x"=2\n', X, KEY, "a.x" },
				{ "[a]\nx={}\nX=1\n", X, KEY, "a.X" },
				-- A lone carriage return hides the second line from the decoder, not from the scanner.
				{ "[p]\na.x=false\na.x=\rfalse\n", { set("p.a", "x", true) }, KEY, "p.a.x" },
				{ "a={x=1,X=2}\n", X, INLINE, "a.x" }, { "a={x=1}\nA={x=2}\n", X, INLINE, "a.x" }, { "a={x=1,X=2}\n", { del("a", "x") }, INLINE, "a.x" },
				{ "[p]\na.x=1\na.X=2\n", { set("p.a", "x", 3) }, SECTION, "p.a.x" }, { "[p]\na.x=1\nA.x=2\n", { set("p.a", "x", 3) }, SECTION, "p.a.x" },
			}) do
				eq(refusal(case[1], case[2]), refused(case[3]), case[1]); eq(notices, { case[4] }, case[1])
			end
			-- The spelling alone differs here: no twin exists, so none is named.
			for _, case in ipairs({
				{ "[p]\nA={x=1}\n", { set("p.a", "x", 3) }, "the section inline scalar has no exact case identity" },
				{ "[P]\na={x=1}\n", { set("p.a", "x", 3) }, "the section inline scalar has no exact case identity" },
				{ "[p]\nA.x=1\n", { set("p.a", "x", 3) }, "the section scalar has no exact case identity" },
				{ "[p]\na.X=1\n", { set("p.a", "x", 3) }, "the section scalar has no exact case identity" },
			}) do
				eq(refusal(case[1], case[2]), refused(case[3]), case[1]); eq(notices, {}, case[1])
			end
			eq(refusal("[a]\nx=1\n[b]\ny=1\nY=2\n", X)[1], true, "a twin elsewhere is no obstacle"); eq(notices, {})
		end)
	end)
end

--- Registers the contract.
--- @param helpers table Driver test API.
function M.register(helpers)
	helpers.describe("toml batch sources: the documents that refuse a batch", function()
		register_stale(helpers)
		register_documents(helpers)
		register_overlaps(helpers)
		register_twins(helpers)
	end)
end

return M
