--- tests/unit/metrics/engine/journal/test_sqlite_writer_refusal_reports.lua

--- ==============================================================================
--- MODULE: Writer Refusal Report Tests
--- DESCRIPTION:
--- What the writer says when a start, an open or a maintenance step is refused,
--- and whether it keeps hold of a database it could not close.
---
--- FEATURES & RATIONALE:
--- 1. A scripted database refuses one step at a time, so each report is checked
---    to name the step that failed and SQLite's own reason.
--- ==============================================================================

local helpers = require("tests.helpers")
local Writer = require("tests.support.metrics.writer_fixture")

local lines = Writer.lines

--- Runs body while the schema file of one name is answered by `answer`.
local function with_schema_file(name, answer, body)
	local real = io.open
	io.open = function(path, ...)
		if tostring(path):sub(-#name - 1) == "/" .. name then return answer() end
		return real(path, ...)
	end
	local ok, failure = pcall(body)
	io.open = real
	if not ok then error(failure, 0) end
end

--- Asserts the one error logged contains every part.
local function assert_one_error(world, ...)
	local errors = lines(world, "error")
	helpers.assert_eq(#errors, 1, table.concat(errors, " | "))
	for _, part in ipairs({ ... }) do
		helpers.assert_true(errors[1]:find(part, 1, true) ~= nil, errors[1])
	end
end

helpers.describe("writer start", function()
	helpers.it("names itself and the call made before it was started", function()
		Writer.run({ deps = false }, function(writer, world)
			helpers.assert_eq(writer.open_db(), false)
			assert_one_error(world, "open_db")
			helpers.assert_eq(world.logs[1].tag, "keystats.sqlite_writer")
		end)
	end)

	for _, field in ipairs({ "paths", "device_obj", "device_id" }) do
		helpers.it("stays unusable when " .. field .. " alone is wrong", function()
			Writer.run({ deps = false }, function(writer, world)
				local deps = { paths = { sqlite_path = world.path }, device_obj = {}, device_id = Writer.DEVICE }
				deps[field] = 7
				writer.init(deps)
				helpers.assert_eq(writer.open_db(), false)
				helpers.assert_eq(#world.opened, 0)
			end)
		end)
	end

	helpers.it("keeps its first database when started twice", function()
		local paths = {}
		Writer.run({ attributes = function(path) paths[#paths + 1] = path; return {} end }, function(writer, world)
			writer.init({ paths = { sqlite_path = "/virtual/other" }, device_obj = {}, device_id = "x" })
			helpers.assert_eq(#lines(world, "warn"), 1)
			helpers.assert_eq(writer.open_db(), true)
			helpers.assert_eq({ paths[1], writer.get_device_id() }, { "/virtual/db.sqlite", Writer.DEVICE })
		end)
	end)

	helpers.it("says why a second open is refused", function()
		Writer.run({}, function(writer, world)
			helpers.assert_eq(writer.open_db(), true)
			helpers.assert_eq(writer.open_db(), false)
			assert_one_error(world, "Cannot reopen")
		end)
	end)
end)

helpers.describe("writer open failures", function()
	for _, case in ipairs({
		{ name = "answers nothing", open = function() return nil, "disk gone" end },
		{ name = "raises", open = function() error("disk gone", 0) end },
	}) do
		helpers.it("reports the file and the reason when SQLite " .. case.name, function()
			Writer.run({ database = case.open }, function(writer, world)
				helpers.assert_eq(writer.open_db(), false)
				assert_one_error(world, world.path, "disk gone")
			end)
		end)
	end

	for _, case in ipairs({
		{ refuse = "PRAGMA journal_mode", phase = "journal mode" },
		{ refuse = "PRAGMA synchronous", phase = "synchronous mode" },
		{ refuse = "PRAGMA encoding", phase = "encoding" },
	}) do
		helpers.it("opens nothing and names the " .. case.phase .. " SQLite refused", function()
			Writer.run({ refuse = { case.refuse } }, function(writer, world)
				helpers.assert_eq(writer.open_db(), false)
				assert_one_error(world, "SQLite startup failed: SQLite startup " .. case.phase .. " failed: refused")
			end)
		end)
	end

	helpers.it("names the counter it could not seed", function()
		Writer.run({ configure = function(db)
			local exec = db.exec
			function db:exec(sql)
				if sql:find("today_log_offset", 1, true) then return 1 end
				return exec(self, sql)
			end
		end }, function(writer, world)
			helpers.assert_eq(writer.open_db(), false)
			assert_one_error(world, "meta seed today_log_offset failed")
		end)
	end)

	for _, case in ipairs({
		{ refuse = "BEGIN IMMEDIATE", part = "UTC offset column",
			rows = { ["pragma_table_info(m.name)"] = { { name = "events_typing" } } } },
		{ refuse = "CREATE TRIGGER", part = "metrics purge triggers", triggers = true },
		{ refuse = "ALTER TABLE events_llm", part = "events_llm.prompt_tokens: refused" },
	}) do
		helpers.it("opens nothing and reports " .. case.part, function()
			Writer.run({ rows = case.rows, refuse = { case.refuse } }, function(writer, world)
				local function open() helpers.assert_eq(writer.open_db(), false) end
				if case.triggers then
					with_schema_file("purge_schema.sql", function()
						return { read = function() return "CREATE TRIGGER t;" end, close = function() return true end }
					end, open)
				else
					open()
				end
				assert_one_error(world, case.part)
			end)
		end)
	end
end)

helpers.describe("writer schema files", function()
	for _, case in ipairs({
		{ file = "media_schema.sql", label = "semantic media schema" },
		{ file = "purge_schema.sql", label = "metrics purge schema" },
		{ file = "schema.sql", label = "schema.sql" },
	}) do
		for _, raised in ipairs({ false, true }) do
			helpers.it("reports " .. case.file .. (raised and " raising" or " refused") .. " once", function()
				Writer.run({}, function(writer, world)
					with_schema_file(case.file, function()
						if raised then error("no access", 0) end
						return nil, "no access"
					end, function() helpers.assert_eq(writer.open_db(), false) end)
					assert_one_error(world, case.label, "no access")
				end)
			end)
		end
	end

	helpers.it("reports a late index it cannot build from an unreadable schema, once", function()
		local rows = { ["name='meta'"] = { { name = "meta" } }, ["key='schema_version'"] = { {} } }
		Writer.run({ rows = rows }, function(writer, world)
			with_schema_file("schema.sql", function() return nil, "no access" end, function()
				helpers.assert_eq(writer.open_db(), false)
			end)
			assert_one_error(world, "no access")
		end)
	end)

	helpers.it("opens nothing and names a late index SQLite refuses", function()
		Writer.run({ rows = { ["name='meta'"] = { { name = "meta" } }, ["key='schema_version'"] = { {} } },
			refuse = { "CREATE INDEX" } }, function(writer, world)
			helpers.assert_eq(writer.open_db(), false)
			assert_one_error(world, "idx_events_typing_device_ts_id", "refused")
		end)
	end)

	helpers.it("reports a fresh schema SQLite refuses", function()
		Writer.run({ rows = {}, refuse = { "CREATE TABLE t" } }, function(writer, world)
			with_schema_file("schema.sql", function()
				return { read = function() return "CREATE TABLE t (a);" end, close = function() return true end }
			end, function() helpers.assert_eq(writer.open_db(), false) end)
			assert_one_error(world, "Schema apply failed: refused")
		end)
	end)
end)

--- Makes the database refuse its next close while staying open.
local function refuse_one_close(db)
	local close = db.close
	function db:close()
		self.close = close
		return 1
	end
end

helpers.describe("writer database it could not close", function()
	helpers.it("accepts a close answered with true", function()
		Writer.run({ configure = function(db)
			function db:close() self.open = false; return true end
		end }, function(writer)
			helpers.assert_eq(writer.open_db(), true)
			helpers.assert_eq(writer.close_db(), true)
		end)
	end)

	for _, name in ipairs({ "quarantine", "lease release" }) do
		helpers.it("keeps it for a later close after a refused " .. name, function()
			Writer.run({}, function(writer)
				helpers.assert_eq(writer.open_db(), true)
				local db = writer.get_db()
				refuse_one_close(db)
				if name == "lease release" then
					helpers.assert_eq(writer.acquire_backup_source(db), true)
					writer.quarantine_db(db)
					helpers.assert_eq(writer.release_backup_source(db), true)
				else
					helpers.assert_eq(writer.quarantine_db(db), false)
				end
				helpers.assert_eq(writer.close_db(), true)
				helpers.assert_eq(db.open, false, "the retry really closed it")
			end)
		end)
	end

	helpers.it("never reports a close while a schema file is still held", function()
		Writer.run({ configure = refuse_one_close }, function(writer, world)
			with_schema_file("media_schema.sql", function()
				return { read = function() return "x" end, close = function() return false end }
			end, function() helpers.assert_eq(writer.open_db(), false) end)
			helpers.assert_eq(writer.close_db(), false)
			helpers.assert_eq(world.opened[1].open, false)
		end)
	end)
end)
