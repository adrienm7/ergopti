--- common/tests/lua/core_text/toml_batch/policies_contract.lua

--- ==============================================================================
--- MODULE: TOML Batch Policies Contract
--- DESCRIPTION:
--- What the writer adds to a batch on its own: the rows a created file must carry,
--- and the absence that stands for a neutral value unless the user chose it.
--- ==============================================================================

local M = {}

local WRITER = "core.text.engine.toml_codec.writer"
local LEAF_ROWS = "core.text.engine.toml_codec.leaf_rows"
local Fixture = require("tests.lua.core_text.toml_writer.fixture")
local Rows = require("tests.lua.core_text.toml_batch.rows")
local set, del, literal, prepare, check, KEPT = Rows.set, Rows.del, Rows.literal, Rows.prepare, Rows.check, Rows.KEPT
-- LuaJIT holds every number as a double; Lua 5.4 also has exact integers.
local HAS_INTEGERS = math.type ~= nil
local PATH = Fixture.TARGET

local function register_create_rows(helpers)
	local it, eq = helpers.it, helpers.assert_eq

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
				{ "a row the file holds in another case is not doubled", "[_META]\nV = 1\n[s]\nk = 1\n", {}, "[_META]\nv = 3\n[s]\nk = 1\n" },
				{ "a held false is a value", "[_meta]\nv = false\n[s]\nk = false\n", {}, KEPT },
				{ "a scalar in place of the table is left alone", "_meta = 1\ns = 2\n", {}, KEPT },
				{ "even when that scalar is false", "_meta = false\ns = false\n", {}, KEPT },
				{ "an empty file is not an absent one", "", {}, '\n[_meta]\nv = 3\n\n[s]\nk = "seed"\n' },
			}, { path = PATH })
			check(helpers, writer, { { "another destination has no such rows", nil, { set("a", "x", 1) }, "\n[a]\nx = 1\n" } })
			writer.set_create_rows(PATH, { set("deep.er", "k", 1) })
			check(helpers, writer, {
				{ "the table is found segment by segment", "[deep.er]\nk = 2\n", {}, KEPT },
				{ "a table on the way lacks the last segment", "[deep]\nx = 1\n", {}, "[deep]\nx = 1\n\n[deep.er]\nk = 1\n" },
				-- A table header below a plain value would make the file unreadable.
				{ "(toml-seed-below-scalar) a plain value on the way holds the place", "deep = 5\n", { set("a", "x", 1) }, "deep = 5\n\n[a]\nx = 1\n" },
				{ "(toml-seed-below-scalar) so does a false one", "deep = false\n", {}, KEPT },
				{ "an inline table gains the missing key", "deep = { er = { x = 1 } }\n", {}, "deep = { er = { x = 1 ,k = 1} }\n" },
			}, { path = PATH })
			writer.set_create_rows(PATH, { set("ext:p.q.r", "k", 1) })
			check(helpers, writer, { { "none of the table's path exists", "[z]\n", {}, '[z]\n\n["ext:p".q.r]\nk = 1\n' } }, { path = PATH })
			writer.set_create_rows(PATH, { set("a..b", "k", 1) })
			eq(prepare(writer, "", {}, { path = PATH }), { count = 4, false, "invalid creation seed section" }, "a row that names no table")
		end)
	end)
end

local function register_sparse_defaults(helpers)
	local it, eq = helpers.it, helpers.assert_eq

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
			writer.set_sparse_defaults(PATH .. ".owner", { has_default = function() return true end,
				sparse_operation = function() return { section = "ext:p", key = "x", value = 1 } end })
			eq(prepare(writer, "", { set("a", "x", 1) }, { path = PATH .. ".owner" })[3], '\n["ext:p"]\nx = 1\n', "in the spelling rows may use")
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
end

local function register_intents(helpers)
	local it, eq = helpers.it, helpers.assert_eq

	it("batch shapes store a neutral value the user chose on purpose", function()
		local Assignment = require("shortcuts.engine.assignment")
		local Keys = require("settings._generated.keys")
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
end

local function register_planned_rows(helpers)
	local it, Writer = helpers.it, require(WRITER)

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

--- Registers the contract.
--- @param helpers table Driver test API.
function M.register(helpers)
	helpers.describe("toml batch policies: created files and neutral values", function()
		register_create_rows(helpers)
		register_sparse_defaults(helpers)
		register_intents(helpers)
		register_planned_rows(helpers)
	end)
end

return M
