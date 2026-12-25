--- tests/unit/metrics/engine/journal/test_sqlite_writer_startup_answers.lua

--- ==============================================================================
--- MODULE: SQLite Writer Startup and Row Answers
--- DESCRIPTION:
--- What the writer answers and logs when a startup step is refused, how it lets
--- a quarantined database go, and what it puts in a row when a value cannot be
--- stored as it is.
--- ==============================================================================

local helpers = require("tests.helpers")
local Writer = require("tests.support.metrics.writer_fixture")

local lines = Writer.lines

--- Opens with schema.sql replaced by `body`, or refused when it is nil.
local function open_with_schema(writer, body)
	local real = io.open
	io.open = function(path, ...)
		if tostring(path):sub(-#"/schema.sql") ~= "/schema.sql" then return real(path, ...) end
		return { read = function() return body end, close = function() return true end }
	end
	local opened = writer.open_db()
	io.open = real
	return opened
end

helpers.describe("writer startup", function()
	helpers.it("starts a fresh cache with no error, first event 1 and an empty context", function()
		Writer.run({}, function(writer, world)
			helpers.assert_eq(writer.open_db(), true)
			helpers.assert_eq(lines(world, "error"), {})
			helpers.assert_eq(writer.get_next_event_id(), 1)
			local context
			for _, sql in ipairs(world.sql) do
				context = context or sql:match("'ngram_ctx_json',%s*'([^']*)'")
			end
			helpers.assert_eq(context, "{}")
		end)
	end)

	for _, case in ipairs({ { rollback = "rolls back", refuse = { "BEGIN;" }, errors = 1 },
		{ rollback = "cannot roll back", refuse = { "BEGIN;", "ROLLBACK;" }, errors = 2 } }) do
		helpers.it("opens nothing when the media schema is refused and it " .. case.rollback, function()
			Writer.run({ refuse = case.refuse }, function(writer, world)
				helpers.assert_eq(writer.open_db(), false)
				helpers.assert_nil(writer.get_db())
				helpers.assert_eq(#lines(world, "error"), case.errors)
			end)
		end)
	end

	helpers.it("opens nothing when the fresh cache refuses its schema", function()
		Writer.run({ refuse = { "CREATE TABLE t" } }, function(writer)
			helpers.assert_eq(open_with_schema(writer, "CREATE TABLE t (a);"), false)
			helpers.assert_nil(writer.get_db())
		end)
	end)

	for _, schema in ipairs({ "media_schema.sql", "purge_schema.sql" }) do
		helpers.it("opens nothing without " .. schema, function()
			Writer.run({}, function(writer)
				local real = io.open
				io.open = function(path, ...)
					if tostring(path):sub(-#schema - 1) == "/" .. schema then return nil, "refused" end
					return real(path, ...)
				end
				local opened = writer.open_db()
				io.open = real
				helpers.assert_eq(opened, false)
				helpers.assert_nil(writer.get_db())
			end)
		end)
	end

	helpers.it("adds a missing offset column inside one transaction", function()
		local Offset = require("metrics.engine.utc_offset_column")
		Writer.run({ rows = { [Offset.missing_query()] = { { name = "events_typing" } } } }, function(writer)
			helpers.assert_eq(writer.open_db(), true)
		end)
	end)

	helpers.it("names a late index the schema no longer declares", function()
		Writer.run({ rows = { ["name='meta'"] = { { name = "meta" } }, ["key='schema_version'"] = { {} } } },
			function(writer, world)
				local opened = open_with_schema(writer, "CREATE TABLE t (a);")
				helpers.assert_eq(opened, false)
				local errors = lines(world, "error")
				helpers.assert_eq(#errors, 1)
				helpers.assert_true(errors[1]:find("idx_events_typing_device_ts_id", 1, true) ~= nil)
			end)
	end)
end)

helpers.describe("writer quarantine", function()
	for _, leased in ipairs({ false, true }) do
		helpers.it("can open again once the set-aside database has closed"
			.. (leased and " after its backup" or ""), function()
			Writer.run({}, function(writer, world)
				helpers.assert_eq(writer.open_db(), true)
				local db = writer.get_db()
				if leased then helpers.assert_eq(writer.acquire_backup_source(db), true) end
				writer.quarantine_db(db)
				if leased then helpers.assert_eq(writer.release_backup_source(db), true) end
				helpers.assert_eq(db.open, false)
				helpers.assert_eq(writer.open_db(), true)
				helpers.assert_eq(#world.opened, 2)
				helpers.assert_eq(writer.close_db(), true)
			end)
		end)
	end
end)

--- One event of each builder, stamped on the same day.
local function events()
	local list = {}
	for _, kind in ipairs({ "typing", "app_switch", "window_switch", "shortcut", "system_event",
		"roi_snapshot", "clipboard_copy", "hotstring", "llm_accepted", "session_start" }) do
		list[#list + 1] = { type = kind, timestamp = "2026-03-04 10:00:00.250", action = "wake" }
	end
	return list
end

helpers.describe("writer rows", function()
	helpers.it("files every kind of event under its calendar day alone", function()
		Writer.run({}, function(writer)
			for _, entry in ipairs(events()) do
				local sql = writer.build_inserts(entry)[1]
				helpers.assert_true(sql:find("'2026-03-04'", 1, true) ~= nil, entry.type .. ": " .. sql)
			end
		end)
	end)

	helpers.it("warns about an event kind it has no row for", function()
		Writer.run({}, function(writer, world)
			helpers.assert_eq(writer.build_inserts({ type = "unheard_of", timestamp = "2026-03-04 10:00:00" }), {})
			local warned = lines(world, "warn")
			helpers.assert_eq(#warned, 1)
			helpers.assert_true(warned[1]:find("unheard_of", 1, true) ~= nil)
		end)
	end)

	helpers.it("stores no typed text under an identifier too large to seal it", function()
		Writer.run({}, function(writer)
			writer.set_next_event_id(2 ^ 60)
			helpers.assert_eq(writer.build_inserts({ type = "typing", timestamp = "2026-03-04 10:00:00",
				text = "private" }), {})
		end)
	end)

	helpers.it("refuses a row whose source data encodes to nothing", function()
		Writer.run({}, function(writer)
			local encode = hs.json.encode
			hs.json.encode = function() return "" end
			local ok = pcall(writer.build_inserts, { type = "system_event", action = "wake",
				timestamp = "2026-03-04 10:00:00" })
			hs.json.encode = encode
			helpers.assert_eq(ok, false)
		end)
	end)
end)

helpers.describe("writer maintenance answers", function()
	helpers.it("says a start with incomplete inputs leaves it unusable", function()
		Writer.run({ deps = false }, function(writer, world)
			writer.init({ paths = {} })
			helpers.assert_eq(#lines(world, "error"), 1)
			helpers.assert_eq(writer.open_db(), false)
		end)
	end)

	helpers.it("counts nothing when the count query returns no row", function()
		Writer.run({}, function(writer)
			helpers.assert_eq(writer.open_db(), true)
			helpers.assert_eq(writer.count_sealed_rows(Writer.DEVICE, "events_typing"), 0)
		end)
	end)

	helpers.it("rewrites event fields in the cache itself when no other file is named", function()
		Writer.run({ rows = { ["FROM events_system"] = { { position = 1, metadata_json = "old" } } } },
			function(writer, world)
				helpers.assert_eq(writer.open_db(), true)
				helpers.assert_eq(writer.replace_event_metadata("wake", function() return "new" end, {}), 1)
				helpers.assert_eq(#world.opened, 1)
				helpers.assert_eq(world.opened[1].open, true)
			end)
	end)
end)
