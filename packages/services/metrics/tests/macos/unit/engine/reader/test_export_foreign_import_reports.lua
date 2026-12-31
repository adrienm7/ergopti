--- tests/unit/metrics/engine/reader/test_export_foreign_import_reports.lua

--- ==============================================================================
--- MODULE: What The Import Of Another Computer's Ledger Says
--- DESCRIPTION:
--- The other computers of a shared metrics folder are read into this Mac's cache.
--- When one is left out, the dashboard silently lacks its typing: the answer and
--- the log are all that says which step refused, and a file or a statement kept
--- open would hold the shared folder or the cache.
--- ==============================================================================

local helpers = require("tests.helpers")
local Disk = require("tests.support.metrics.writer_disk_fixture")

local SNAPSHOT = "diagnostics.adapters.foreign_ledger_snapshot"
local MODULES = { "metrics.engine.reader.export", "core.logger.engine.logger", "core.fs.engine.dir",
	"core.fs.adapters.file_system", SNAPSHOT }
local BATCH = "BEGIN TRANSACTION;\nCOMMIT;\n"

local function identity(id) return '{"device_id":"' .. id .. '"}' end

--- The verified reader: scripted by world.poll, kept open while world.keep_reader.
local function snapshot(world)
	return {
		open = function(path)
			world.opened[#world.opened + 1] = path
			if world.no_reader then return nil, "open" end
			return { handle = {}, expected_offset = world.row and world.row.imported_data_sql_size }, world.open_failure
		end,
		start = function() return not world.refuse_start end,
		poll = function(reader)
			if not reader.handle then return "cancelled" end
			local status, receipt = world.poll()
			-- A finished reading has already let go of the file
			if status ~= "pending" then reader.handle = nil end
			return status, receipt
		end,
		close = function(reader)
			if world.keep_reader then return false end
			reader.handle = nil
			world.closes = world.closes + 1
			return true
		end,
	}
end

--- The cache: one device row, and an exec that world.refuse makes fail.
local function cache(world)
	return {
		prepare = function()
			return { bind_values = function() end, step = function() end,
				finalize = function() world.finalized = world.finalized + 1 end }
		end,
		nrows = function(_, sql)
			local rows, index = { sql:find("sqlite_master", 1, true) and { name = "events_typing" } or world.row }, 0
			return function() index = index + 1; return rows[index] end
		end,
		exec = function(_, sql)
			world.executed[#world.executed + 1] = sql
			return world.refuse and 1 or 0
		end,
		errmsg = function() return nil end,
	}
end

--- @param world table Changes to the default world of one readable sibling, "peer".
--- @param body function fn(world); world.sync(on_applied) runs one import.
local function with_import(world, body)
	local defaults = { metrics_dir = "/m/", entries = { "peer" }, json = { peer = identity("peer") }, attributes = { size = 100 },
		row = { imported_data_sql_size = 0 }, opened = {}, executed = {}, logs = {}, finalized = 0, closed = 0, closes = 0,
		poll = function() return "ready", { chunk = BATCH, offset = 0, applied_to = #BATCH, digest = "d" } end }
	for name, value in pairs(defaults) do if world[name] == nil then world[name] = value end end
	helpers.with_fresh_modules(MODULES, function()
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "error", "warn", "info", "debug" }) do
			logger[level] = function(_, message, ...) world.logs[#world.logs + 1] = level .. " " .. string.format(message, ...) end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.engine.dir"] = { try_entries = function() return world.entries, true end }
		package.loaded["core.fs.adapters.file_system"] = { classify_no_follow = function() return nil, "absent" end }
		local previous, real_open = package.preload[SNAPSHOT], io.open
		package.preload[SNAPSHOT] = function() return snapshot(world) end
		local ok, failure = pcall(function()
			local export = helpers.load_with_stubs("metrics.engine.reader.export", { fs = { attributes = function()
				return not world.folder_gone and world.attributes or nil
			end } })
			world.db = world.db or cache(world)
			if not world.unstarted then
				export.init({ paths = { metrics_dir = world.metrics_dir or nil }, device_id = "mine",
					get_db = function() return world.db or nil end })
			end
			function world.sync(on_applied)
				io.open = function(path, mode)
					local folder = path:match("/by_device/(.+)/device%.json$")
					if not folder then return real_open(path, mode) end
					local text = world.json[folder]
					return text and { read = function(_, format)
						assert(format == "*a", "bad argument #1 to 'read' (invalid format)")
						return text
					end, close = function() world.closed = world.closed + 1 return true end }
				end
				local called, synced, reason = pcall(export.sync_foreign_data_sql, on_applied)
				io.open = real_open
				assert(called, synced)
				return synced, reason
			end
			body(world)
		end)
		package.preload[SNAPSHOT] = previous
		if not ok then error(failure, 0) end
	end)
end

--- @return boolean said Whether a line of the log holds a text.
local function said(world, text)
	for _, line in ipairs(world.logs) do if line:find(text, 1, true) then return true end end
	return false
end

helpers.describe("the answer of an import that could not run", function()
	helpers.it("names the call made before the start", function()
		with_import({ unstarted = true }, function(world)
			helpers.assert_eq(world.sync(), {})
			helpers.assert_true(said(world, "error 'sync_foreign_data_sql' called before"))
		end)
	end)

	for name, change in pairs({
		["the cache closed"] = function(world) world.db = false end,
		["the shared folder disappeared"] = function(world) world.folder_gone = true end,
	}) do
		helpers.it("says a reading is still open after " .. name, function()
			with_import({ poll = function() return "pending" end }, function(world)
				helpers.assert_eq(world.sync(), {}, "the reading has begun")
				world.keep_reader = true
				change(world)
				helpers.assert_eq({ world.sync() }, { nil, "foreign verification reader cleanup refused" })
			end)
		end)
	end

	helpers.it("says another sibling's reading is still open after the rebuild replaced the cache", function()
		with_import({ entries = { "slow", "peer" }, json = { slow = identity("slow"), peer = identity("peer") } }, function(world)
			local ready = world.poll
			world.poll = function()
				world.poll = ready
				return "pending"
			end
			local synced, reason = world.sync(function()
				world.keep_reader, world.db = true, cache(world)
				return true
			end)
			helpers.assert_eq({ synced, reason }, { nil, "foreign verification reader cleanup refused" })
			helpers.assert_eq(world.executed, { BATCH }, "the replaced cache keeps its old position")
		end)
	end)

	for name, folder in pairs({ ["no shared folder"] = false, ["an empty path"] = "" }) do
		helpers.it("does not take " .. name .. " for a folder without siblings", function()
			with_import({ metrics_dir = folder, folder_gone = true }, function(world)
				helpers.assert_eq({ world.sync() }, { nil, "foreign metrics directory is unavailable" })
			end)
		end)
	end
end)

helpers.describe("what an import reads of a sibling", function()
	helpers.it("never takes the folder itself or its parent for a computer", function()
		with_import({ entries = { ".", ".." }, json = { ["."] = identity("."), [".."] = identity("..") } }, function(world)
			helpers.assert_eq({ world.sync(), world.opened }, { {}, {} })
		end)
	end)

	helpers.it("leaves neither the identity file nor its statement open", function()
		with_import({}, function(world)
			helpers.assert_eq(world.sync(), { "peer" })
			helpers.assert_eq({ world.closed, world.finalized }, { 1, 1 })
		end)
	end)

	helpers.it("reads a ledger of one byte, but not one whose size is unknown", function()
		with_import({ attributes = { size = 1 }, poll = function() return "pending" end }, function(world)
			world.sync()
			helpers.assert_eq(world.opened, { "/m/by_device/peer/data.sql" })
		end)
		with_import({ attributes = {} }, function(world)
			helpers.assert_eq({ world.sync(), world.opened }, { {}, {} })
		end)
	end)

	helpers.it("goes on from a position that is an odd number of bytes", function()
		with_import({ row = { imported_data_sql_size = 41 } }, function(world)
			helpers.assert_eq(world.sync(), { "peer" })
		end)
	end)

	helpers.it("records the sibling under its own names in the cache", function()
		if os.execute("command -v sqlite3 >/dev/null 2>&1") ~= true then return end
		local path = os.tmpname()
		Disk.sql(path, Disk.schema())
		local db = {
			prepare = function(_, sql)
				if not pcall(Disk.sql, path, "EXPLAIN " .. sql:gsub("%?", "'x'") .. ";") then return nil end
				local values
				return { bind_values = function(_, ...) values = { ... } end, finalize = function() end,
					step = function()
						local index = 0
						Disk.sql(path, sql:gsub("%?", function() index = index + 1 return "'" .. values[index] .. "'" end) .. ";")
					end }
			end,
			nrows = function(_, sql)
				local rows, index = Disk.rows(path, sql), 0
				return function() index = index + 1; return rows[index] end
			end,
			exec = function(_, sql) return pcall(Disk.sql, path, sql) and 0 or 1 end,
			errmsg = function() return "refused" end,
		}
		local ok, failure = pcall(with_import, { db = db, json = { peer = '{"device_id":"peer","name":"Studio","os":"linux",'
			.. '"os_version":"41","host_signature":"h","created_at":"2026-01-01"}' } }, function(world)
			helpers.assert_eq(world.sync(), { "peer" }, table.concat(world.logs, "\n"))
			helpers.assert_eq(Disk.rows(path, "SELECT device_id, name, os, os_version, host_signature, created_at, "
				.. "imported_data_sql_size AS size FROM devices"), { { device_id = "peer", name = "Studio", os = "linux",
				os_version = "41", host_signature = "h", created_at = "2026-01-01", size = #BATCH } })
		end)
		os.remove(path)
		if not ok then error(failure, 0) end
	end)
end)

helpers.describe("a reading of a sibling that did not finish", function()
	for name, change in pairs({
		["its file could not be read or closed"] = { open_failure = "seek" },
		["its timer was refused"] = { refuse_start = true },
	}) do
		helpers.it("is closed and begun again after " .. name, function()
			with_import(change, function(world)
				helpers.assert_eq(world.sync(), {})
				helpers.assert_eq(#world.logs, 1, "one line says why")
				world.open_failure, world.refuse_start = nil, nil
				helpers.assert_eq(world.sync(), { "peer" })
				helpers.assert_eq({ #world.opened, world.closes }, { 2, 1 })
			end)
		end)
	end

	helpers.it("says that its timer was refused", function()
		with_import({ refuse_start = true }, function(world)
			world.sync()
			helpers.assert_true(said(world, "warn Foreign sync: verification scheduling failed; watermark preserved."))
		end)
	end)

	helpers.it("is never doubled while its file refuses to close", function()
		with_import({ open_failure = "seek" }, function(world)
			world.sync()
			world.open_failure, world.keep_reader = nil, true
			helpers.assert_eq({ world.sync(), #world.opened }, { {}, 1 })
		end)
	end)

	helpers.it("is dropped when the cache's position moved meanwhile", function()
		with_import({ poll = function() return "pending" end }, function(world)
			world.sync()
			world.row = { imported_data_sql_size = 8 }
			world.sync()
			helpers.assert_eq({ #world.opened, world.closes }, { 2, 1 })
			world.row, world.no_reader = { imported_data_sql_size = 16 }, true
			world.sync()
			world.sync()
			helpers.assert_eq(world.closes, 2, "a reading is closed once")
		end)
	end)

	helpers.it("begins again when the sibling's folder comes back", function()
		with_import({ poll = function() return "pending" end }, function(world)
			world.sync()
			world.entries = {}
			helpers.assert_eq({ world.sync(), world.closes }, { {}, 1 })
			world.entries = { "peer" }
			world.sync()
			helpers.assert_eq(#world.opened, 2)
		end)
	end)

	helpers.it("is reported when a removed sibling's file refuses to close", function()
		with_import({ poll = function() return "pending" end }, function(world)
			world.sync()
			world.entries, world.keep_reader = {}, true
			helpers.assert_eq({ world.sync() }, { nil, "foreign verification reader cleanup refused" })
		end)
	end)

	helpers.it("says again that a sibling needs an update once it was readable in between", function()
		local newer = function() return "refused", "written by a newer version" end
		with_import({ poll = newer }, function(world)
			local readable = function() return "ready", { chunk = "" } end
			for _, poll in ipairs({ newer, newer, readable, newer }) do
				world.poll = poll
				world.sync()
			end
			local line = "warn Foreign sync: a device is not imported: written by a newer version."
			helpers.assert_eq(world.logs, { line, line })
		end)
	end)
end)

helpers.describe("the log of an import that left a sibling out", function()
	for name, case in pairs({
		["a position that is no byte count"] = { { row = { imported_data_sql_size = -1 } },
			"warn Foreign sync: invalid committed source offset; import refused." },
		["bytes that do not end on a batch"] = { { poll = function()
			return "ready", { chunk = "x", offset = 0, applied_to = 1, digest = "d" }
		end }, "warn Foreign sync: verified batch boundary changed; watermark preserved." },
		["a batch the cache refuses without a reason"] = { { refuse = true }, "foreign exec failed: ?." },
	}) do
		helpers.it("names " .. name, function()
			with_import(case[1], function(world)
				helpers.assert_eq(world.sync(), {})
				helpers.assert_eq(#world.logs, 1, table.concat(world.logs, "\n"))
				helpers.assert_true(said(world, case[2]), world.logs[1])
			end)
		end)
	end

	helpers.it("counts the bytes it added, not those it already had", function()
		with_import({ row = { imported_data_sql_size = 40 }, poll = function()
			return "ready", { chunk = BATCH, offset = 40, applied_to = 40 + #BATCH, digest = "d" }
		end }, function(world)
			helpers.assert_eq(world.sync(), { "peer" })
			helpers.assert_eq(world.logs, { "debug Foreign sync: applied " .. #BATCH .. " byte(s)." })
		end)
	end)

	helpers.it("says a sibling is read again from its start, even after one byte", function()
		with_import({ row = { imported_data_sql_size = 1 } }, function(world)
			helpers.assert_eq(world.sync(), { "peer" })
			helpers.assert_true(said(world, "info Foreign sync: prior source prefix is unproved"))
		end)
	end)
end)
