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
local Files = require("tests.support.metrics.purge_files")

local WHOLE, HALF = Files.WHOLE, Files.HALF
local type_now, holders, purge_elsewhere, tick = Files.type_now, Files.holders, Files.purge_elsewhere, Files.tick

--- Records the two words, lets the ledger export them, then runs `purge`.
--- @param purge function Returns false when the files keep the words, so nothing is awaited.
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
		if purge(collector, metrics_dir) ~= false then
			-- This device's own file follows a purge from another computer
			tick(collector, function() return #holders(root) == 0 end)
		end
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

--- Writes a file of its own under the temporary directory.
--- @param text string
--- @return string Its path.
local function temporary(text)
	local path = os.tmpname()
	local file = assert(io.open(path, "w"))
	assert(file:write(text) and file:close())
	return path
end

--- Runs the body against a sqlite3 whose build leaves deleted rows in place: every
--- connection starts with secure_delete off, as on a system compiled without it.
--- The setting comes from a start file, the last one named being the one read: since
--- SQLite 3.53, a `-cmd` holding SQL ends a `-bail` shell before its standard input.
local function without_secure_delete(body)
	local Owned = require("settings.engine.preferences.owned_programs")
	local real_path = Owned.path
	local start = temporary(".output /dev/null\nPRAGMA secure_delete = OFF;\n.output stdout\n")
	local wrapper = temporary("#!/bin/sh\nexec '" .. real_path("sqlite3") .. "' \"$@\" -init '" .. start .. "'\n")
	assert(os.execute("chmod 700 '" .. wrapper .. "'"))
	Owned.path = function(name)
		if name == "sqlite3" then return wrapper end
		return real_path(name)
	end
	local ok, reason = xpcall(function()
		local answer = assert(io.popen("echo 'PRAGMA secure_delete;' | '" .. wrapper .. "' -batch -bail -init /dev/null :memory:"))
		local setting = answer:read("*a")
		answer:close()
		helpers.assert_eq(setting, "0\n", "this sqlite3 leaves deleted rows in place and still reads its input")
		body()
	end, debug.traceback)
	Owned.path = real_path
	os.remove(wrapper)
	os.remove(start)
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
			return false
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
