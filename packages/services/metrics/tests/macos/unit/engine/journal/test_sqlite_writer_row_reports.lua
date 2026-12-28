--- tests/unit/metrics/engine/journal/test_sqlite_writer_row_reports.lua

--- ==============================================================================
--- MODULE: Writer Row and Migration Report Tests
--- DESCRIPTION:
--- The values a row keeps when an entry leaves fields out, what an encoding
--- failure names, and what each refused migration step reports.
--- ==============================================================================

local helpers = require("tests.helpers")
local Disk = require("tests.support.metrics.writer_disk_fixture")
local Writer = require("tests.support.metrics.writer_fixture")

local lines = Writer.lines
local STAMP = "2026-03-04 10:00:00.250"
local UPDATES = { { id = 3, assignments = { { name = "text", value = "v" } } } }

--- Builds the entries and returns the rows they leave in one table.
local function stored(table_name, entries, body)
	Disk.run({}, function(writer, world)
		helpers.assert_eq(writer.open_db(), true)
		for _, entry in ipairs(entries) do
			entry.timestamp = STAMP
			for _, statement in ipairs(writer.build_inserts(entry)) do Disk.sql(world.path, statement) end
		end
		body(Disk.rows(world.path, "SELECT * FROM " .. table_name .. " ORDER BY id"))
	end)
end

helpers.describe("rows of entries that leave fields out", function()
	helpers.it("files an unnamed window change under Unknown, lasting nothing", function()
		stored("events_window_switch", { { type = "window_switch" } }, function(rows)
			helpers.assert_eq({ rows[1].app, rows[1].duration_ms }, { "Unknown", 0 })
		end)
	end)

	helpers.it("keeps a replacement's application, and empty texts when none are given", function()
		stored("events_hotstring", { { type = "hotstring", app = "Editor" }, { type = "hotstring" } },
			function(rows)
				helpers.assert_eq({ rows[1].app, rows[2].app }, { "Editor", "Unknown" })
				helpers.assert_eq({ rows[2].trigger, rows[2].replacement }, { "", "" })
			end)
	end)

	helpers.it("files an unnamed assistant event under Unknown", function()
		stored("events_llm", { { type = "llm_accepted" } }, function(rows)
			helpers.assert_eq(rows[1].app, "Unknown")
		end)
	end)

	helpers.it("dates a window event with its calendar day", function()
		stored("events_window_topo", { { type = "window_resize" } }, function(rows)
			helpers.assert_eq(rows[1].date, "2026-03-04")
		end)
	end)
end)

helpers.describe("an entry whose details cannot be encoded", function()
	for _, case in ipairs({
		{ entry = { type = "typing", events = {} }, names = "typing event" },
		{ entry = { type = "roi_snapshot" }, names = "trigger ROI event" },
		{ entry = { type = "screen_recording_start" }, names = "events.av event" },
		{ entry = { type = "llm_accepted", predictions = {} }, names = "LLM predictions" },
		{ entry = { type = "llm_accepted", all_predictions = {} }, names = "LLM all predictions" },
	}) do
		helpers.it("is refused naming the " .. case.names, function()
			Writer.run({}, function(writer)
				local encode = hs.json.encode
				hs.json.encode = function() return nil end
				case.entry.timestamp = STAMP
				local ok, failure = pcall(writer.build_inserts, case.entry)
				hs.json.encode = encode
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(failure):find(case.names .. " JSON encoding failed", 1, true) ~= nil,
					tostring(failure))
			end)
		end)
	end

	helpers.it("says a clear row was refused because the sealed mark stayed", function()
		Writer.run({ rows = { ["ledger_vault_id"] = { { value = "vault-1" } } } }, function(writer, world)
			helpers.assert_eq(writer.open_db(), true)
			world.refuse[1] = "INSERT"
			local ok, failure = pcall(writer.build_inserts, { type = "typing", timestamp = STAMP })
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find("kept the mark of a sealed ledger", 1, true) ~= nil,
				tostring(failure))
		end)
	end)
end)

helpers.describe("writer migration reports", function()
	--- Opens a writer that refuses statements starting with `refused`.
	local function migrating(refused, body)
		Writer.run({}, function(writer, world)
			helpers.assert_eq(writer.open_db(), true)
			world.refuse[1] = refused
			body(writer, world)
		end)
	end

	for _, case in ipairs({
		{ refuse = "BEGIN", level = "error", part = "Cannot open the migration transaction" },
		{ refuse = "UPDATE", level = "error", part = "Migration batch failed" },
		{ refuse = "COMMIT", level = "error", part = "Cannot commit the migration batch" },
		{ refuse = "PRAGMA secure_delete", level = "warn", part = "cannot overwrite replaced text" },
	}) do
		helpers.it("reports only the step refused: " .. case.part, function()
			migrating(case.refuse, function(writer, world)
				writer.apply_sealed_updates(Writer.DEVICE, UPDATES, "events_typing")
				local said = {}
				for _, line in ipairs(world.logs) do
					if line.level == "warn" or line.level == "error" then said[#said + 1] = line end
				end
				helpers.assert_eq(#said, 1)
				helpers.assert_eq(said[1].level, case.level)
				helpers.assert_true(said[1].text:find(case.part, 1, true) ~= nil, said[1].text)
				helpers.assert_true(said[1].text:find("refused", 1, true) ~= nil, said[1].text)
			end)
		end)
	end

	helpers.it("says nothing when the batch is written", function()
		migrating(nil, function(writer, world)
			helpers.assert_eq(writer.apply_sealed_updates(Writer.DEVICE, UPDATES, "events_typing"), true)
			helpers.assert_eq({ lines(world, "warn"), lines(world, "error") }, { {}, {} })
		end)
	end)

	helpers.it("names the row that left no statement", function()
		migrating(nil, function(writer, world)
			writer.apply_sealed_updates(Writer.DEVICE, { { id = 41, assignments = {} } }, "events_typing")
			helpers.assert_true(lines(world, "error")[1]:find("row 41", 1, true) ~= nil)
		end)
	end)

	helpers.it("reports formatted text it could not clear", function()
		migrating("UPDATE", function(writer, world)
			helpers.assert_eq(writer.clear_rich_text(Writer.DEVICE), false)
			helpers.assert_true(lines(world, "error")[1]:find("formatted typed text: refused", 1, true) ~= nil)
		end)
	end)

end)

helpers.describe("writer answers to values it cannot use as they are", function()
	helpers.it("counts nothing for a count that is not a number", function()
		Writer.run({ rows = { ["COUNT(*)"] = { {} } } }, function(writer)
			helpers.assert_eq(writer.open_db(), true)
			helpers.assert_eq(writer.count_sealed_rows(Writer.DEVICE, "events_typing"), 0)
		end)
	end)

	helpers.it("reads nothing under an empty key, even over a row stored with one", function()
		Writer.run({ rows = { ["FROM meta"] = { { value = "1" } } } }, function(writer)
			helpers.assert_eq(writer.open_db(), true)
			helpers.assert_nil(writer.get_meta(""))
			helpers.assert_eq(writer.get_meta("mutated"), "1")
		end)
	end)

	helpers.it("answers nothing for another file SQLite cannot open", function()
		local opens = 0
		local function database()
			opens = opens + 1
			return nil, "unreadable"
		end
		Writer.run({ database = database }, function(writer)
			local ok, changed = pcall(writer.replace_event_metadata, "wake", function() return "n" end,
				{ path = "/virtual/copy" })
			helpers.assert_eq({ ok, changed, opens }, { true, nil, 1 })
		end)
	end)

	helpers.it("accepts an event counter SQLite hands back as a number", function()
		Writer.run({ rows = { ["'next_event_id'"] = { { value = 5 } } } }, function(writer)
			helpers.assert_eq(writer.open_db(), true)
			helpers.assert_eq(writer.get_next_event_id(), 5)
		end)
	end)
end)
