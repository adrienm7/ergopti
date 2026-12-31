--- common/tests/lua/core_text/toml_batch/tables_contract.lua

--- ==============================================================================
--- MODULE: TOML Batch Tables Contract
--- DESCRIPTION:
--- The document a batch yields when a value is a table: one member of an inline
--- table is edited in place, and a value held by table headers is replaced whole.
--- ==============================================================================

local M = {}

local WRITER = "core.text.engine.toml_codec.writer"
local Rows = require("tests.lua.core_text.toml_batch.rows")
local set, del, check, KEPT = Rows.set, Rows.del, Rows.check, Rows.KEPT

local function register_inline_edits(helpers)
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
			{ "nor does it take a row of a table with a header", "A={x=1}\n[a]\nx = 1\n", { set("a", "x", 2) }, "A={x=1}\n[a]\nx = 2\n" },
			{ "a quoted line under a header is no root table", '[p]\n"a"={x=1}\n', { set("a", "x", 2) }, '[p]\n"a"={x=1}\n\n[a]\nx = 2\n' },
			{ "nor a second one", 'a={x=1}\n[p]\n"a"={x=1}\n', { set("a", "x", 2) }, 'a={x=2}\n[p]\n"a"={x=1}\n' },
			{ "a dotted line's member already right", "a.b={n=0x05}\n", { set("a.b", "n", 5) }, KEPT },
			{ "a deeper header holds the inline table", "[p.q]\na={x=1}\n", { set("p.q.a", "x", 4) }, "[p.q]\na={x=4}\n" },
			{ "unchanged", "a={ x = 1 , y = 0x10 }\n", { set("a", "x", 1), set("a", "y", 16) }, KEPT },
			{ "one of two unchanged", 'a={ x = "s" , y = 0x10 }\n', { set("a", "x", "t"), set("a", "y", 16) }, 'a={ x = "t" , y = 0x10 }\n' },
			{ "the first line keeps its mark", "\239\187\191a={x=1}\n", { set("a", "x", 2) }, "\239\187\191a={x=2}\n" },
			{ "the last line gets no line ending", "a={x=1}", { set("a", "x", 2) }, "a={x=2}" },
			{ "a member that is absent needs no removal", "a={x=1}\n", { del("a", "y"), del("a.b", "z") }, KEPT },
			{ "two members of other cases are not the one to remove", "a={Xy=1,xY=2}\n", { del("a", "xy") }, KEPT },
			{ "the whole table removed", "[p]\na = {x=1}\nb = 1\n", { del("p", "a") }, "[p]\nb = 1\n" },
			{ "the whole table replaced on its own line", "[p]\na = {x=1}\n", { set("p", "a", "s") }, '[p]\na = "s"\n' },
			{ "a neighbour of another case under the same table", "[p]\nb={x=1}\na={x=1}\n", { set("p.a", "x", 2) }, "[p]\nb={x=1}\na={x=2}\n" },
		})
	end)
end

local function register_inline_additions(helpers)
	local it, Writer = helpers.it, require(WRITER)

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

	-- A sort whose order is not strict only shows from four members on: it raises on
	-- one runtime and misplaces a member on the other.
	it("batch shapes add four members in key order, whatever order they are given in", function()
		for _, given in ipairs({ "bdce", "cbed", "ebcd", "edcb" }) do
			local rows = {}
			for key in given:gmatch(".") do rows[#rows + 1] = set("a", key, 1) end
			check(helpers, Writer, { { "given as " .. given, "a={}\n", rows, "a={b = 1,c = 1,d = 1,e = 1}\n" } })
		end
	end)
end

local function register_headers(helpers)
	local it, Writer = helpers.it, require(WRITER)

	it("batch shapes replace a value its table headers hold", function()
		local nested = "# top\n[a.b]\n# own\nx = [\n1]\n\n[c]\nz = 1\n[a.b.d]\ny = 2\n"
		check(helpers, Writer, {
			{ "every header and assignment goes, comments stay", nested, { set("a", "b", "s") }, '# top\n# own\n\n[c]\nz = 1\n\n[a]\nb = "s"\n' },
			-- The decoder trims a vertical tab in a header, the line scanner reads no path from it.
			{ "beside a header no path can be read from", "[q\v]\n[a]\n[a.b]\nx = 1\n", { set("a", "b", "s"), set("a", "y", 2) }, '[q\v]\n[a]\nb = "s"\ny = 2\n' },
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

--- Registers the contract.
--- @param helpers table Driver test API.
function M.register(helpers)
	helpers.describe("toml batch tables: inline members and values held by headers", function()
		register_inline_edits(helpers)
		register_inline_additions(helpers)
		register_headers(helpers)
	end)
end

return M
