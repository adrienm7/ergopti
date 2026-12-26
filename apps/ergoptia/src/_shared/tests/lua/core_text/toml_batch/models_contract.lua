--- _shared/tests/lua/core_text/toml_batch/models_contract.lua

--- ==============================================================================
--- MODULE: TOML Batch Models Contract
--- DESCRIPTION:
--- A saved model list edited in the same batch as ordinary settings: its records
--- keep their own bytes, new tables never fall inside them, and a row that would
--- write the list a second time is refused.
--- ==============================================================================

local M = {}

local WRITER = "core.text.engine.toml_codec.writer"
local LEAF_ROWS = "core.text.engine.toml_codec.leaf_rows"
local RECORDS = "core.text.engine.toml_codec.record_list"
local Fixture = require("tests.lua.core_text.toml_writer.fixture")
local Rows = require("tests.lua.core_text.toml_batch.rows")
local set, prepare, check, refused, with_function = Rows.set, Rows.prepare, Rows.check, Rows.refused, Rows.with_function
local PATH = "/controlled/batch.toml"

local function register_edits(helpers)
	local it, eq, Writer = helpers.it, helpers.assert_eq, require(WRITER)
	local Records = require(RECORDS)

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
end

local function register_new_tables(helpers)
	local it, eq, Writer = helpers.it, helpers.assert_eq, require(WRITER)
	local Records = require(RECORDS)
	local LeafRows = require(LEAF_ROWS)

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
			-- The decoder trims a vertical tab in a header, the line scanner reads no path from it.
			{ "below a header no path can be read from", "[q\v]\n" .. record .. "\n", same, "[q\v]\n\n[a]\nx = 1\n\n" .. record .. "\n" },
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
end

local function register_restored(helpers)
	local it, eq, Writer = helpers.it, helpers.assert_eq, require(WRITER)
	local Records = require(RECORDS)
	local LeafRows = require(LEAF_ROWS)

	it("batch shapes restore a removed model into a file left absent", function()
		local path = "/controlled/restored.toml"
		local source = '[[llm.models.user_models]]\nbackend = "b"\nname = "n"\n'
		local kept = LeafRows.clone_value(LeafRows.decode_source(source).llm.models.user_models)
		local removal = assert(Records.prepare(source, {}, path))
		eq(prepare(Writer, source, { removal }, { path = path })[3], "")
		Records.acknowledge(removal, "")
		eq(prepare(Writer, nil, { assert(Records.prepare("", kept, path)) }, { path = path })[3], source)
	end)
end

local function register_neutral(helpers)
	local it, eq = helpers.it, helpers.assert_eq
	local Records = require(RECORDS)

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

local function register_collisions(helpers)
	local it, eq, Writer = helpers.it, helpers.assert_eq, require(WRITER)
	local Records = require(RECORDS)

	it("batch refusals protect the saved model list from its neighbours", function()
		local Records = require("core.text.engine.toml_codec.record_list")
		local source = '[llm.models]\nuser_models = [{ backend = "b", name = "n" }]\n'
		local COLLISION = "another batch row collides with saved model record ownership"
		for _, row in ipairs({ set("llm", "models", { x = 1 }), set("LLM", "Models", 1), set("llm.models.user_models", "x", 1), set("llm.models.USER_MODELS.x", "y", 1) }) do
			local model = assert(Records.prepare(source, {}, "/controlled/batch.toml"))
			eq(prepare(Writer, source, { model, row }), refused(COLLISION), row.section .. " " .. row.key)
			model = assert(Records.prepare(source, {}, "/controlled/batch.toml"))
			eq(prepare(Writer, source, { row, model }), refused(COLLISION), "in either order")
		end
		for _, case in ipairs({
			{ source, "/elsewhere.toml", "saved model operation belongs to another destination" },
			{ source .. "\n", "/controlled/batch.toml", "saved model operation belongs to another source" },
		}) do
			local model = assert(Records.prepare(source, {}, case[2]))
			local result = prepare(Writer, case[1], { model })
			eq({ result[1], result[3], result[4] }, { false }); helpers.assert_contains(result[2], case[3])
			local collision = prepare(Writer, case[1], { model, set("llm", "models", 1) })
			helpers.assert_contains(collision[2], case[3], "the list's own proof is judged first")
		end
		local model = assert(Records.prepare(source, {}, "/controlled/batch.toml"))
		with_function(Records, "apply", function() return function() error("controlled list failure", 0) end end, function()
			eq(prepare(Writer, source, { model }), refused("controlled list failure"))
		end)
	end)
end

--- Registers the contract.
--- @param helpers table Driver test API.
function M.register(helpers)
	helpers.describe("toml batch models: the saved model list beside other settings", function()
		register_edits(helpers)
		register_new_tables(helpers)
		register_restored(helpers)
		register_neutral(helpers)
		register_collisions(helpers)
	end)
end

return M
