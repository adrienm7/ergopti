--- tests/unit/keyboard/engine/watchers_input/capsword_world.lua

--- ==============================================================================
--- MODULE: CapsWord Watcher World
--- DESCRIPTION:
--- The CapsWord watcher over the real settings, policy and driver-output relay,
--- with doubles a case drives by hand: the event tap, the Karabiner variable and
--- its writer, the control signals, the trackpads and Caps Lock.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.unit.keyboard.engine.watchers_input.doubles")

local M = {}

M.TOKEN = "0123456789abcdef0123456789abcdef"
M.TYPES = { mouseMoved = 5, scrollWheel = 22, gesture = 29, leftMouseDown = 1, rightMouseDown = 3,
	otherMouseDown = 25, keyDown = 10 }

local BUTTON_PROPERTY = 3
local SENTINELS = "hotstrings.engine.expander.control_sentinels"





-- ==========================
-- ==========================
-- ======= 1/ Doubles =======
-- ==========================
-- ==========================

--- The Karabiner variable and its serialized writer.
local function ke_variables(w)
	return {
		capsword_revision = function()
			if w.revision_error then error(w.revision_error, 0) end
			return w.revision
		end,
		capsword_known_active = function()
			if w.active_error then error(w.active_error, 0) end
			return w.active
		end,
		observe_capsword_state = function(value, token)
			w.observed[#w.observed + 1] = { value, token }
			if w.foreign_lease then return false end
			w.revision, w.active = w.revision + 1, value == 1
			return true
		end,
		supersede_capsword_activation = function(callback)
			w.clears = w.clears + 1
			if w.on_supersede then return w.on_supersede(callback) end
			if not w.active then return false, w.revision end
			return w.accept_clear(callback)
		end,
	}
end

--- The control-signal owner; w.signal(name) delivers one signal to the listener.
local function sentinels(w)
	return {
		CAPSWORD_ACTIVATED = "on", CAPSWORD_DEACTIVATED = "off", TAP_HOLD_COMMAND = "command",
		set_listener = function(name, callback)
			w.listener_calls[#w.listener_calls + 1] = { name, callback ~= nil }
			if w.on_listener then w.on_listener(callback) end
			if callback then w.signals[#w.signals + 1] = callback end
		end,
	}
end

--- The trackpad reader: what it was asked, in order.
local function trackpads(w)
	return {
		begin = function(on_landing, fed)
			w.touch[#w.touch + 1] = "begin"
			w.land, w.fed = on_landing, fed
			if w.touch_error then error(w.touch_error, 0) end
		end,
		stop = function() w.touch[#w.touch + 1] = "stop" end,
		observe = function(source, touches) w.frames[#w.frames + 1] = { source, touches } end,
	}
end

--- The event-tap constructor. A case shapes the tap in w.on_tap.
local function tap_gate(w)
	return {
		new = function(types, callback)
			local tap = Doubles.stoppable({ types = types, callback = callback, live = false })
			function tap:start() self.live = true return self end
			w.taps[#w.taps + 1] = tap
			if w.on_tap then return w.on_tap(tap) end
			return tap
		end,
	}
end

--- Installs every double a CapsWord case needs.
local function install(w)
	package.loaded["platform.input.key_state"] = {
		set_capslock = function(value)
			w.capslock[#w.capslock + 1] = value
			if w.capslock_error then error(w.capslock_error, 0) end
			return w.capslock_answer
		end,
	}
	package.loaded["keyboard.adapters.karabiner.ke_variables"] = ke_variables(w)
	package.loaded["keyboard.adapters.capsword_touch"] = trackpads(w)
	package.loaded["keyboard.adapters.capsword_keys"] = {
		reset = function() w.key_resets = w.key_resets + 1 end,
		note_command_tap = function() w.command_taps = w.command_taps + 1 end,
		ending_cause = function(policy, event)
			helpers.assert_eq(policy, w.settings.policy(), "a key is judged by the settings in force")
			w.judged[#w.judged + 1] = event
			if w.on_judge then w.on_judge() end
			return w.cause
		end,
	}
	package.loaded["keyboard.engine.capsword_reports"] = {
		left_to_sequences = function() return w.for_sequences == true end,
	}
	package.loaded["keyboard.adapters.event_tap_gate"] = tap_gate(w)
	package.loaded["platform.input.hotkey_registrar"] = { bind = function() error("CapsWord binds no hotkey") end }
	package.loaded[SENTINELS] = not w.sentinels_missing and sentinels(w) or nil
end





-- ===========================
-- ===========================
-- ======= 2/ Gestures =======
-- ===========================
-- ===========================

--- Keeps each observer the settings and the output relay were given, and in
--- w.listening the one each has now.
local function record_observers(w)
	w.output = require("keyboard.engine.capsword_output")
	w.listening = {}
	for owner, kept in pairs({ [w.settings] = w.policy_observers, [w.output] = w.output_observers }) do
		local set = owner.set_observer
		owner.set_observer = function(observer)
			if observer then kept[#kept + 1] = observer end
			w.listening[owner] = observer
			return set(observer)
		end
	end
end

--- What the user and Karabiner do.
local function add_drivers(w)
	--- The writer accepts one clear; w.settle(ok, reason) settles the newest.
	function w.accept_clear(callback)
		w.revision, w.active = w.revision + 1, false
		w.writes[#w.writes + 1] = { callback = callback, revision = w.revision }
		return true, w.revision
	end
	function w.settle(ok, reason, index)
		local write = w.writes[index or #w.writes]
		write.callback(ok, reason, write.revision)
	end
	function w.signal(name, index) return w.signals[index or #w.signals](name) end
	--- One event of the newest tap, or of the one at `index`.
	function w.event(kind, button, index)
		return w.taps[index or #w.taps].callback({
			getType = function() return M.TYPES[kind] or kind end,
			getProperty = function(_, property)
				helpers.assert_eq(property, BUTTON_PROPERTY)
				return button
			end,
		})
	end
	--- Replaces some settings, as a menu click does.
	function w.set(values)
		for key, value in pairs(values) do w.state[key] = value end
		return w.settings.apply_state(w.state)
	end
	function w.set_pointer(kind, enabled)
		local kinds = {}
		for name, value in pairs(w.state.caps_word_pointer) do kinds[name] = value end
		kinds[kind] = enabled
		return w.set({ caps_word_pointer = kinds })
	end
	function w.start(gestures) return w.watchers.start_gesture_watcher(gestures or w.gestures, M.TOKEN) end
	--- A running watcher and a CapsWord just switched on, with a clean log.
	function w.running()
		helpers.assert_eq(w.start(), w.taps[1], "the watcher starts")
		w.signal("on")
		w.take()
		return w
	end
end

--- Runs one case. The inactivity delay is 10 seconds unless `options` says so.
--- @param body function body(w)
--- @param options table|nil World fields set before the module loads.
function M.run(body, options)
	Doubles.run(function(w)
		w.active, w.revision, w.clears, w.key_resets, w.command_taps = false, 7, 0, 0, 0
		w.capslock, w.capslock_answer = {}, true
		w.writes, w.observed, w.signals, w.listener_calls, w.touch, w.frames = {}, {}, {}, {}, {}, {}
		w.taps, w.judged, w.policy_observers, w.output_observers, w.hooks = {}, {}, {}, {}, {}
		for key, value in pairs(options or {}) do w[key] = value end
		install(w)
		w.gestures = {
			set_any_touch_hook = function(callback)
				w.hooks[#w.hooks + 1] = callback or "none"
				if w.on_hook then w.on_hook(callback) end
			end,
			receives_touches = function() return "fed" end,
		}
		w.settings = require("keyboard.engine.capsword_auto_off")
		w.state = {}
		for key, value in pairs(w.settings.DEFAULT_STATE) do w.state[key] = value end
		w.state.caps_word_idle_timeout_seconds = 10
		record_observers(w)
		add_drivers(w)
		helpers.assert_eq(w.set({}), true, "the settings compile")
		return { eventtap = { event = { types = M.TYPES,
			properties = { mouseEventButtonNumber = BUTTON_PROPERTY } } } }
	end, body)
end

--- The « on » and « off » Caps Lock orders are booleans: a short reading of them.
--- @param w table World.
--- @return integer count How often Caps Lock was switched off.
function M.unlocks(w)
	for _, value in ipairs(w.capslock) do helpers.assert_eq(value, false, "Caps Lock is only switched off") end
	return #w.capslock
end

return M
