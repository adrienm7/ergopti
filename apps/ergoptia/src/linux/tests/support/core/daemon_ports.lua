--- tests/support/core/daemon_ports.lua

--- ==============================================================================
--- MODULE: Daemon Ports (Linux tests)
--- DESCRIPTION:
--- The boundaries the whole-daemon world replaces: kernel, desktop, disk and
--- privacy owners. Every port records what the daemon asked of it in the world,
--- and answers from the world's own fields, so a case changes one fact of the
--- session and reads what the daemon did about it.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

-- Loaded once: its pure resolver is the only part the world keeps.
local resolve_repeat = helpers.load_module("hotstrings.engine.repeat_key").resolve

local function nothing() end
local function yes() return true end

--- A port whose unlisted functions answer nothing.
--- @param members table Members the case answers.
--- @return table
function M.quiet(members)
	return setmetatable(members or {}, { __index = function() return nothing end })
end

--- Records one call under a name.
--- @param world table
--- @param name string
function M.note(world, name, ...)
	local list = world.calls[name]
	if not list then list = {}; world.calls[name] = list end
	list[#list + 1] = { ... }
	world.order[#world.order + 1] = name
end

--- A function that records its arguments and answers fixed values.
local function noting(world, name, ...)
	local answers = { n = select("#", ...), ... }
	return function(...)
		M.note(world, name, ...)
		return unpack(answers, 1, answers.n)
	end
end

--- The logger: every line is kept with its level, formatted.
local function logger(world)
	local out = {}
	for _, level in ipairs({ "debug", "info", "warn", "error", "success", "start", "trace", "done" }) do
		out[level] = function(_, message, ...)
			local ok, text = pcall(string.format, tostring(message), ...)
			world.log[#world.log + 1] = { level = level, text = ok and text or tostring(message) }
		end
	end
	out.flush_repeats = nothing
	return M.quiet(out)
end

local function metrics(world)
	local out = {
		init = function() return world.metrics_ready end,
		stop = function() M.note(world, "keys.stop"); return true end,
		is_unrecorded_app = function(app) return world.unrecorded[app] == true end,
		is_private_window = function(title) return type(title) == "string" and title:find("Private", 1, true) ~= nil end,
		is_context_protected = function(app, title)
			return world.unrecorded[app] == true or (type(title) == "string" and title:find("Private", 1, true) ~= nil)
		end,
		row_marker = function(key) return world.markers[key] end,
		media_id = function(code) return world.media[code] end,
		hold_accounting_token = function() return world.hold_token end,
		get_session_stats = function() return { keystrokes = 7, words = 2, duration_ms = 3500 } end,
		get_live_stats = function() return { wpm = 1 } end,
		is_collecting = function() return true end,
		get_categories = function() return {} end,
		withdraw_for_pointer = function(withdraw) M.note(world, "keys.withdraw_for_pointer"); withdraw() end,
	}
	return setmetatable(out, { __index = function(_, name)
		return function(...) M.note(world, "keys." .. name, ...) end
	end })
end

--- The virtual keyboard: what it types lands on the world's screen.
local function injector(world)
	local queue, injecting = {}, false
	local out = {
		_is_injecting = function() return injecting or world.injecting end,
		_begin_injection = function() injecting = true end,
		_end_injection = function()
			injecting = false
			local held = queue
			queue = {}
			return held
		end,
		_queue_char = function(entry) queue[#queue + 1] = entry; M.note(world, "output.queued", entry) end,
		open_fast_channel = function() M.note(world, "output.open"); return world.channel_opens end,
		reopen_fast_channel = function() M.note(world, "output.reopen"); return world.channel_reopens end,
		close_fast_channel = function() M.note(world, "output.close"); return world.channel_closes end,
		output_broker = function() return { id = "broker" } end,
		set_output_observer = function(fn) if fn then world.output_observer = fn end; return true end,
		set_erase_pacing = function(fn) world.erase_pacing = fn end,
		set_insertion_rule = function(fn) world.insertion_rule = fn end,
		set_inline_completion = function(fn) world.inline_completion = fn end,
		emit_key = nothing, emit_relative = nothing, release_pointer = nothing,
		caret_steps = function(text) return utf8.len(text) end,
		inject = function(erase, text, private, replay, destination, on_payload)
			world.injected[#world.injected + 1] = { erase = erase, text = text, private = private,
				replay = replay, destination = destination }
			for _, entry in ipairs(world.during_injection or {}) do world.cb.onChar(entry, 30) end
			world.during_injection = nil
			if on_payload and not world.injection_result then on_payload() end
			if world.injection_error then error(world.injection_error, 0) end
			if world.injection_result then return world.injection_result end
			world.erase_screen(erase)
			world.screen = world.screen .. text .. (replay or "")
			return { ok = true, cleanup_ok = true }
		end,
	}
	out.inject_tokens = function(erase, tokens, private, replay, destination)
		M.note(world, "output.tokens", tokens)
		return out.inject(erase, "<tokens>", private, replay, destination)
	end
	return out
end

local function layout(world)
	return {
		refresh = function(keymap) M.note(world, "layout.refresh", keymap); return world.layout_ready end,
		refresh_unless_current = function(keymap)
			M.note(world, "layout.refresh_unless_current", keymap); return world.layout_ready
		end,
		publish_current_capture = function(keymap) M.note(world, "layout.publish", keymap); return world.capture_published end,
		is_ready = function() return world.layout_ready end,
		layout_name = function() return "Controlled (US)" end,
	}
end

local function hook(world)
	local out = {}
	out.start = function(options)
		M.note(world, "hook.start", options)
		world.cb = options
		world.hook_running = world.hook_starts
		return world.hook_starts
	end
	out.isRunning = function() return world.hook_running end
	out.isRecovering = function() return world.hook_recovering end
	out.stop = function() world.hook_running = false; M.note(world, "hook.stop"); return true end
	out.emergency_stop = function(reason) world.hook_running = false; M.note(world, "hook.emergency", reason); return true end
	out.last_stop = function() return world.hook_stop end
	out.get_mode = function() return world.grabbed and "intercept" or "observe" end
	out.held_modifiers = function() return world.held end
	out.held_modifier_role = function(source, code) return world.roles[code] end
	out.source_device_identity = function(source) return source end
	out.pump = function() M.note(world, "hook.pump"); if world.pump_error then error(world.pump_error, 0) end end
	out.check_device = function() M.note(world, "hook.check_device") end
	out.idle_wait = function(timeout, companions) M.note(world, "hook.idle_wait", timeout, companions); return "waited" end
	out.set_number_row_native_gate = function(fn) world.number_row_gate = fn end
	out.set_layout = yes
	out.refresh_capture = yes
	out.physical_source_receipt = nothing
	return out
end

--- The focus guard, whose verdict the world states.
local function focus_guard(world)
	return { new = function(options)
		world.guard_options = options
		return {
			text_automation = function() return world.admitted, world.mode end,
			blocks_text = function() M.note(world, "guard.blocks"); return world.blocked end,
			capture_text_owner = function(focus, admitted_only)
				M.note(world, "guard.capture", focus, admitted_only)
				if not world.owner_available then return nil end
				return { focus = focus or "field", current = function() return world.owner_current end,
					cached = function() return world.owner_cached end }
			end,
			current_context = function() return world.context end,
			admitted_text_identity = function() return "field" end,
			focused_text_identity = function() return "field" end,
			-- As the real guard, a withdrawal also retires the daemon's text state.
			invalidate = function() M.note(world, "guard.invalidate"); options.reset_text() end,
			refresh = function(immediate) M.note(world, "guard.refresh", immediate); return world.refreshes end,
			prime = function() M.note(world, "guard.prime"); return world.primes end,
			window_changed = noting(world, "guard.window_changed"),
			has_context_operation = function() return world.context_pending end,
			automation_state = nothing,
			stop = function() M.note(world, "guard.stop"); return world.guard_stops end,
		}
	end }
end

local function catalogue(world)
	local config = {}
	config.init = function(engine, path, rebuild) world.engine, world.config_path, world.on_catalogue = engine, path, rebuild end
	config.load_all = function()
		world.engine:load_mappings(world.mappings)
		return #world.mappings, world.committed, nil, world.receipt
	end
	config.resolve = function(group, section)
		M.note(world, "config.resolve", group, section)
		return world.delays[group or ""] or { delay = world.delay }
	end
	config.set_magic_key = function() return true end
	config.parse_error_count = function() return 0 end
	config.get_categories = function() return { one = true, two = true } end
	config.is_group_enabled = function(id) return id == "one" end
	config.reload = function() M.note(world, "config.reload"); return 1, true end
	config.publication_pending = function() return false end
	config.migrate_legacy_delays = nothing
	config.set_extra_mappings_provider = function(fn) world.extra_mappings = fn end
	return M.quiet(config)
end

local function loop(world)
	return {
		run = function(callbacks)
			-- A retirement wait, unlike the daemon's loop, has no idle wait: it
			-- polls its owners and returns.
			if not callbacks.idleWait then
				M.note(world, "loop.retire")
				for _ = 1, world.retire_polls do callbacks.onIdle() end
				return
			end
			world.loop = callbacks
			M.note(world, "loop.run")
			coroutine.yield("loop")
		end,
		stop = noting(world, "loop.stop"),
		defer = function(fn) world.deferred[#world.deferred + 1] = fn; return true end,
	}
end

--- Ports whose calls are recorded and otherwise answer nothing.
local RECORDED = {
	["dictionary.engine.daemon_start"] = { "start", "before_key", "take_back" },
	["hotstrings.engine.dynamic.typography.layer"] = { "hold", "undone" },
	["hotstrings.engine.dynamic.typography.typography_settings"] = { "refresh", "start_or_report" },
	["shortcuts.engine.workflows"] = { "on_escape" },
	["shortcuts.engine.sequences"] = { "on_physical", "on_pointer", "stop" },
	["layouts.engine.emulation.pause_layout_switch"] = { "init", "start_safely", "on_pause_change", "quit_safely" },
	["gestures.engine.pointer_spotlight"] = { "dismiss" },
	["metrics.engine.typed_input_withheld"] = { "record", "set_observer" },
	["metrics.engine.system.topology_metrics"] = { "daemon_stop", "daemon_tick", "bind_topology_source" },
	["metrics.engine.system.network_metrics"] = { "daemon_tick" },
	["updater.engine.boot_ready"] = { "report", "report_quit" },
	["shortcuts.engine.timed_pause_owner"] = { "install", "changed" },
	["diagnostics.ui.field_check.field_report"] = { "show_interrupted_run" },
	["shortcuts.engine.personal_shortcuts"] = { "load" },
	["settings.engine.folder_volume"] = { "check_at_start" },
	["onboarding.ui.startup"] = { "run" },
	["clipboard.adapters.owed_restore"] = { "before_press" },
	["core.events.input_activity"] = { "note_press" },
	["core.lifecycle.engine.stage_owner"] = { "reap_settings" },
	["core.lifecycle.engine.app_identity_migration"] = { "run" },
	["hotstrings.ui.hotstring_editor.opening"] = { "init", "open_from_shortcut" },
	["shortcuts.engine.sequences_start"] = { "start" },
	["metrics.engine.tap_click_sources"] = { "bind" },
	["gestures.engine.terminal_chords"] = { "watch" },
}

--- Ports the daemon only needs to be inert.
local INERT = {
	"tap_hold.engine.writer_start", "tap_hold.ui.remap_capability",
	"layouts.adapters.input_source_switch", "layouts.engine.emulation.pause_layout_preferences",
	"gestures.adapters.workspace_switcher", "core.ui.engine.component_status",
}

local function session_ports(world, ports)
	ports["settings.engine.paths"] = { config = function(name) return world.root .. "/" .. name end,
		state = function(name) return world.root .. "/state/" .. name end,
		get_config_dir = function() return world.root end, data = function() return world.root .. "/data" end }
	ports["core.fs.adapters.storage"] = require("tests.fakes").storage()
	ports["core.events.timer_scheduler"] = world.timers
	ports["core.logger.engine.monotonic"] = { now_ms = function() return world.now end,
		resolution_ms = function() return 1 end }
	ports["core.logger.engine.shim"] = logger(world)
	ports["core.logger.engine.sink"] = { install = yes, is_installed = yes }
	ports["core.logger.engine.bootstrap_log"] = { append = noting(world, "bootstrap") }
	ports["core.lifecycle.engine.shutdown.session_lock"] = {
		protect = function() return world.lock_protects, "lock marker refused" end,
		acquire = function() return world.lock_acquires, "held elsewhere", world.lock_contended end }
	ports["core.lifecycle.engine.shutdown.signal_handlers"] = {
		start = function(handlers) world.signals = handlers; return world.signals_start end,
		stop = yes, is_settled = yes, reserve_webkit_gc_signal = yes,
		survive_closed_pipes = nothing }
	ports["core.lifecycle.engine.reload.restart_pause"] = { restore = function(actions, carry_chords)
		world.script, world.carry_chords = actions, carry_chords
		if world.restore_paused then actions.toggle_pause() end
		return world.restores
	end }
	ports["core.process.adapters.host_environment"] = { install = nothing }
	ports["core.process.engine.system_commands"] = M.quiet({ path = function(name) return "/controlled/" .. name end,
		production_deps = function() return {} end, has = yes })
	ports["settings.engine.scope.script_settings"] = { apply = noting(world, "settings.apply"),
		current = function() return "ERROR" end, set = yes }
	ports["updater.engine.config_backup"] = { recover = nothing, tell_undone = nothing }
	ports["settings.engine.scope.script_scope"] = { adopt_configured = nothing }
	ports["settings.engine.migration.migrate"] = { REGISTRY_PATH = "settings/engine/migration", boot = function() return {} end,
		read_only_notice_key = function() return world.read_only_key end }
	ports["settings.engine.migration.legacy_folder_migration"] = require("tests.support.legacy_folder_migration_stub")
	ports["hotstrings.engine.legacy_hotstring_storage"] = { import = noting(world, "legacy.import") }
	ports["diagnostics.engine.reports.snapshot"] = { pid = function() return world.pid end, prepare = function()
		return function(context) world.snapshot = context end
	end }
	ports["diagnostics.engine.reports.crash_reporter"] = { remove_legacy_dumps = nothing, dump = nothing,
		protect = function(_, body)
			local ok, result = xpcall(body, debug.traceback)
			if not ok then world.crash = tostring(result) end
			return ok, result
		end }
	ports["core.logger.engine.boot_profiler"] = M.quiet({ complete = function() return 12 end,
		begin = noting(world, "boot.begin"), stage = noting(world, "boot.stage"),
		stage_done = noting(world, "boot.done") })
	ports["core.lifecycle.engine.driver_control"] = { start = function(options)
		world.control_options = options
		return { stop = yes, handle = noting(world, "control.handle") }
	end }
	ports["diagnostics.engine.field_run.field_run"] = { start = function() return { stop = yes } end }
	ports["core.timing.engine.reload_timing"] = { complete = nothing, mark = nothing, clear = nothing }
end

local function input_ports(world, ports)
	ports["platform.input.keyboard_hook"] = hook(world)
	ports["platform.input.access"] = { is_denied = function() return world.device_denied end,
		missing_program = function() return world.missing_program end,
		report = function(...) M.note(world, "access.report", ...); return 77 end }
	ports["hotstrings.engine.device_finder"] = { find_keyboard = function() return world.found_device end,
		pin_pointer = noting(world, "pointer.pin") }
	ports["layouts.adapters.keyboard_layout"] = layout(world)
	ports["hotstrings.engine.injector"] = injector(world)
	ports["core.events.loop"] = loop(world)
	ports["metrics.engine.keystats"] = metrics(world)
	ports["metrics.engine.focus_guard"] = focus_guard(world)
	ports["platform.focus.atspi_focus_watch"] = { new = function() return M.quiet({
		start = function() return true end, wait_ready = function() return true end, stop = yes,
		take_caret_move = function() return world.caret_moved end,
		selection_length = function() return world.selection_length end }) end }
	ports["platform.focus.text_automation_status"] = M.quiet({ bind = noting(world, "status.bind"),
		publish = noting(world, "status.publish"), tick = noting(world, "status.tick"),
		set_notice_listener = function(listener) world.notice_listener = listener end,
		check_desktop_focus = noting(world, "status.desktop"), check_focus_extension = noting(world, "status.extension") })
	ports["clipboard.adapters.field_report"] = { attach = function(watch) return watch end }
	ports["clipboard.engine.history_owner"] = M.quiet()
	ports["clipboard.adapters.clipboard"] = M.quiet({ read_primary = function() return world.selection end,
		arm_transient_hint = noting(world, "clipboard.arm") })
	ports["clipboard.adapters.selection_transaction"] = { new = function(options)
		world.selection_options = options
		return world.selection_owner
	end }
	-- No native toolkit is loaded: each case would drop it and leave its finalizers.
	ports["core.ui.adapters.graphics_renderer"] = M.quiet({ is_available = function() return false end })
	ports["hotstrings.adapters.editor_selection"] = { start = noting(world, "editor_selection.start") }
end

local function engine_ports(world, ports)
	ports["hotstrings.engine.catalogue.config"] = catalogue(world)
	ports["hotstrings.engine.catalogue.language_settings"] = {
		disabled_apps = function() return world.disabled_apps end,
		personal_only = function() return world.personal_only end,
		note_fired = noting(world, "language.fired"), follow_focus = noting(world, "language.focus") }
	ports["hotstrings.engine.magic_key"] = M.quiet({ get = function() return world.magic end,
		marker = function() return world.magic end, display_text = function(text) return text end,
		init = function(_, apply) world.apply_magic = apply end })
	ports["hotstrings.engine.repeat_key"] = { is_enabled = function() return world.repeat_enabled end,
		resolve = resolve_repeat, WINDOW_CATEGORY = "magickey" }
	ports["hotstrings.engine.dynamic.typography.typography_result"] = { of = function(ch, _, app, admitted)
		M.note(world, "typography", ch, app, admitted)
		return world.typography[ch]
	end }
	ports["dictionary.engine.dictionary_layer"] = M.quiet({
		is_ready = function() return world.dictionary_ready end,
		correction = function(request) M.note(world, "dictionary.correction", request); return world.correction end,
		on_key = noting(world, "dictionary.key"), withdraw = noting(world, "dictionary.withdraw"),
		on_config_changed = noting(world, "dictionary.config"),
		handle_shortcut = function() return world.dictionary_takes end })
	ports["hotstrings.engine.matcher.terminator_settings"] = { load = noting(world, "terminators.load"), persist = nothing }
	ports["hotstrings.engine.expander.reminder"] = { start = noting(world, "reminder.start"),
		on_char = function(ch, app) M.note(world, "reminder.on_char", ch, app); return world.reminder[ch] end,
		declined = noting(world, "reminder.declined"), DISPLAY_MS = 5000,
		undo = function(record) M.note(world, "reminder.undo", record); return unpack(world.reminder_undo) end }
	ports["hotstrings.engine.template.runner"] = { fire = function(result, destination, context)
		M.note(world, "template.fire", result, destination, context)
		return world.template_outcome(context)
	end }
end

local function shortcut_ports(world, ports)
	ports["layouts.engine.game_keys_focus"] = M.quiet({
		gaming = function(code) return world.gaming end,
		hotstrings_on = function(code, disabled, app)
			for _, id in ipairs(disabled or {}) do if id == app then return false end end
			return world.hotstrings_on
		end,
		on_physical = noting(world, "game.physical"), consume_resync = function() return world.resync end,
		follow_focus = noting(world, "game.focus"), start = function(options) world.game_options = options end,
		on_pause_change = noting(world, "game.pause") })
	ports["layouts.engine.registry.emulation"] = M.quiet({
		chord_key = function() return world.chord_key end,
		on_key = function() return unpack(world.emulated, 1, 4) end,
		owns_chord = function() return false end,
		start = function(options) world.emulation = options end,
		drop_pending_dead_key = noting(world, "emulation.drop") })
	ports["layouts.engine.registry.registry"] = M.quiet({ shutdown = yes })
	ports["shortcuts.engine.keyboard_shortcuts"] = M.quiet({
		collision_identity = function(key) return key and key:lower() end,
		chord_name = function(detail) return "chord:" .. tostring(detail and detail.key) end,
		consume = function(detail, options) M.note(world, "slot.consume", detail, options); return world.slot_takes end,
		dispatch = noting(world, "slot.dispatch"), retry_failed_load = nothing,
		load_ahead = noting(world, "slot.load_ahead") })
	ports["shortcuts.engine.script_chords"] = { carry_pause_text = noting(world, "chords.carry"), init = function(options) world.chords = options end,
		on_key = function() return world.script_takes end, retry_failed_load = nothing,
		catalogue = function() return { paused_actions = { script_pause = true } } end }
	ports["shortcuts.engine.tap_keys"] = { init = function(options) world.tap_options = options end,
		on_key = function() return world.tap_takes end, keys = function() return world.tap_list end,
		get_action = function(id) return world.tap_actions[id] or "none" end, retry_failed_load = nothing }
	ports["shortcuts.engine.accented_shortcuts"] = { on_key = function(_, options)
		world.accent_options = options
		return world.accented, nothing
	end }
	ports["shortcuts.engine.action_handlers"] = { compose = function(...)
		M.note(world, "actions.compose", ...)
		return { composed = true }
	end }
	ports["shortcuts.engine.star_key_source"] = { init = function(options) world.star = options end }
	ports["shortcuts.engine.wrap_on_type"] = { new = function(options)
		world.wrap = options
		return { on_key = function() return world.wrap_takes end,
			end_selection_window = noting(world, "wrap.end"), on_pointer_down = noting(world, "wrap.pointer") }
	end }
	ports["tap_hold.engine.manager"] = M.quiet({
		init = function(options) world.tap_hold = options; return world.tap_hold_starts end,
		set_paused = function(paused) M.note(world, "taphold.paused", paused); return true end,
		is_active = function() return world.tap_hold_active end, feature_enabled = yes,
		keys = function() return world.hold_keys end, observe_copy_activity = noting(world, "taphold.copy") })
	ports["tap_hold.engine.writer"] = { FILE_NAME = "tap_hold.toml", migrate_file = nothing }
end

--- Every port of one world.
--- @param world table
--- @return table ports Module name to module.
function M.build(world)
	local ports = {}
	for name, functions in pairs(RECORDED) do
		local port = {}
		for _, fn in ipairs(functions) do port[fn] = noting(world, name:match("[^%.]+$") .. "." .. fn) end
		ports[name] = M.quiet(port)
	end
	for _, name in ipairs(INERT) do ports[name] = M.quiet({ start = nothing }) end
	ports["tap_hold.engine.writer_start"] = nothing
	ports["core.ui.engine.display_server"] = { is_wayland = function() return world.wayland end,
		is_x11 = function() return not world.wayland end, desktop_is = function() return false end,
		kind = function() return "x11" end }
	ports["core.lifecycle.engine.runtime_guard"] = {
		optional_require = function(name) return world.optional[name] end,
		call = function(label, callback, on_error)
			local ok, result = pcall(callback)
			if ok then return true, result end
			M.note(world, "guard.failed", label, result)
			if on_error then on_error() end
			return false, result
		end }
	session_ports(world, ports)
	input_ports(world, ports)
	engine_ports(world, ports)
	shortcut_ports(world, ports)
	return ports
end

return M
