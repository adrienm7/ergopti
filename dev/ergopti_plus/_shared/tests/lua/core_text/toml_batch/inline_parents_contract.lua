--- _shared/tests/lua/core_text/toml_batch/inline_parents_contract.lua

--- ==============================================================================
--- MODULE: TOML Inline Parents Contract
--- DESCRIPTION:
--- source_inline_scalar_parents tells a settings owner which inline tables the
--- batch writer can edit member by member. A parent named by mistake makes the save
--- fail; one withheld by mistake rewrites the whole table and loses the spelling of
--- every neighbour. Named parents are also played through the writer.
--- ==============================================================================

local M = {}

local WRITER = "core.text.engine.toml_codec.writer"
local Fixture = require("tests.lua.core_text.toml_writer.fixture")
local Rows = require("tests.lua.core_text.toml_batch.rows")
local set, del, prepare = Rows.set, Rows.del, Rows.prepare
local pack = Fixture.pack

local function register_batches(helpers)
	local it, eq, Writer = helpers.it, helpers.assert_eq, require(WRITER)
	local parents = require(WRITER).source_inline_scalar_parents

	it("inline parents name each table whose whole batch fits", function()
		local source = '[p]\na = { x = 1, s = "t", n = { y = 1, d.z = true }, l = [1] }\nb = { x = 1 }\nk = 1\n'
		local A, B = { ["p.a"] = true }, { ["p.b"] = true }
		for _, case in ipairs({
			{ "a changed member", { set("p.a", "x", 2) }, A },
			{ "a member over again", { set("p.a", "x", 1) }, A },
			{ "a removed member", { del("p.a", "x") }, A },
			{ "a nested member", { set("p.a.n", "y", 2) }, A },
			{ "a nested dotted member", { set("p.a.n.d", "z", false) }, A },
			{ "a new member", { set("p.a", "new", "v") }, A },
			{ "a new nested member", { set("p.a.n", "new", 0.5) }, A },
			{ "an absent member removed", { del("p.a", "new") }, A },
			{ "a member of an absent table removed", { del("p.a.new", "z") }, A },
			{ "members side by side", { set("p.a", "x", 2), del("p.a", "s"), set("p.a.n", "y", 2) }, A },
			{ "two tables", { set("p.a", "x", 2), set("p.b", "x", 2) }, { ["p.a"] = true, ["p.b"] = true } },
			{ "a row elsewhere", { set("p", "k", 2), set("q", "x", 1), set("p.b", "x", 2) }, B },
			{ "no row of theirs", { set("p", "k", 2) }, {} },
			{ "no row at all", {}, {} },
			-- One row that does not fit withholds its table and no other.
			{ "another kind", { set("p.a", "x", "s"), set("p.a", "s", "u"), set("p.b", "x", 2) }, B },
			{ "a list member", { set("p.a", "l", 1), set("p.b", "x", 2) }, B },
			{ "a member of a list", { del("p.a.l", "x"), set("p.b", "x", 2) }, B },
			{ "a member of a scalar", { del("p.a.x", "y"), set("p.b", "x", 2) }, B },
			{ "a new table", { set("p.a", "new", {}), set("p.b", "x", 2) }, B },
			{ "a member of a missing table", { set("p.a.new", "y", 1), set("p.b", "x", 2) }, B },
			{ "a new member below a dotted one", { set("p.a.n.d", "new", 1), set("p.b", "x", 2) }, B },
			{ "a new infinity", { set("p.a", "new", math.huge), set("p.b", "x", 2) }, B },
			{ "a new negative infinity", { set("p.a", "new", -math.huge), set("p.b", "x", 2) }, B },
			{ "a new not a number", { set("p.a", "new", 0 / 0), set("p.b", "x", 2) }, B },
			{ "an infinity", { set("p.a", "x", math.huge), set("p.b", "x", 2) }, B },
			{ "not a number", { set("p.a", "x", 0 / 0), set("p.b", "x", 2) }, B },
			{ "a dotted key", { set("p.a", "x.y", 1), set("p.b", "x", 2) }, B },
			{ "a key that starts with a dot", { set("p.a", ".x", 1), set("p.b", "x", 2) }, B },
			{ "an empty key", { set("p.a", "", 1), set("p.b", "x", 2) }, B },
			{ "a member of another case", { set("p.a", "X", 2), set("p.b", "x", 2) }, B },
			{ "a table of another case", { set("p.A", "x", 2), set("p.b", "x", 2) }, B },
			{ "a table of another case beside a row that fits", { set("p.A", "x", 2), set("p.a", "s", "u"), set("p.b", "x", 2) }, B },
			{ "a header of another case", { set("P.a", "x", 2), set("p.b", "x", 2) }, B },
			{ "the table itself", { set("p", "a", 1), set("p.b", "x", 2) }, B },
			{ "the table removed", { del("p", "a"), set("p.b", "x", 2) }, B },
			-- Two rows of one path fight for it, whichever comes first.
			{ "a member and its own member", { set("p.a", "new", 1), del("p.a.new", "z"), set("p.b", "x", 2) }, B },
			{ "the inner one first", { del("p.a.new", "z"), set("p.a", "new", 1), set("p.b", "x", 2) }, B },
			{ "through another case", { del("p.a.NEW", "z"), set("p.a", "new", 1), set("p.b", "x", 2) }, B },
			{ "a deeper one", { del("p.a", "new"), del("p.a.new.y", "z"), set("p.b", "x", 2) }, B },
		}) do
			eq(pack(parents(source, case[2])), { count = 1, case[3] }, case[1])
			if next(case[3]) and not next(case[3], next(case[3])) and case[3]["p.a"] then
				eq(prepare(Writer, source, case[2])[1], true, "the writer accepts " .. case[1])
			end
		end
	end)
end

local function register_shapes(helpers)
	local it, eq = helpers.it, helpers.assert_eq
	local parents = require(WRITER).source_inline_scalar_parents

	it("inline parents name only a table one line under a header spells", function()
		local X = { set("p.a", "x", 2) }
		local source_of_neighbours = "[p]\na={bx=1}\nab={x=1}\n"
		for _, case in ipairs({
			{ "a quoted header", '["p"]\na={x=1}\n', { ["p.a"] = true } },
			{ "a mark on the first line", "\239\187\191[p]\na={x=1}\n", { ["p.a"] = true } },
			{ "without a line ending", "[p]\na={x=1}", { ["p.a"] = true } },
			{ "a second table under the header", "[p]\nz=1\na={x=1}\n", { ["p.a"] = true } },
			{ "a dotted header", "[p.a]\nx=1\n", {} },
			{ "a root line", "p={a={x=1}}\n", {} },
			{ "a dotted line", "[p]\na.x=1\n", {} },
			{ "a dotted inline line", "[q]\np.a={x=1}\n", {} },
			{ "a quoted line", '[p]\n"a"={x=1}\n', {} },
			{ "an element of an array", "[[p]]\na={x=1}\n", {} },
			{ "a scalar", "[p]\na=1\n", {} },
			{ "a list", "[p]\na=[{x=1}]\n", {} },
			{ "a member over two lines", '[p]\na={x="""\n"""}\n', {} },
			{ "a twin of the member", "[p]\na={x=1,X=2}\n", {} },
			{ "a twin of the table", "[p]\na={x=1}\nA={x=2}\n", {} },
			{ "a twin of the header", "[p]\na={x=1}\n[P]\n", {} },
		}) do
			eq(pack(parents(case[2], X)), { count = 1, case[3] }, case[1])
		end
		eq(parents('["p q"]\n"b"=1\na={x=1}\n', { set('"p q".a', "x", 2) }), { ['"p q".a'] = true }, "the parent is named in canonical spelling")
		eq(parents('["ext:p"]\na={x=1}\n', { set("ext:p.a", "x", 2) }), { ['"ext:p".a'] = true }, "a colon identity needs no quotes in a row")
		eq(parents("[q]\np.a={x=1}\n", { set("q.p.a", "x", 2) }), {}, "a dotted line holds no table the writer edits")
		eq(parents(source_of_neighbours, { set("p.a", "bx", 2), set("p.ab", "x", 2) }), { ["p.a"] = true, ["p.ab"] = true },
			"two paths of the same letters are two identities")
		eq(parents("[p.q]\na={x=1}\n", { set("p.q.a", "x", 2) }), { ["p.q.a"] = true }, "a deeper header")
		eq(parents("[p]\na={x=inf,y=nan}\n", { del("p.a", "x") }), {}, "an infinite member has no finite owner")
		eq(parents("[p]\na={x=inf,y=nan}\n", { del("p.a", "y") }), {}, "nor has one that is no number")
	end)
end

local function register_refusals(helpers)
	local it, eq = helpers.it, helpers.assert_eq
	local parents = require(WRITER).source_inline_scalar_parents

	it("inline parents say why a description cannot be judged", function()
		local ok = set("p.a", "x", 1)
		local source = "[p]\na={x=1}\n"
		local REQUIRED, DENSE = "inline source and rows are required", "inline rows must be a dense array"
		local SECTION, TWICE = "invalid inline row section", "duplicate inline row identity"
		local EVIDENCE = "inline source has no canonical shape evidence"
		local function invalid(index) return "invalid inline row at " .. index end
		for index, case in ipairs({
			{ nil, { ok }, REQUIRED }, { 1, { ok }, REQUIRED }, { source, nil, REQUIRED }, { source, "rows", REQUIRED },
			{ source, { ok, name = ok }, DENSE }, { source, { [0] = ok }, DENSE }, { source, { ok, [1.5] = ok }, DENSE }, { source, { [-1] = ok }, DENSE },
			{ source, { [2] = ok }, invalid(1) }, { source, { ok, 7 }, invalid(2) },
			{ source, { { key = "x", value = 1 } }, invalid(1) }, { source, { set("", "x", 1) }, invalid(1) },
			{ source, { set("p.a", nil, 1) }, invalid(1) }, { source, { set("p.a", 1, 1) }, invalid(1) },
			{ source, { set("p.a", "x", nil) }, invalid(1) },
			{ source, { { section = "p.a", key = "x", value = 1, delete = false } }, invalid(1) },
			{ source, { { section = "p.a", key = "x", delete = 1 } }, invalid(1) },
			{ source, { { section = "p.a", key = "x", value = false, delete = true } }, invalid(1) },
			{ source, { set("p..a", "x", 1) }, SECTION },
			{ source, { ok, ok }, TWICE }, { source, { ok, set("P.A", "X", 2) }, TWICE }, { source, { ok, set('"p".a', "x", 2) }, TWICE },
			{ "[p]\na={x=1\n", { ok }, EVIDENCE }, { "[p]\na={x=1,x=2}\n", { ok }, EVIDENCE },
		}) do
			eq(pack(parents(case[1], case[2])), { count = 2, nil, case[3] }, "description " .. index)
		end
		eq(parents(source, { set("p.a", "x", false) }), {}, "a false value is a value")
		--- Judges the same description while one reader of the source is broken.
		local function while_broken(name, field, replacement)
			local owner = require(name)
			local original = owner[field]
			owner[field] = replacement
			local result = pack(pcall(parents, source, { ok }))
			owner[field] = original
			return result
		end
		for _, decoded in ipairs({ {}, { "document", { arrays = {} } }, { {} }, { {}, {} }, { {}, { arrays = 1 } } }) do
			eq(while_broken("core.text.engine.toml_codec.leaf_rows", "decode_source", function() return decoded[1], decoded[2] end),
				{ count = 3, true, nil, EVIDENCE })
		end
		eq(while_broken("core.text.engine.toml_codec.record_scanner", "scan_records", function() return nil, "controlled scanner refusal" end),
			{ count = 3, true, nil, "controlled scanner refusal" })
	end)
end

--- Registers the contract.
--- @param helpers table Driver test API.
function M.register(helpers)
	helpers.describe("toml inline parents: the tables a batch can edit in place", function()
		register_batches(helpers)
		register_shapes(helpers)
		register_refusals(helpers)
	end)
end

return M
