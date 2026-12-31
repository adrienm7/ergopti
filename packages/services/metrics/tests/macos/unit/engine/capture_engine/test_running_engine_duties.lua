--- tests/unit/metrics/engine/capture_engine/test_running_engine_duties.lua

--- ==============================================================================
--- MODULE: Duties of a Running Engine
--- DESCRIPTION:
--- Without these, metrics turned off keep a copy of the history, a purge asked
--- while they are off erases nothing, the tap stays dead after macOS disabled it,
--- or a resume that failed records under the application left before the pause.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.engine.engine_ports_world")

local CONTROL = { is_paused = function() return false end }
local DUTIES = { "metrics.adapters.private_copies", "metrics.adapters.transfer_host",
	"metrics.engine.journal.purge_offline", "metrics.engine.privacy.network_name_cleanup",
	"metrics.engine.privacy.filtered_rows_cleanup",
	"metrics.engine.privacy.vault", "metrics.engine.capture.host_signature" }

--- Replaces what the engine owes beside the capture by a list of what it asked for.
local function install_duties(duties)
	local function note(duty)
		return function(...) duties[#duties + 1] = { duty, ... }; return true end
	end
	package.loaded["metrics.adapters.private_copies"] = { set_off = note("copies off"),
		remove_leftovers = note("leftovers"), retry_purged = note("retry purge"),
		remove_interrupted_write = note("interrupted") }
	package.loaded["metrics.adapters.transfer_host"] = { attach = note("attach"),
		maintain = note("transfer"), purge_ports = note("ports") }
	package.loaded["metrics.engine.journal.purge_offline"] = { start = note("offline purge") }
	package.loaded["metrics.engine.privacy.network_name_cleanup"] = { start = note("network names") }
	package.loaded["metrics.engine.privacy.filtered_rows_cleanup"] = { start = note("filtered rows") }
	package.loaded["metrics.engine.privacy.vault"] = { stop_waiting = note("vault wait"),
		keyring = function() return {} end }
end

--- Registers one scenario over an engine whose duties are written down.
local function it(name, scenario)
	helpers.it(name, function()
		helpers.with_stub_scope(DUTIES, function()
			local duties = {}
			package.loaded["metrics.engine.capture.host_signature"] = {
				prefetch = function(on_ready) duties[#duties + 1] = { "signature", on_ready }; return false end }
			World.run(function(w)
				install_duties(duties)
				scenario(w, duties)
			end)
		end)
	end)
end

--- Whether a duty ran, and what it was given.
local function find(duties, name)
	for index = #duties, 1, -1 do
		if duties[index][1] == name then return duties[index] end
	end
	return nil
end

--- Keeps the messages of the given logger levels, each after its level.
local function record(...)
	local lines = {}
	for _, level in ipairs({ ... }) do
		package.loaded["core.logger.engine.logger"][level] = function(_, message, ...)
			lines[#lines + 1] = level .. ": " .. string.format(message, ...)
		end
	end
	return lines
end

helpers.describe("engine: turned on and off", function()
	it("allows history copies only while it runs and finishes a purge while it is off", function(w, duties)
		w.log.local_paths = function() end
		w.start()
		helpers.assert_eq(find(duties, "copies off"), { "copies off", false })
		helpers.assert_true(find(duties, "network names") ~= nil)
		helpers.assert_nil(find(duties, "offline purge"))
		helpers.assert_eq(w.engine.context_allows_logging(), true)
		helpers.assert_eq(w.engine.stop(), true)
		helpers.assert_eq(w.engine.context_allows_logging(), false, "nothing is trusted once stopped")
		helpers.assert_eq(find(duties, "copies off"), { "copies off", true })
		helpers.assert_true(find(duties, "leftovers") ~= nil)
		helpers.assert_true(find(duties, "vault wait") ~= nil)
		helpers.assert_eq(find(duties, "offline purge"),
			{ "offline purge", w.state.LOG_DIR, w.state.CACHE_DIR, w.log.local_paths })
	end)

	it("leaves the purge to a later stop while something is still held", function(w, duties)
		w.start()
		w.refuse_caffeinate_stop = true
		helpers.assert_eq(w.engine.stop(), false)
		helpers.assert_nil(find(duties, "offline purge"))
	end)

	it("tells a start, a second start, a stop and a stop too many apart", function(w)
		local lines = record("start", "success", "warn")
		w.start()
		helpers.assert_eq(w.engine.start(CONTROL), true)
		helpers.assert_eq(w.engine.stop(), true)
		helpers.assert_eq(w.engine.stop(), true)
		helpers.assert_eq(lines, { "start: Starting keystats engine…", "success: Keystats engine started.",
			"warn: M.start() called while already running — ignoring.", "start: Stopping keystats engine…",
			"success: Keystats engine stopped.", "warn: M.stop() called while not running — cleanup verified." })
	end)

	it("reads the hardware identity ahead of the first start only", function(w, duties)
		local function ready() end
		helpers.assert_eq(w.engine.prepare_start(ready), false)
		helpers.assert_eq(find(duties, "signature"), { "signature", ready })
		w.start()
		local before = #duties
		helpers.assert_eq(w.engine.prepare_start(ready), true)
		w.engine.stop()
		helpers.assert_eq(w.engine.prepare_start(ready), true)
		helpers.assert_eq(find({ table.unpack(duties, before + 1) }, "signature"), nil)
	end)

	it("takes its long-lived owners once, whatever the number of starts", function(w)
		local counts = {}
		local function count(owner, method)
			local real = owner[method]
			owner[method] = function(...) counts[method] = (counts[method] or 0) + 1; return real(...) end
		end
		count(w.log, "init")
		count(package.loaded["core.process.adapters.lifecycle"], "onAppActivate")
		w.start()
		w.engine.stop()
		w.engine.start(CONTROL)
		helpers.assert_eq(counts, { init = 1, onAppActivate = 1 })
	end)

	it("starts each run without the speed and the window of the last one", function(w)
		w.start()
		w.key(0, "a")
		w.state.roi_window_id = 42
		w.engine.stop()
		w.now = 2000000000
		w.engine.start(CONTROL)
		helpers.assert_eq({ #w.state.recent_typing_eff, #w.state.recent_typing_phys, w.state.roi_window_id,
			w.state.last_flush_time, w.engine.get_live_stats().last_input_time }, { 0, 0, nil, 2000000000 })
	end)
end)

helpers.describe("engine: recurring duties", function()
	it("runs the idle check, the upkeep, the purge retry and the transfer", function(w, duties)
		local watchers = package.loaded["metrics.engine.system.watchers"]
		local ran = {}
		for _, name in ipairs({ "check_idle", "perform_maintenance" }) do
			watchers[name] = function() ran[name] = (ran[name] or 0) + 1 end
		end
		w.start()
		w.state.trigger_roi = {}
		w.roi = {}
		w.tick()
		helpers.assert_eq(ran, { check_idle = 1, perform_maintenance = 1 })
		helpers.assert_eq({ find(duties, "retry purge"), find(duties, "transfer"), w.roi },
			{ { "retry purge" }, { "transfer" }, { "tick Editor" } })
		w.state.is_secure_field, w.roi = true, {}
		w.tick()
		helpers.assert_eq(w.roi, { "discard" }, "no statistics from a password field")
	end)

	it("samples trigger statistics at the monotonic time in milliseconds", function(w)
		local at
		w.start()
		require("metrics.engine.privacy.trigger_roi").tick = function(_, now) at = now end
		w.now = 2000000000
		w.tick()
		helpers.assert_eq(at, 2000000000)
	end)

	it("names the upkeep that failed and keeps the next ones", function(w)
		w.start()
		package.loaded["metrics.engine.system.watchers"].perform_maintenance = function() error("upkeep broke") end
		w.tick()
		helpers.assert_true(w.logged("Maintenance timer callback raised") and w.logged("upkeep broke"),
			table.concat(w.lines, "\n"))
		helpers.assert_eq(w.engine.is_running(), true)
	end)

	it("restarts a tap found disabled and reads the front application again", function(w)
		w.start()
		local before = w.captures
		w.tick()
		helpers.assert_eq({ w.captures, w.lines }, { before, {} }, "a live tap is left alone")
		w.tap_down = true
		package.loaded["platform.input.keyboard_hook"].start = function() w.tap_down = false; return true end
		w.tick()
		helpers.assert_eq({ w.captures, w.lines, w.state.is_secure_field },
			{ before + 1, { "Keystats event tap found disabled — restarting." }, false })
	end)

	it("records nothing after a tap restart whose context could not be read", function(w)
		local function open_context() w.state.is_secure_field = false end
		for _, capture in ipairs({ function() open_context(); return false end,
			function() open_context(); error("no front application") end }) do
			if not w.engine.is_running() then w.engine.start(CONTROL) end
			package.loaded["platform.input.keyboard_hook"].start = function() w.tap_down = false; return true end
			w.tracker.capture_frontmost_app = capture
			w.state.is_secure_field, w.tap_down, w.lines = false, true, {}
			w.tick()
			helpers.assert_eq(w.state.is_secure_field, true)
			helpers.assert_true(w.logged("Keystats event tap recovered without a trusted context."),
				table.concat(w.lines, "\n"))
		end
	end)

	it("says a tap stays dead when its restart or its state fails", function(w)
		w.start()
		local hook = package.loaded["platform.input.keyboard_hook"]
		for _, start in ipairs({ function() return true end, function() error("tap gone") end }) do
			hook.start = start
			w.tap_down, w.lines = true, {}
			local before = w.captures
			w.tick()
			helpers.assert_eq(w.captures, before)
			helpers.assert_true(w.logged("Keystats event tap restart failed — persistence disabled until recovery."),
				table.concat(w.lines, "\n"))
		end
	end)
end)

helpers.describe("engine: Accessibility grant", function()
	it("says whether the first context waits for the permission or failed", function(w)
		local gate = require("keyboard.adapters.event_tap_gate")
		local is_open, lines = gate.is_open, record("info", "error")
		w.start()
		w.tracker.capture_frontmost_app = function() return false end
		gate.is_open = function() return false end
		w.gate(true)
		gate.is_open = function() return true end
		w.gate(true)
		gate.is_open = is_open
		helpers.assert_eq(lines, {
			"info: The application in front is read once the Accessibility permission is granted.",
			"error: Initial application context was unavailable — logging remains disabled." })
	end)

	it("names a grant whose reading failed", function(w)
		w.start()
		w.tracker.capture_frontmost_app = nil
		package.loaded["core.logger.engine.logger"].pcall = nil
		w.gate(true)
		helpers.assert_true(w.logged("Accessibility grant context callback raised"), table.concat(w.lines, "\n"))
	end)

	it("hands the store to the physical key drain at each start", function(w)
		local bridge, given = package.loaded["metrics.adapters.kc_bridge"], {}
		bridge.set_log_manager = function(manager) given[#given + 1] = manager end
		w.start()
		helpers.assert_eq(#given, 1)
		helpers.assert_true(rawequal(given[1], w.log))
	end)

	it("ignores a grant that belongs to an earlier run", function(w)
		w.start()
		local earlier = w.gate
		w.engine.stop()
		w.engine.start(CONTROL)
		local before = w.captures
		earlier(true)
		helpers.assert_eq(w.captures, before)
	end)
end)
