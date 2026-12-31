--- tests/unit/metrics/engine/reader/test_export_replaced_ledger.lua

--- ==============================================================================
--- MODULE: Another Computer's Ledger That Was Replaced
--- DESCRIPTION:
--- A purge, the vault or the repair of the row numbers gives a computer a new
--- history file, in which a row may have another number or be gone. Read over the
--- rows of the former one, it is counted twice or misses rows on this Mac; and
--- forgetting too much erases what this Mac or a third computer counted. The
--- statements run in a real SQLite with the shared schema.
--- ==============================================================================

local helpers = require("tests.helpers")
local quote = require("core.text.engine.utils_core").shell_quote

local AVAILABLE = os.execute("command -v sqlite3 >/dev/null 2>&1") == true
local SNAPSHOT = "diagnostics.adapters.foreign_ledger_snapshot"
local MODULES = { "metrics.engine.reader.export", "core.logger.engine.logger", "core.fs.engine.dir", SNAPSHOT }

--- @return string output What SQLite printed.
--- @return boolean ok
local function sqlite(path, sql, mode)
	local script = os.tmpname()
	local file = assert(io.open(script, "wb"))
	file:write(sql, "\n")
	file:close()
	local pipe = assert(io.popen("sqlite3 -bail " .. (mode or "") .. " " .. quote(path) .. " < " .. quote(script) .. " 2>&1"))
	local output = pipe:read("a")
	local ok = pipe:close() == true
	os.remove(script)
	return output, ok
end

local function schema()
	local parts = {}
	for _, name in ipairs({ "schema.sql", "media_schema.sql", "purge_schema.sql" }) do
		local file = assert(io.open(require("core.fs.engine.paths").shared("metrics/data/db/" .. name), "rb"))
		parts[#parts + 1] = file:read("a")
		file:close()
	end
	return table.concat(parts, "\n")
end

--- A cache that runs every statement, and refuses those that hold `refuse`.
local function cache(world)
	return {
		prepare = function() return nil end,
		nrows = function(_, sql)
			local output, index = sqlite(world.path, sql, "-json"), 0
			local rows = output ~= "" and require("core.text.engine.json").decode(output) or {}
			return function() index = index + 1 return rows[index] end
		end,
		exec = function(_, sql)
			if world.refuse and sql:find(world.refuse, 1, true) then return 1 end
			local _, ok = sqlite(world.path, sql)
			return ok and 0 or 1
		end,
		errmsg = function() return "refused" end,
	}
end

--- @param body function fn(world); world.import(ledger, offset) reads the sibling's file from an offset.
local function with_cache(body)
	if not AVAILABLE then return end
	local world = { path = os.tmpname(), logs = {} }
	local real_open, preloaded = io.open, package.preload[SNAPSHOT]
	local ok, failure = pcall(helpers.with_fresh_modules, MODULES, function()
		assert(select(2, sqlite(world.path, schema() .. "\nINSERT INTO devices (device_id, name, os, host_signature, created_at, updated_at) VALUES "
			.. "('peer', 'Peer', 'darwin', '', '', ''), ('mine', 'Mine', 'darwin', '', '', '');")))
		local logger, receipt = helpers.make_logger_stub(), nil
		logger.info = function(_, message)
			if message:find("^Foreign sync") then world.logs[#world.logs + 1] = message end
		end
		logger.warn = logger.info
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.engine.dir"] = { try_entries = function() return { "peer" }, true end }
		package.preload[SNAPSHOT] = function() return { open = function(_, _, offset) return { handle = {}, expected_offset = offset } end,
			start = function() return true end, close = function() return true end,
			poll = function(reader) reader.handle = nil return "ready", receipt end } end
		local Export = helpers.load_with_stubs("metrics.engine.reader.export", { fs = { attributes = function()
			return { size = 100 }
		end } })
		local db = cache(world)
		Export.init({ paths = { metrics_dir = "/m/" }, device_id = "mine", get_db = function() return db end })
		io.open = function(path, mode)
			if path ~= "/m/by_device/peer/device.json" then return real_open(path, mode) end
			return { read = function() return '{"device_id":"peer"}' end, close = function() return true end }
		end
		function world.import(ledger, offset, cut)
			receipt = { chunk = ledger, offset = offset, applied_to = offset + #ledger, digest = "d", cut = cut }
			return Export.sync_foreign_data_sql()
		end
		function world.value(sql) return (sqlite(world.path, sql):gsub("\n$", "")) end
		body(world)
	end)
	io.open, package.preload[SNAPSHOT] = real_open, preloaded
	os.remove(world.path)
	if not ok then error(failure, 0) end
end

local function shortcut(device, id, key)
	return string.format("INSERT OR IGNORE INTO events_shortcut (device_id, id, ts, date, app, key) VALUES ('%s', %d, "
		.. "'2026-03-04 10:00:0%d.000', '2026-03-04', 'Editor', '%s');", device, id, id, key)
end

local function system(device, id, action, minute)
	return string.format("INSERT OR IGNORE INTO events_system (device_id, id, ts, date, utc_offset_min, action, metadata_json) VALUES "
		.. "('%s', %d, '2026-03-01 10:0%d:00.000', '2026-03-01', 0, '%s', '{\"utc\":\"2026-03-01 10:00:00.000\"}');", device, id, minute or 0, action)
end

local function batch(...) return "BEGIN TRANSACTION;\n" .. table.concat({ ... }, "\n") .. "\nCOMMIT;\n" end

local KEYS = "SELECT group_concat(device_id || id || key, ' ') FROM (SELECT * FROM events_shortcut ORDER BY device_id, id);"

helpers.describe("another computer's ledger", function()
	helpers.it("replaces every row of the former one, and no other computer's", function()
		with_cache(function(world)
			assert(select(2, sqlite(world.path, shortcut("mine", 1, "m"))))
			world.import(batch(shortcut("peer", 1, "a"), shortcut("peer", 2, "b"), system("peer", 3, "wake")), 0)
			helpers.assert_eq({ world.value(KEYS), #world.logs }, { "mine1m peer1a peer2b", 0 })
			helpers.assert_eq(world.import(batch(shortcut("peer", 1, "a"), shortcut("peer", 4, "b")), 0), { "peer" })
			helpers.assert_eq(world.value(KEYS), "mine1m peer1a peer4b")
			helpers.assert_eq(world.value("SELECT count(*) FROM events_system;"), "0")
			helpers.assert_eq(world.logs, { "Foreign sync: prior source prefix is unproved; replaying committed batches." })
		end)
	end)

	helpers.it("replaces the rows of every table", function()
		with_cache(function(world)
			local names, tables = world.value("SELECT group_concat(name, ' ') FROM sqlite_master WHERE type='table' AND name GLOB 'events_*';"), 0
			for name in names:gmatch("%S+") do
				local columns = world.value("SELECT group_concat(name) FROM pragma_table_info('" .. name .. "') WHERE \"notnull\" OR name='ts';")
				local values = columns:gsub("[^,]+", function(column)
					return column == "device_id" and "'peer'" or column == "id" and "7" or "'{}'"
				end)
				local output, ok = sqlite(world.path, "PRAGMA ignore_check_constraints=ON; INSERT INTO " .. name .. " (" .. columns .. ") VALUES (" .. values .. ");")
				helpers.assert_eq({ ok, output }, { true, "" }, name)
				tables = tables + 1
			end
			assert(select(2, sqlite(world.path, "UPDATE devices SET imported_data_sql_size=5 WHERE device_id='peer';")))
			world.import(batch(shortcut("peer", 1, "a")), 0)
			for name in names:gmatch("%S+") do
				helpers.assert_eq(world.value("SELECT count(*) FROM " .. name .. " WHERE id=7;"), "0", name)
			end
			helpers.assert_true(tables > 10, "every raw table")
		end)
	end)

	helpers.it("only adds rows when it grew", function()
		with_cache(function(world)
			local first = batch(shortcut("peer", 1, "a"))
			world.import(first, 0)
			world.import(batch(shortcut("peer", 2, "b")), #first)
			helpers.assert_eq({ world.value(KEYS), #world.logs }, { "peer1a peer2b", 0 })
		end)
	end)

	helpers.it("keeps its rows while the file that replaces it is cut short, and says so once", function()
		with_cache(function(world)
			world.import(batch(shortcut("peer", 1, "a"), shortcut("peer", 2, "b")), 0, true)
			helpers.assert_eq({ world.value(KEYS), #world.logs }, { "peer1a peer2b", 0 }, "a first reading takes what is whole")
			for _ = 1, 2 do
				helpers.assert_eq(world.import(batch(shortcut("peer", 1, "a")), 0, true), {})
				helpers.assert_eq(world.value(KEYS), "peer1a peer2b")
			end
			helpers.assert_eq(world.logs, { "Foreign sync: a ledger is cut short; its device's rows are kept until the whole file is back." })
			helpers.assert_eq(world.import(batch(shortcut("peer", 1, "a")), 0), { "peer" })
			helpers.assert_eq(world.value(KEYS), "peer1a")
			world.import(batch(shortcut("peer", 7, "a")), 0, true)
			helpers.assert_eq(#world.logs, 3, "told again for a new cut")
		end)
	end)

	helpers.it("goes on adding rows to a file that is still being written", function()
		with_cache(function(world)
			local first = batch(shortcut("peer", 1, "a"))
			world.import(first, 0)
			world.import(batch(shortcut("peer", 2, "b")), #first, true)
			helpers.assert_eq(world.value(KEYS), "peer1a peer2b")
		end)
	end)

	helpers.it("is read again from its start when its rows are refused halfway", function()
		with_cache(function(world)
			world.import(batch(shortcut("peer", 1, "a")), 0)
			world.refuse = "peer', 4"
			helpers.assert_eq(world.import(batch(shortcut("peer", 4, "a")), 0), {})
			world.refuse = nil
			helpers.assert_eq(world.import(batch(shortcut("peer", 4, "a")), 0), { "peer" })
			helpers.assert_eq(world.value(KEYS), "peer4a")
		end)
	end)
end)

helpers.describe("the purge of another computer, read again", function()
	--- Imports a purge, then counts five characters of this Mac on the day of that purge.
	--- @return function counted The characters of that day still there.
	local function counted_since_a_purge(world, ...)
		world.import(batch(system("peer", 1, "metrics_purge"), ...), 0)
		assert(select(2, sqlite(world.path, "INSERT INTO agg_app_day (device_id, date, app, chars) VALUES ('mine', '2026-03-01', 'Editor', 5);")))
		return function() return world.value("SELECT coalesce(sum(chars), 0) FROM agg_app_day;") end
	end
	local ACTIONS = "SELECT group_concat(action, ' ') FROM (SELECT action FROM events_system ORDER BY action, id);"

	helpers.it("does not apply its purge a second time to what was counted since", function()
		with_cache(function(world)
			local counted = counted_since_a_purge(world, shortcut("peer", 2, "a"))
			-- The new file numbers the purge otherwise, and gives its number to another row
			world.import(batch(system("peer", 1, "wake", 1), system("peer", 9, "metrics_purge"), shortcut("peer", 2, "a")), 0)
			helpers.assert_eq({ counted(), world.value(ACTIONS), world.value(KEYS) }, { "5", "metrics_purge wake", "peer2a" })
			world.import(batch(system("peer", 9, "metrics_purge")), 0)
			helpers.assert_eq({ counted(), world.value(ACTIONS) }, { "5", "metrics_purge" }, "nor a third time")
		end)
	end)

	helpers.it("does not either when the purge comes in a later piece of the new file", function()
		with_cache(function(world)
			local counted = counted_since_a_purge(world)
			local first = batch(shortcut("peer", 2, "a"))
			world.import(first, 0)
			world.import(batch(system("peer", 9, "metrics_purge")), #first)
			helpers.assert_eq({ counted(), world.value(ACTIONS), world.value(KEYS) }, { "5", "metrics_purge", "peer2a" })
		end)
	end)

	helpers.it("still applies a purge that is new, or another computer's", function()
		for _, purge in ipairs({ system("peer", 9, "metrics_purge", 1), system("mine", 9, "metrics_purge") }) do
			with_cache(function(world)
				local counted = counted_since_a_purge(world)
				world.import(batch(purge), 0)
				helpers.assert_eq({ counted(), world.value(ACTIONS) }, { "0", "metrics_purge metrics_purge" })
			end)
		end
	end)
end)

helpers.describe("another computer's rows, when SQLite has no temporary storage", function()
	--- @return table synced The devices whose rows came in.
	local function import(action)
		local synced
		with_cache(function(world)
			-- What holds a known purge back is a temporary object
			world.refuse = "TEMP"
			synced = world.import(batch(system("peer", 1, action)), 0)
		end)
		return synced
	end

	helpers.it("come in when they hold no purge, and wait when one could erase twice", function()
		if not AVAILABLE then return end
		helpers.assert_eq({ import("wake"), import("metrics_purge") }, { { "peer" }, {} })
	end)
end)
