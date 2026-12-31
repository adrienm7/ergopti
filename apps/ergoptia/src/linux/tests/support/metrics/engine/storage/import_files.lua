--- tests/support/metrics/engine/storage/import_files.lua

--- ==============================================================================
--- MODULE: Foreign Ledger Files
--- DESCRIPTION:
--- A real store, a real metrics folder holding another device's data.sql and the
--- importer over them, with the statements the other drivers write.
--- ==============================================================================

local helpers = require("tests.helpers")
local Store = require("tests.support.metrics.ledger_store")
local sqlite, schema_sql = Store.sqlite, Store.schema_sql

local Import = require("metrics.engine.ledger_import")
local Rebuild = require("metrics.engine.ledger_rebuild")
local MediaStore = require("metrics.engine.media.store")
local Digest = require("core.network.engine.openssl_digest")
local quote = require("core.text.engine.utils_core").shell_quote

local FOREIGN = "0b6f4c1e-3a2d-4f5b-9c8e-1d2e3f4a5b6c"
local LOCAL = "linux-import-host"

local function temp_dir()
	local uv = require("luv")
	return assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-import-XXXXXX"))
end

local function shared_sql(name)
	local handle = assert(io.open(helpers.driver_root() .. "/../_shared/metrics/data/db/" .. name, "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

local function write(path, text, mode)
	local handle = assert(io.open(path, mode or "wb"))
	handle:write(text)
	handle:close()
end

local function scalar(db, sql)
	local output = assert(sqlite(db, sql))
	return (output:gsub("\n$", ""))
end

--- A store, a metrics folder holding one foreign device, and its importer.
local function fixture(options)
	options = options or {}
	local dir = temp_dir()
	local db = dir .. "/metrics.sqlite"
	local schema = schema_sql()
	assert(sqlite(db, ".output /dev/null\n" .. schema))
	assert(sqlite(db, shared_sql("media_schema.sql")))
	if options.purge then assert(sqlite(db, shared_sql("purge_schema.sql"))) end
	local folder = dir .. "/metrics/by_device/" .. FOREIGN
	assert(os.execute("mkdir -p " .. quote(folder)))
	write(folder .. "/device.json", string.format(
		'{"device_id":"%s","name":"Mac","os":"%s","os_version":"26.1","host_signature":"sig","created_at":"2026-11-01 08:00:00.000","schema_version":1}\n',
		FOREIGN, options.os or "darwin"))
	local store = {}
	function store.query_rows(sql)
		local output = sqlite(db, sql)
		if output == nil then return nil end
		local lines = {}
		for line in output:gmatch("([^\n]*)\n") do lines[#lines + 1] = line end
		return lines
	end
	function store.exec_sql(sql) return sqlite(db, sql) ~= nil end
	local warnings = {}
	local rebuild_calls = 0
	local ports = {
		metrics_dir = dir .. "/metrics", local_device_id = LOCAL, schema = schema, store = store,
		fs = Import.native_ports(), digest_stream = Digest.stream,
		rebuild = function(device_id)
			rebuild_calls = rebuild_calls + 1
			if options.rebuild_fails and rebuild_calls == 1 then error("simulated rebuild failure") end
			return Rebuild.render({ store = store, device_id = device_id, schema = schema,
				decrypt = function(value) return options.decrypt and options.decrypt(value) or value end,
				statement = require("metrics.engine.journal.sqlite_writer").derived_statement })
		end,
		media_rebuild = function(device_id) return MediaStore.rebuild_sql(device_id, 200) end,
		readable_keys = function() return options.keys or "" end,
		now_ts = function() return "2026-11-06 10:00:00.000" end,
		logger = { info = function() end, debug = function() end,
			warn = function(_, fmt, ...) warnings[#warnings + 1] = string.format(fmt, ...) end },
	}
	local f = { dir = dir, db = db, ledger = folder .. "/data.sql", warnings = warnings, fs = ports.fs }
	--- Opens the importer as a daemon that starts, which knows only what the store holds.
	function f.restart() f.importer = Import.new(ports) end
	f.restart()
	return f
end

local HEADER = "-- ergopti metrics — device " .. FOREIGN .. " — schema_version 1\n"
	.. "-- This file is APPEND-ONLY. Do not edit by hand.\nPRAGMA foreign_keys = OFF;\n"

local function batch(...)
	return "\n-- === ingest batch 2026-11-06 09:00:00 (offset 0 -> 1, 1 entry(ies)) ===\nBEGIN TRANSACTION;\n"
		.. table.concat({ ... }, "\n") .. "\nCOMMIT;\n"
end

local function typing(id, events_json, device)
	return string.format("INSERT OR IGNORE INTO events_typing (device_id, id, ts, date, app, app_category, title, url, "
		.. "field_role, layout, document_path, is_fullscreen, in_meeting, mouse_clicks, mouse_scrolls, mouse_distance_px, "
		.. "pause_before_ms, battery_level, audio_volume, wpm, text, rich_text, events_json) VALUES ('%s', %d, "
		.. "'2026-11-05 09:15:00.000', '2026-11-05', 'Safari', NULL, 'Docs', '', '', 'macos-azerty', '', 0, 0, 2, 0, 40, "
		.. "0, 0, 0, 42.5, 'it''s', '', '%s');", device or FOREIGN, id, events_json)
end

local EVENTS = '[["h",0,{}],["e",120,{}],["l",130,{}],["l",110,{}],["o",125,{}],[" ",140,{}]]'

local function drain(f)
	for _ = 1, 50 do
		local status = f.importer:step()
		if status == "idle" then return end
	end
	error("the importer never caught up")
end

local function sha_of(path)
	local handle = assert(io.open(path, "rb"))
	local bytes = handle:read("*a")
	handle:close()
	return Digest.sha256(bytes), #bytes
end

return { FOREIGN = FOREIGN, LOCAL = LOCAL, HEADER = HEADER, EVENTS = EVENTS, scalar = scalar, fixture = fixture,
	write = write, batch = batch, typing = typing, drain = drain, sha_of = sha_of }
