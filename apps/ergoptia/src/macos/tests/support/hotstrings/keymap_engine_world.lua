--- tests/support/hotstrings/keymap_engine_world.lua

--- ==============================================================================
--- MODULE: Keymap Engine World (macOS test support)
--- DESCRIPTION:
--- The real keymap and its four event taps over a scripted desktop: the case
--- decides each event's provenance, the focused window, the clock and the
--- timers, and reads what the keymap logged, deferred and asked of the AI.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

--- A logger that keeps every line as "level message".
local function logger(w)
	local stub = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "start", "success", "warn", "error" }) do
		stub[level] = function(_, message, ...)
			w.lines[#w.lines + 1] = level .. " " .. string.format(message, ...)
		end
	end
	stub.is_enabled = function() return w.debug_level == true end
	return stub
end

--- An AI bridge that records each call; `w.answers[name]` replaces an answer.
local function bridge(w)
	local defaults = {
		init = true, reset_quarantined_context = true, reset_for_action_epoch = true,
		invalidate_hotstring_preview = true, reconcile_observation_gap = true,
		is_runtime_available = true, reset_for_teardown = true, stop = true,
		reset_predictions = true, handle_llm_keys = false, get_llm_enabled = false,
		check_escape_reset = false, has_pending_prediction = false,
		is_hotstring_preview_visible = false, owns_visible_magic_action = false,
	}
	return setmetatable({}, { __index = function(self, name)
		local fn = function(...)
			w.bridge[#w.bridge + 1] = { name, ... }
			local answer = w.answers[name]
			if answer == nil then answer = defaults[name] end
			if type(answer) == "function" then return answer(...) end
			return answer
		end
		rawset(self, name, fn)
		return fn
	end })
end

--- Event provenance read off the scripted event.
local function provenance()
	return {
		STATUS_OWNED = "owned", STATUS_FOREIGN = "foreign", STATUS_UNREADABLE = "unreadable",
		classify_with_fence = function(e)
			if e.classify_error then error(e.classify_error) end
			return e.provenance, e.status or (e.provenance and "owned" or "foreign"), e.fence, e.replay
		end,
		classify = function(e) return e.provenance, e.status or "foreign" end,
		is_owned = function(e) return e.owned == true end,
	}
end

--- Scripts the focused window and field.
local function script_desktop(w)
	local Utils = package.loaded["hotstrings.engine.expander.utils"]
	Utils.is_ignored_window = function() return w.ignored, w.generation end
	Utils.is_secure_field = function() return w.secure, 0 end
	Utils.window_mode_admits = function() return w.window_mode end
	Utils.focus_moved_since = function() return w.focus_moved end
	Utils.field_changed_since = function() return w.field_changed end
	Utils.start_ignored_win_tracking = function() return w.tracking end
	Utils.prewarm_ignored_win_watchers = function() return w.prewarmed end
	Utils.stop = function() w.utils_stops = w.utils_stops + 1 return w.utils_stop end
	w.utils = Utils
end

--- Puts the clock, the zero-delay timers and the deferred work in the case's hands.
local function script_time(w)
	local Scheduler = require("core.events.timer_scheduler")
	Scheduler.hotstring_time = function() return w.now end
	Scheduler.after = function(delay, fn)
		local handle = { timer = {}, delay = delay, fn = fn }
		w.timers[#w.timers + 1] = handle
		return handle, w.timer_committed
	end
	Scheduler.onSettled = function(handle, observer) handle.settled = observer return true end
	Scheduler.cancel = function(handle)
		if w.cancel_refused then return false end
		handle.cancelled, handle.timer = true, nil
		return true
	end
	local Synthetic = require("platform.input.synthetic_input")
	Synthetic.defer_after_callback = function(label, fn, ...)
		w.deferred[#w.deferred + 1] = { label = label, fn = fn, args = table.pack(...) }
		return w.defer_refused ~= true
	end
	Synthetic.admission_open = function() return w.admission end
	Synthetic.current_action_epoch = function() return w.epoch end
	Synthetic.register_action_listener = function(_, fn)
		w.listener = fn
		return true
	end
	Synthetic.unregister_action_listener = function() w.listener = nil return true end
	w.synthetic = Synthetic
	require("core.events.clock").lateness_ms = function(e) return e.lateness, e.stamp end
end

--- The doubles the keymap graph is loaded over.
local function install(w)
	for name in pairs(package.loaded) do
		if type(name) == "string" and (helpers.is_driver_module(name)
			or helpers.in_module_family(name, "hotstrings.engine.expander")) then
			package.loaded[name] = nil
		end
	end
	local hs_stub = require("tests.stubs.hs")
	hs_stub.__reset()
	_G.hs = hs_stub
	package.loaded["hs"] = hs_stub
	if w.options.prepare then w.options.prepare(hs_stub, w) end
	package.loaded["core.logger.engine.logger"] = logger(w)
	package.loaded["ai.engine.bridge"] = bridge(w)
	package.loaded["diagnostics.adapters.event_provenance"] = provenance()
	local State = require("hotstrings.engine.expander.state")
	package.loaded["hotstrings.engine.expander.state"] = setmetatable({ new = function(...)
		w.state = State.new(...)
		return w.state
	end }, { __index = State })
	for name, module in pairs(w.options.modules or {}) do package.loaded[name] = module end
	return hs_stub
end

--- Files each of the keymap's four taps under its name; taps of an earlier
--- world stay listed by the stub, so the latest one of each kind is kept.
local function collect_taps(w, hs_stub)
	local types = hs_stub.eventtap.event.types
	local names = { [types.keyDown] = "keyDown", [types.keyUp] = "keyUp",
		[types.flagsChanged] = "flags", [types.leftMouseDown] = "mouse" }
	w.types = types
	for _, tap in ipairs(hs_stub.eventtap.__taps) do
		local name = names[tap.types[1]]
		if name then w.taps[name] = tap end
	end
end

--- A scripted event. `fields`: code, chars, flags, raw, kind, provenance, status,
--- fence, replay, owned, properties, plus any `*_error` message.
function M.event(fields)
	local e = {}
	for key, value in pairs(fields or {}) do e[key] = value end
	e.getKeyCode = function()
		if e.code_error then error(e.code_error) end
		return e.code or 0
	end
	e.getCharacters = function() return e.chars end
	e.getFlags = function()
		if e.flags_error then error(e.flags_error) end
		return e.flags or {}
	end
	e.getType = function() return e.kind end
	e.rawFlags = function()
		if e.raw_error then error(e.raw_error) end
		return e.raw
	end
	e.getProperty = function(_, property) return e.properties and e.properties[property] or 0 end
	return e
end

--- Adds the case's gestures to the world.
local function add_gestures(w)
	local function send(tap, fields)
		w.now = w.now + 0.01
		return w.taps[tap].fn(M.event(fields))
	end
	--- A physical key-down; `fields` as for M.event.
	function w.down(code, chars, fields)
		local all = { code = code, chars = chars }
		for key, value in pairs(fields or {}) do all[key] = value end
		return send("keyDown", all)
	end
	--- Types characters one key each.
	function w.type(text)
		for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do w.down(0, ch) end
	end
	function w.up(code, fields)
		local all = { code = code }
		for key, value in pairs(fields or {}) do all[key] = value end
		return send("keyUp", all)
	end
	--- A modifier edge.
	function w.edge(code, fields)
		local all = { code = code }
		for key, value in pairs(fields or {}) do all[key] = value end
		return send("flags", all)
	end
	--- A pointer event of the named type.
	function w.pointer(type_name, fields)
		local all = { kind = w.types[type_name] }
		for key, value in pairs(fields or {}) do all[key] = value end
		return send("mouse", all)
	end
	--- Runs the work deferred off the taps.
	function w.run_deferred()
		local queued = w.deferred
		w.deferred = {}
		for _, item in ipairs(queued) do item.fn(table.unpack(item.args, 1, item.args.n)) end
	end
	--- Fires the zero-delay timers armed so far.
	function w.run_timers()
		local armed = w.timers
		w.timers = {}
		for _, handle in ipairs(armed) do
			if not handle.cancelled and handle.delay == 0 then
				handle.fn()
				handle.timer = nil
				if handle.settled then handle.settled() end
			end
		end
	end
end

--- Adds the readings of the log and of the AI calls.
local function add_readings(w)
	--- How many lines of a level hold `text`.
	function w.logged(level, text)
		local count = 0
		for _, line in ipairs(w.lines) do
			if line:sub(1, #level + 1) == level .. " " and line:find(text, 1, true) then count = count + 1 end
		end
		return count
	end
	--- How many times the AI was asked `name`.
	function w.asked(name)
		local count = 0
		for _, call in ipairs(w.bridge) do
			if call[1] == name then count = count + 1 end
		end
		return count
	end
	--- Puts a long pause before the next key.
	function w.pause_typing() w.now = w.now + 60 end
	--- Forgets what was logged, asked and deferred so far.
	function w.clear() w.lines, w.bridge, w.deferred = {}, {}, {} end
end

--- Builds a fresh keymap and runs `body(world)`.
--- @param options table|function { modules = name -> double,
---   prepare = fn(hs_stub, world) run before the keymap loads } or the body.
--- @param body function|nil
function M.with(options, body)
	if type(options) == "function" then options, body = {}, options end
	local w = { options = options, lines = {}, bridge = {}, answers = {}, deferred = {}, timers = {},
		taps = {}, now = 1000, epoch = {}, admission = true, ignored = false, generation = 0,
		secure = false, window_mode = false, focus_moved = false, field_changed = false,
		tracking = 0, prewarmed = true, utils_stop = true, utils_stops = 0, timer_committed = true }
	local saved = {}
	for name, module in pairs(package.loaded) do saved[name] = module end
	local saved_hs = _G.hs
	local ok, err = xpcall(function()
		local hs_stub = install(w)
		script_time(w)
		w.keymap = require("hotstrings.engine.expander")
		script_desktop(w)
		collect_taps(w, hs_stub)
		add_gestures(w)
		add_readings(w)
		body(w)
	end, debug.traceback)
	for name in pairs(package.loaded) do package.loaded[name] = saved[name] end
	for name, module in pairs(saved) do package.loaded[name] = module end
	_G.hs = saved_hs
	if not ok then error(err, 0) end
end

--- Runs `body(world)` with Quartz carrying the given device bits for each Shift.
function M.with_shift_masks(left, right, body)
	M.with(function(w)
		hs.eventtap.event.rawFlagMasks = { deviceLeftShift = left, deviceRightShift = right }
		local ok, err = pcall(body, w)
		hs.eventtap.event.rawFlagMasks = nil
		if not ok then error(err, 0) end
	end)
end

return M
