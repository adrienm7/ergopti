--- tests/unit/gestures/engine/engine/lifecycle_harness.lua

--- ==============================================================================
--- MODULE: Gesture Lifecycle Harness
--- DESCRIPTION:
--- Loads a fresh gestures.engine over scriptable doubles of every boundary it
--- owns: touch devices, event taps, the wake watcher, recurring timers (see
--- lifecycle_natives.lua), the engine, the actions and the log. Each double records what it was asked, so a
--- test states what the module did, and reads `ctl` at call time, so a test can
--- change a native answer between two lifecycle steps.
--- ==============================================================================

local M = {}

local Natives = require("tests.unit.gestures.engine.engine.lifecycle_natives")
local note, hook = Natives.note, Natives.hook

local PRIMARY = "hs._asm.undocumented.touchdevice"
local VENDOR = "vendor.hs_asm.undocumented.touchdevice"

local PREWARMED = {
	"hs.window", "hs.spaces", "hs.eventtap", "hs.mouse",
	"hs.asapplescript", "hs.layout", "hs.timer", "hs.canvas",
}

local OWNED = {
	"hs", PRIMARY, VENDOR, "hs.caffeinate.watcher",
	"core.events.timer_scheduler", "core.logger.engine.logger",
	"menu.engine.manifest_reader", "keyboard.adapters.event_tap_gate",
	"core.ui.engine.notifications", "core.timing.engine.timings",
	"gestures.engine", "gestures.engine.actions", "gestures.engine.conflicts",
	"gestures.engine.engine", "gestures.engine.frame_evidence", "tests.stubs.hs",
}
for _, name in ipairs(PREWARMED) do OWNED[#OWNED + 1] = name end

local GLOBALS = {
	"hs", "ERGOPTI_TOUCH_DEVICES", "ERGOPTI_TOUCH_WATCHERS",
	"ERGOPTI_TOUCH_WATCHER_TOKENS", "ERGOPTI_SLEEP_WATCHER",
	"ERGOPTI_GESTURE_PRIMER", "ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME",
}

-- The delegations gestures.engine exposes under its own names.
M.ACTION_DELEGATES = {
	get_sg_names = "get_sg_names", get_action_label = "get_label",
	get_action_parameter_spec = "get_action_parameter_spec",
	program_binding_supported = "program_binding_supported",
	is_assignable = "is_assignable",
	validate_action_parameter = "validate_action_parameter",
	parameter_prompt = "parameter_prompt", parameter_error = "parameter_error",
	get_action_parameter = "get_action_parameter",
	set_action_parameter = "set_action_parameter",
	send_vocabulary = "send_vocabulary", llm_prompt_choices = "llm_prompt_choices",
	llm_prompt_default_count = "llm_prompt_default_count",
	llm_vision_choices = "llm_vision_choices",
	llm_language_choices = "llm_language_choices",
	get_all_action_parameters = "get_all_action_parameters",
	configure_program_admission = "configure_program_admission",
	program_admission_available = "program_admission_available",
	split_action_parameter_key = "split_action_parameter_key",
	replace_action_parameters = "replace_action_parameters",
	begin_click_binding_change = "begin_click_binding_change",
	finish_click_binding_change = "finish_click_binding_change",
	forceCleanup = "force_cleanup", toggleRightClick = "toggle_right_click",
	triggerLookup = "trigger_lookup", isRightClickHeld = "is_right_click_held",
}





-- ===================================
-- ===================================
-- ======= 1/ Boundary Doubles =======
-- ===================================
-- ===================================

local function install_logger(ctx)
	local logger = {
		pcall = function(_, fn, ...) return pcall(fn, ...) end,
	}
	local levels = { "error", "warn", "info", "success", "debug", "start", "done", "trace" }
	for _, level in ipairs(levels) do
		logger[level] = function(tag, message, ...)
			ctx.logs[#ctx.logs + 1] = { level = level, tag = tag, text = string.format(message, ...) }
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
end

local function install_actions(ctx)
	local actions = { AX_NAMES = { "ax" }, SG_NAMES = { "sg" } }
	for _, source in pairs(M.ACTION_DELEGATES) do
		actions[source] = function() return source end
	end
	actions.init = function(core) ctx.core = core end
	actions.is_assignable = function(action)
		note(ctx, "actions.is_assignable:" .. action)
		return action ~= "unknown"
	end
	actions.force_cleanup = function(parent)
		note(ctx, "actions.force_cleanup:" .. tostring(parent))
		if ctx.ctl.cleanup == "throw" then error("cleanup raised") end
		if ctx.ctl.cleanup == "refuse" then return false end
		return true
	end
	actions.resume_after_cleanup = function(parent)
		note(ctx, "actions.resume:" .. tostring(parent))
		hook(ctx, "resume_after_cleanup")
		if ctx.ctl.resume == "throw" then error("resume raised") end
		if ctx.ctl.resume == "refuse" then return false end
		return true
	end
	actions.begin_click_binding_change = function(slot, previous)
		note(ctx, "actions.begin:" .. slot .. ":" .. tostring(previous))
		if ctx.ctl.click_begin == "refuse" then return nil end
		return { slot = slot }
	end
	actions.finish_click_binding_change = function(change, commit)
		note(ctx, "actions.finish:" .. change.slot .. ":" .. tostring(commit))
		return ctx.ctl.click_finish ~= "refuse"
	end
	ctx.actions = actions
	package.loaded["gestures.engine.actions"] = actions
end

local function install_engine(ctx)
	package.loaded["gestures.engine.engine"] = {
		init = function(core, actions)
			note(ctx, "engine.init")
			ctx.engine_init_args = { core, actions }
			hook(ctx, "engine_init")
			if ctx.ctl.engine_init == "throw" then error("engine init raised") end
			if ctx.ctl.engine_init == "refuse" then return false end
			return true
		end,
		process_frame = function(touches, stamp)
			ctx.frames[#ctx.frames + 1] = { touches = touches, stamp = stamp or false }
			if ctx.ctl.process == "throw" then error("frame refused") end
		end,
		stop = function()
			note(ctx, "engine.stop")
			if ctx.ctl.engine_stop == "throw" then error("engine stop raised") end
			if ctx.ctl.engine_stop == "refuse" then return false end
			return true
		end,
		cancel_current_gesture = function()
			note(ctx, "engine.cancel")
			if ctx.ctl.cancel_gesture == "throw" then error("cancel raised") end
			if ctx.ctl.cancel_gesture == "refuse" then return false end
			return true
		end,
		emergency_reset = function() note(ctx, "engine.emergency_reset") end,
	}
end

local function install_conflicts(ctx)
	local function record(name, value)
		return function(...)
			ctx.conflict_calls[#ctx.conflict_calls + 1] = { name = name, args = { ... } }
			return value
		end
	end
	local conflicts = {
		slot_held_by_system = record("held", "held"),
		apply_all_overrides = record("apply", "applied"),
		restore_all_overrides = record("restore", "restored"),
		refresh = record("refresh", "refreshed"),
		active_conflicts = record("active", "active"),
		open_settings = record("open", "opened"),
		native_pinch_enabled = record("pinch", "pinched"),
		slot_system_state = record("slot_state", "state"),
		set_state_listener = record("listener", "listened"),
		on_action_changed = record("changed", "changed"),
	}
	ctx.conflicts = conflicts
	package.loaded["gestures.engine.conflicts"] = conflicts
end

local function install_hs(ctx)
	local hs_stub = require("tests.stubs.hs")
	hs_stub.__reset()
	hs_stub.timer.secondsSinceEpoch = function() return ctx.clock end
	hs_stub.timer.doAfter = function(delay, fn)
		ctx.delayed[#ctx.delayed + 1] = { delay = delay, fn = fn }
		return {}
	end
	hs_stub.mouse.absolutePosition = function(point)
		if ctx.ctl.kickstart == "throw" then error("mouse refused") end
		if point == nil then
			hook(ctx, "kickstart")
			return { x = 100, y = 200 }
		end
		ctx.mouse_moves[#ctx.mouse_moves + 1] = point
	end
	hs_stub.eventtap.event.newScrollWheelEvent = function(offsets, mods, unit)
		return { post = function()
			ctx.scroll_posts[#ctx.scroll_posts + 1] = { offsets = offsets, mods = mods, unit = unit }
		end }
	end
	hs_stub.eventtap.event.types = ctx.ctl.event_types
	hs_stub.window.focusedWindow = function() ctx.focus_polls = ctx.focus_polls + 1 end
	_G.hs = hs_stub
	package.loaded["hs"] = hs_stub
end





-- =================================
-- =================================
-- ======= 2/ Fixture Runner =======
-- =================================
-- =================================

local function default_ctl()
	return {
		gate_open = true,
		devices = { 42 },
		hooks = {},
		touch = "primary",
		event_types = {
			gesture = 29, scrollWheel = 22, beginGesture = 61, endGesture = 62,
			swipe = 31, magnify = 30, rotate = 18, directTouch = 37, smartMagnify = 32,
		},
	}
end

local function install_touchdevice(ctx)
	local module = Natives.new_touchdevice(ctx)
	ctx.touchdevice = module
	local where = ctx.ctl.touch
	for _, name in ipairs({ PRIMARY, VENDOR }) do
		package.preload[name] = function() error("not installed") end
	end
	if where == "primary" then
		package.preload[PRIMARY] = function() return module end
		package.preload[VENDOR] = function() return { devices = function() return {} end } end
	elseif where == "vendor" then
		package.preload[VENDOR] = function() return module end
	elseif where == "false" then
		package.preload[PRIMARY] = function() return false end
		package.preload[VENDOR] = function() return module end
	end
end

local function install_prewarm(ctx)
	for _, name in ipairs(PREWARMED) do
		package.preload[name] = function()
			ctx.required[name] = true
			hook(ctx, "prewarm")
			return {}
		end
	end
end

--- Runs one scenario against a fresh gesture lifecycle.
--- @param overrides table|nil Initial `ctl` values.
--- @param scenario function fn(gestures, ctx).
function M.run(overrides, scenario)
	local ctl = default_ctl()
	for key, value in pairs(overrides or {}) do ctl[key] = value end
	local saved_loaded, saved_preload, saved_globals = {}, {}, {}
	for _, name in ipairs(OWNED) do
		saved_loaded[name], saved_preload[name] = package.loaded[name], package.preload[name]
		package.loaded[name] = nil
	end
	for _, name in ipairs(GLOBALS) do saved_globals[name] = _G[name] end
	for _, name in ipairs(GLOBALS) do _G[name] = nil end

	local ctx = {
		ctl = ctl, logs = {}, trace = {}, frames = {}, timers = {}, delayed = {},
		callbacks = {}, watchers = {}, watcher_of = {}, devices_of = {}, primers = {},
		wakes = {}, listeners = {}, mouse_moves = {}, scroll_posts = {},
		conflict_calls = {}, required = {}, enumerations = 0, focus_polls = 0, clock = 1000,
	}
	local ok, err = xpcall(function()
		install_hs(ctx)
		install_logger(ctx)
		install_actions(ctx)
		install_engine(ctx)
		install_conflicts(ctx)
		Natives.install_scheduler(ctx)
		install_touchdevice(ctx)
		Natives.install_primer_gate(ctx)
		Natives.install_wake(ctx)
		install_prewarm(ctx)
		package.loaded["menu.engine.manifest_reader"] = {
			default_for = function(key)
				if key == "gestures.enabled" then return "ENABLED_DEFAULT" end
				if key:match("^gestures%.modes%.") then return "mode:" .. key end
				if key:match("^gestures%.sensitivities%.") then return ctl.default_step or 5 end
				return "default:" .. key
			end,
			recommended_for = function(key) return "recommended:" .. key end,
		}
		package.loaded["core.ui.engine.notifications"] = {}
		package.loaded["core.timing.engine.timings"] = {
			sec = function(group, key)
				assert(group == "gestures", "unknown timing group")
				local seconds = {
					startup_safety_probe_ms = 5, startup_phase_timeout_ms = 40,
					health_check_interval_ms = 30, probe_interval_ms = 2,
					emergency_recycle_delay_ms = 0.02,
				}
				return assert(seconds[key], "unknown timing " .. tostring(key))
			end,
		}
		-- What a reload finds published by the previous instance.
		for name, value in pairs(ctl.globals or {}) do _G[name] = value end
		ctx.gestures = require("gestures.engine")
		scenario(ctx.gestures, ctx)
	end, debug.traceback)

	for _, name in ipairs(GLOBALS) do _G[name] = saved_globals[name] end
	for _, name in ipairs(OWNED) do
		package.loaded[name], package.preload[name] = saved_loaded[name], saved_preload[name]
	end
	if not ok then error(err, 0) end
end





-- ===============================
-- ===============================
-- ======= 3/ Observations =======
-- ===============================
-- ===============================

-- One native owner of each kind that can refuse its release: the `ctl` answer
-- that makes it refuse, and whether that owner is still live.
M.DEBTS = {
	["primer"] = { "primer_stop", "false", function(ctx) return ctx.primers[1].running end },
	["wake watcher"] = { "wake_stop", "false", function(ctx) return ctx.wakes[1].running end },
	["timer"] = { "cancel_timer", "refuse", function(ctx) return ctx.timers[1].active end },
	["touch watcher"] = { "watcher_stop", "stuck", function(ctx) return ctx.watchers[1].running_state end },
}

--- Counts log lines of one level containing a fragment.
function M.logged(ctx, level, fragment)
	local count = 0
	for _, line in ipairs(ctx.logs) do
		if line.level == level and line.text:find(fragment, 1, true) then count = count + 1 end
	end
	return count
end

--- Counts trace entries starting with a prefix.
function M.traced(ctx, prefix)
	local count = 0
	for _, entry in ipairs(ctx.trace) do
		if entry:sub(1, #prefix) == prefix then count = count + 1 end
	end
	return count
end

--- Forgets what was observed so far, keeping the module's state.
function M.clear(ctx)
	ctx.logs, ctx.trace = {}, {}
end

--- Returns the live discovery timers.
function M.live_timers(ctx)
	local live = {}
	for _, timer in ipairs(ctx.timers) do
		if timer.active then live[#live + 1] = timer end
	end
	return live
end

--- Delivers one frame with a capture stamp to a device's registered callback.
function M.frame(ctx, id, touches, stamp)
	ctx.callbacks[id](nil, touches, stamp, nil)
end

return M
