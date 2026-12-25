--- _shared/tests/lua/core_text/toml_writer/registries_contract.lua

--- ==============================================================================
--- MODULE: TOML Writer Registries Contract
--- DESCRIPTION:
--- What a session registers per file: the fence that refuses every write, the rows
--- a created file starts with, and the owner of its neutral values.
--- ==============================================================================

local M = {}

local Fixture = require("tests.lua.core_text.toml_writer.fixture")
local pack, TARGET = Fixture.pack, Fixture.TARGET
local BEFORE, AFTER = "[menu]\nsize = 1\n", "[menu]\nsize = 2\n"
local ROW = { section = "menu", key = "size", value = 2 }





-- ================================
-- ================================
-- ======= 1/ Session Fence =======
-- ================================
-- ================================

--- Runs a call that must raise on its caller and returns the bare message.
local function raised(helpers, call)
	local text = tostring(helpers.assert_throws(call))
	local position, message = text:match("^(.-):%d+: (.*)$")
	helpers.assert_true(position and position:find("registries_contract.lua", 1, true), "the error blames the caller: " .. text)
	return message
end

local function fenced_path(helpers)
	local eq = helpers.assert_eq
	Fixture.with_writer({}, function(writer)
		local source = { status = "ok", content = BEFORE }
		local fenced = "writes to this file are refused for the session: newer schema"
		local adapter, calls = Fixture.recording_adapter(BEFORE, { write = true, remove_if_unchanged = true, delete = true })
		helpers.assert_nil(writer.write_refusal(TARGET))
		writer.refuse_writes(TARGET, "newer schema")
		eq(writer.write_refusal(TARGET), "newer schema")
		eq(pack(writer.publish_if_unchanged(TARGET, AFTER, adapter, source)), { count = 2, false, fenced })
		eq(pack(writer.remove_if_unchanged(TARGET, adapter, source)), { count = 2, false, fenced })
		eq({ writer.write(TARGET, {}, adapter) }, { false, "Erreur lors de la publication : " .. fenced })
		eq(calls, {}, "a fenced file is not even read")
		helpers.assert_nil(writer.write_refusal(TARGET .. ".bak"), "a neighbour stays writable")
		eq({ writer.publish_if_unchanged(TARGET .. ".bak", AFTER, adapter, source) }, { true })
		writer.refuse_writes(TARGET, "failed migration")
		eq(writer.write_refusal(TARGET), "failed migration", "the latest reason is the one reported")
	end)
end

local function path_spellings(helpers)
	local eq = helpers.assert_eq
	Fixture.with_writer({}, function(writer)
		writer.refuse_writes("C:\\Users\\\\me///config.toml", "newer schema")
		for _, spelling in ipairs({ "C:/Users/me/config.toml", "C:\\Users\\me\\config.toml", "C://Users/me\\\\config.toml" }) do
			eq(pack(writer.write_refusal(spelling)), { count = 1, "newer schema" }, spelling)
		end
		helpers.assert_nil(writer.write_refusal("C:/Usersme/config.toml"))
		-- A value that is not a path never borrows a path's refusal.
		writer.refuse_writes("5", "a file named 5"); writer.refuse_writes("nil", "a file named nil")
		helpers.assert_nil(writer.write_refusal(5)); helpers.assert_nil(writer.write_refusal(nil))
	end)
end

local function fence_arguments(helpers)
	local eq = helpers.assert_eq
	Fixture.with_writer({}, function(writer)
		for index, case in ipairs({ { nil, "why" }, { 5, "why" }, { "", "why" }, { TARGET, nil }, { TARGET, 5 }, { TARGET, "" } }) do
			eq(raised(helpers, function() writer.refuse_writes(case[1], case[2]); return nil end),
				"refuse_writes needs a path and a reason", "case " .. index)
		end
		helpers.assert_nil(writer.write_refusal(TARGET))
	end)
end





-- ================================
-- ================================
-- ======= 2/ Creation Rows =======
-- ================================
-- ================================

local STAMP = { { section = "_meta", key = "schema_version", value = 3 }, { section = "_meta", key = "origin", value = "x" },
	{ section = "_meta", key = "fresh", value = false } }

local function creation_rows(helpers)
	local eq = helpers.assert_eq
	Fixture.with_writer({}, function(writer)
		helpers.assert_nil(writer.create_rows(TARGET))
		local rows = {}
		for index, row in ipairs(STAMP) do rows[index] = { section = row.section, key = row.key, value = row.value, extra = 1 } end
		writer.set_create_rows("/virtual//config.toml", rows)
		rows[1].value, rows[4] = 9, { section = "late", key = "late", value = 1 }
		eq(writer.create_rows(TARGET), STAMP, "later edits of the caller's array do not reach the registry")
		local copy = writer.create_rows("\\virtual\\config.toml")
		copy[1].value, copy[2] = 9, nil
		eq(writer.create_rows(TARGET), STAMP, "nor do edits of a returned copy")
		helpers.assert_nil(writer.create_rows("/virtual/other.toml"))
		local adapter = Fixture.recording_adapter(nil, { write = true })
		eq({ writer.batch_write(TARGET, { ROW }, adapter) },
			{ true, nil, "\n[_meta]\nschema_version = 3\norigin = \"x\"\nfresh = false\n\n[menu]\nsize = 2\n" })
		writer.set_create_rows(TARGET, {})
		eq(writer.create_rows(TARGET), {}, "a new registration replaces the old one")
		writer.set_create_rows("5", STAMP); writer.set_create_rows("nil", STAMP)
		helpers.assert_nil(writer.create_rows(5)); helpers.assert_nil(writer.create_rows(nil))
	end)
end

local function malformed_rows(helpers)
	local eq = helpers.assert_eq
	Fixture.with_writer({}, function(writer)
		for index, case in ipairs({ { nil, STAMP }, { 5, STAMP }, { "", STAMP }, { TARGET, nil }, { TARGET, "rows" } }) do
			eq(raised(helpers, function() writer.set_create_rows(case[1], case[2]); return nil end),
				"set_create_rows needs a path and an array of rows", "case " .. index)
		end
		for index, row in ipairs({ "row", 5, { key = "k", value = 1 }, { section = "", key = "k", value = 1 }, { section = 5, key = "k", value = 1 },
			{ section = "s", value = 1 }, { section = "s", key = "", value = 1 }, { section = "s", key = 5, value = 1 },
			{ section = "s", key = "k" }, { section = "s", key = "k", value = {} } }) do
			eq(raised(helpers, function() writer.set_create_rows(TARGET, { STAMP[1], row }); return nil end),
				"set_create_rows: row 2 must be { section, key, scalar value }", "row " .. index)
		end
		helpers.assert_nil(writer.create_rows(TARGET), "a refused registration leaves nothing")
	end)
end





-- ==================================
-- ==================================
-- ======= 3/ Sparse Defaults =======
-- ==================================
-- ==================================

local function neutral_owner(helpers)
	local eq = helpers.assert_eq
	local function owner(neutral)
		return { has_default = function(path) return path == "menu.size" end,
			sparse_operation = function(_, value)
				return { section = "menu", key = "size", value = value ~= neutral and value or nil, delete = value == neutral or nil }
			end }
	end
	Fixture.with_writer({}, function(writer)
		local first = owner(2)
		writer.set_sparse_defaults("/virtual//config.toml", first)
		writer.set_sparse_defaults(TARGET, first)
		local adapter = Fixture.recording_adapter(BEFORE, { write = true })
		eq({ writer.batch_write(TARGET, { ROW }, adapter) }, { true, nil, "[menu]\n" }, "a neutral value is not stored")
		eq({ writer.batch_write("/virtual/data.toml", { ROW }, adapter) }, { true, nil, AFTER }, "a data file keeps it explicit")
		helpers.assert_contains(helpers.assert_throws(function() writer.set_sparse_defaults(TARGET, owner(1)) end),
			"configuration sparse-default owner cannot be replaced")
		eq({ writer.batch_write(TARGET, { ROW }, adapter) }, { true, nil, "[menu]\n" }, "the first owner stays")
		local complete = "sparse defaults require a configuration path and a complete manifest reader"
		for index, case in ipairs({ { nil, first }, { 5, first }, { "", first }, { "/a", nil }, { "/a", "reader" },
			{ "/a", { has_default = first.has_default } }, { "/a", { sparse_operation = first.sparse_operation } } }) do
			helpers.assert_contains(helpers.assert_throws(function() writer.set_sparse_defaults(case[1], case[2]) end),
				complete, "case " .. index)
		end
	end)
end

function M.register(helpers)
	local it = helpers.it
	helpers.describe("toml writer refusals: session fence", function()
		it("writer refusals fence every publication to a path until restart", function() fenced_path(helpers) end)
		it("writer refusals know one path whatever its separators", function() path_spellings(helpers) end)
		it("writer refusals need a path and a reason", function() fence_arguments(helpers) end)
	end)
	helpers.describe("toml writer refusals: creation rows", function()
		it("writer refusals registry adds its rows to a file it creates", function() creation_rows(helpers) end)
		it("writer refusals registry names the malformed creation row", function() malformed_rows(helpers) end)
	end)
	helpers.describe("toml writer refusals: sparse defaults", function()
		it("writer refusals registry keeps one neutral-value owner per file", function() neutral_owner(helpers) end)
	end)
end

return M
