--- tests/unit/metrics/engine/privacy/test_purge_imported.lua

--- ==============================================================================
--- MODULE: A Purge From Another Computer Removes The Saved Copies (Linux)
--- DESCRIPTION:
--- A purge asked on another computer arrives in its ledger and empties the
--- store here. Ergopti Studio shows its saved read at once, so that file must
--- go too, and only once: the read saved afterwards holds no purged word.
--- A real sqlite3, the real writer and the real importer run.
--- ==============================================================================

local helpers = require("tests.helpers")
local Home = require("tests.support.metrics.home_fixture")
local Native = require("tests.support.metrics.native_fixture")

local OTHER = "0b6f4c1e-3a2d-4f5b-9c8e-1d2e3f4a5b6c"
local WAIT_MS = 20000

--- @param path string
--- @param text string
local function write(path, text)
	local handle = assert(io.open(path, "wb"))
	assert(handle:write(text))
	handle:close()
end

--- @param path string
--- @return boolean
local function exists(path)
	local handle = io.open(path, "rb")
	if handle then handle:close() end
	return handle ~= nil
end

--- The ledger of another computer whose user purged the history.
--- @param metrics_dir string
local function purge_elsewhere(metrics_dir)
	local folder = metrics_dir .. "/by_device/" .. OTHER
	assert(os.execute("mkdir -p '" .. folder .. "'"))
	write(folder .. "/device.json", string.format('{"device_id":"%s","name":"Other","os":"linux",'
		.. '"os_version":"6","host_signature":"sig","created_at":"2026-11-01 08:00:00.000","schema_version":1}\n', OTHER))
	write(folder .. "/data.sql", "-- ergopti metrics — device " .. OTHER .. " — schema_version 1\n"
		.. "-- This file is APPEND-ONLY. Do not edit by hand.\nPRAGMA foreign_keys = OFF;\n"
		.. "\n-- === ingest batch 2026-11-06 09:00:00 (offset 0 -> 1, 1 entry(ies)) ===\nBEGIN TRANSACTION;\n"
		.. "INSERT OR IGNORE INTO events_system (device_id, id, ts, date, action, metadata_json) VALUES ('" .. OTHER
		.. "', 1, '2099-01-01 10:00:00.000', '2099-01-01', 'metrics_purge', '{\"utc\":\"2099-01-01 10:00:00.000\"}');"
		.. "\nCOMMIT;\n")
end

--- Ticks the ledger as the daemon does until `done()` or the time is spent.
local function tick(collector, done)
	local uv = require("luv")
	local deadline = uv.hrtime() + WAIT_MS * 1000000
	while uv.hrtime() < deadline and not done() do
		collector.pump_ledger()
		uv.run("nowait")
		uv.sleep(5)
	end
	return done()
end

helpers.describe("a purge imported from another computer (Linux)", function()

	Home.it("removes this computer's saved read, once (purge-imported)", function()
		Native.with(function(collector)
			local metrics_dir = Home.path("metrics")
			assert(collector.init(Home.options({ sqlite_path = Home.fresh_db(), metrics_dir = metrics_dir })))
			require("tests.support.metrics.consent_fixture").enable(collector)
			local now = require("core.logger.engine.monotonic").now_ms()
			for index, char in ipairs({ "s", "e", "c", "r", "e", "t", " " }) do
				collector.on_keydown(char, now - (8 - index) * 100, "editor")
			end
			Native.flush(collector)
			local saved = require("metrics.engine.view.studio_ngrams").snapshot_path(Home.path("metrics.sqlite"))
			write(saved, "a read holding the word secret")
			require("core.events.input_activity")._reset()
			local generation = collector.purge_generation()

			purge_elsewhere(metrics_dir)
			helpers.assert_true(tick(collector, function() return not exists(saved) end), "the saved read is gone")
			helpers.assert_true(collector.purge_generation() > generation, "readers under way start over")

			-- A read saved after the purge holds nothing deleted: it stays
			write(saved, "a later read")
			local interval = require("core.timing.engine.timings").ms("keystats", "ledger_import_interval_ms")
			local Monotonic = require("core.logger.engine.monotonic")
			local real = Monotonic.now_ms
			Monotonic.now_ms = function() return real() + 2 * interval end
			local scans = 0
			local ok, failure = pcall(tick, collector, function() scans = scans + 1 return scans > 40 end)
			Monotonic.now_ms = real
			assert(ok, failure)
			helpers.assert_true(exists(saved), "the same purge removes nothing again")
		end)
	end)

end)
