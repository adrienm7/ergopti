--- _shared/tests/lua/core_text/toml_batch/calls_contract.lua

--- ==============================================================================
--- MODULE: TOML Batch Calls Contract
--- DESCRIPTION:
--- The calls the batch writer turns down before it reads the file, with the exact
--- reason and the one category their caller receives.
--- ==============================================================================

local M = {}

local WRITER = "core.text.engine.toml_codec.writer"
local Fixture = require("tests.lua.core_text.toml_writer.fixture")
local Rows = require("tests.lua.core_text.toml_batch.rows")
local set, del, prepare, refused = Rows.set, Rows.del, Rows.prepare, Rows.refused
local pack = Fixture.pack
local PATH = Fixture.TARGET
local BAD_VALUE = "value must contain only TOML scalars, dense arrays, or dictionaries"

local function register_rows(helpers)
	local it, eq, Writer = helpers.it, helpers.assert_eq, require(WRITER)

	it("batch refusals turn down an invalid call before reading the file", function()
		local shared = { 1 }
		local cyclic = {}
		cyclic.self = cyclic
		local reads = 0
		local function call(path, updates)
			local reported = {}
			local result = pack(Writer.prepare_batch(path, updates, {
				read_with_status = function() reads = reads + 1; return "", "ok" end,
			}, nil, function(...) reported[#reported + 1] = pack(...) end))
			return result, reported
		end
		for _, case in ipairs({ { "", {}, "Invalid path." }, { 7, {}, "Invalid path." }, { "/p", "rows", "updates must be a table." }, { "/p", nil, "updates must be a table." } }) do
			local result, reported = call(case[1], case[2])
			eq(result, refused(case[3])); eq(reported, { { count = 1, "validation" } }, "the caller learns the category once")
		end
		local ROW = "row must be a table"
		local SECTION, KEY = "section must be a non-empty string", "key must be a non-empty string"
		local LITERAL, DELETE = "literal_key capability must be Boolean", "delete must be true when present"
		for index, case in ipairs({
			{ "row", ROW }, { { key = "x", value = 1 }, SECTION }, { set("", "x", 1), SECTION },
			{ { section = "a", value = 1 }, KEY }, { set("a", "", 1), KEY }, { set("a", 1, 1), KEY },
			{ { section = "a", key = "x", value = 1, literal_key = 1 }, LITERAL }, { { section = "a", key = "x", value = 1, literal_key = "true" }, LITERAL },
			{ { section = "a", key = "x", value = 1, delete = false }, DELETE }, { { section = "a", key = "x", delete = 1 }, DELETE },
			{ { section = "a", key = "x", value = 1, delete = true }, "delete and value are mutually exclusive" },
			{ { section = "a", key = "x", value = false, delete = true }, "delete and value are mutually exclusive" },
			{ { section = "a", key = "x" }, BAD_VALUE }, { set("a", "x", print), BAD_VALUE }, { set("a", "x", cyclic), BAD_VALUE },
			{ set("a", "x", { [0] = 1 }), BAD_VALUE }, { set("a", "x", { [-1] = 1 }), BAD_VALUE }, { set("a", "x", { 1, [2.5] = 1 }), BAD_VALUE },
			{ set("a", "x", { 1, nil, 3 }), BAD_VALUE }, { set("a", "x", { [2] = 1 }), BAD_VALUE }, { set("a", "x", { 1, k = 2 }), BAD_VALUE },
			{ set("a", "x", { [true] = 1 }), BAD_VALUE }, { set("a", "x", { k = { print } }), BAD_VALUE },
			{ set("a..b", "x", 1), "section is not a valid table path" }, { set("a.", "x", 1), "section is not a valid table path" },
		}) do
			local result, reported = call("/p", { case[1] })
			eq(result, refused("Invalid update row at index 1: " .. case[2]), "row " .. index)
			eq(reported, { { count = 1, "preparation" } }, "row " .. index)
		end
		eq(call("/p", { set("a", "x", 1), set("a", "y", 1), "row" }), refused("Invalid update row at index 3: " .. ROW), "the row is numbered")
		for _, twin in ipairs({ set("a", "x", 2), set("A", "X", 2), set('"a"', "x", 2), del("a", "x") }) do
			eq(call("/p", { set("a", "x", 1), twin }), refused("Invalid update row at index 2: logical key is duplicated"))
		end
		eq(reads, 0, "an invalid batch never reads the file")
		eq(prepare(Writer, "", { set("a", "x", { shared, shared, { k = shared } }) })[3], "\n[a]\nx = [[1], [1], { k = [1] }]\n",
			"a value used twice is no cycle")
	end)
end

local function register_capabilities(helpers)
	local it, eq, Writer = helpers.it, helpers.assert_eq, require(WRITER)

	it("batch refusals turn down a capability its row does not own", function()
		for _, case in ipairs({
			{ { section = "a", key = "x", value = "v", intent = "other" }, "keyboard assignment intent requires an exact nondelete ordinary action row" },
			{ { section = "a", key = "x", value = true, personal_choice = true }, "personal choice intent needs an exact nondelete canonical Boolean true leaf" },
			{ { section = "a", key = "x", value = 1, record_list = {} }, "saved model row capability is unowned or changed" },
		}) do
			local result = prepare(Writer, "", { case[1] })
			eq({ result[1], result[3], result[4] }, { false }, "no candidate")
			helpers.assert_contains(result[2], "Invalid update row at index 1: "); helpers.assert_contains(result[2], case[2])
		end
		local result = prepare(Writer, "", { { section = "a", key = "x", value = 1, source_shape = {} } })
		eq({ result[1], result[3], result[4] }, { false }); helpers.assert_contains(result[2], "unowned TOML source-shape capability")
	end)
end

local function register_fence(helpers)
	local it, eq = helpers.it, helpers.assert_eq

	it("batch refusals keep a file fenced for the session unread", function()
		Fixture.with_writer({}, function(writer)
			writer.refuse_writes(PATH, "a newer version wrote it")
			local reads = 0
			eq(pack(writer.prepare_batch(PATH:gsub("/", "//"), { set("a", "x", 1) }, { read_with_status = function() reads = reads + 1; return "", "ok" end })),
				refused("configuration writes remain refused for this session"))
			eq(reads, 0)
		end)
	end)
end

local function register_logs(helpers)
	local it, eq = helpers.it, helpers.assert_eq

	it("batch refusals log an invalid call when no caller owns the diagnostic", function()
		Fixture.with_writer({}, function(writer, env)
			for _, case in ipairs({
				{ "", {}, "batch_write: invalid path." }, { PATH, 1, "batch_write: updates must be a table." },
				{ PATH, { 1 }, "batch_write: Invalid update row at index 1: row must be a table." },
			}) do
				writer.prepare_batch(case[1], case[2])
				eq(env.take_levels(), "error"); eq(env.last_text, case[3])
			end
			writer.prepare_batch(PATH, {}, { read_with_status = function() return nil, "error", "locked" end })
			eq(env.take_levels(), "error"); eq(env.last_text, "batch_write: refusing unreadable destination '" .. PATH .. "' — locked.")
		end)
	end)
end

--- Registers the contract.
--- @param helpers table Driver test API.
function M.register(helpers)
	helpers.describe("toml batch calls: what is refused before the file is read", function()
		register_rows(helpers)
		register_capabilities(helpers)
		register_fence(helpers)
		register_logs(helpers)
	end)
end

return M
