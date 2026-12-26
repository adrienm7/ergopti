--- tests/unit/metrics/engine/privacy/test_purge_remains.lua

--- ==============================================================================
--- MODULE: No Typed Character Outlives The History It Belonged To (Linux)
--- DESCRIPTION:
--- After « delete my data », asked here or on another computer, no file kept by
--- the statistics may still hold a word that was typed, finished or not. Every
--- file under the home is read as bytes. The synced ledger is left out: its
--- erasure is a decision still to be made.
--- ==============================================================================

local helpers = require("tests.helpers")
local Home = require("tests.support.metrics.home_fixture")
local Native = require("tests.support.metrics.native_fixture")

local OTHER = "0b6f4c1e-3a2d-4f5b-9c8e-1d2e3f4a5b6c"
local WHOLE, HALF = "zorglubian", "quixot"

local function type_now(collector, text)
	local now = require("core.logger.engine.monotonic").now_ms()
	for index = 1, #text do
		collector.on_keydown(text:sub(index, index), now - (#text - index) * 100, "editor")
	end
end

--- Every file under a folder that still holds one of the typed words.
local function holders(root)
	local found = {}
	local list = assert(io.popen("find '" .. root .. "' -type f ! -name data.sql"))
	for path in list:lines() do
		local handle = io.open(path, "rb")
		if handle then
			local bytes = handle:read("*a")
			handle:close()
			for _, word in ipairs({ WHOLE, HALF }) do
				if bytes:find(word, 1, true) then found[#found + 1] = path:sub(#root + 1) .. " holds " .. word end
			end
		end
	end
	list:close()
	table.sort(found)
	return found
end

--- The ledger of another computer whose user deleted the history.
local function purge_elsewhere(metrics_dir)
	local folder = metrics_dir .. "/by_device/" .. OTHER
	assert(os.execute("mkdir -p '" .. folder .. "'"))
	local function write(name, text)
		local handle = assert(io.open(folder .. "/" .. name, "wb"))
		assert(handle:write(text))
		handle:close()
	end
	write("device.json", string.format('{"device_id":"%s","name":"Other","os":"linux",'
		.. '"os_version":"6","host_signature":"sig","created_at":"2026-11-01 08:00:00.000","schema_version":1}\n', OTHER))
	write("data.sql", "-- ergopti metrics — device " .. OTHER .. " — schema_version 1\n"
		.. "PRAGMA foreign_keys = OFF;\n"
		.. "\n-- === ingest batch 2026-11-06 09:00:00 (offset 0 -> 1, 1 entry(ies)) ===\nBEGIN TRANSACTION;\n"
		.. "INSERT OR IGNORE INTO events_system (device_id, id, ts, date, action, metadata_json) VALUES ('" .. OTHER
		.. "', 1, '2099-01-01 10:00:00.000', '2099-01-01', 'metrics_purge', '{\"utc\":\"2099-01-01 10:00:00.000\"}');"
		.. "\nCOMMIT;\n")
end

--- Records the two words, lets the ledger export them, then runs `purge`.
local function after(purge)
	local left
	Native.with(function(collector)
		local metrics_dir = Home.path("metrics")
		assert(collector.init(Home.options({ sqlite_path = Home.fresh_db(), metrics_dir = metrics_dir })))
		require("tests.support.metrics.consent_fixture").enable(collector)
		type_now(collector, WHOLE .. " " .. HALF)
		Native.flush(collector)
		local root = Home.path("")
		helpers.assert_true(#holders(root) > 0, "the words are stored before the purge")
		require("core.events.input_activity")._reset()
		purge(collector, metrics_dir, root)
		Native.flush(collector)
		left = holders(root)
	end)
	return left
end

local function tick(collector, done)
	local uv = require("luv")
	local deadline = uv.hrtime()
		+ require("core.timing.engine.timings").ms("keystats", "sqlite_operation_timeout_ms") * 1000000
	while uv.hrtime() < deadline and not done() do
		collector.pump_flush()
		collector.pump_ledger()
		uv.run("nowait")
		uv.sleep(5)
	end
	return done()
end

helpers.describe("what a purge leaves of the typed words (Linux)", function()
	Home.it("leaves no character of them after a purge asked here (purge-remains-own)", function()
		helpers.assert_eq(after(function(collector)
			local answered
			assert(collector.request_metrics_maintenance("purge", function(success) answered = success end))
			helpers.assert_true(tick(collector, function() return answered ~= nil end), "the purge is answered")
			helpers.assert_eq(answered, true)
		end), {})
	end)

	Home.it("leaves no character of them after a purge from another computer (purge-remains-synced)", function()
		helpers.assert_eq(after(function(collector, metrics_dir)
			local generation = collector.purge_generation()
			purge_elsewhere(metrics_dir)
			helpers.assert_true(tick(collector, function() return collector.purge_generation() > generation end),
				"the purge arrives")
		end), {})
	end)
end)
