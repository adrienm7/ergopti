--- tests/unit/metrics/engine/storage/sqlite/test_sqlite_writer_flush.lua

--- ==============================================================================
--- MODULE: The Owned Flush On A Real Database
--- DESCRIPTION:
--- One flush snapshot through the real event loop and sqlite3 worker: every raw
--- family and derived row lands in one transaction with consecutive ids and a
--- new revision, a refused one leaves nothing and can be retried, and the writer
--- takes no other statement while a flush is unsettled.
--- ==============================================================================

local helpers = require("tests.helpers")
local Timings = require("core.timing.engine.timings")
local Store = require("tests.support.metrics.engine.storage.real_store")

local DEVICE = Store.DEVICE
local DAY = "2026-10-15"
local TS = DAY .. " 10:00:00.000"

local RAW_TABLES = { typing = "events_typing", hotstrings = "events_hotstring", shortcuts = "events_shortcut",
	switches = "events_app_switch", llm = "events_llm", windows = "events_window_switch",
	sessions = "events_session", system = "events_system", media = "events_system", network = "events_network",
	clipboard = "events_clipboard", window_topo = "events_window_topo", av = "events_av", roi = "events_roi" }

local function media(action, extra)
	local event = { action = action, media_id = "media.play_pause", timestamp = TS, capture = "linux_evdev",
		device = "1", app = "kate" }
	for key, value in pairs(extra or {}) do event[key] = value end
	return event
end

local function full_payload()
	local function base(extra)
		extra.ts, extra.date, extra.app = TS, DAY, "kate"
		return extra
	end
	return {
		raw = {
			typing = { base({ text = "one" }), base({ text = "two" }) },
			hotstrings = { base({ trigger = "a" }) },
			shortcuts = { base({ key = "ctrl+s" }) },
			switches = { base({ prev_app = "a", next_app = "b", duration_ms = 1 }) },
			llm = { base({ kind = "generation" }) },
			windows = { base({ prev_title = "a", next_title = "b", duration_ms = 1 }) },
			sessions = { base({ kind = "session_start" }) },
			system = { base({ action = "lock" }) },
			media = { media("physical_media_press"), media("physical_media_release", { hold_ms = 100 }) },
			network = { base({ kind = "vpn" }) },
			clipboard = { base({ kind = "clipboard_copy", meta = { content_type = "text" } }) },
			window_topo = { base({ kind = "window_move", meta = {} }) },
			av = { base({ kind = "screen_recording_start", meta = { exe = "obs" } }) },
			roi = { base({ kind = "roi_snapshot", meta = { session_saved = 1, session_fired = 2 } }) },
		},
		media_threshold_ms = 200,
		upserts = {
			{ kind = "app_day", args = { DAY, "kate", { chars = 6 } } },
			{ kind = "ngrams", args = { DAY, "kate", { a = 1 }, "ngram_chars" } },
			{ kind = "ngrams", args = { DAY, "kate", {}, "ngram_words" } },
			{ kind = "scancodes", args = { DAY, "kate", { [30] = 2 } } },
			{ kind = "open_walk", args = { "[1]" } },
		},
	}
end

local function small_payload()
	return { raw = { typing = { { ts = TS, date = DAY, app = "kate", text = "one" } }, hotstrings = {},
		shortcuts = {}, switches = {} }, upserts = { { kind = "open_walk", args = { "[2]" } } } }
end

--- Runs the event loop until the flush settles or asks to be retried.
local function drive(operation)
	local uv = require("luv")
	local deadline = uv.hrtime() + Timings.ms("keystats", "sqlite_operation_timeout_ms") * 1000000
	while not operation:is_settled() and not operation:is_retryable() do
		assert(uv.hrtime() < deadline, "the flush neither settled nor asked for a retry: " .. operation:phase())
		uv.run("nowait")
		operation:pump()
		uv.sleep(1)
	end
end

local function with_writer(body)
	Store.with({ mode = Store.MODES[#Store.MODES] }, body)
end

local function refuse_typing(db)
	Store.sql(db, "CREATE TRIGGER refuse BEFORE INSERT ON events_typing BEGIN SELECT RAISE(ABORT,'no'); END;")
end

helpers.describe("metrics writer: one flush, one transaction", function()
	helpers.it("commits every family and derived row with consecutive ids", function()
		with_writer(function(writer, db)
			helpers.assert_eq(writer.flush_transport_available(), true)
			local revision = writer.get_revision()
			local operation = assert(writer.start_flush(DEVICE, full_payload()))
			helpers.assert_eq(operation:is_settled(), false)
			helpers.assert_eq(operation:is_read_safe(), false)
			drive(operation)
			helpers.assert_eq(operation.result, { committed = true })
			helpers.assert_eq(operation:is_read_safe(), true)
			helpers.assert_eq(operation:has_native_operation(), false)
			local ids = {}
			local seen = {}
			for family, table_name in pairs(RAW_TABLES) do
				if not seen[table_name] then
					seen[table_name] = true
					local found = Store.sql(db, "SELECT id FROM " .. table_name .. " WHERE device_id='" .. DEVICE .. "';")
					helpers.assert_true(found ~= "", family .. " was not stored")
					for id in found:gmatch("%d+") do ids[#ids + 1] = tonumber(id) end
				end
			end
			table.sort(ids)
			helpers.assert_eq(#ids, 16)
			for index, id in ipairs(ids) do helpers.assert_eq(id, index) end
			helpers.assert_eq(Store.value(db, "SELECT value FROM meta WHERE key='linux_next_event_id';"), "17")
			helpers.assert_eq(Store.value(db, "SELECT chars FROM agg_app_day;"), "6")
			helpers.assert_eq(Store.value(db, "SELECT c FROM ngram_chars;"), "1")
			helpers.assert_eq(Store.value(db, "SELECT c FROM ngram_scancodes;"), "2")
			helpers.assert_eq(Store.value(db, "SELECT c FROM ngram_media_keys;"), "1")
			helpers.assert_eq(Store.value(db, "SELECT tap_count || '/' || hold_count FROM agg_app_day_media_hold;"), "1/0")
			helpers.assert_eq({ writer.read_open_walk(DEVICE) }, { "[1]", true })
			helpers.assert_eq(writer.get_revision(), revision + 1)
			helpers.assert_eq(Store.value(db, "SELECT count(*) FROM meta WHERE key LIKE 'linux_flush_commit:%';"), "0")
		end)
	end)

	helpers.it("accepts a payload that names only the four oldest families, or none", function()
		with_writer(function(writer, db)
			local operation = assert(writer.start_flush(DEVICE, small_payload()))
			drive(operation)
			helpers.assert_eq(operation.result.committed, true)
			operation = assert(writer.start_flush(DEVICE, { raw = { typing = {}, hotstrings = {}, shortcuts = {},
				switches = {} }, upserts = { { kind = "open_walk", args = { "[3]" } } } }))
			drive(operation)
			helpers.assert_eq(operation.result.committed, true)
			helpers.assert_eq({ writer.read_open_walk(DEVICE) }, { "[3]", true })
			helpers.assert_eq(Store.value(db, "SELECT count(*) FROM events_typing;"), "1")
		end)
	end)

	helpers.it("takes no other statement, flush, open or close until it settles", function()
		with_writer(function(writer, db)
			local operation = assert(writer.start_flush(DEVICE, small_payload()))
			helpers.assert_nil(writer.start_flush(DEVICE, small_payload()))
			helpers.assert_eq(writer.set_meta("early", "1"), false)
			helpers.assert_eq(writer.exec_sql("INSERT INTO meta VALUES('early','1');"), false)
			helpers.assert_eq(writer.close_db(), false)
			helpers.assert_eq(writer.get_db_path(), db)
			helpers.assert_eq({ writer.open_db(db) }, { false, "store_refused" })
			drive(operation)
			helpers.assert_eq(operation.result.committed, true)
			helpers.assert_eq(writer.set_meta("late", "1"), true)
			helpers.assert_eq(writer.open_db(db), true)
			local nothing = assert(writer.start_flush(DEVICE, small_payload()))
			drive(nothing)
		end)
	end)
end)

helpers.describe("metrics writer: a flush SQLite refuses", function()
	helpers.it("stores nothing, offers a retry and commits it once the cause is gone", function()
		with_writer(function(writer, db)
			refuse_typing(db)
			local revision = writer.get_revision()
			local operation = assert(writer.start_flush(DEVICE, small_payload()))
			drive(operation)
			helpers.assert_eq(operation:phase(), "commit_retry")
			helpers.assert_eq(operation:is_read_safe(), true)
			helpers.assert_eq(operation:is_retryable(), true)
			helpers.assert_eq({ writer.read_open_walk(DEVICE) }, { nil, true }, "the derived half rolled back too")
			helpers.assert_eq(writer.get_revision(), revision)
			Store.sql(db, "DROP TRIGGER refuse;")
			helpers.assert_eq(operation:retry(), true)
			drive(operation)
			helpers.assert_eq(operation.result, { committed = true })
			helpers.assert_eq(Store.value(db, "SELECT group_concat(id) FROM events_typing;"), "1")
			helpers.assert_eq(operation:retry(), false)
			helpers.assert_eq(operation:is_retryable(), false)
		end)
	end)

	helpers.it("can be abandoned after a refusal, saying it was not committed", function()
		with_writer(function(writer, db)
			refuse_typing(db)
			local operation = assert(writer.start_flush(DEVICE, small_payload()))
			drive(operation)
			helpers.assert_eq(operation:cancel(), false)
			helpers.assert_eq(operation:is_retryable(), false)
			helpers.assert_eq(operation:retry(), false)
			helpers.assert_eq(operation:pump(), true)
			helpers.assert_eq(operation.result.committed, false)
			helpers.assert_eq(type(operation.result.error), "string")
			helpers.assert_eq(operation:is_settled(), true)
			helpers.assert_eq(operation:is_read_safe(), true, "the batch was already resolved as rolled back")
			helpers.assert_eq(writer.set_meta("after", "1"), true, "an abandoned flush frees the writer")
		end)
	end)

	helpers.it("keeps a batch it cannot compose and commits it once it can", function()
		with_writer(function(writer, db)
			local payload = small_payload()
			payload.upserts = { { kind = "system_day", args = { {} } } }
			local operation
			local lines = Store.logged(function()
				operation = assert(writer.start_flush(DEVICE, payload))
				drive(operation)
				helpers.assert_eq(operation:phase(), "compose_retry")
				helpers.assert_eq(operation:is_read_safe(), true)
				helpers.assert_eq(operation:retry(), true)
				helpers.assert_eq(operation:phase(), "compose_retry")
			end)
			helpers.assert_eq(Store.count(lines, "error", "cannot be rendered as its statements"), 1, "told once")
			payload.upserts[1].args[1].date = DAY
			helpers.assert_eq(operation:retry(), true)
			drive(operation)
			helpers.assert_eq(operation.result.committed, true)
			helpers.assert_eq(Store.value(db, "SELECT count(*) FROM events_typing;"), "1")
			helpers.assert_eq(Store.value(db, "SELECT date FROM agg_system_day;"), DAY)
		end)
	end)

	helpers.it("waits for another process's lock by asking for retries, losing nothing", function()
		with_writer(function(writer, db, dir)
			local holder = Store.hold_lock(db, "EXCLUSIVE")
			local operation = assert(writer.start_flush(DEVICE, small_payload()))
			drive(operation)
			helpers.assert_eq(operation:phase(), "reservation_retry")
			holder:close()
			helpers.assert_eq(operation:retry(), true)
			drive(operation)
			helpers.assert_eq(operation.result.committed, true)
			helpers.assert_eq(Store.value(db, "SELECT count(*) FROM events_typing;"), "1")
		end)
	end)
end)

helpers.describe("metrics writer: trigger ROI rows", function()
	local function roi(kind, meta)
		local payload = small_payload()
		payload.raw.roi = { { ts = TS, date = DAY, app = "kate", kind = kind, meta = meta } }
		return payload
	end

	local ACCEPTED = {
		{ "roi_snapshot", { session_saved = 0, session_fired = 0 } },
		{ "new_trigger_candidate", { word = "typed", occurrences = 5 } },
		{ "trigger_halflife", { days = -1 } },
	}
	for _, case in ipairs(ACCEPTED) do
		helpers.it("commits a " .. case[1] .. " with its metadata", function()
			with_writer(function(writer, db)
				local operation = assert(writer.start_flush(DEVICE, roi(case[1], case[2])))
				drive(operation)
				helpers.assert_eq(operation.result.committed, true)
				local stored = Store.value(db, "SELECT kind || ' ' || meta_json FROM events_roi;")
				helpers.assert_eq(require("core.text.engine.json").decode(stored:match("^%S+ (.*)$")), case[2])
				helpers.assert_eq(stored:match("^%S+"), case[1])
			end)
		end)
	end

	helpers.it("seals the typed words of a candidate when a vault is open", function()
		local Cipher = require("metrics.engine.privacy.text_cipher")
		local sealing, encrypt = Cipher.is_sealing, Cipher.encrypt
		Cipher.is_sealing = function() return true end
		Cipher.encrypt = function() return "sealed" end
		local ok, reason = pcall(with_writer, function(writer, db)
			local operation = assert(writer.start_flush(DEVICE, roi("new_trigger_candidate", { word = "typed" })))
			drive(operation)
			helpers.assert_eq(operation.result and operation.result.committed, true)
			helpers.assert_eq(Store.value(db, "SELECT meta_json FROM events_roi;"), "sealed")
			helpers.assert_eq(Store.value(db, "SELECT text FROM events_typing;"), "sealed")
		end)
		Cipher.is_sealing, Cipher.encrypt = sealing, encrypt
		if not ok then error(reason, 0) end
	end)

	local REFUSED = {
		{ "an unknown kind", "roi_total", {} },
		{ "no metadata", "trigger_halflife", nil },
		{ "an incomplete snapshot", "roi_snapshot", { session_saved = 1 } },
		{ "a snapshot naming something else", "roi_snapshot", { session_saved = 1, session_fired = 1, word = 1 } },
		{ "a negative snapshot", "roi_snapshot", { session_saved = -1, session_fired = 1 } },
		{ "a snapshot that is no number", "roi_snapshot", { session_saved = "1", session_fired = 1 } },
		{ "an endless snapshot", "roi_snapshot", { session_saved = math.huge, session_fired = 1 } },
		{ "a snapshot that is not a number at all", "roi_snapshot", { session_saved = 0 / 0, session_fired = 1 } },
	}
	for _, case in ipairs(REFUSED) do
		helpers.it("composes nothing from " .. case[1], function()
			with_writer(function(writer, db)
				local operation = assert(writer.start_flush(DEVICE, roi(case[2], case[3])))
				drive(operation)
				helpers.assert_eq(operation:phase(), "compose_retry")
				helpers.assert_eq(Store.value(db, "SELECT count(*) FROM events_typing;"), "0")
				operation:cancel()
				helpers.assert_eq(operation:pump(), true)
				helpers.assert_eq(operation.result.committed, false)
			end)
		end)
	end
end)

helpers.describe("metrics writer: a flush that waits for its row numbers", function()
	helpers.it("says once why it waits when no number can be reserved", function()
		with_writer(function(writer, db)
			Store.sql(db, "INSERT OR REPLACE INTO meta VALUES ('linux_next_event_id', 'broken');")
			local operation
			local lines = Store.logged(function()
				operation = assert(writer.start_flush(DEVICE, small_payload()))
				for _ = 1, 2 do
					drive(operation)
					helpers.assert_eq(operation:phase(), "reservation_retry")
					helpers.assert_eq(operation:retry(), true)
				end
				drive(operation)
			end)
			helpers.assert_eq(Store.count(lines, "error", "reservation was not acknowledged"), 1)
			Store.sql(db, "DELETE FROM meta WHERE key='linux_next_event_id';")
			helpers.assert_eq(operation:retry(), true)
			drive(operation)
			helpers.assert_eq(operation.result.committed, true)
		end)
	end)
end)

helpers.describe("metrics writer: a flush that cannot start", function()
	helpers.it("refuses a payload that is not a snapshot before touching the store", function()
		with_writer(function(writer, db)
			local function raw(extra)
				local out = { typing = {}, hotstrings = {}, shortcuts = {}, switches = {} }
				for key, value in pairs(extra or {}) do out[key] = value end
				return out
			end
			local BAD = {
				{ "", { raw = raw(), upserts = {} } }, { 7, { raw = raw(), upserts = {} } },
				{ DEVICE, "payload" }, { DEVICE, { upserts = {} } }, { DEVICE, { raw = raw() } },
				{ DEVICE, { raw = raw(), upserts = { "row" } } }, { DEVICE, { raw = raw(), upserts = { {} } } },
				{ DEVICE, { raw = raw(), upserts = { { kind = "nothing", args = {} } } } },
				{ DEVICE, { raw = raw(), upserts = { { kind = "open_walk" } } } },
				{ DEVICE, { raw = raw(), upserts = { a = { kind = "open_walk", args = { "[]" } } } } },
				{ DEVICE, { raw = raw({ typing = { "row" } }), upserts = {} } },
				{ DEVICE, { raw = raw({ shortcuts = { [2] = {} } }), upserts = {} } },
				{ DEVICE, { raw = raw({ roi = { x = {} } }), upserts = {} } },
				{ DEVICE, { raw = { typing = {}, hotstrings = {}, shortcuts = {} }, upserts = {} } },
			}
			for index, case in ipairs(BAD) do
				helpers.assert_throws(function() writer.start_flush(case[1], case[2]) end, nil, "case " .. index)
			end
			helpers.assert_eq(Store.value(db, "SELECT count(*) FROM meta WHERE key='linux_next_event_id';"), "0")
			helpers.assert_eq(writer.set_meta("free", "1"), true)
		end)
	end)

	helpers.it("answers nothing for media without a threshold, and on a closed store", function()
		with_writer(function(writer, db)
			local payload = small_payload()
			payload.raw.media = { media("physical_media_press") }
			helpers.assert_nil(writer.start_flush(DEVICE, payload))
			payload.media_threshold_ms = "200"
			helpers.assert_nil(writer.start_flush(DEVICE, payload))
			writer.close_db()
			helpers.assert_nil(writer.start_flush(DEVICE, small_payload()))
			helpers.assert_eq(Store.value(db, "SELECT count(*) FROM events_typing;"), "0")
		end)
	end)

	helpers.it("answers nothing without the event loop transport", function()
		with_writer(function(writer)
			local process = require("core.fs.engine.sqlite_batch_process")
			local available = process.is_available
			process.is_available = function() return false end
			local ok, reason = pcall(function()
				helpers.assert_eq(writer.flush_transport_available(), false)
				helpers.assert_nil(writer.start_flush(DEVICE, small_payload()))
				helpers.assert_eq(writer.release_flush_transport(), true)
			end)
			process.is_available = available
			if not ok then error(reason, 0) end
		end)
	end)
end)
