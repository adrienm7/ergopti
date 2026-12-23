--- tests/support/capsword_watcher_harness.lua

--- ==============================================================================
--- MODULE: CapsWord Watcher Harness
--- DESCRIPTION:
--- A running CapsWord watcher over the real settings owner and policy, with the
--- clock, the event tap, the trackpad and the Karabiner variable under control.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local TOKEN = "0123456789abcdef0123456789abcdef"
M.TOKEN = TOKEN
M.TYPES = {
	mouseMoved = 1, scrollWheel = 2, gesture = 3,
	leftMouseDown = 4, rightMouseDown = 5, otherMouseDown = 6, keyDown = 7,
}

--- A logger that keeps the INFO and ERROR lines of one harness.
local function recording_logger(h)
	local logger = helpers.make_logger_stub()
	logger.info = function(_module, format_string, ...)
		h.logged_info[#h.logged_info + 1] = string.format(format_string, ...)
	end
	logger.error = function(_module, format_string, ...)
		h.logged_errors[#h.logged_errors + 1] = string.format(format_string, ...)
	end
	logger.pcall = function(module, fn, ...)
		local results = table.pack(pcall(fn, ...))
		if not results[1] then logger.error(module, "Exception: %s", tostring(results[2])) end
		return table.unpack(results, 1, results.n)
	end
	return logger
end

--- The driver's owners the watcher speaks to, in memory.
local function stub_owners(h)
	package.loaded["core.events.timer_scheduler"] = {
		now_ns = function() return h.clock * 1000000000 end,
		after = function(delay, callback)
			local handle = { delay = delay, callback = callback, cancelled = false }
			h.timers[#h.timers + 1] = handle
			return handle, true
		end,
		cancel = function(handle)
			if handle then handle.cancelled = true end
			return true
		end,
	}
	package.loaded["platform.input.key_state"] = {
		set_capslock = function(value) h.capslock[#h.capslock + 1] = value end,
	}
	package.loaded["keyboard.adapters.karabiner.ke_variables"] = {
		capsword_revision = function() return h.revision end,
		capsword_known_active = function() return h.active end,
		observe_capsword_state = function(value, token)
			if token ~= TOKEN then return false, h.revision end
			h.revision = h.revision + 1
			h.active = value == 1
			return true, h.revision
		end,
		supersede_capsword_activation = function(callback)
			h.supersede_calls = h.supersede_calls + 1
			if not h.active then return false, h.revision end
			h.active = false
			h.revision = h.revision + 1
			h.writers[#h.writers + 1] = { callback = callback, revision = h.revision }
			return true, h.revision
		end,
	}
end

--- One trackpad behind the touch API, for a Mac whose Gestures is off.
local function stub_trackpad(h)
	h.pads = {}
	package.loaded["keyboard.adapters.capsword_touch"] = nil
	package.loaded["hs._asm.undocumented.touchdevice"] = {
		devices = function() return { 7 } end,
		forDeviceID = function(id)
			return { frameCallback = function(_self, callback)
				local pad = { id = id, running = false, stops = 0 }
				function pad.start() pad.running = true return pad end
				function pad.stop() pad.running, pad.stops = false, pad.stops + 1 return pad end
				function pad.frame(touches) callback(nil, touches) end
				h.pads[#h.pads + 1] = pad
				return pad
			end }
		end,
	}
end

--- The settings a harness runs with: a known base unless the overrides ask for
--- the shipped ones.
--- @param defaults table The settings owner's own defaults.
--- @param overrides table|nil
--- @return table state
local function settings_of(defaults, overrides)
	local state = {}
	for key, value in pairs(defaults) do state[key] = value end
	-- Each case names its settings: these pin a known base, "shipped" keeps
	-- the manifest defaults themselves.
	if not (overrides and overrides.shipped) then
		state.caps_word_idle_timeout_seconds = 0
		state.caps_word_terminators = { "space", "tab", "enter" }
	end
	local pointer, keys = {}, {}
	for kind, enabled in pairs(state.caps_word_pointer) do pointer[kind] = enabled end
	for kind, enabled in pairs(state.caps_word_keys) do keys[kind] = enabled end
	state.caps_word_pointer, state.caps_word_keys = pointer, keys
	for key, value in pairs(overrides or {}) do
		-- caps_word_pointer_<kind> and caps_word_keys_<kind> override one kind.
		local kind, key_kind = key:match("^caps_word_pointer_(.+)$"), key:match("^caps_word_keys_(.+)$")
		if kind then pointer[kind] = value elseif key_kind then keys[key_kind] = value elseif key ~= "shipped" and key ~= "gestures_off" then state[key] = value end
	end
	return state
end

--- Builds a running watcher over the real settings owner and policy.
--- @param overrides table|nil Menu-state values replacing the manifest defaults.
--- @return table harness
function M.fresh(overrides)
	package.loaded["keyboard.engine.runtime.watchers"] = nil
	package.loaded["keyboard.engine.capsword_auto_off"] = nil
	package.loaded["hotstrings.engine.expander.control_sentinels"] = nil
	package.loaded["platform.input.synthetic_input"] = {
		defer_after_callback = function(_label, callback) callback(); return true end,
	}
	package.loaded["core.process.adapters.shell_runner"] = nil

	local h = {
		clock = 1000, writers = {}, supersede_calls = 0, timers = {}, capslock = {},
		active = false, revision = 0, logged_info = {}, logged_errors = {},
	}
	package.loaded["core.logger.engine.logger"] = recording_logger(h)
	stub_owners(h)
	h.gestures = {
		set_any_touch_hook = function(callback) h.touch = callback end,
		receives_touches = function() return overrides == nil or overrides.gestures_off ~= true end,
	}

	package.loaded["keyboard.adapters.capsword_keys"] = nil
	package.loaded["diagnostics.adapters.event_provenance"] = { is_owned = function() return h.owned end }

	stub_trackpad(h)

	h.settings = require("keyboard.engine.capsword_auto_off")
	local state = settings_of(h.settings.DEFAULT_STATE, overrides)
	helpers.assert_true(h.settings.apply_state(state), "the test settings must compile")

	h.sentinels = require("hotstrings.engine.expander.control_sentinels")
	h.watchers = helpers.load_with_stubs("keyboard.engine.runtime.watchers", {
		eventtap = {
			new = function(types, callback)
				h.types = types
				h.callback = callback
				return { start = function() return true end, stop = function() end }
			end,
			event = { types = M.TYPES, properties = { mouseEventButtonNumber = 3, keyboardEventAutorepeat = 8 } },
		},
		timer = { secondsSinceEpoch = function() return h.clock end },
	})
	h.watcher = h.watchers.start_gesture_watcher(h.gestures, TOKEN)
	helpers.assert_true(h.watcher ~= nil, "the watcher must start")
	return h
end

--- Switches CapsWord on through its Karabiner control signal.
function M.activate(h)
	h.sentinels.claim_key(90, true, { ctrl = true, alt = true, shift = true })
	helpers.assert_true(h.active, "the activation signal must be observed")
end

--- One pointer event of a type, past the pointer throttle.
function M.pointer(h, event_type, button)
	h.clock = h.clock + 1
	h.callback({
		getType = function() return event_type end,
		getProperty = function(_self, property)
			helpers.assert_eq(property, 3, "the button number is read from its event property")
			return button
		end,
	})
end

--- One keystroke typing `text`.
--- @param options table|nil { code, flags, autorepeat, owned }; a letter key by default.
function M.key(h, text, options)
	options = options or {}
	h.owned = options.owned == true
	h.callback({
		getType = function() return M.TYPES.keyDown end,
		getCharacters = function() return text end,
		getKeyCode = function() return options.code or 0 end,
		getFlags = function() return options.flags or {} end,
		getProperty = function(_self, property)
			helpers.assert_eq(property, 8, "a key-down is asked for its auto-repeat only")
			return options.autorepeat and 1 or 0
		end,
	})
end

--- Asserts one INFO line names the deactivation cause.
function M.assert_logged(h, text)
	for _, line in ipairs(h.logged_info) do
		if line:find(text, 1, true) then return end
	end
	error("no INFO line contains " .. text .. ": " .. table.concat(h.logged_info, " | "), 2)
end

--- The pending timers at an exact delay.
function M.timers_at(h, delay)
	local found = {}
	for _, handle in ipairs(h.timers) do
		if handle.delay == delay and not handle.cancelled then found[#found + 1] = handle end
	end
	return found
end

return M
