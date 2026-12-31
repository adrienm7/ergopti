--- tests/unit/metrics/engine/storage/sqlite/test_sqlite_writer_media.lua

--- ==============================================================================
--- MODULE: Media Keys In The Store, And A Write Nobody Saw End
--- DESCRIPTION:
--- Media presses and releases with their derived rows on a real database, and
--- what the writer does when it cannot tell whether a media batch or a backup
--- ran: a media batch of unknown outcome is never written a second time, so the
--- store stays closed until the daemon restarts.
--- ==============================================================================

local helpers = require("tests.helpers")
local Store = require("tests.support.metrics.engine.storage.real_store")

local DEVICE = Store.DEVICE
local TS = "2026-10-15 10:00:00.000"

local function media(action, extra)
	local event = { action = action, media_id = "media.play_pause", timestamp = TS, capture = "linux_evdev",
		device = "1", app = "kate" }
	for key, value in pairs(extra or {}) do event[key] = value end
	return event
end

local function batch()
	return { media("physical_media_press"), media("physical_media_release", { hold_ms = 200 }),
		media("physical_media_press"), media("physical_media_release", { hold_ms = 201 }) }
end

local function projections(db)
	return Store.value(db, "SELECT c FROM ngram_media_keys;") .. " | " .. Store.value(db,
		"SELECT sum_ms || ' ' || count || ' ' || max_ms || ' ' || tap_count || ' ' || hold_count FROM agg_app_day_media_hold;")
end

local function raw_count(db)
	return Store.value(db, "SELECT count(*) FROM events_system;")
end

helpers.describe("metrics writer: media keys", function()
	Store.it_each_mode("stores the raw events and their presses, holds and taps", function(mode)
		Store.with({ mode = mode }, function(writer, db)
			local revision = writer.get_revision()
			local events = batch()
			helpers.assert_eq(writer.insert_media_events(DEVICE, events, 200), true)
			helpers.assert_eq(events, batch(), "the caller's events stay as they were")
			helpers.assert_eq(raw_count(db), "4")
			helpers.assert_eq(Store.value(db, "SELECT group_concat(id) FROM events_system;"), "1,2,3,4")
			helpers.assert_eq(projections(db), "2 | 401 2 201 1 1")
			helpers.assert_eq(writer.get_revision(), revision + 1)
		end)
	end)

	helpers.it("rebuilds one device's media rows from its raw events", function()
		Store.with({ mode = "process" }, function(writer, db)
			assert(writer.insert_media_events(DEVICE, batch(), 200))
			assert(writer.insert_media_events("other", { media("physical_media_press") }, 200))
			Store.sql(db, "UPDATE ngram_media_keys SET c = 99;")
			local revision = writer.get_revision()
			helpers.assert_eq(writer.rebuild_media(DEVICE, 500), true)
			helpers.assert_eq(Store.value(db, "SELECT c FROM ngram_media_keys WHERE device_id='" .. DEVICE .. "';"), "2")
			helpers.assert_eq(Store.value(db, "SELECT c FROM ngram_media_keys WHERE device_id='other';"), "99")
			helpers.assert_eq(Store.value(db, "SELECT tap_count || '/' || hold_count FROM agg_app_day_media_hold;"), "2/0")
			helpers.assert_eq(writer.get_revision(), revision + 1)
			local lines = Store.logged(function()
				helpers.assert_eq(writer.rebuild_media(DEVICE, -1), false)
				helpers.assert_eq(writer.rebuild_media(DEVICE, "200"), false)
			end)
			helpers.assert_eq(Store.count(lines, "error", ""), 0, "a refused threshold reaches no SQL")
		end)
	end)

	local REFUSED = {
		{ "no event", {} },
		{ "not a list", "events" },
		{ "a hole", { [1] = media("physical_media_press"), [3] = media("physical_media_press") } },
		{ "a named entry", { media("physical_media_press"), extra = media("physical_media_press") } },
		{ "a fractional index", { media("physical_media_press"), [1.5] = media("physical_media_press") } },
		{ "an entry that is no event", { media("physical_media_press"), "event" } },
		{ "an unknown action", { media("physical_media_tap") } },
		{ "an unknown key", { media("physical_media_press", { media_id = "media.stop" }) } },
		{ "a release without its duration", { media("physical_media_release") } },
		{ "a fabricated key code", { media("physical_media_press", { keycode = 1 }) } },
		{ "a fabricated scan code", { media("physical_media_press", { scancode = 1 }) } },
	}
	for _, case in ipairs(REFUSED) do
		helpers.it("refuses a batch holding " .. case[1] .. " without taking an id", function()
			Store.with({ mode = "process" }, function(writer, db)
				local answer
				local lines = Store.logged(function() answer = writer.insert_media_events(DEVICE, case[2], 200) end)
				helpers.assert_eq(answer, false)
				helpers.assert_eq(raw_count(db), "0")
				helpers.assert_eq(Store.value(db, "SELECT count(*) FROM meta WHERE key='linux_next_event_id';"), "0")
				helpers.assert_eq(Store.count(lines, "error", "Semantic media input admission refused"), 1)
			end)
		end)
	end

	Store.it_each_mode("answers false and stores nothing while the store refuses the batch", function(mode)
		Store.with({ mode = mode }, function(writer, db)
			Store.sql(db, "CREATE TRIGGER refuse BEFORE INSERT ON ngram_media_keys BEGIN SELECT RAISE(ABORT,'no'); END;")
			helpers.assert_eq(writer.insert_media_events(DEVICE, batch(), 200), false)
			helpers.assert_eq(raw_count(db), "0")
			helpers.assert_eq(writer.media_available(), true, "a refusal SQLite reported is no doubt about the outcome")
			Store.sql(db, "DROP TRIGGER refuse;")
			helpers.assert_eq(writer.insert_media_events(DEVICE, batch(), 200), true)
			Store.sql(db, "CREATE TRIGGER refuse_id BEFORE UPDATE ON meta WHEN NEW.key='linux_next_event_id' "
				.. "BEGIN SELECT RAISE(ABORT,'no'); END;")
			helpers.assert_eq(writer.insert_media_events(DEVICE, batch(), 200), false)
			helpers.assert_eq(raw_count(db), "4")
		end)
	end)
end)

--- Runs a body while one method of the persistent child answers `answer` for
--- the scripts that hold `needle`.
local function with_child_answer(needle, answer, body)
	local child = require("metrics.engine.journal.sqlite_child")
	local run = child.run
	child.run = function(program, path, script, deadline)
		if script:find(needle, 1, true) then return answer end
		return run(program, path, script, deadline)
	end
	local ok, reason = xpcall(body, debug.traceback)
	child.run = run
	if not ok then error(reason, 0) end
end

--- A pipe for the command holding `needle` whose read or close fails.
local function with_pipe_fault(needle, fault, body)
	local popen = io.popen
	io.popen = function(command, mode)
		local pipe = popen(command, mode)
		if not command:find(needle, 1, true) then return pipe end
		return {
			read = function(_, format)
				if fault == "read raises" then error("read refused") end
				if fault == "read answers nothing" then return nil end
				local output = pipe:read(format)
				if fault == "no receipt" then return (output:gsub("[%u_]+EXIT_STATUS=%d+\n$", "")) end
				if fault == "a broken receipt" then return (output:gsub("%d+\n$", "999\n")) end
				if fault == "a message before success" then return "Runtime warning\n" .. output end
				return output
			end,
			close = function()
				pipe:close()
				if fault == "close raises" then error("close refused") end
				if fault == "close fails" then return nil, "close refused" end
				return true
			end,
		}
	end
	local ok, reason = xpcall(body, debug.traceback)
	io.popen = popen
	if not ok then error(reason, 0) end
end

--- The store is closed for good: no write, no close, no other open.
local function assert_owed(writer, db)
	helpers.assert_eq(writer.is_available(), false)
	helpers.assert_eq(writer.media_available(), false)
	helpers.assert_eq(writer.insert_media_events(DEVICE, batch(), 200), false)
	local lines = Store.logged(function()
		helpers.assert_eq(writer.close_db(), false)
		helpers.assert_eq({ writer.open_db(db) }, { false, "store_refused" })
	end)
	helpers.assert_eq(Store.count(lines, "error", "terminal cleanup remains unresolved"), 1)
	helpers.assert_eq(Store.count(lines, "error", "Cannot reopen SQLite"), 1)
end

--- A batch whose pipe could not be observed says that the events are unresolved.
local function assert_unresolved_logged(lines)
	helpers.assert_eq(Store.count(lines, "error", "exact owner and pending events remain unresolved"), 1)
end

helpers.describe("metrics writer: a media batch nobody saw end", function()
	for _, fault in ipairs({ "read raises", "read answers nothing", "close raises", "close fails", "no receipt",
		"a broken receipt", "a message before success" }) do
		helpers.it("keeps the store closed after " .. fault, function()
			Store.with({ mode = "process" }, function(writer, db)
				local answer
				local lines = Store.logged(function()
					with_pipe_fault("INSERT INTO events_system", fault, function()
						answer = writer.insert_media_events(DEVICE, batch(), 200)
					end)
				end)
				helpers.assert_eq(answer, false)
				-- A receipt that was read and is wrong is reported as the write's own refusal.
				if fault:find("^read ") or fault:find("^close ") then assert_unresolved_logged(lines) end
				assert_owed(writer, db)
				helpers.assert_eq(raw_count(db), "4", "it did run: writing it again would count it twice")
			end)
		end)
	end

	if rawget(_G, "jit") then
		local ANSWERS = {
			{ "the child was killed before answering", { status = "lost", detail = "deadline" } },
			{ "the child printed a message", { status = "ok", output = "", stderr = "Runtime warning\n" } },
			{ "the child printed a result", { status = "ok", output = "1\n", stderr = "" } },
		}
		for _, case in ipairs(ANSWERS) do
			helpers.it("keeps the store closed when " .. case[1], function()
				Store.with({ mode = "child" }, function(writer, db)
					local answer
					local lines = Store.logged(function()
						with_child_answer("INSERT INTO events_system", case[2], function()
							answer = writer.insert_media_events(DEVICE, batch(), 200)
						end)
					end)
					helpers.assert_eq(answer, false)
					if case[2].status == "lost" then assert_unresolved_logged(lines) end
					assert_owed(writer, db)
				end)
			end)
		end

		helpers.it("keeps the store open after an ordinary write of unknown outcome", function()
			Store.with({ mode = "child" }, function(writer)
				local lines = Store.logged(function()
					with_child_answer("'probe'", { status = "lost", detail = "deadline" }, function()
						helpers.assert_eq(writer.set_meta("probe", "1"), false)
					end)
					with_child_answer("'probe'", { status = "ok", output = "", stderr = "database is locked\n" }, function()
						helpers.assert_eq(writer.set_meta("probe", "1"), false)
					end)
					with_child_answer("'probe'", { status = "unavailable" }, function()
						helpers.assert_eq(writer.set_meta("probe", "1"), false)
					end)
					with_child_answer("'probe'", { status = "refused", stderr = "", exit_code = 3 }, function()
						helpers.assert_eq(writer.set_meta("probe", "1"), false)
					end)
					with_child_answer("'probe'", { status = "refused", stderr = "", exit_code = 3 }, function()
						helpers.assert_nil(writer.query_rows("SELECT 'probe';"))
					end)
					with_child_answer("'probe'", { status = "lost", detail = "deadline" }, function()
						helpers.assert_nil(writer.query_rows("SELECT 'probe';"))
					end)
				end)
				helpers.assert_eq(Store.count(lines, "error", "SQLite write refused: "
					.. require("diagnostics._generated.adapter_errors").SQLITE_EXIT_RECEIPT_MISSING), 1)
				helpers.assert_eq(Store.count(lines, "error", "SQLite error: database is locked"), 1)
				helpers.assert_eq(Store.count(lines, "error", "Cannot spawn the sqlite3 CLI"), 1)
				helpers.assert_eq(Store.count(lines, "error", "exited with status 3"), 1)
				helpers.assert_eq(Store.count(lines, "warn", "SQLite read refused: SQLite CLI exited with status 3"), 1)
				helpers.assert_eq(Store.count(lines, "warn", "could not be completely read and closed"), 1)
				helpers.assert_eq(writer.is_available(), true)
				helpers.assert_eq(writer.set_meta("probe", "2"), true)
			end)
		end)
	end
end)

helpers.describe("metrics writer: a media rebuild nobody saw end", function()
	helpers.it("treats the media schema of an open like a media batch", function()
		Store.with({ open = false }, function(writer, db)
			with_pipe_fault("CREATE TABLE IF NOT EXISTS ngram_media_keys", "close fails", function()
				helpers.assert_eq({ writer.open_db(db) }, { false, "store_refused" })
			end)
			helpers.assert_eq({ writer.open_db(db) }, { false, "store_refused" })
		end)
	end)

	helpers.it("keeps the store closed", function()
		Store.with({ mode = "process" }, function(writer, db)
			assert(writer.insert_media_events(DEVICE, batch(), 200))
			with_pipe_fault("media_rebuild_admission", "close fails", function()
				helpers.assert_eq(writer.rebuild_media(DEVICE, 200), false)
			end)
			assert_owed(writer, db)
		end)
	end)
end)

helpers.describe("metrics writer: a backup nobody saw end", function()
	local function seed(writer)
		assert(writer.upsert_ngrams(DEVICE, "2026-10-15", "a", { ["["] = 3 }))
	end
	local function assert_not_migrated(writer, db)
		helpers.assert_eq(Store.value(db, "SELECT token FROM ngram_chars;"), "[")
		helpers.assert_eq(writer.is_available(), true)
		helpers.assert_eq(writer.ensure_token_encoding(), true)
		helpers.assert_eq(Store.value(db, "SELECT token FROM ngram_chars;"), "[[")
	end

	for _, fault in ipairs({ "read raises", "read answers nothing", "close raises", "close fails", "no receipt" }) do
		helpers.it("migrates no key after " .. fault, function()
			Store.with({ mode = "process" }, function(writer, db)
				seed(writer)
				local answer
				local lines = Store.logged(function()
					with_pipe_fault("VACUUM INTO", fault, function() answer = writer.ensure_token_encoding() end)
				end)
				helpers.assert_eq(answer, false)
				helpers.assert_eq(Store.count(lines, "error", "Cannot back the metrics store up"), 1)
				if fault ~= "no receipt" then
					helpers.assert_eq(Store.count(lines, "error", "backup process was not completely observed"), 1)
				end
				assert_not_migrated(writer, db)
			end)
		end)
	end

	if rawget(_G, "jit") then
		helpers.it("migrates no key when the child was killed during the backup", function()
			Store.with({ mode = "child" }, function(writer, db)
				seed(writer)
				local answer
				local lines = Store.logged(function()
					with_child_answer("VACUUM INTO", { status = "lost", detail = "deadline" }, function()
						answer = writer.ensure_token_encoding()
					end)
				end)
				helpers.assert_eq(answer, false)
				helpers.assert_eq(Store.count(lines, "error", "backup process was not completely observed"), 1)
				assert_not_migrated(writer, db)
			end)
		end)
	end
end)
