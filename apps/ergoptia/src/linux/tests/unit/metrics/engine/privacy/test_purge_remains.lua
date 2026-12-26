--- tests/unit/metrics/engine/privacy/test_purge_remains.lua

--- ==============================================================================
--- MODULE: No Typed Character Outlives The History It Belonged To (Linux)
--- DESCRIPTION:
--- After « delete my data », asked here or on another computer, no file kept by
--- the statistics may still hold a word that was typed, finished or not. Every
--- file under the home is read as bytes, the synced ledger included.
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
	local list = assert(io.popen("find '" .. root .. "' -type f"))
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

--- Records the two words, lets the ledger export them, then runs `purge`.
--- @param purge function
--- @param journal string|nil A journal mode the store is switched to first.
local function after(purge, journal)
	local left
	Native.with(function(collector)
		local metrics_dir = Home.path("metrics")
		-- The cases share a home: a new store must not meet the last one's ledger
		os.execute("rm -rf '" .. metrics_dir .. "'")
		assert(collector.init(Home.options({ sqlite_path = Home.fresh_db(), metrics_dir = metrics_dir })))
		if journal then
			assert(require("metrics.engine.journal.sqlite_writer").exec_sql("PRAGMA journal_mode = " .. journal .. ";"))
		end
		require("tests.support.metrics.consent_fixture").enable(collector)
		type_now(collector, WHOLE .. " " .. HALF)
		Native.flush(collector)
		local root = Home.path("")
		require("core.events.input_activity")._reset()
		local function exported()
			for _, found in ipairs(holders(root)) do
				if found:find("data.sql holds", 1, true) then return true end
			end
			return false
		end
		helpers.assert_true(tick(collector, exported), "the words are in data.sql before the purge")
		purge(collector, metrics_dir)
		-- This device's own file follows a purge from another computer
		tick(collector, function() return #holders(root) == 0 end)
		left = holders(root)
	end)
	return left
end


--- Purges as the dashboard does.
local function purge_here(collector)
	local answered
	assert(collector.request_metrics_maintenance("purge", function(success) answered = success end))
	helpers.assert_true(tick(collector, function() return answered ~= nil end), "the purge is answered")
	helpers.assert_eq(answered, true)
end

--- Purges as another computer does, and waits for it to arrive.
local function purge_there(collector, metrics_dir)
	local generation = collector.purge_generation()
	purge_elsewhere(metrics_dir)
	helpers.assert_true(tick(collector, function() return collector.purge_generation() > generation end),
		"the purge arrives")
end

--- Runs the body against a sqlite3 whose build leaves deleted rows in place: every
--- connection starts with secure_delete off, as on a system compiled without it.
local function without_secure_delete(body)
	local Owned = require("settings.engine.preferences.owned_programs")
	local real_path = Owned.path
	local wrapper = os.tmpname()
	local file = assert(io.open(wrapper, "w"))
	assert(file:write("#!/bin/sh\nexec '" .. real_path("sqlite3") .. "' -cmd '.output /dev/null' "
		.. "-cmd 'PRAGMA secure_delete = OFF;' -cmd '.output stdout' \"$@\"\n") and file:close())
	assert(os.execute("chmod 700 '" .. wrapper .. "'"))
	Owned.path = function(name)
		if name == "sqlite3" then return wrapper end
		return real_path(name)
	end
	local ok, reason = xpcall(body, debug.traceback)
	Owned.path = real_path
	os.remove(wrapper)
	if not ok then error(reason, 0) end
end

helpers.describe("a purge whose data.sql cannot be replaced (Linux)", function()
	Home.it("is answered as recorded and unfinished, never as done (purge-file-refused)", function()
		local real = os.rename
		local answered
		local ok, failure = pcall(after, function(collector)
			os.rename = function(source, destination)
				if destination:match("/data%.sql$") then return nil, "read-only file system" end
				return real(source, destination)
			end
			assert(collector.request_metrics_maintenance("purge", function(success, _, recorded)
				answered = { success, recorded }
			end))
			helpers.assert_true(tick(collector, function() return answered ~= nil end), "the purge is answered")
		end)
		os.rename = real
		assert(ok, failure)
		helpers.assert_eq(answered, { false, true })
	end)
end)

local BUILDS = {
	{ "as installed", function(body) body() end },
	{ "built without secure_delete", without_secure_delete },
	{ "built without it, behind a write-ahead log", without_secure_delete, "WAL" },
}

helpers.describe("what a purge leaves of the typed words (Linux)", function()
	for _, build in ipairs(BUILDS) do
		for _, asked in ipairs({ { "asked here", purge_here }, { "from another computer", purge_there } }) do
			Home.it("leaves no character of them after a purge " .. asked[1] .. ", SQLite " .. build[1], function()
				build[2](function() helpers.assert_eq(after(asked[2], build[3]), {}) end)
			end)
		end
	end
end)
