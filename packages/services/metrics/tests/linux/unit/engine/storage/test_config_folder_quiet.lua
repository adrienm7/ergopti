--- tests/unit/metrics/engine/storage/test_config_folder_quiet.lua

--- ==============================================================================
--- MODULE: Metrics Writes In The Configuration Folder Wait For A Quiet Keyboard
--- DESCRIPTION:
--- The ledger lives in <config>/metrics, and the 250 ms tick that exports and
--- imports it shares the daemon's one thread with the keyboard pump. With the
--- configuration folder on a network share every file call of that tick held
--- the next key for a round trip: the export appended, sized and renamed on the
--- first tick after each flush and the import listed the folder every 5 s,
--- while typing. The file ports are wrapped by a counter: a typing session
--- costs zero calls, the catch-up runs once the keyboard is quiet, and the
--- foreign scan is bounded by ledger_import_interval_ms. The summary written
--- to <config>/logs while SQLite is unavailable follows the same rule.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fakes = helpers.load_module("tests.fakes")

local TICK_MS, KEY_MS = 250, 125

--- Wraps every function of a port table with a call counter.
--- @param ports table Native file ports.
--- @param counter table { calls, by } accumulator.
--- @return table wrapped
local function counted(ports, counter)
	local wrapped = {}
	for name, value in pairs(ports) do
		if type(value) == "function" then
			wrapped[name] = function(...)
				counter.calls = counter.calls + 1
				counter.by[name] = (counter.by[name] or 0) + 1
				-- A scan lists the folder more than once; its instants count scans.
				if counter.instants and name == "list" then counter.instants[counter.now()] = true end
				return value(...)
			end
		else
			wrapped[name] = value
		end
	end
	return wrapped
end

--- Runs one session over a fresh keystats with counted ledger file ports.
--- @param run function Receives { keystats, activity, counter, clock }.
local function session(run)
	local writer_name, module_name = "metrics.engine.journal.sqlite_writer", "metrics.engine.keystats"
	local restore = helpers.keep_loaded({ writer_name, module_name })
	local Ledger = require("metrics.engine.ledger")
	local LedgerImport = require("metrics.engine.ledger_import")
	local Monotonic = require("core.logger.engine.monotonic")
	local Activity = require("core.events.input_activity")
	local real_ports, real_import_ports, real_now = Ledger.native_ports, LedgerImport.native_ports, Monotonic.now_ms
	local state = { counter = { calls = 0, by = {} }, clock = 1000000, activity = Activity }
	Ledger.native_ports = function() return counted(real_ports(), state.counter) end
	LedgerImport.native_ports = function() return counted(real_import_ports(), state.counter) end
	Monotonic.now_ms = function() return state.clock end
	Activity._reset()
	package.loaded[writer_name] = Fakes.sqlite_writer({ fresh_store = true })
	package.loaded[module_name] = nil
	local uv = require("luv")
	local metrics = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-ledger-quiet-XXXXXX")) .. "/metrics"
	local ok, failure = pcall(function()
		state.keystats = require(module_name)
		state.keystats.init({ sqlite_path = "/tmp/ergopti_ledger_quiet_probe.sqlite", metrics_dir = metrics })
		helpers.assert_eq(state.keystats.ledger_status().available, true, "the ledger is prepared")
		-- The startup preparation is not the tick's work.
		state.counter.calls, state.counter.by = 0, {}
		run(state)
	end)
	Ledger.native_ports, LedgerImport.native_ports, Monotonic.now_ms = real_ports, real_import_ports, real_now
	Activity._reset()
	restore()
	if not ok then error(failure, 0) end
end

--- Advances the clock by `duration_ms`, a key every KEY_MS when typing, the
--- ledger pump every TICK_MS.
local function advance(state, duration_ms, typing)
	local until_ms = state.clock + duration_ms
	while state.clock < until_ms do
		state.clock = state.clock + KEY_MS
		if typing then state.activity.note_press(state.clock) end
		if state.clock % TICK_MS == 0 then
			state.keystats.pump_ledger()
			-- The ledger's flushes answer from the event loop
			require("luv").run("once")
		end
	end
end

helpers.describe("metrics ledger: the tick waits for a quiet keyboard", function()
	helpers.it("ledger-typing-quiet: a typing session makes no file call in the metrics folder", function()
		session(function(state)
			advance(state, 30000, true)
			helpers.assert_eq(state.counter.calls, 0, "ledger file calls while typing")
		end)
	end)

	helpers.it("ledger-typing-quiet: the export catches up once the keyboard is quiet", function()
		session(function(state)
			advance(state, 10000, true)
			helpers.assert_eq(state.counter.calls, 0, "ledger file calls while typing")
			advance(state, 4000, false)
			helpers.assert_true((state.counter.by.rename or 0) >= 1, "the pending ledger was published after the pause")
		end)
	end)

	helpers.it("ledger-typing-quiet: the foreign scan runs once per ledger_import_interval_ms", function()
		session(function(state)
			local interval = require("core.timing.engine.timings").ms("keystats", "ledger_import_interval_ms")
			advance(state, 4000, false)
			state.counter.calls, state.counter.by = 0, {}
			state.counter.instants, state.counter.now = {}, function() return state.clock end
			advance(state, 2 * interval, false)
			local scans = 0
			for _ in pairs(state.counter.instants) do scans = scans + 1 end
			helpers.assert_true(scans >= 1, "the foreign scan runs while the keyboard is quiet")
			helpers.assert_true(scans <= 3, "foreign scans in two intervals: " .. tostring(scans))
		end)
	end)
end)

helpers.describe("keystats summary fallback: the tick waits for a quiet keyboard", function()
	helpers.it("summary-typing-quiet: the periodic summary is not written while keys arrive", function()
		local writer_name, module_name = "metrics.engine.journal.sqlite_writer", "metrics.engine.keystats"
		local restore = helpers.keep_loaded({ writer_name, module_name })
		local Monotonic = require("core.logger.engine.monotonic")
		local Activity = require("core.events.input_activity")
		local real_now, clock = Monotonic.now_ms, 1000000
		Monotonic.now_ms = function() return clock end
		Activity._reset()
		package.loaded[writer_name] = Fakes.sqlite_writer({ available = false })
		package.loaded[module_name] = nil
		local uv = require("luv")
		local logs = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-summary-quiet-XXXXXX")) .. "/logs"
		local path = logs .. "/keystrokes_" .. os.date("%Y-%m-%d") .. ".json"
		local ok, failure = pcall(function()
			local keystats = require(module_name)
			keystats.init({ log_dir = logs, sqlite_path = "/tmp/ergopti_summary_quiet_probe.sqlite" })
			Activity.note_press(clock)
			clock = clock + 250
			keystats.flush()
			helpers.assert_eq(uv.fs_stat(path), nil, "no summary written between two keys")
			clock = clock + 4000
			keystats.flush()
			helpers.assert_true(uv.fs_stat(path) ~= nil, "the summary is written once the keyboard is quiet")
		end)
		Monotonic.now_ms = real_now
		Activity._reset()
		restore()
		if not ok then error(failure, 0) end
	end)
end)
