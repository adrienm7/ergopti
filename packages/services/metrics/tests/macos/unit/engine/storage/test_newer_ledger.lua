--- tests/unit/metrics/engine/storage/test_newer_ledger.lua

--- A ledger a newer app wrote is left alone: a sibling's is not imported, and
--- this device's is not extended. Nothing read the version its header states.
local Helpers = require("tests.helpers")
local ContentDigest = require("tests.support.content_digest")
local RunloopTimers = require("tests.support.runloop_timers")
local Fixture = require("tests.support.keystats.metrics_ignore_fixture")
local LedgerVersion = require("metrics.engine.journal.ledger_version")

local NEWER = "-- ergopti metrics — device d — schema_version " .. (LedgerVersion.VERSION + 1) .. "\n"

local BATCH = "\nBEGIN TRANSACTION;\nINSERT OR IGNORE INTO events_later VALUES (1);\nCOMMIT;\n"

--- Syncs one sibling through each of its ledgers in turn, to the end of each.
--- @param ledgers string[]
--- @return string[] applied The SQL that reached the store.
--- @return string[] warnings
local function sync(ledgers)
	local applied, warnings = {}, {}
	Helpers.with_stub_scope({ "core.logger.engine.logger", "core.fs.engine.dir", "metrics.engine.reader.export",
		"diagnostics.adapters.foreign_ledger_snapshot" }, function()
		local logger = Helpers.make_logger_stub()
		logger.warn = function(_, format, ...) warnings[#warnings + 1] = string.format(format, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.engine.dir"] = { try_entries = function() return { "sibling" }, true end }
		local db = {}
		function db:prepare() return { bind_values = function() end, step = function() end, finalize = function() end } end
		function db:nrows()
			local served = false
			return function()
				if not served then served = true; return { imported_data_sql_size = 0 } end
			end
		end
		function db:exec(sql)
			if sql:find("events_later", 1, true) then applied[#applied + 1] = sql end
			return 0
		end
		local ledger
		local runloop = RunloopTimers.create()
		local export = Helpers.load_with_stubs("metrics.engine.reader.export", { hash = ContentDigest.create(),
			timer = runloop.api, fs = { attributes = function() return { size = #ledger } end } })
		export.init({ paths = { metrics_dir = "/owned/" }, device_id = "local", get_db = function() return db end })
		local original = io.open
		io.open = function(path)
			local content = path:match("/device%.json$") and '{"device_id":"sibling"}' or ledger
			local at = 0
			return {
				seek = function(_, _, offset) at = offset; return offset end,
				read = function(_, count)
					local bytes = type(count) == "number" and content:sub(at + 1, at + count) or content
					at = at + #bytes
					return bytes
				end,
				close = function() return true end,
			}
		end
		local ok, err = pcall(function()
			for _, current in ipairs(ledgers) do
				ledger = current
				export.sync_foreign_data_sql()
				runloop.drain()
				export.sync_foreign_data_sql()
			end
		end)
		io.open = original
		assert(ok, err)
	end)
	return applied, warnings
end

Helpers.describe("a metrics ledger of a newer app", function()
	Helpers.it("ledger-version-foreign: is not imported, and the log says once to update", function()
		local applied, warnings = sync({ NEWER .. BATCH, NEWER .. BATCH .. BATCH })
		Helpers.assert_eq(applied, {})
		Helpers.assert_eq(#warnings, 1)
		Helpers.assert_contains(warnings[1], "update the app")
	end)

	Helpers.it("ledger-version-foreign: is imported once this app reads its version", function()
		local readable = LedgerVersion.header("sibling") .. BATCH
		Helpers.assert_eq((sync({ NEWER .. BATCH, readable })), { readable })
	end)

	Helpers.it("ledger-version-local: is neither extended nor replaced", function()
		Fixture.run(function(f)
			local path = f.metrics .. "/by_device/device/data.sql"
			f.write(path, NEWER)
			Helpers.assert_eq(f.init(), false)
			Helpers.assert_eq(f.cache_path, nil)
			Helpers.assert_contains(f.errors[#f.errors], "update the app")
			Helpers.assert_eq(f.files.read(path), NEWER)
		end)
	end)
end)
