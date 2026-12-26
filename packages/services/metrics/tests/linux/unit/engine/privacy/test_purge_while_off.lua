--- tests/unit/metrics/engine/privacy/test_purge_while_off.lua

--- ==============================================================================
--- MODULE: A Purge With The Statistics Off (Linux)
--- DESCRIPTION:
--- Statistics switched off for good must not keep the typed text: this
--- computer's data.sql loses it at a purge asked here or on another computer,
--- at the latest at the next start, and the recorded position of the file stays
--- the one of what is on disk.
--- ==============================================================================

local helpers = require("tests.helpers")
local Home = require("tests.support.metrics.home_fixture")
local Native = require("tests.support.metrics.native_fixture")
local Files = require("tests.support.metrics.purge_files")
local Store = require("tests.support.metrics.engine.storage.real_store")
local Consent = require("tests.support.metrics.preferences_fixture")

local OLD = { Files.WHOLE, Files.HALF }

--- Every file holding a typed word, the other computer's ledger left out.
local function holders()
	return Files.holders(Home.path(""))
end

local function exported()
	for _, found in ipairs(holders()) do
		if found:find("data.sql holds", 1, true) then return true end
	end
	return false
end

--- Runs a collector over one folder and store.
--- @param database string
--- @param body function (collector, metrics_dir)
local function daemon(database, body)
	Native.with(function(collector)
		local metrics_dir = Home.path("metrics-off")
		assert(collector.init(Home.options({ sqlite_path = database, metrics_dir = metrics_dir })))
		body(collector, metrics_dir)
	end)
end

--- Records the words with the statistics on, then switches them off.
local function recorded_then_off(collector)
	require("tests.support.metrics.consent_fixture").enable(collector)
	Files.type_now(collector, table.concat(OLD, " ") .. " ")
	Native.flush(collector)
	require("core.events.input_activity")._reset()
	helpers.assert_true(Files.tick(collector, exported), "the words are in data.sql")
	Consent.with(function() assert(collector.set_enabled(false)) end)
	helpers.assert_eq(collector.is_enabled(), false)
end

--- Turns the daemon until the file holds no word and the exporter's recorded
--- position is that of the file: the record follows the folder flush.
local function settles(collector, database, metrics_dir)
	local function recorded()
		local own = Store.value(database, "SELECT value FROM meta WHERE key='linux_ledger_device';")
		local handle = assert(io.open(metrics_dir .. "/by_device/" .. own .. "/data.sql", "rb"))
		local size = handle:seek("end")
		handle:close()
		return Store.value(database, "SELECT value FROM meta WHERE key='linux_ledger_size';") == tostring(size)
	end
	Files.tick(collector, function() return #holders() == 0 and recorded() end)
	helpers.assert_eq(holders(), {})
	helpers.assert_true(recorded(), "the recorded position is that of the file on disk")
end

helpers.describe("a purge with the statistics off (Linux)", function()
	Home.it("erases this computer's data.sql when asked here (purge-off-own)", function()
		local database = Home.fresh_db()
		os.execute("rm -rf '" .. Home.path("metrics-off") .. "'")
		daemon(database, function(collector)
			recorded_then_off(collector)
			local answered
			assert(collector.request_metrics_maintenance("purge", function(success) answered = success end))
			Files.tick(collector, function() return answered ~= nil end)
			helpers.assert_eq(answered, true)
			helpers.assert_eq(holders(), {})
		end)
	end)

	Home.it("erases it when another computer purges, without moving the position (purge-off-synced)", function()
		local database = Home.fresh_db()
		os.execute("rm -rf '" .. Home.path("metrics-off") .. "'")
		daemon(database, function(collector, metrics_dir)
			recorded_then_off(collector)
			Files.purge_elsewhere(metrics_dir)
			settles(collector, database, metrics_dir)
		end)
	end)

	Home.it("erases it at the next start, the statistics still off (purge-off-restart)", function()
		local database = Home.fresh_db()
		os.execute("rm -rf '" .. Home.path("metrics-off") .. "'")
		daemon(database, function(collector, metrics_dir)
			recorded_then_off(collector)
			-- The sibling's purge arrives while this computer's daemon is down
			Files.purge_elsewhere(metrics_dir)
		end)
		helpers.assert_true(exported(), "nothing erased it yet")
		daemon(database, function(collector, metrics_dir)
			helpers.assert_eq(collector.is_enabled(), false)
			settles(collector, database, metrics_dir)
		end)
	end)
end)
