--- tests/unit/metrics/engine/privacy/test_purge_imported.lua

--- ==============================================================================
--- MODULE: A Purge From Another Computer Removes The Saved Copies (Linux)
--- DESCRIPTION:
--- A purge asked on another computer arrives in its ledger and empties the
--- store here. The dashboard shows its saved read at once, so that file must
--- go too, and only once: the read saved afterwards holds no purged word.
--- A real sqlite3, the real writer and the real importer run.
--- ==============================================================================

local helpers = require("tests.helpers")
local Home = require("tests.support.metrics.home_fixture")
local Native = require("tests.support.metrics.native_fixture")
local Store = require("tests.support.metrics.engine.storage.real_store")

local OTHER = "0b6f4c1e-3a2d-4f5b-9c8e-1d2e3f4a5b6c"
local WAIT_MS = 20000
local FIRST_SCAN_MS = 2000
local INTERVAL_MS = require("core.timing.engine.timings").ms("keystats", "ledger_import_interval_ms")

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
--- @param instant string|nil UTC instant of the purge; far ahead by default.
local function purge_elsewhere(metrics_dir, instant)
	instant = instant or "2099-01-01 10:00:00.000"
	local folder = metrics_dir .. "/by_device/" .. OTHER
	assert(os.execute("mkdir -p '" .. folder .. "'"))
	write(folder .. "/device.json", string.format('{"device_id":"%s","name":"Other","os":"linux",'
		.. '"os_version":"6","host_signature":"sig","created_at":"2026-11-01 08:00:00.000","schema_version":1}\n', OTHER))
	write(folder .. "/data.sql", "-- ergopti metrics — device " .. OTHER .. " — schema_version 1\n"
		.. "-- This file is APPEND-ONLY. Do not edit by hand.\nPRAGMA foreign_keys = OFF;\n"
		.. "\n-- === ingest batch 2026-11-06 09:00:00 (offset 0 -> 1, 1 entry(ies)) ===\nBEGIN TRANSACTION;\n"
		.. "INSERT OR IGNORE INTO events_system (device_id, id, ts, date, action, metadata_json) VALUES ('" .. OTHER
		.. "', 1, '" .. instant .. "', '" .. instant:sub(1, 10) .. "', 'metrics_purge', '{\"utc\":\""
		.. instant .. "\"}');"
		.. "\nCOMMIT;\n")
end

--- Types characters a tenth of a second apart, the last one now.
local function type_now(collector, chars)
	local now = require("core.logger.engine.monotonic").now_ms()
	for index, char in ipairs(chars) do
		collector.on_keydown(char, now - (#chars - index) * 100, "editor")
	end
end

--- The sessions a crashed daemon would still be owed.
local OPEN_SESSIONS = "SELECT value FROM meta WHERE key LIKE 'open_walk%';"

--- Ticks the ledger as the daemon does until `done()` or the time is spent.
local function tick(collector, done, wait_ms)
	local uv = require("luv")
	local deadline = uv.hrtime() + (wait_ms or WAIT_MS) * 1000000
	while uv.hrtime() < deadline and not done() do
		collector.pump_ledger()
		uv.run("nowait")
		uv.sleep(5)
	end
	return done()
end

--- Runs `body` as if scans of the other computers were due since.
--- @param body function
--- @param minutes integer|nil How many times the wait between two scans went by; one by default.
local function at_next_scan(body, minutes)
	local Monotonic = require("core.logger.engine.monotonic")
	local real = Monotonic.now_ms
	Monotonic.now_ms = function() return real() + 2 * (minutes or 1) * INTERVAL_MS end
	local ok, result = pcall(body)
	Monotonic.now_ms = real
	assert(ok, result)
	return result
end

--- The daemon reads the other computers once a minute, and tries a refused reading
--- again a minute later. A scan made before the file came, or refused by a slow disk,
--- therefore answers at the next one. Each of those minutes is lived at once here: with
--- one alone, a second refusal left the test waiting for a real minute.
local function arrives(collector, done)
	if tick(collector, done, FIRST_SCAN_MS) then return true end
	for minutes = 1, WAIT_MS / FIRST_SCAN_MS do
		if at_next_scan(function() return tick(collector, done, FIRST_SCAN_MS) end, minutes) then return true end
	end
	return false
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
			helpers.assert_true(arrives(collector, function() return not exists(saved) end), "the saved read is gone")
			helpers.assert_true(collector.purge_generation() > generation, "readers under way start over")

			-- A read saved after the purge holds nothing deleted: it stays
			write(saved, "a later read")
			local scans = 0
			at_next_scan(function()
				return tick(collector, function() scans = scans + 1 return scans > 40 end)
			end)
			helpers.assert_true(exists(saved), "the same purge removes nothing again")
		end)
	end)

	Home.it("forgets the word still being typed when the purge arrived (purge-imported-word)", function()
		Native.with(function(collector)
			local metrics_dir, database = Home.path("metrics"), Home.fresh_db()
			assert(collector.init(Home.options({ sqlite_path = database, metrics_dir = metrics_dir })))
			require("tests.support.metrics.consent_fixture").enable(collector)
			type_now(collector, { "s", "e", "c", "r" })
			local Monotonic = require("core.logger.engine.monotonic")
			collector.record_hotstring("editor", "zzsecret", "expanded", Monotonic.now_ms(), "personal")
			Native.flush(collector)
			require("core.events.input_activity")._reset()
			local generation = collector.purge_generation()
			helpers.assert_true(Store.sql(database, OPEN_SESSIONS):find("editor", 1, true) ~= nil, "a session is open")

			purge_elsewhere(metrics_dir, os.date("!%Y-%m-%d %H:%M:%S.000", os.time() + 1))
			helpers.assert_true(arrives(collector, function() return collector.purge_generation() > generation end),
				"the purge arrives")
			helpers.assert_nil(Store.sql(database, OPEN_SESSIONS):find("editor", 1, true),
				"a daemon killed now would count the purged session again")
			require("luv").sleep(2100)
			type_now(collector, { "e", "t", " " })
			Native.flush(collector)
			local words = Store.sql(database, "SELECT token FROM ngram_words ORDER BY token;")
			helpers.assert_nil(words:find("secr", 1, true), "the purged letters are counted again: " .. words)
			helpers.assert_true(words:find("et", 1, true) ~= nil, "what is typed after the purge is counted: " .. words)

			-- A month later the unused-trigger warning names no purged trigger
			local real = Monotonic.now_ms
			Monotonic.now_ms = function() return real() + 31 * 24 * 3600 * 1000 end
			local ok, failure = pcall(Native.flush, collector)
			Monotonic.now_ms = real
			assert(ok, failure)
			helpers.assert_eq(Store.value(database, "SELECT count(*) FROM events_roi WHERE kind='trigger_halflife';"), "0",
				"a trigger used only before the purge is named again")
		end)
	end)
end)

helpers.describe("a purge that arrives after a scan (Linux)", function()
	Home.it("removes it once the other computer's folder is whole (purge-imported-partial)", function()
		Native.with(function(collector)
			local metrics_dir = Home.path("metrics-partial")
			assert(collector.init(Home.options({ sqlite_path = Home.fresh_db(), metrics_dir = metrics_dir })))
			require("tests.support.metrics.consent_fixture").enable(collector)
			local saved = require("metrics.engine.view.studio_ngrams").snapshot_path(Home.path("metrics.sqlite"))
			write(saved, "a read holding the word secret")
			require("core.events.input_activity")._reset()
			purge_elsewhere(metrics_dir)
			-- A synchronizer still copies: two scans refuse the folder, the third reads it
			local described = metrics_dir .. "/by_device/" .. OTHER .. "/device.json"
			local handle = assert(io.open(described, "rb"))
			local whole = handle:read("*a")
			handle:close()
			write(described, whole:sub(1, 20))
			local Monotonic = require("core.logger.engine.monotonic")
			local started, polls = Monotonic.now_ms(), 0
			local gone = arrives(collector, function()
				if Monotonic.now_ms() - started > INTERVAL_MS then polls = polls + 1 end
				if polls == 5 then write(described, whole) end
				return not exists(saved)
			end)
			helpers.assert_true(polls >= 5, "a scan of the next minute was refused too")
			helpers.assert_true(gone, "the saved read is gone")
		end)
	end)

	Home.it("removes it at the next scan when the last one came too early (purge-imported-late)", function()
		Native.with(function(collector)
			-- The cases share one home: another one's ledger is not this one's
			local metrics_dir = Home.path("metrics-late")
			assert(collector.init(Home.options({ sqlite_path = Home.fresh_db(), metrics_dir = metrics_dir })))
			require("tests.support.metrics.consent_fixture").enable(collector)
			local saved = require("metrics.engine.view.studio_ngrams").snapshot_path(Home.path("metrics.sqlite"))
			write(saved, "a read holding the word secret")
			require("core.events.input_activity")._reset()
			tick(collector, function() return false end, FIRST_SCAN_MS)

			purge_elsewhere(metrics_dir)
			local gone = function() return not exists(saved) end
			helpers.assert_eq(tick(collector, gone, 200), false, "the minute is not over")
			helpers.assert_true(at_next_scan(function() return tick(collector, gone) end), "the saved read is gone")
		end)
	end)
end)

helpers.describe("a purge asked here, seen again by the ledger scan (Linux)", function()
	Home.it("sweeps a purge asked here once, and keeps what is typed after it (purge-own-once)", function()
		Native.with(function(collector)
			local metrics_dir, database = Home.path("metrics-own"), Home.fresh_db()
			assert(collector.init(Home.options({ sqlite_path = database, metrics_dir = metrics_dir })))
			require("tests.support.metrics.consent_fixture").enable(collector)
			type_now(collector, { "o", "l", "d", " " })
			Native.flush(collector)
			local answered
			assert(collector.request_metrics_maintenance("purge", function(success) answered = success end))
			helpers.assert_true(tick(collector, function() collector.pump_flush() return answered ~= nil end))
			local generation = collector.purge_generation()
			require("core.events.input_activity")._reset()
			type_now(collector, { "k", "e", "p" })
			local Monotonic = require("core.logger.engine.monotonic")
			local real, scans = Monotonic.now_ms, 0
			Monotonic.now_ms = function() return real() + 2 * INTERVAL_MS end
			local ok, failure = pcall(tick, collector, function()
				collector.pump_flush()
				scans = scans + 1
				return scans > 60
			end)
			Monotonic.now_ms = real
			assert(ok, failure)
			helpers.assert_eq(collector.purge_generation(), generation, "the own purge is swept a second time")
			type_now(collector, { "t", " " })
			Native.flush(collector)
			local words = Store.sql(database, "SELECT token FROM ngram_words;")
			helpers.assert_true(words:find("kept", 1, true) ~= nil, "what was typed since is dropped: " .. words)
		end)
	end)
end)
