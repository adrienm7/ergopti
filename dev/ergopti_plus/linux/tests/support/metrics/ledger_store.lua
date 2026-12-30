--- tests/support/metrics/ledger_store.lua

--- ==============================================================================
--- MODULE: Metrics Ledger Store Fixture
--- DESCRIPTION:
--- A real store behind the real sqlite3 CLI, rows of every raw family, and the
--- ledger exporter over the native file ports, in temporary folders.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

--- Whether the sqlite3 CLI is installed.
M.available = (function()
	local status = os.execute("command -v sqlite3 >/dev/null 2>&1")
	return status == true or status == 0
end)()

local Ledger = require("metrics.engine.ledger")
local Queries = require("metrics.engine.queries")
local quote = require("core.text.engine.utils_core").shell_quote

local DEVICE = "linux-ledger-host"

local function temp_dir()
	local uv = require("luv")
	return assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-ledger-XXXXXX"))
end

local function schema_sql()
	local root = helpers.driver_root()
	local handle = assert(io.open(root .. "/../_shared/metrics/data/db/schema.sql", "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

--- Runs a script through the real CLI on stdin; returns the output, nil on failure.
local function sqlite(db, script)
	local input = os.tmpname()
	local handle = assert(io.open(input, "wb"))
	handle:write(script)
	handle:close()
	local pipe = assert(io.popen("sqlite3 -bail -noheader " .. quote(db) .. " < " .. quote(input) .. " 2>&1; echo \"#$?\""))
	local output = pipe:read("*a")
	pipe:close()
	os.remove(input)
	local body, status = output:match("^(.*)#(%d+)\n$")
	if status ~= "0" then return nil, body end
	return body
end

local function new_store(db)
	assert(sqlite(db, ".output /dev/null\n" .. schema_sql()))
	local store = {}
	function store.query_rows(sql)
		local output = sqlite(db, sql)
		if output == nil then return nil end
		local lines = {}
		for line in output:gmatch("([^\n]*)\n") do lines[#lines + 1] = line end
		return lines
	end
	function store.exec_sql(sql) return sqlite(db, sql) ~= nil end
	function store.get_meta(key)
		local output = sqlite(db, "SELECT hex(value) FROM meta WHERE key='" .. key .. "';")
		local hex = output and output:match("^(%x*)\n")
		if not hex then return nil end
		return (hex:gsub("%x%x", function(pair) return string.char(tonumber(pair, 16)) end))
	end
	return store
end

local function logger()
	return { info = function() end, warn = function() end }
end

local TS = "2026-11-06 10:00:00.000"

--- One row of every raw family, with text that stresses the literal framing.
local function insert_rows(db, first_id, date)
	local tricky = "l'été\nsecond line\0after nul; COMMIT;\n-- === day rollover x -> 2000-01-01 ==="
	local rows = {
		{ "events.typing", { app = "kate", app_category = nil, title = tricky, url = "", field_role = "", layout = "ergopti",
			document_path = "", is_fullscreen = 0, in_meeting = 0, mouse_clicks = 1, mouse_scrolls = 2, mouse_distance_px = 30,
			pause_before_ms = 0, battery_level = 0, audio_volume = 0, wpm = 72.5, text = tricky, rich_text = "",
			events_json = "[[\"a\",0,{\"sk\":30}]]" } },
		{ "events.app_switch", { prev_app = "kate", next_app = "firefox", duration_ms = 1200 } },
		{ "events.window_switch", { app = "kate", prev_title = "a", next_title = "b", duration_ms = 5 } },
		{ "events.shortcut", { app = "kate", key = "ctrl+s" } },
		{ "events.system", { action = "lock", metadata_json = "{\"k\":1}" } },
		{ "events.hotstring", { app = "kate", kind = "fired", trigger = "btw", replacement = "by the way", h_type = "user",
			net_saved_chars = 7 } },
		{ "events.session", { kind = "session_start", duration_ms = 0 } },
		{ "events.roi", { app = "kate", kind = "new_trigger_candidate", meta_json = require("core.text.engine.json").encode({ word = tricky, occurrences = 5 }) } },
		{ "events.llm", { app = "kate", kind = "suggested", context = "ctx", predictions_json = "[]", prediction = "p",
			all_predictions_json = "[]", chosen_index = 0, deletes = 0, deleted_text = "", net_saved_chars = 0, count = 1,
			prompt_tokens = 1, completion_tokens = 1, total_tokens = 2, est_cost_usd = 0 } },
	}
	local script = {}
	for index, entry in ipairs(rows) do
		local params = entry[2]
		params.device_id, params.id, params.ts, params.date = DEVICE, first_id + index - 1, TS, date
		script[#script + 1] = Queries.render(entry[1], "cli_json", params)
	end
	-- events_clipboard is rendered by the shared clipboard module, outside the catalogue.
	local clipboard_id = first_id + #rows
	script[#script + 1] = require("metrics.engine.capture.clipboard_events").insert_sql({ device_id = DEVICE, id = clipboard_id,
		ts = TS, date = date, kind = "clipboard_paste", app = "kate",
		meta_json = require("core.text.engine.json").encode({ copy_lag_ms = 12, source_app = tricky }) })
	assert(sqlite(db, table.concat(script, "\n")))
	-- INSERT OR IGNORE drops a row a CHECK refuses: prove every family landed.
	local count = assert(sqlite(db, "SELECT (SELECT count(*) FROM events_typing)"
		.. "+(SELECT count(*) FROM events_app_switch)+(SELECT count(*) FROM events_window_switch)"
		.. "+(SELECT count(*) FROM events_shortcut)+(SELECT count(*) FROM events_system)"
		.. "+(SELECT count(*) FROM events_hotstring)+(SELECT count(*) FROM events_session)"
		.. "+(SELECT count(*) FROM events_llm)+(SELECT count(*) FROM events_roi)"
		.. "+(SELECT count(*) FROM events_clipboard);"))
	assert(tonumber(count) == clipboard_id, "a fixture row was refused by the schema")
	return clipboard_id
end

local DUMP = "SELECT name FROM sqlite_master WHERE type='table' AND name LIKE 'events_%' ORDER BY name;"

--- Every raw row, hex-encoded, for an exact comparison of two stores.
local function dump(db)
	local out = {}
	for name in assert(sqlite(db, DUMP)):gmatch("([^\n]+)\n") do
		local columns = {}
		for column in assert(sqlite(db, "SELECT name FROM pragma_table_info('" .. name .. "');")):gmatch("([^\n]+)\n") do
			columns[#columns + 1] = "quote(hex(" .. column .. "))||typeof(" .. column .. ")"
		end
		out[#out + 1] = name .. ":" .. assert(sqlite(db, "SELECT " .. table.concat(columns, "||'|'||")
			.. " FROM " .. name .. " ORDER BY device_id, id;"))
	end
	return table.concat(out, "\n")
end

--- The daemon's streaming digest; plain Lua has no binding to OpenSSL, so the
--- bytes themselves stand for it there.
local function digest_stream()
	local Digest = require("core.network.engine.openssl_digest")
	if Digest.streaming then return Digest.stream() end
	local bytes = {}
	return {
		update = function(text) bytes[#bytes + 1] = text return true end,
		digest = function() return table.concat(bytes) end,
	}
end

local function make_ledger(dir, store, identity, fs, after_purge)
	return Ledger.new({
		metrics_dir = dir .. "/metrics",
		identity = identity or { device_id = DEVICE, name = "host", os = "linux", os_version = "",
			host_signature = "machine", created_at = TS, schema_version = 1 },
		store = store, fs = fs or Ledger.native_ports(), digest_stream = digest_stream, now_ts = function() return TS end, logger = logger(),
		after_purge = after_purge or function() return true end,
	})
end

local function run_to_idle(ledger)
	for _ = 1, 50 do
		local status, reason = ledger:step()
		if status == "idle" then return end
		assert(status == "more", "ledger step failed: " .. tostring(reason))
		-- The flushes answer from the event loop
		require("luv").run("once")
	end
	error("ledger never became idle")
end

local function read(path)
	local handle = assert(io.open(path, "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

local function replay(ledger_text)
	local db = temp_dir() .. "/replay.sqlite"
	assert(sqlite(db, ".output /dev/null\n" .. schema_sql()))
	local ok, detail = sqlite(db, ledger_text)
	assert(ok ~= nil, "the ledger does not replay: " .. tostring(detail))
	return db
end

M.DEVICE, M.TS = DEVICE, TS
M.sqlite, M.new_store, M.insert_rows, M.dump = sqlite, new_store, insert_rows, dump
M.make_ledger, M.run_to_idle, M.read, M.replay = make_ledger, run_to_idle, read, replay
M.temp_dir, M.schema_sql = temp_dir, schema_sql

return M
