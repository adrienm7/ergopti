--- tests/unit/metrics/engine/journal/id_repair/test_import_without_a_purge.lua

--- ==============================================================================
--- MODULE: Another Mac's Rows When SQLite Has No Temporary Storage
--- DESCRIPTION:
--- A purge read again is held back by a temporary trigger. A piece of another
--- Mac's history that holds no purge needs none: its rows must come in even when
--- SQLite refuses its temporary storage.
--- ==============================================================================

local helpers = require("tests.helpers")

local SNAPSHOT = "diagnostics.adapters.foreign_ledger_snapshot"
local MODULES = { "metrics.engine.reader.export", "core.logger.engine.logger", "core.fs.engine.dir", SNAPSHOT }

--- Imports one batch of another Mac into a cache that refuses temporary objects.
--- @return table synced The devices whose rows came in.
local function import(action)
	local ledger = "BEGIN TRANSACTION;\nINSERT OR IGNORE INTO events_system (device_id, id, ts, action) VALUES ('peer', 1, "
		.. "'2026-03-04 10:00:00.000', '" .. action .. "');\nCOMMIT;\n"
	local real_open, preloaded, synced = io.open, package.preload[SNAPSHOT], nil
	local db = { prepare = function() return nil end, errmsg = function() return "unable to open a temporary database file" end,
		nrows = function(_, sql)
			local rows = sql:find("imported_data_sql_size", 1, true) and { { imported_data_sql_size = 0 } } or {}
			return function() return table.remove(rows) end
		end,
		exec = function(_, sql) return sql:find("TEMP", 1, true) and 14 or 0 end }
	local ok, failure = pcall(helpers.with_fresh_modules, MODULES, function()
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		package.loaded["core.fs.engine.dir"] = { try_entries = function() return { "peer" }, true end }
		package.preload[SNAPSHOT] = function() return { open = function(_, _, offset) return { handle = {}, expected_offset = offset } end,
			start = function() return true end, close = function() return true end,
			poll = function(reader)
				reader.handle = nil
				return "ready", { chunk = ledger, offset = 0, applied_to = #ledger, digest = "d" }
			end } end
		local Export = helpers.load_with_stubs("metrics.engine.reader.export", { fs = { attributes = function()
			return { size = #ledger }
		end } })
		Export.init({ paths = { metrics_dir = "/m/" }, device_id = "mine", get_db = function() return db end })
		io.open = function(path, mode)
			if path ~= "/m/by_device/peer/device.json" then return real_open(path, mode) end
			return { read = function() return '{"device_id":"peer"}' end, close = function() return true end }
		end
		synced = Export.sync_foreign_data_sql()
	end)
	io.open, package.preload[SNAPSHOT] = real_open, preloaded
	if not ok then error(failure, 0) end
	return synced
end

helpers.describe("another Mac's rows, without temporary storage", function()
	helpers.it("come in when they hold no purge", function() helpers.assert_eq(import("wake"), { "peer" }) end)

	helpers.it("wait when they hold a purge, which could erase twice", function() helpers.assert_eq(import("metrics_purge"), {}) end)
end)
