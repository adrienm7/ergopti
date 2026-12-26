--- tests/support/keyboard/remap_lifecycle.lua

--- ==============================================================================
--- MODULE: Remap Lifecycle Fixture
--- DESCRIPTION:
--- Loads the real remap bridge over a modeled Mac on which nothing was started
--- yet. Every collaborator is one named port: it records its arguments, then
--- answers what a healthy Mac answers, unless the test gave that port its own
--- answer in `world.on`. A test therefore reads as the one thing that differs.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

M.TOKEN = "00112233445566778899aabbccddeeff"
M.OTHER_TOKEN = "ffeeddccbbaa99887766554433221100"
M.SHARED_CONFIG = "~/.config/karabiner/karabiner.json"
M.GUARDIAN_ENV = "ERGOPTI_REMAP_GUARDIAN_STATUS"
-- The caffeinate events the modeled Mac sends.
M.WAKE = { did_wake = 1, did_unlock = 2, will_sleep = 3 }
M.OUTPUT_ENV = "ERGOPTI_KARABINER_OUT"

-- Each module the bridge asks, and its functions as named ports.
local PORT_MODULES = {
	["keyboard.engine.runtime.config"] = { "config", { "load_available_actions", "load_tap_hold_keys",
		"load_mod_combos", "compute_non_canonical_combos", "load_user_config", "save_user_config",
		"resolve_layout_actions" } },
	["keyboard.engine.runtime.generator"] = { "generator", { "build_karabiner_json",
		"merge_and_deploy_config", "deploy_owned_config" } },
	["keyboard.engine.layers.nav_layer"] = { "nav_layer", { "load", "capture_configured_inputs" } },
	["keyboard.adapters.karabiner.ke_lifecycle"] = { "ke_lifecycle", { "open_gui", "stop", "notify_ready" } },
	["keyboard.adapters.karabiner.ke_variables"] = { "ke_variables", { "set_recovery_observer",
		"clear_recovery_observer" } },
	["keyboard.adapters.karabiner.lease_controller"] = { "lease", { "init", "status", "token", "stop",
		"stop_exact", "pause", "resume", "resume_prepared", "unregister_guardian", "start_paused", "refresh_liveness",
		"open_guardian_settings", "guardian_registration_required", "register_guardian",
		"probe_guardian_status" } },
	["keyboard.adapters.runtime.managed_rule_removal"] = { "rules", { "remove_managed_rules" } },
	["keyboard.engine.runtime.watchers"] = { "watchers", { "start_input_source_watcher",
		"stop_input_source_watcher", "start_gesture_watcher", "stop_gesture_watcher",
		"start_cycle_windows_hotkey", "start_alt_tab_windows_hotkey", "start_alt_tab_monitor_hotkey",
		"start_alt_tab_apps_hotkey", "stop_alt_tab_apps_tracker" } },
	["platform.input.hotkey_registrar"] = { "registrar", { "unbind" } },
	["core.events.timer_scheduler"] = { "timer", { "after", "cancel" } },
	["settings.engine.paths"] = { "paths", { "get" } },
	["core.ui.engine.notifications"] = { "notifications", { "notify" } },
	["metrics.adapters.kc_bridge"] = { "classifier", { "clear_managed_set", "refresh_managed_set" } },
	["core.process.adapters.shell_runner"] = { "shell", { "open" } },
	["tap_hold.engine.file"] = { "tap_hold_file", { "import_legacy" } },
	["settings.engine.migration.file_inverse"] = { "receipt", { "settle_publication", "restore" } },
	["keyboard.adapters.event_tap_gate"] = { "event_taps", { "is_open" } },
	["shortcuts.engine"] = { "shortcuts", { "is_paused", "rebind_for_layout" } },
	["keyboard.adapters.runtime.owner"] = { "owner", { "init", "stop", "release", "admitted", "ensure_peers",
		"status" } },
	["keyboard.adapters.runtime.activation"] = { "activation_rule", { "wanted", "new" } },
	["diagnostics.adapters.runtime_owner_ports"] = { "owner_ports", { "new", "activation" } },
	["keyboard.ui.runtime_install_progress"] = { "install_progress", { "attach" } },
}

-- Loaded afresh for the bridge, and restored with everything above.
local FRESH_MODULES = { "keyboard.engine", "keyboard.adapters.karabiner.ke_paths", "core.logger.engine.logger",
	"core.i18n.engine.i18n", "keyboard.engine.runtime.onboarding", "keyboard.engine.runtime.relayed_actions",
	"keyboard.adapters.runtime.guardian_notice", "hs.caffeinate.watcher", "core.timing.engine.timings",
	"core.fs.adapters.file_system", "core.fs.engine.dir", "layouts.engine.layout" }

--- The settings a shared-runtime Mac saved, every one unlike its default.
--- @return table settings
function M.saved_settings()
	return {
		runtime = "shared", enabled = true, close_other_instances = true, tap_holds_enabled = true,
		key_combinations_enabled = true, mod_combos_enabled = true, tap_hold_config = {}, home_row = { on = true },
		mod_combos_config = {}, tap_hold_timeout_ms = 211, lone_modifier_tap_max_ms = 307,
		sticky_timeout_ms = 1009, simultaneous_threshold_ms = 53, combo_symmetric = true,
	}
end

--- What a healthy Mac answers on each port that answers more than true.
--- @param world table
--- @return table answers
local function healthy_answers(world)
	local function arm_timer(delay, callback)
		local timer = { timer = {}, delay = delay, callback = callback, running = true }
		world.timers[#world.timers + 1] = timer
		return timer, true
	end
	return {
		["config.load_available_actions"] = function() return { { id = "none" }, { id = "escape" } } end,
		["config.load_tap_hold_keys"] = function() return { { id = "left_shift" } } end,
		["config.load_mod_combos"] = function() return { { id = "a+b" }, { id = "b+a" }, { id = "c+d" } } end,
		["config.compute_non_canonical_combos"] = function() return { ["b+a"] = true } end,
		["config.load_user_config"] = function() return world.settings, world.settings_status end,
		["config.resolve_layout_actions"] = function() return 1, "ansi" end,
		["generator.build_karabiner_json"] = function() return { built = true }, nil, {}, {} end,
		["nav_layer.load"] = function() return { layer = true }, {} end,
		["lease.init"] = function(on_phase) world.publish_phase = on_phase; return true end,
		["ke_variables.set_recovery_observer"] = function(observer) world.poison = observer; return true end,
		["watchers.start_input_source_watcher"] = function(on_change)
			world.change_layout = on_change
			return true
		end,
		["lease.status"] = function()
			return world.phase, { phase = world.phase, token = world.token,
				activation_blocked = false, guardian_status = world.guardian }
		end,
		["lease.token"] = function()
			if world.phase == "idle" then world.phase = "prepared" end
			return world.token
		end,
		["lease.start_paused"] = function(on_done)
			world.phase = "paused"
			on_done(true, "ready-paused")
			return true
		end,
		["lease.resume_prepared"] = function(_, on_done) return world.resume_lease(on_done) end,
		["lease.resume"] = function(on_done) return world.resume_lease(on_done) end,
		["lease.unregister_guardian"] = function(on_done) on_done(true, "unregistered"); return true end,
		["lease.guardian_registration_required"] = function() return false end,
		["lease.probe_guardian_status"] = function() return { terminate = function() return true end } end,
		["lease.register_guardian"] = function() return { terminate = function() return true end } end,
		["rules.remove_managed_rules"] = function() return true, "removed", 1 end,
		["watchers.start_gesture_watcher"] = function() return { id = "gesture" } end,
		["timer.after"] = arm_timer,
		["timer.cancel"] = function(timer) timer.running = false; return true end,
		["paths.get"] = function(name) return "/config/" .. name end,
		["shortcuts.is_paused"] = function() return world.script_paused end,
		["owner.admitted"] = function() return false end,
		["owner_ports.new"] = function() return { ports = true } end,
		["owner_ports.activation"] = function(owner, consent, reload)
			return { owner = owner, consent = consent, reload = reload }
		end,
		["activation_rule.wanted"] = function(lifecycle) return lifecycle end,
		["activation_rule.new"] = function()
			return { reconcile = world.port("activation.reconcile", "start"),
				restore_if_closed = world.port("activation.restore_if_closed") }
		end,
	}
end

--- Builds the wake watcher class of the modeled Mac.
--- @param world table
--- @return table watcher_class
local function wake_watcher_class(world)
	return {
		systemDidWake = M.WAKE.did_wake, screensDidUnlock = M.WAKE.did_unlock, systemWillSleep = M.WAKE.will_sleep,
		new = world.port("wake.new", function(callback)
			world.wake = callback
			local watcher = {}
			watcher.start = world.port("wake.start", watcher)
			watcher.stop = world.port("wake.stop", watcher)
			world.wake_watcher = watcher
			return watcher
		end),
	}
end

--- Creates the world and its observers, before anything is loaded.
--- @return table world
local function new_world()
	local world = { calls = {}, order = {}, on = {}, log = {}, timers = {}, layout_timers = {}, env = {},
		settings = M.saved_settings(), settings_status = "loaded", phase = "idle", token = M.TOKEN,
		script_paused = false, clock_ns = 0 }

	--- Makes one recording port.
	--- @param name string
	--- @param healthy any Its answer, or the function giving it; true when absent.
	--- @return function port
	function world.port(name, healthy)
		if healthy == nil then healthy = true end
		return function(...)
			local list = world.calls[name] or {}
			world.calls[name] = list
			list[#list + 1] = table.pack(...)
			world.order[#world.order + 1] = name
			local answer = world.on[name]
			if answer == nil then answer = healthy end
			if type(answer) == "function" then return answer(...) end
			return answer
		end
	end
	--- How many times a port was called.
	function world.count(name) return #(world.calls[name] or {}) end
	--- The arguments of a port's last call.
	function world.last(name)
		local list = world.calls[name] or {}
		return list[#list] or {}
	end
	--- How many lines of one level hold every given text.
	function world.logged(level, ...)
		local found = 0
		for _, line in ipairs(world.log) do
			local all = line.level == level
			for _, text in ipairs({ ... }) do all = all and line.text:find(text, 1, true) ~= nil end
			if all then found = found + 1 end
		end
		return found
	end
	--- Answers a port with fixed values, in order.
	function world.answer(name, ...)
		local values = table.pack(...)
		world.on[name] = function() return table.unpack(values, 1, values.n) end
	end
	--- Makes a port raise.
	function world.raise(name, detail)
		world.on[name] = function() error(detail or "synthetic refusal", 0) end
	end
	--- Brings the paused lease to active and acknowledges it.
	function world.resume_lease(on_done)
		world.phase = "active"
		on_done(true, "resumed")
		return true
	end
	--- Forgets the calls and lines so far.
	function world.forget() world.calls, world.order, world.log = {}, {}, {} end
	return world
end

--- A logger keeping every line it is given.
--- @param world table
--- @return table logger
local function recording_logger(world)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "trace", "done", "info", "start", "success", "warn", "error" }) do
		logger[level] = function(tag, text, ...)
			world.log[#world.log + 1] = { level = level, tag = tag, text = string.format(text, ...) }
		end
	end
	return logger
end

--- Installs every port module.
--- @param world table
local function install_ports(world)
	local healthy = healthy_answers(world)
	for name, spec in pairs(PORT_MODULES) do
		local module = {}
		for _, method in ipairs(spec[2]) do
			local port = spec[1] .. "." .. method
			module[method] = world.port(port, healthy[port])
		end
		package.loaded[name] = module
	end
	package.loaded["keyboard.engine.runtime.config"].RUNTIME_DEFAULT = "shared"
	package.loaded["core.logger.engine.logger"] = recording_logger(world)
	package.loaded["hs.caffeinate.watcher"] = wake_watcher_class(world)
end

--- The hs members the bridge reads.
--- @param world table
--- @return table overrides
local function hs_overrides(world)
	return {
		reload = world.port("hs.reload"),
		timer = {
			absoluteTime = function() return world.clock_ns end,
			secondsSinceEpoch = function() return 1000 end,
			usleep = function() end,
			doEvery = function() return { stop = function() return true end } end,
			doAfter = world.port("layout_timer.after", function(delay, callback)
				local timer = { delay = delay, callback = callback }
				timer.stop = world.port("layout_timer.stop", timer)
				world.layout_timers[#world.layout_timers + 1] = timer
				return timer
			end),
		},
	}
end

--- Runs one behavior over a freshly loaded, not yet initialized bridge.
--- @param prepare function|nil fn(world) run before the bridge is loaded.
--- @param body function fn(engine, world); `world.boot()` initializes it.
function M.with_bridge(prepare, body)
	local names = {}
	for name in pairs(PORT_MODULES) do names[#names + 1] = name end
	for _, name in ipairs(FRESH_MODULES) do names[#names + 1] = name end
	local world, previous_getenv = new_world(), os.getenv
	local outcome = table.pack(xpcall(helpers.with_stub_scope, debug.traceback, names, function()
		os.getenv = function(name)
			if name == M.GUARDIAN_ENV or name == M.OUTPUT_ENV then return world.env[name] end
			return previous_getenv(name)
		end
		install_ports(world)
		if prepare then prepare(world) end
		local engine = helpers.load_with_stubs("keyboard.engine", hs_overrides(world))
		world.files = { expand_path = world.port("files.expand_path", function(path) return "/home" .. path:sub(2) end) }
		--- Initializes the bridge over the modeled file system.
		function world.boot() return engine.init(world.files) end
		return body(engine, world)
	end))
	os.getenv = previous_getenv
	if not outcome[1] then error(outcome[2], 0) end
end

--- Runs one behavior over an initialized bridge.
--- @param prepare function|nil fn(world) run before the bridge is loaded.
--- @param body function fn(engine, world).
function M.with_running(prepare, body)
	M.with_bridge(prepare, function(engine, world)
		helpers.assert_eq(world.boot(), true, "the modeled Mac is healthy enough to initialize")
		return body(engine, world)
	end)
end

--- A callback keeping what it was told.
--- @return table record { [i] = { ok, detail } }
--- @return function callback
function M.recorder()
	local record = {}
	return record, function(ok, detail) record[#record + 1] = { ok, detail } end
end

--- A callback keeping what it was told, then raising as a faulty caller would.
--- @return table record { [i] = { ok, detail } }
--- @return function callback
function M.faulty_caller()
	local record = {}
	return record, function(ok, detail)
		record[#record + 1] = { ok, detail }
		error("faulty caller", 0)
	end
end

--- Proves what a faulty caller was told, and that its error was contained and named.
--- @param world table
--- @param label string How the bridge names the operation.
--- @param record table What the caller was told.
--- @param expected table What it must have been told.
--- @param case string|nil Diagnostic label.
function M.assert_told(world, label, record, expected, case)
	helpers.assert_eq(record, expected, (case or label) .. ": what the caller is told")
	helpers.assert_eq(world.logged("error", label .. " callback failed", "faulty caller"), #expected,
		(case or label) .. ": the caller's own error is contained and named")
end

--- The error lines that are not a faulty caller's.
--- @param world table
--- @return integer count
function M.refusals(world) return world.logged("error", "") - world.logged("error", "faulty caller") end

--- Loads an onboarding module whose stop is the port `onboarding.stop`.
--- @param world table
--- @param answer any What the port answers; by default it settles at once.
function M.load_onboarding(world, answer)
	world.on["onboarding.stop"] = answer
	package.loaded["keyboard.engine.runtime.onboarding"] = {
		run_first_run_wizard = world.port("onboarding.wizard"),
		stop = world.port("onboarding.stop", function(on_done)
			if on_done then on_done(true, "stopped") end
			return true
		end),
	}
end

--- Deploys and brings the lease to active, its input consumers mounted.
--- @param engine table
--- @param world table
function M.activate(engine, world)
	local record, callback = M.recorder()
	helpers.assert_eq(engine.regenerate(callback), true)
	helpers.assert_eq(record, { { true, "resumed" } })
	helpers.assert_eq(world.phase, "active")
end

--- Retains one regeneration behind the native guardian's answer.
--- @param engine table
--- @param world table
--- @return table record What the regeneration's caller was told.
function M.wait_for_guardian(engine, world)
	world.env[M.GUARDIAN_ENV] = "unavailable"
	local record, callback = M.recorder()
	helpers.assert_eq(engine.regenerate(callback), true)
	helpers.assert_eq(#record, 0, "the regeneration waits for the guardian")
	return record
end

--- Retains one regeneration behind a keyboard layout that is still settling.
--- @param engine table
--- @param world table
--- @return table record What the regeneration's caller was told.
function M.wait_for_layout(engine, world)
	world.change_layout("Ergopti")
	local record, callback = M.recorder()
	helpers.assert_eq(engine.regenerate(callback), true)
	helpers.assert_eq(#record, 0, "the regeneration waits for the layout")
	return record
end

--- Leaves a settled layout change waiting for the lease, without any timer.
--- @param world table
function M.retain_layout(world)
	local phase, armed = world.phase, #world.layout_timers
	world.phase = "resuming"
	world.change_layout("Ergopti")
	helpers.assert_eq(#world.layout_timers, armed + 1)
	world.layout_timers[armed + 1].callback()
	helpers.assert_eq(#world.layout_timers, armed + 1, "a lease in transition retains the layout")
	world.phase = phase
end

--- Starts turning the integration off behind an installer that has not stopped.
--- @param engine table
--- @param world table
--- @return table record What the request's caller was told.
function M.wait_for_installer(engine, world)
	M.load_onboarding(world, function(on_done) world.installer_stopped = on_done; return true end)
	local record, callback = M.recorder()
	helpers.assert_eq(engine.set_enabled(false, callback), true)
	helpers.assert_eq(#record, 0, "the switch waits for the installer")
	return record
end

--- Loses the lease, so a bounded recovery is armed.
--- @param world table
--- @return table timer The recovery's timer.
function M.lose_lease(world)
	local before = #world.timers
	world.phase = "failed"
	world.publish_phase("failed", M.TOKEN)
	helpers.assert_eq(#world.timers, before + 1, "the loss arms one recovery")
	return world.timers[#world.timers]
end

return M
