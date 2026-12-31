--- tests/support/metrics/engine/storage/import_world.lua

--- ==============================================================================
--- MODULE: Foreign Ledger Import World
--- DESCRIPTION:
--- A real store behind the sqlite3 CLI and a metrics folder held in memory, so a
--- test can tear, rewrite or refuse any read of another device's ledger, refuse
--- any write of the store, and read back what the importer logged.
---
--- FEATURES & RATIONALE:
--- 1. The store is real: what a test asserts is the rows another program finds.
--- 2. The folder is in memory, so a short read, an unreadable descriptor or a
---    file whose content changes between two steps need no timing.
--- ==============================================================================

local Store = require("tests.support.metrics.ledger_store")
local Import = require("metrics.engine.ledger_import")
local LedgerVersion = require("metrics.engine.journal.ledger_version")
local Digest = require("core.network.engine.openssl_digest")

local M = {}

-- A head size no proof or replay step asks for: the read that looks up a
-- ledger's version before anything else is told apart, and left out of `reads`.
local VERSION_HEAD = 97

M.available = Store.available
M.sqlite = Store.sqlite
M.OTHER = "0b6f4c1e-3a2d-4f5b-9c8e-1d2e3f4a5b6c"
M.LOCAL = "linux-this-host"
M.NOW = "2026-11-06 10:00:00.000"
M.ROOT = "/metrics/by_device"

M.HEADER = "-- metrics ledger, schema_version 1\nPRAGMA foreign_keys = OFF;\n"

--- One system row of a device, as every driver exports it.
function M.row(id, device, action)
	return string.format("INSERT OR IGNORE INTO events_system (device_id, id, ts, date, action, metadata_json) "
		.. "VALUES ('%s', %d, '2026-11-05 10:00:00.000', '2026-11-05', '%s', NULL);", device or M.OTHER, id, action or "wake")
end

--- One committed batch of rows.
function M.batch(...)
	return "\nBEGIN TRANSACTION;\n" .. table.concat({ ... }, "\n") .. "\nCOMMIT;\n"
end

--- The device.json of a folder, as JSON text.
function M.descriptor(device, fields)
	local parts = { string.format('"device_id":"%s"', device) }
	for key, value in pairs(fields or { os = '"darwin"', name = '"Mac"' }) do
		parts[#parts + 1] = string.format('"%s":%s', key, value)
	end
	return "{" .. table.concat(parts, ",") .. "}"
end

local function scalar(db, query)
	local output = assert(Store.sqlite(db, query))
	return (output:gsub("\n$", ""))
end

-- The store is thrown away with the test: waiting for the disk only slows it.
local UNSYNCED = "PRAGMA synchronous=OFF;\n"
local template = nil

local folder_of_stores = nil

--- A new store holding the shared schema. Every world reuses one file, so a
--- run leaves one small folder behind, not one per case: a world is over once
--- the next one is made.
--- @return string path
local function new_database()
	folder_of_stores = folder_of_stores or Store.temp_dir()
	local path = folder_of_stores .. "/metrics.sqlite"
	os.remove(path)
	if not template then
		assert(Store.sqlite(path, UNSYNCED .. ".output /dev/null\n" .. Store.schema_sql()))
		local handle = assert(io.open(path, "rb"))
		template = handle:read("*a")
		handle:close()
		return path
	end
	local handle = assert(io.open(path, "wb"))
	handle:write(template)
	handle:close()
	return path
end

--- An in-memory metrics folder with the importer's file ports.
local function folder()
	local disk = { files = {}, versions = {}, entries = {}, reads = {}, stats = {}, fail = {} }

	function disk.add_device(device, fields, kind)
		disk.entries[#disk.entries + 1] = { name = device, kind = kind or "directory" }
		disk.put(M.ROOT .. "/" .. device .. "/device.json", M.descriptor(device, fields))
	end

	function disk.put(path, text)
		disk.files[path] = text
		disk.versions[path] = (disk.versions[path] or 0) + 1
	end

	function disk.ledger(device, text)
		disk.put(M.ROOT .. "/" .. device .. "/data.sql", text)
	end

	function disk.append(device, text)
		local path = M.ROOT .. "/" .. device .. "/data.sql"
		disk.put(path, disk.files[path] .. text)
	end

	disk.ports = {
		list = function(path)
			if path ~= M.ROOT or disk.fail.list then return nil end
			local out = {}
			for index, entry in ipairs(disk.entries) do out[index] = entry end
			return out
		end,
		read = function(path)
			local text = disk.files[path]
			if text == nil or disk.fail.read then return nil, "error" end
			return text, "ok"
		end,
		stat = function(path)
			disk.stats[#disk.stats + 1] = path
			local text = disk.files[path]
			if text == nil then return nil end
			return { size = #text, ino = 7, mtime = tostring(disk.versions[path]) }
		end,
		read_range = function(path, offset, length)
			if offset == 0 and length == VERSION_HEAD then return disk.files[path]:sub(1, length) end
			disk.reads[#disk.reads + 1] = { path = path, offset = offset, length = length }
			local bytes = disk.files[path]:sub(offset + 1, offset + length)
			if disk.fail.range then return disk.fail.range(bytes, offset, length) end
			return bytes
		end,
	}
	return disk
end

--- One importer step, its version read told apart from the others.
local function step(importer)
	local saved = LedgerVersion.HEAD_BYTES
	LedgerVersion.HEAD_BYTES = VERSION_HEAD
	local ok, status, rebuilt = pcall(importer.step, importer)
	LedgerVersion.HEAD_BYTES = saved
	if not ok then error(status, 0) end
	return status, rebuilt
end

--- A store, a folder and an importer over them.
--- @param options table|nil { rebuild, readable_keys, digest_stream, database = false }
--- @return table world
function M.new(options)
	options = options or {}
	local db = new_database()
	local world = { db = db, disk = folder(), warnings = {}, infos = {}, debugs = {}, scripts = {}, rebuilds = {},
		tags = {}, fail = {}, keys = "" }

	local store = {}
	function store.query_rows(sql)
		if world.fail.query and sql:find(world.fail.query, 1, true) then return nil end
		if world.answer and sql:find(world.answer.match, 1, true) then return world.answer.lines end
		local output = Store.sqlite(db, UNSYNCED .. sql)
		if output == nil then return nil end
		local lines = {}
		for line in output:gmatch("([^\n]*)\n") do lines[#lines + 1] = line end
		return lines
	end
	function store.exec_sql(sql)
		world.scripts[#world.scripts + 1] = sql
		if world.fail.exec and sql:find(world.fail.exec, 1, true) then return false end
		return Store.sqlite(db, UNSYNCED .. sql) ~= nil
	end

	local function record(into)
		return function(tag, format, ...)
			world.tags[#world.tags + 1] = tag
			into[#into + 1] = string.format(format, ...)
		end
	end

	world.importer = Import.new({
		metrics_dir = "/metrics", local_device_id = M.LOCAL, schema = Store.schema_sql(), store = store,
		fs = world.disk.ports,
		digest_stream = options.digest_stream or Digest.stream,
		rebuild = function(device_id)
			world.rebuilds[#world.rebuilds + 1] = device_id
			if options.rebuild then return options.rebuild(device_id, world) end
			return "SELECT 1;", 0
		end,
		media_rebuild = function() return "" end,
		readable_keys = function() return world.keys end,
		now_ts = function() return M.NOW end,
		logger = { info = record(world.infos), debug = record(world.debugs), warn = record(world.warnings) },
	})

	--- Steps once: the status and the devices rebuilt.
	function world.step() return step(world.importer) end

	--- Steps until every device is caught up.
	function world.drain()
		for _ = 1, 200 do
			if world.step() == "idle" then return end
		end
		error("the importer never caught up")
	end

	function world.value(query) return scalar(db, query) end

	--- The ids of the imported system rows of a device, in order.
	function world.ids(device)
		return scalar(db, "SELECT group_concat(id) FROM (SELECT id FROM events_system WHERE device_id='"
			.. (device or M.OTHER) .. "' ORDER BY id);")
	end

	--- The stored watermark of a device: "size digest".
	function world.watermark(device)
		return scalar(db, "SELECT imported_data_sql_size || ' ' || imported_data_sql_sha256 FROM devices WHERE device_id='"
			.. (device or M.OTHER) .. "';")
	end

	--- The watermark that covers the first `size` bytes of a device's ledger.
	function world.expected(size, device)
		local text = world.disk.files[M.ROOT .. "/" .. (device or M.OTHER) .. "/data.sql"]
		return (size or #text) .. " " .. Digest.sha256(text:sub(1, size))
	end

	return world
end

return M
