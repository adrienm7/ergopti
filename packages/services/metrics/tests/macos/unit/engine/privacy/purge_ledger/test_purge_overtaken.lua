--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_overtaken.lua

--- ==============================================================================
--- MODULE: A Purge Asked While Another One Is Applied
--- DESCRIPTION:
--- The rewrite of data.sql for one purge can still be waiting for the disk when
--- a second purge reaches the cache. The second is answered only once its own
--- text left every file, not when the first one ends.
--- ==============================================================================

local helpers = require("tests.helpers")
local lfs = require("lfs")
local World = require("tests.support.metrics.purge_ledger_world")

local HEADER = "-- ergopti metrics — device d — schema_version 2\nPRAGMA foreign_keys = OFF;\n"
local FIRST = { ts = "2030-01-01 10:00:00.000", utc = "2030-01-01 10:00:00.000", utc_offset_min = 0 }
local SECOND = { ts = "2030-01-02 10:00:00.000", utc = "2030-01-02 10:00:00.000", utc_offset_min = 0 }
local BETWEEN = "2030-01-01 12:00:00.000"

local function batch(ts, text)
	return string.format("\n-- === ingest batch %s (offset 0 -> 9, 1 entry(ies)) ===\nBEGIN TRANSACTION;\n"
		.. "INSERT OR IGNORE INTO events_typing (device_id, id, ts, date, text, utc_offset_min) VALUES "
		.. "('d', 1, '%s', '%s', '%s', 0);\nCOMMIT;\n", ts, ts, ts:sub(1, 10), text)
end

--- Loaded over the ports of the case.
local FRESH = { "metrics.engine.journal.purge_copy", "metrics.engine.journal.purge_sources", "core.fs.adapters.ledger_rewrite_files",
	"core.fs.adapters.ledger_append", "core.fs.adapters.ledger_scrub", "core.fs.adapters.file_system", "core.fs.engine.dir",
	"core.process.adapters.shell_runner" }

--- A cache that answers the purges it holds and keeps what is recorded.
local function cache()
	local db = { purges = {}, meta = {} }
	function db:nrows(sql)
		local rows = {}
		if sql:find("COUNT(*)", 1, true) then rows[1] = { mark = #self.purges .. ":" .. #self.purges }
		elseif sql:find("json_extract", 1, true) then rows = self.purges
		elseif self.recorded then rows[1] = { value = self.recorded } end
		local index = 0
		return function() index = index + 1 return rows[index] end
	end
	function db:exec(sql)
		self.recorded = sql:match("INSERT OR REPLACE INTO meta.*VALUES%('[^']+', '([^']*)'%)") or self.recorded
		return 0
	end
	return db
end

helpers.describe("a purge that arrives while an older one is applied", function()
	helpers.it("is answered once its own text left data.sql", function()
		local folder = os.tmpname()
		os.remove(folder)
		assert(os.execute("mkdir -p '" .. folder .. "/device-a'"))
		local paths = { data_sql_path = folder .. "/device-a/data.sql", today_log_path = folder .. "/device-a/today.log" }
		World.append(paths.data_sql_path, HEADER .. batch("2029-01-01 10:00:00.000", "oldword") .. batch(BETWEEN, "betweenword")
			.. batch("2031-01-01 10:00:00.000", "keptword"))
		local ok, failure = pcall(helpers.with_fresh_modules, FRESH, function()
			local flushes = {}
			package.loaded["core.process.adapters.shell_runner"] = { spawn = function(_, _, on_exit)
				return { start = function() flushes[#flushes + 1] = on_exit return true end }
			end }
			-- No other process appends here: the move needs no append journal
			package.loaded["core.fs.adapters.ledger_append"] = { replace = function(path, stage)
				return os.rename(stage, path) and "done" or nil
			end }
			local PurgeLedger = helpers.load_with_stubs("metrics.engine.journal.purge_ledger", {
				fs = { attributes = lfs.attributes, dir = lfs.dir, symlinkAttributes = lfs.symlinkattributes },
			})
			local PurgeCopy, told = require("metrics.engine.journal.purge_copy"), 0
			PurgeCopy.attach(function() return { purged = function() told = told + 1 return true end } end)
			local db = cache()
			db.purges = { FIRST }
			local writer = { db = db, paths = paths, is_idle = function() return true end, settled = function() end }
			local status
			for _ = 1, 10 do status = PurgeLedger.advance(writer) end
			helpers.assert_eq({ status, #flushes }, { "running", 1 }, "the first rewrite waits for the disk")
			db.purges = { FIRST, SECOND }
			for _ = 1, 50 do
				while #flushes > 0 do table.remove(flushes)(0, "", "") end
				status = PurgeLedger.advance(writer)
				if status ~= "running" then break end
			end
			helpers.assert_eq(status, "done")
			local ledger = World.read(paths.data_sql_path)
			for word, stays in pairs({ oldword = false, betweenword = false, keptword = true }) do
				helpers.assert_eq(ledger:find(word, 1, true) ~= nil, stays, word)
			end
			helpers.assert_eq({ db.recorded, told }, { "2:2", 2 }, "each rewrite is recorded and told once")
		end)
		os.execute("rm -rf '" .. folder .. "'")
		if not ok then error(failure, 0) end
	end)
end)
