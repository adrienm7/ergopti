--- tests/support/keystats/network_name_world.lua

--- ==============================================================================
--- MODULE: Stored Wi-Fi Names Fixture
--- DESCRIPTION:
--- One Mac's stored metrics for the cleanup of its Wi-Fi names: the real SQLite
--- writer over two real databases (the cache and a kept copy), an in-memory
--- ledger, a scripted scheduler and a recorded log. SQLite runs in the parent
--- process (rebuild_sqlite_bridge.py).
--- ==============================================================================

local M = {}

M.NAMES = { "Clinique du Parc", "Bureau d'Anna" }

local EVENTS = {
	{ "wifi_change", { ssid = M.NAMES[1] } }, { "wifi_change", { ssid = M.NAMES[2] } },
	{ "wifi_change", { ssid = "Disconnected" } }, { "space_change", { space_id = 5 } }, { "lock", {} },
}

local json = require("core.text.engine.json")

--- Every event as one ledger statement per line.
local function ledger_text()
	local rows = {}
	for id, event in ipairs(EVENTS) do
		local fields = next(event[2]) and json.encode(event[2]) or "{}"
		rows[id] = string.format("INSERT OR IGNORE INTO events_system (device_id, id, ts, date, action, metadata_json) "
			.. "VALUES ('device', %d, '2026-01-01 08:00:00.000', '2026-01-01', '%s', '%s');\n",
			id, event[1], (fields:gsub("'", "''")))
	end
	return table.concat(rows)
end

--- Asks the parent process to run SQLite.
local function request(message)
	message.kind = "request"
	assert(io.stdout:write(json.encode(message), "\n") and io.stdout:flush())
	return assert(json.decode(assert(io.stdin:read("*l"))))
end

local function open(sqlite, path, schemas, rows)
	local db = sqlite.open(path)
	for _, name in ipairs({ "schema.sql", "media_schema.sql", "purge_schema.sql" }) do
		local file = assert(io.open(schemas .. name, "rb"))
		assert(db:exec(assert(file:read("*a"))) == sqlite.OK)
		file:close()
	end
	assert(db:exec(rows) == sqlite.OK)
	return db
end

--- The stored events of one database, one per line.
local function stored(db)
	local out = {}
	for row in db:nrows("SELECT action, metadata_json FROM events_system ORDER BY id") do
		out[#out + 1] = row.action .. row.metadata_json
	end
	return table.concat(out, "\n")
end

--- The file ports of the ledger rewrite over the in-memory ledger.
local function ledger_files(world)
	return {
		identity = function() return world.file end,
		new = function(_, _, suffix)
			assert(suffix == ".network-names", "a stage of its own")
			return {
				read = function(offset, count)
					world.reads, world.first_read = world.reads + 1, world.first_read or offset
					return world.ledger:sub(offset + 1, offset + count)
				end,
				write = function(offset, text)
					world.stage = world.stage:sub(1, offset) .. text
					return true
				end,
				read_stage = function(offset, count) return world.stage:sub(offset + 1, offset + count) end,
				publish = function()
					if world.flushing then return "wait" end
					world.ledger, world.stage = world.stage, ""
					return "done"
				end,
				discard = function() world.stage = "" end,
			}
		end,
	}
end

--- Hands the writer its open database.
local function give_database(get_db, database)
	for index = 1, math.huge do
		local name = assert(debug.getupvalue(get_db, index), "the writer keeps its handle in _db")
		if name == "_db" then return debug.setupvalue(get_db, index, database) end
	end
end

--- Installs every module around the cleanup.
local function install(world, helpers, sqlite, temporary, copy_path)
	local function log(_, format, ...) world.log[#world.log + 1] = string.format(format, ...) end
	local loaded = package.loaded
	loaded["core.logger.engine.logger"] = setmetatable({}, { __index = function() return log end })
	loaded["metrics.engine.privacy.text_cipher"] = {}
	loaded["core.crypto.crypto"] = { sha256 = function(text) return world.hash_refused and "" or "h" .. #text end }
	world.writer = helpers.load_with_stubs("metrics.engine.journal.sqlite_writer", { sqlite3 = sqlite, json = json,
		fs = { attributes = function(path)
			local file = io.open(path, "rb")
			return file and file:close() and { mode = "file" } or nil
		end } })
	world.writer.init({ paths = { sqlite_path = world.cache_path }, device_obj = { device_id = "device" }, device_id = "device" })
	give_database(world.writer.get_db, world.cache)
	loaded["metrics.engine.journal.sqlite_writer"] = world.writer
	loaded["metrics.engine.journal.log_manager"] = {
		ledger_for_rewrite = function() return { path = "/ledger", is_idle = function() return true end } end,
		kept_cache_copies = function() return { copy_path, temporary .. "/absent" } end,
	}
	loaded["metrics.engine.privacy.text_migration"] = {
		is_running = function() return false end, is_rewriting = function() return world.vault end,
	}
	loaded["core.fs.adapters.ledger_rewrite_files"] = ledger_files(world)
	loaded["core.events.timer_scheduler"] = {
		now_ns = function() return 0 end, cancel = function() return true end,
		after = function(delay, fn)
			world.queue[#world.queue + 1] = { delay = delay, fn = fn }
			return {}, true
		end,
	}
end

--- Builds the fixture.
--- @param helpers table The suite's helpers.
--- @param temporary string An empty folder.
--- @param schemas string The folder of the schema files, with its separator.
--- @return table world
function M.new(helpers, temporary, schemas)
	local sqlite = require("tests.support.keystats.rebuild_sqlite_bridge").new(request)
	local original, copy_path = ledger_text(), temporary .. "/kept.sqlite"
	local world = { ledger = original, stage = "", file = "1:1", reads = 0, vault = false, log = {}, queue = {},
		cache_path = temporary .. "/db.sqlite" }
	world.cache = open(sqlite, world.cache_path, schemas, original)
	local copy = open(sqlite, copy_path, schemas, original)
	install(world, helpers, sqlite, temporary, copy_path)

	function world.exec(sql) assert(world.cache:exec(sql) == sqlite.OK) end
	function world.restore_ledger() world.ledger = original end

	--- A new process: the module is loaded again over the same files.
	function world.start()
		world.queue = {}
		package.loaded["metrics.engine.privacy.network_name_cleanup"] = nil
		return require("metrics.engine.privacy.network_name_cleanup").start()
	end

	--- Runs at most `limit` armed slices.
	function world.run(limit)
		for _ = 1, limit or 50 do
			local slice = table.remove(world.queue, 1)
			if not slice then return end
			slice.fn()
		end
	end

	--- What the disk holds now.
	function world.snapshot()
		return { ledger = world.ledger == original, cache = stored(world.cache), copy = stored(copy),
			done = world.writer.get_meta("network_names_hashed"), stage = world.stage }
	end

	function world.close() assert(copy:close() == sqlite.OK and world.writer.close_db()) end

	return world
end

return M
