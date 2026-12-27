--- tests/support/gestures/recognizer_rig.lua

--- ==============================================================================
--- MODULE: Gesture Recognizer Rig
--- DESCRIPTION:
--- Loads a fresh gestures.engine.engine over a driven clock, a recording logger,
--- recording dispatchers and native doubles, so a test plays touch frames at
--- exact times and reads what fired and what was logged.
---
--- FEATURES & RATIONALE:
--- 1. Every timing is a distinct binary fraction, so a test can stand exactly on
---    a threshold and a swapped registry key is visible.
--- 2. Everything the engine requires is restored after each scenario.
--- ==============================================================================

local M = {}

M.SEC = {
	tap_max_ms               = 1.0,
	live_rearm_ms            = 0.5,
	live_rearm_reverse_ms    = 0.25,
	finger_confirm_ms        = 0.125,
	finger_drop_confirm_ms   = 0.75,
	finger_count_stable_ms   = 0.0625,
	multi_finger_landing_ms  = 769 / 2048,
	pair_join_confirm_ms     = 129 / 4096,
	scroll_momentum_guard_ms = 1535 / 8192,
}

local MODULE_NAMES = {
	"hs",
	"core.events.timer_scheduler",
	"core.logger.engine.logger",
	"core.timing.engine.timings",
	"menu.engine.manifest_reader",
	"onboarding.adapters.accessibility_permission",
	"shortcuts.adapters.mouse_control",
	"diagnostics.adapters.event_provenance",
	"shortcuts.engine.ai_actions",
	"keyboard.adapters.event_tap_gate",
	"gestures.engine.geometry",
	"gestures.engine.frame_clock",
	"gestures.engine.engine",
}

local DIRS = { "left", "right", "up", "down", "left_up", "right_up", "left_down", "right_down" }

--- Returns a bindings table with every slot of two to five fingers unbound.
--- @param bound table|nil Slot bindings laid over the unbound table.
--- @return table
function M.bindings(bound)
	local ga = {}
	for n = 2, 5 do
		ga["tap_" .. n] = "none"
		for _, d in ipairs(DIRS) do ga["swipe_" .. n .. "_" .. d] = "none" end
		if n > 2 then ga["swipe_" .. n .. "_horiz"] = "none" end
	end
	for slot, action in pairs(bound or {}) do ga[slot] = action end
	return ga
end

--- Builds the contacts of one hand, ten millimeters apart.
--- @param n number Finger count.
--- @param dx number|nil Horizontal offset of every contact.
--- @param dy number|nil Vertical offset of every contact.
--- @return table touches
function M.hand(n, dx, dy)
	local touches = {}
	for i = 1, n do
		touches[i] = { absoluteVector = { position = {
			x = 40 + 10 * (i - 1) + (dx or 0), y = 50 + (dy or 0) } } }
	end
	return touches
end

--- One contact at a position.
--- @param x number
--- @param y number
--- @param major number|nil
--- @return table touch
function M.touch(x, y, major)
	return { absoluteVector = { position = { x = x, y = y } }, majorAxis = major }
end

local function recording_logger(lines)
	local logger = {}
	for _, level in ipairs({ "debug", "info", "warn", "error", "start", "success", "done", "trace" }) do
		logger[level] = function(module, fmt, ...)
			local text = fmt
			if select("#", ...) > 0 then
				local ok, out = pcall(string.format, fmt, ...)
				text = ok and out or ("UNFORMATTABLE " .. tostring(fmt))
			end
			lines[#lines + 1] = { level = level, module = module, text = text }
		end
	end
	logger.callback = function(module, label, fn, ...)
		local results = table.pack(xpcall(fn, debug.traceback, ...))
		if not results[1] then
			logger.error(module, "Callback '%s' raised: %s.", label, tostring(results[2]))
		end
		return table.unpack(results, 1, results.n)
	end
	return logger
end

local function native_tap(rig, callback)
	local tap = { callback = callback, enabled = false, stops = 0, starts = 0 }
	function tap:start()
		self.starts = self.starts + 1
		self.enabled = true
		return self
	end
	function tap:stop()
		self.stops = self.stops + 1
		self.enabled = false
		return self
	end
	function tap:isEnabled() return self.enabled end
	if rig.options.shape_tap then rig.options.shape_tap(tap) end
	return tap
end

local function install(rig)
	local options = rig.options
	local hs = require("tests.stubs.hs")
	hs.__reset()
	_G.hs = hs
	package.loaded["hs"] = hs
	hs.timer.absoluteTime = function() return rig.now * 1e9 end
	hs.timer.secondsSinceEpoch = function() return 1700000000 + rig.now end

	package.loaded["core.logger.engine.logger"] = recording_logger(rig.lines)
	local Count = require("tests.support.registry_count")
	package.loaded["core.timing.engine.timings"] = {
		count = Count,
		sec = function(section, key)
			assert(section == "gestures" and M.SEC[key], "unknown timing " .. section .. "." .. key)
			return M.SEC[key]
		end,
	}
	package.loaded["menu.engine.manifest_reader"] = {
		default_for = function(key)
			rig.defaults_read[#rig.defaults_read + 1] = key
			return options.default_step or 20
		end,
	}
	package.loaded["onboarding.adapters.accessibility_permission"] = {
		is_trusted = function() return options.trusted end,
	}
	package.loaded["shortcuts.adapters.mouse_control"] = {
		any_button_down = function()
			rig.button_reads = rig.button_reads + 1
			return rig.button_down
		end,
	}
	package.loaded["diagnostics.adapters.event_provenance"] = {
		is_owned = function(event) return type(event) == "table" and event.owned == true end,
	}
	package.loaded["shortcuts.engine.ai_actions"] = {
		blocked = function(action) return action:sub(1, 4) == "llm_" end,
	}
	package.loaded["keyboard.adapters.event_tap_gate"] = {
		new = function(types, callback)
			if options.tap_factory then return options.tap_factory(rig, types, callback) end
			rig.tap = native_tap(rig, callback)
			rig.tap.types = types
			rig.taps[#rig.taps + 1] = rig.tap
			return rig.tap
		end,
	}
end

--- Plays one frame at a time.
--- @param rig table
--- @param at number Awake time of the frame.
--- @param touches table
--- @param stamp number|nil Device capture stamp.
local function frame(rig, at, touches, stamp)
	rig.now = at
	rig.engine.process_frame(touches, stamp)
end

local function new_rig(options)
	local rig = {
		options = options, now = 0, lines = {}, fired = {}, defaults_read = {},
		button_reads = 0, button_down = false, taps = {},
	}
	rig.state = {
		enabled = true, suspended = false, ga = M.bindings(options.ga),
		modes = options.modes or {}, sensitivities = options.sensitivities or {},
		system_held = options.system_held,
	}
	rig.actions = {
		execute_single = function(action, slot)
			rig.fired[#rig.fired + 1] = { "single", action, slot }
			if options.single then return options.single(action, slot) end
			return true
		end,
		execute_axis = function(action, forward)
			rig.fired[#rig.fired + 1] = { "axis", action, forward }
			if options.axis then return options.axis(action, forward) end
			return true
		end,
	}
	rig.frame = function(at, touches, stamp) frame(rig, at, touches, stamp) end
	rig.lift = function(at) frame(rig, at, {}) end
	--- Counts the log lines of a level holding a substring.
	rig.logged = function(level, needle)
		local count = 0
		for _, line in ipairs(rig.lines) do
			if line.level == level and line.text:find(needle, 1, true) then count = count + 1 end
		end
		return count
	end
	--- Returns the actions dispatched so far, as one comma-separated string.
	rig.actions_fired = function()
		local names = {}
		for _, f in ipairs(rig.fired) do names[#names + 1] = f[2] end
		return table.concat(names, ",")
	end
	return rig
end

--- Runs a scenario against a fresh engine.
--- @param options table|nil ga, modes, sensitivities, system_held, single, axis,
---   shape_tap, tap_factory, trusted, default_step, no_init.
--- @param scenario function Receives the rig.
function M.with(options, scenario)
	options = options or {}
	local saved = {}
	for _, name in ipairs(MODULE_NAMES) do
		saved[name] = package.loaded[name]
		package.loaded[name] = nil
	end
	local saved_hs = _G.hs
	local saved_first = _G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME
	local rig = new_rig(options)
	local ok, err = xpcall(function()
		install(rig)
		rig.engine = require("gestures.engine.engine")
		if not options.no_init then
			assert(rig.engine.init(rig.state, rig.actions) == true, "the engine must initialize")
		end
		scenario(rig)
	end, debug.traceback)
	_G.hs = saved_hs
	_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME = saved_first
	for _, name in ipairs(MODULE_NAMES) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

--- Runs a scenario with every finger count's tap bound, unless options bind slots.
--- @param options table As for M.with.
--- @param scenario function Receives the rig.
function M.with_taps(options, scenario)
	options.ga = options.ga or { tap_2 = "two", tap_3 = "three", tap_4 = "four", tap_5 = "five" }
	M.with(options, scenario)
end

--- Plays still contacts at each of the given times.
--- @param r table The rig.
--- @param fingers number
--- @param times number[]
function M.still(r, fingers, times)
	for _, time in ipairs(times) do r.frame(time, M.hand(fingers)) end
end

--- Returns frame times one 64th of a second apart.
--- @param from number
--- @param count number
--- @return number[]
function M.ticks(from, count)
	local times = {}
	for i = 1, count do times[i] = from + (i - 1) / 64 end
	return times
end

return M
