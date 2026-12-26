--- tests/unit/metrics/engine/storage/test_sqlite_writer_refused_writes.lua

--- ==============================================================================
--- MODULE: A Write The Store Refuses
--- DESCRIPTION:
--- What the metrics writer answers, and what is left in the database, when
--- SQLite will not take a write: another process holds the lock, the disk is
--- full, a constraint aborts a row of a batch, the file is damaged or cannot be
--- written. A refusal must be reported as one, store nothing at all, keep the
--- typed text out of the log, and leave the writer usable once the cause goes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Store = require("tests.support.metrics.engine.storage.real_store")

local DEVICE = Store.DEVICE
local SECRET = "typed-secret-51c2"
local DAY = "2026-10-15"
local TS = DAY .. " 10:00:00.000"

--- One batch of each raw family: the writer method, its table and two events.
local function families()
	local function pair(fields)
		local first, second = { ts = TS, date = DAY, app = "kate" }, { ts = TS, date = DAY, app = "kate" }
		for key, value in pairs(fields) do first[key], second[key] = value, value end
		return { first, second }
	end
	return {
		{ "insert_typing_events", "events_typing", pair({ text = SECRET, events_json = "[]" }) },
		{ "insert_hotstring_events", "events_hotstring", pair({ trigger = SECRET, replacement = SECRET }) },
		{ "insert_llm_events", "events_llm", pair({ kind = "suggested", context = SECRET }) },
		{ "insert_shortcut_events", "events_shortcut", pair({ key = "ctrl+s" }) },
		{ "insert_app_switch_events", "events_app_switch", pair({ prev_app = "a", next_app = "b", duration_ms = 4 }) },
		{ "insert_window_switch_events", "events_window_switch",
			pair({ prev_title = SECRET, next_title = SECRET, duration_ms = 4 }) },
		{ "insert_session_events", "events_session", pair({ kind = "session_start" }) },
		{ "insert_system_events", "events_system", pair({ action = "lock" }) },
		{ "insert_network_events", "events_network", pair({ kind = "wifi_change" }) },
		{ "insert_clipboard_events", "events_clipboard", pair({ kind = "clipboard_copy", meta = { content_type = "text" } }) },
		{ "insert_window_topo_events", "events_window_topo",
			pair({ kind = "monitor_focus_change", meta = { from_monitor = 1, to_monitor = 2 } }) },
		{ "insert_av_events", "events_av", pair({ kind = "screen_recording_start", meta = { exe = "obs" } }) },
	}
end

--- Every one-row upsert: the writer method and its argument after the device.
local function upserts()
	local function row(extra)
		extra.date, extra.app = DAY, "kate"
		return extra
	end
	return {
		{ "upsert_chars_class", "agg_app_day_chars_class", row({ letter = 1 }) },
		{ "upsert_errors", "agg_app_day_errors", row({ bs_total = 1 }) },
		{ "upsert_hourly", "agg_app_day_hourly", row({ hour = "10", c = 1 }) },
		{ "upsert_hourly_min5", "agg_app_day_hourly_min5", row({ slot = "10:05", c = 1 }) },
		{ "upsert_app_bucket", "agg_app_day_buckets", row({ bucket_ms = 5000, time_sum = 1 }) },
		{ "upsert_burst", "agg_app_day_burst", row({ count_total = 1 }) },
		{ "upsert_system_day", "agg_system_day", row({ locked_ms = 1 }) },
		{ "upsert_kc_hold", "agg_app_day_kc_hold", row({ keycode = 30, count = 1, sum_ms = 1 }) },
		{ "upsert_layout", "agg_app_day_layouts", row({ layout = "custom-layout", count = 1 }) },
		{ "upsert_ergo", "agg_app_day_ergo", row({ auto_repeat_count = 1 }) },
		{ "upsert_switch_to", "agg_app_day_switches_to", { date = DAY, app_from = "a", app_to = "b", count = 1 } },
		{ "upsert_session", "agg_app_day_session", row({ count_total = 1 }) },
		{ "upsert_title", "agg_app_day_titles", row({ title = SECRET, c = 1 }) },
	}
end

--- Holds the store's exclusive lock in another sqlite3 until `release` is called.
local function lock(db, dir)
	local marker = dir .. "/locked"
	local holder = assert(io.popen("sqlite3 '" .. db .. "' >/dev/null", "w"))
	assert(holder:write("BEGIN EXCLUSIVE;\n.system touch '" .. marker .. "'\n"))
	assert(holder:flush())
	local uv = require("luv")
	for _ = 1, 500 do
		if uv.fs_stat(marker) then break end
		uv.sleep(10)
	end
	assert(uv.fs_stat(marker), "the holder never took the lock")
	return function()
		holder:write("ROLLBACK;\n")
		holder:close()
		os.remove(marker)
	end
end

local function rows_in(db, table_name)
	return Store.value(db, "SELECT count(*) FROM " .. table_name .. ";")
end

local function assert_no_secret(lines)
	for _, line in ipairs(lines) do
		helpers.assert_true(not line:find(SECRET, 1, true), "a log line carries typed text: " .. line)
	end
end

helpers.describe("metrics writer: a store another process holds", function()
	Store.it_each_mode("answers false for every raw batch and stores none of it", function(mode)
		Store.with({ mode = mode }, function(writer, db, dir)
			local release = lock(db, dir)
			local answers = {}
			local lines = Store.logged(function()
				for _, family in ipairs(families()) do answers[#answers + 1] = writer[family[1]](DEVICE, family[3]) end
			end)
			release()
			helpers.assert_eq(#answers, #families())
			for index, family in ipairs(families()) do
				helpers.assert_eq(answers[index], false, family[1] .. " reported a refused batch as stored")
				helpers.assert_eq(rows_in(db, family[2]), "0", family[2])
			end
			helpers.assert_true(Store.count(lines, "error", "Event ID reservation was not acknowledged") > 0,
				"the refusal is not logged")
			assert_no_secret(lines)
			for _, family in ipairs(families()) do
				helpers.assert_eq(writer[family[1]](DEVICE, family[3]), true, family[1] .. " after the lock is gone")
				helpers.assert_eq(rows_in(db, family[2]), "2", family[2])
			end
		end)
	end)

	Store.it_each_mode("answers false for every upsert and leaves the aggregates untouched", function(mode)
		Store.with({ mode = mode }, function(writer, db, dir)
			local release = lock(db, dir)
			local answers = {}
			local lines = Store.logged(function()
				for _, upsert in ipairs(upserts()) do answers[#answers + 1] = writer[upsert[1]](DEVICE, upsert[3]) end
				helpers.assert_eq(writer.upsert_app_day(DEVICE, DAY, "kate", { chars = 1 }), false)
				helpers.assert_eq(writer.upsert_ngrams(DEVICE, DAY, "kate", { a = 1 }), false)
				helpers.assert_eq(writer.upsert_scancodes(DEVICE, DAY, "kate", { [30] = 1 }), false)
				helpers.assert_eq(writer.upsert_open_walk(DEVICE, "[]"), false)
				helpers.assert_eq(writer.set_meta("probe", SECRET), false)
				helpers.assert_eq(writer.bump_rev(), false)
				helpers.assert_eq(writer.drop_legacy_category_scores(), false)
				helpers.assert_eq(writer.exec_sql("DELETE FROM meta;"), false)
				helpers.assert_eq(writer.register_device(DEVICE, "host", "linux", "6", "sig"), false)
			end)
			release()
			for index, upsert in ipairs(upserts()) do
				helpers.assert_eq(answers[index], false, upsert[1] .. " reported a refused write as stored")
				helpers.assert_eq(rows_in(db, upsert[2]), "0", upsert[2])
			end
			for _, name in ipairs({ "agg_app_day", "ngram_chars", "ngram_scancodes", "devices" }) do
				helpers.assert_eq(rows_in(db, name), "0", name)
			end
			helpers.assert_true(Store.count(lines, "error", "database is locked") > 0, "the cause is named")
			assert_no_secret(lines)
		end)
	end)

end)

helpers.describe("metrics writer: reading a store another process holds", function()
	Store.it_each_mode("answers no value, never an empty one, for every read", function(mode)
		Store.with({ mode = mode }, function(writer, db, dir)
			assert(writer.set_meta("probe", "kept"))
			assert(writer.upsert_open_walk(DEVICE, "[1]"))
			local release = lock(db, dir)
			local lines = Store.logged(function()
				helpers.assert_nil(writer.get_revision())
				helpers.assert_nil(writer.get_meta("probe"))
				helpers.assert_nil(writer.query_rows("SELECT key FROM meta;"))
				local walk, walk_read = writer.read_open_walk(DEVICE)
				helpers.assert_nil(walk)
				helpers.assert_eq(walk_read, false, "an unread record is not an absent one")
				local row, accepted = writer.read_system_day(DEVICE, DAY)
				helpers.assert_nil(row)
				helpers.assert_eq(accepted, false, "an unread day is not an absent one")
				helpers.assert_eq(writer.ensure_token_encoding(), false)
				helpers.assert_eq(writer.ensure_awake_definition(DEVICE, DAY), false)
			end)
			release()
			-- One process per statement discards the reader's diagnostics, so only its status remains.
			local cause = mode == "child" and "database is locked" or "SQLite CLI exited with status"
			helpers.assert_true(Store.count(lines, "warn", "SQLite read refused: " .. cause) > 0,
				"the refused read names its cause")
			helpers.assert_true(Store.count(lines, "error", "Cannot read the n-gram key migration version") == 1)
			helpers.assert_true(Store.count(lines, "error", "Cannot read the awake_ms definition") == 1)
			helpers.assert_eq(writer.get_meta("probe"), "kept")
			helpers.assert_eq({ writer.read_open_walk(DEVICE) }, { "[1]", true })
		end)
	end)
end)

helpers.describe("metrics writer: a call with nothing to write", function()
	Store.it_each_mode("succeeds for an empty key code map even while the store is held", function(mode)
		Store.with({ mode = mode }, function(writer, db, dir)
			local release = lock(db, dir)
			local answer = writer.upsert_scancodes(DEVICE, DAY, "kate", {})
			release()
			helpers.assert_eq(answer, true)
		end)
	end)
end)

helpers.describe("metrics writer: a batch SQLite stops half way", function()
	Store.it_each_mode("keeps no row of a batch whose second row is refused", function(mode)
		Store.with({ mode = mode }, function(writer, db)
			Store.sql(db, "CREATE TRIGGER refuse_second BEFORE INSERT ON events_typing "
				.. "WHEN (SELECT count(*) FROM events_typing) = 1 BEGIN SELECT RAISE(ABORT, 'constraint failed'); END;")
			local lines = Store.logged(function()
				helpers.assert_eq(writer.insert_typing_events(DEVICE, families()[1][3]), false)
			end)
			helpers.assert_eq(rows_in(db, "events_typing"), "0", "the first row of a refused batch stayed")
			helpers.assert_eq(Store.count(lines, "error", "SQLite error: constraint failed"), 1)
			assert_no_secret(lines)
			Store.sql(db, "DROP TRIGGER refuse_second;")
			helpers.assert_eq(writer.insert_typing_events(DEVICE, families()[1][3]), true)
			-- The refused attempt's ids are not given out again.
			helpers.assert_eq(Store.value(db, "SELECT group_concat(id) FROM events_typing;"), "3,4")
		end)
	end)

	Store.it_each_mode("keeps no n-gram of a group whose later token is refused", function(mode)
		Store.with({ mode = mode }, function(writer, db)
			Store.sql(db, "CREATE TRIGGER refuse_second BEFORE INSERT ON ngram_chars "
				.. "WHEN (SELECT count(*) FROM ngram_chars) = 1 BEGIN SELECT RAISE(FAIL, 'constraint failed'); END;")
			helpers.assert_eq(writer.upsert_ngrams(DEVICE, DAY, "kate", { a = 1, b = 1, c = 1 }), false)
			helpers.assert_eq(rows_in(db, "ngram_chars"), "0")
		end)
	end)

	Store.it_each_mode("rolls a registration back when a trigger refuses after the write", function(mode)
		Store.with({ mode = mode }, function(writer, db)
			Store.sql(db, "CREATE TRIGGER refuse_device AFTER INSERT ON devices "
				.. "BEGIN SELECT RAISE(FAIL, 'constraint failed'); END;")
			local lines = Store.logged(function()
				helpers.assert_eq(writer.register_device(DEVICE, "host", "linux", "6", "sig"), false)
			end)
			helpers.assert_eq(rows_in(db, "devices"), "0")
			helpers.assert_eq(Store.count(lines, "debug", "Device registered"), 0, "a refusal reported as done")
		end)
	end)
end)

helpers.describe("metrics writer: a full disk", function()
	if not rawget(_G, "jit") then return end

	-- max_page_count belongs to one connection: only the persistent child keeps
	-- it between statements, and it reports the same SQLITE_FULL a full disk does.
	helpers.it("refuses the batch, names the cause and stores again once there is room", function()
		Store.with({ mode = "child" }, function(writer, db)
			local pages = tonumber(Store.value(db, "PRAGMA page_count;"))
			helpers.assert_true(writer.exec_sql("PRAGMA max_page_count = " .. pages .. ";"))
			local big = { { ts = TS, date = DAY, app = "kate", text = string.rep(SECRET, 4000) } }
			local lines = Store.logged(function()
				helpers.assert_eq(writer.insert_typing_events(DEVICE, big), false)
			end)
			helpers.assert_eq(rows_in(db, "events_typing"), "0")
			helpers.assert_eq(Store.count(lines, "error", "database or disk is full"), 1)
			assert_no_secret(lines)
			-- The refusing child ended with its connection, and with it the limit.
			helpers.assert_eq(writer.insert_typing_events(DEVICE, big), true)
			helpers.assert_eq(rows_in(db, "events_typing"), "1")
		end)
	end)
end)

helpers.describe("metrics writer: a store that is damaged or read only", function()
	Store.it_each_mode("reports a store overwritten behind its back and writes nothing into it", function(mode)
		Store.with({ mode = mode }, function(writer, db)
			local garbage = string.rep("not a database, never was one.\n", 400)
			local file = assert(io.open(db, "wb"))
			assert(file:write(garbage) and file:close())
			local lines = Store.logged(function()
				for _, family in ipairs(families()) do
					helpers.assert_eq(writer[family[1]](DEVICE, family[3]), false, family[1])
				end
				helpers.assert_eq(writer.register_device(DEVICE, "host", "linux", "6", "sig"), false)
				helpers.assert_nil(writer.query_rows("SELECT count(*) FROM meta;"))
				helpers.assert_nil(writer.get_revision())
			end)
			assert_no_secret(lines)
			local reread = assert(io.open(db, "rb"))
			helpers.assert_eq(reread:read("*a"), garbage, "the writer changed a file it could not read")
			reread:close()
		end)
	end)

	Store.it_each_mode("reports a folder that takes no journal", function(mode)
		Store.with({ mode = mode }, function(writer, db, dir)
			assert(os.execute("chmod 500 '" .. dir .. "'"))
			local lines = Store.logged(function()
				helpers.assert_eq(writer.insert_shortcut_events(DEVICE, families()[4][3]), false)
				helpers.assert_eq(writer.set_meta("probe", "x"), false)
			end)
			assert(os.execute("chmod 700 '" .. dir .. "'"))
			helpers.assert_true(Store.count(lines, "error", "SQLite") > 0, "the refusal is not logged")
			helpers.assert_eq(rows_in(db, "events_shortcut"), "0")
			helpers.assert_eq(writer.insert_shortcut_events(DEVICE, families()[4][3]), true)
		end)
	end)
end)
