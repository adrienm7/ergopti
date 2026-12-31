--- tests/support/shortcuts/mouse_display_fixture.lua

--- ==============================================================================
--- MODULE: Mouse and Display Fixture Support
--- DESCRIPTION:
--- Loads the real system_mouse owner over recording doubles of the screen,
--- canvas, eventtap, timer, process and log contracts. Every native object
--- carries its own knobs, so a scenario refuses exactly one capability.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MODULES = {
	"shortcuts.engine.actions.system_mouse", "core.logger.engine.logger",
	"core.ui.engine.notifications", "core.i18n.engine.i18n", "shortcuts.adapters.mouse_control",
	"core.process.adapters.shell_runner", "platform.input.synthetic_input",
	"core.events.timer_scheduler", "ai.adapters.python_interpreter",
	"core.ui.adapters.system_accessibility", "keyboard.adapters.event_tap_gate",
	"ai.ui.python_runtime_offer", "platform.input.hotkey_registrar",
}

local LOG_LEVELS = { "trace", "debug", "info", "start", "success", "done", "warn", "error" }

--- Builds a logger double that keeps each line with its level.
local function recording_logger(lines, tags)
	local logger = {}
	for _, level in ipairs(LOG_LEVELS) do
		logger[level] = function(tag, format, ...)
			tags[tag] = true
			lines[#lines + 1] = level .. " " .. string.format(format, ...)
		end
	end
	return logger
end

--- Runs a knob that may be a value, or "throw" for a native exception.
local function answer(value, what)
	if value == "throw" then error(what .. " exploded") end
	return value
end

--- Builds one screen double.
--- @param id integer Screen identity.
--- @param frame table Screen frame.
--- @param name string|nil Screen name.
--- @return table screen
function M.screen(id, frame, name)
	return {
		id = function() return id end,
		frame = function() return frame end,
		name = function() return name end,
	}
end

local function build_canvas(fx, frame)
	local canvas = {
		frame_given = frame, shown = false, deleted = 0,
		level_result = true, show_result = true, delete_result = nil,
	}
	function canvas:level(value)
		self.level_given = value
		if self.on_level then self.on_level() end
		return answer(self.level_result == true and self or self.level_result, "level")
	end
	function canvas:show()
		if self.on_show then self.on_show() end
		self.shown = self.show_result == true
		return answer(self.show_result == true and self or self.show_result, "show")
	end
	function canvas:isShowing()
		if self.showing ~= nil then return self.showing end
		return self.shown
	end
	function canvas:delete()
		self.deleted = self.deleted + 1
		local result = answer(self.delete_result, "delete")
		if result ~= false and not self.stays_visible then self.shown = false end
		return result
	end
	return canvas
end

local function build_tap(fx, types, callback)
	local tap = { types = types, callback = callback, enabled = false,
		starts = 0, stops = 0, start_result = true, stop_result = true }
	function tap:start()
		self.starts = self.starts + 1
		if self.on_start then self.on_start() end
		self.enabled = self.start_result == true
		return answer(self.start_result == true and self or self.start_result, "tap start")
	end
	function tap:stop()
		self.stops = self.stops + 1
		local result = answer(self.stop_result, "tap stop")
		if result == true and not self.stays_enabled then self.enabled = false end
		return result
	end
	function tap:isEnabled() return self.enabled end
	return tap
end

local function build_timer_scheduler(fx)
	local scheduler = {}
	function scheduler.after(delay, callback)
		local handle = { delay = delay, callback = callback, cancels = 0,
			cancel_result = true, observe_result = true, committed = true }
		fx.timers[#fx.timers + 1] = handle
		if fx.on_timer then fx.on_timer(handle, #fx.timers) end
		if handle.fire_during_after then callback() end
		answer(handle.after_result, "timer acquisition")
		if handle.no_handle then return nil, handle.committed end
		return handle, handle.committed
	end
	function scheduler.cancel(handle)
		handle.cancels = handle.cancels + 1
		return answer(handle.cancel_result, "timer cancel")
	end
	function scheduler.onSettled(handle, callback)
		handle.observers = (handle.observers or 0) + 1
		handle.settle = callback
		return answer(handle.observe_result, "timer observer")
	end
	return scheduler
end

local function build_process(fx, executable, args, callback)
	local handle = { executable = executable, args = args, deliver = callback,
		starts = 0, terminations = 0, settled = false, start_result = true,
		terminate_result = true, terminate_state = "pending", observe_result = true,
		observers = 0 }
	handle.start = function()
		handle.starts = handle.starts + 1
		if handle.on_start then handle.on_start() end
		return answer(handle.start_result, "process start")
	end
	handle.terminate = function()
		handle.terminations = handle.terminations + 1
		if handle.on_terminate then handle.on_terminate() end
		return answer(handle.terminate_result, "process terminate"), handle.terminate_state
	end
	handle.isSettled = function() return handle.settled end
	handle.onSettled = function(observer)
		handle.observers = handle.observers + 1
		handle.settle = observer
		return answer(handle.observe_result, "process observer")
	end
	return handle
end

--- Publishes the recording doubles of every module the subject requires.
local function install_ports(fx)
	package.loaded["core.logger.engine.logger"] = recording_logger(fx.logs, fx.tags)
	package.loaded["core.ui.engine.notifications"] = {
		notify = function(message, _, level)
			fx.notifications[#fx.notifications + 1] = { message, level }
		end,
	}
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
	package.loaded["shortcuts.adapters.mouse_control"] = {
		setPos = function(x, y)
			fx.moves[#fx.moves + 1] = { x, y }
			if fx.on_move then fx.on_move() end
			return answer(fx.move_result, "warp")
		end,
	}
	package.loaded["core.process.adapters.shell_runner"] = {
		spawn = function(executable, args, callback)
			local handle = build_process(fx, executable, args, callback)
			fx.processes[#fx.processes + 1] = handle
			if fx.on_spawn then return fx.on_spawn(handle) end
			return handle
		end,
	}
	package.loaded["platform.input.synthetic_input"] = {
		emit_key_stroke = function(modifiers, key, delay)
			fx.strokes[#fx.strokes + 1] = { modifiers, key, delay }
			if fx.on_stroke then fx.on_stroke() end
			return answer(fx.stroke_result, "key stroke")
		end,
	}
	package.loaded["platform.input.hotkey_registrar"] = {
		lend = function(modifiers, key)
			fx.loans[#fx.loans + 1] = { modifiers, key, strokes = #fx.strokes }
			return fx.lend_result
		end,
	}
	package.loaded["core.events.timer_scheduler"] = build_timer_scheduler(fx)
	package.loaded["ai.adapters.python_interpreter"] = {
		resolve = function() return fx.python, "missing" end,
	}
	package.loaded["ai.ui.python_runtime_offer"] = {
		offer = function(state) fx.offers[#fx.offers + 1] = state end,
	}
	package.loaded["core.ui.adapters.system_accessibility"] = {
		announce_event = function(text) fx.spoken[#fx.spoken + 1] = text end,
	}
	package.loaded["keyboard.adapters.event_tap_gate"] = {
		new = function(types, callback)
			local tap = build_tap(fx, types, callback)
			fx.taps[#fx.taps + 1] = tap
			if fx.on_tap then return fx.on_tap(tap) end
			return tap
		end,
	}
end

--- Publishes the native screen, pointer, canvas and eventtap surface.
local function install_native(fx)
	_G.hs = {
		mouse = {
			getCurrentScreen = function()
				if fx.on_current_screen then return fx.on_current_screen() end
				return fx.current
			end,
			absolutePosition = function() return answer(fx.cursor, "mouse position") end,
		},
		screen = { allScreens = function() return answer(fx.screens, "screen list") end },
		caffeinate = {
			lockScreen = function()
				fx.locks = fx.locks + 1
				if fx.on_lock then fx.on_lock() end
				return answer(fx.lock_result, "screen lock")
			end,
		},
		canvas = {
			windowLevels = { overlay = 25 },
			new = function(frame)
				local canvas = build_canvas(fx, frame)
				if fx.on_canvas then
					local replaced = fx.on_canvas(canvas, #fx.canvases + 1)
					if replaced == "nil" then return nil end
					if replaced ~= nil then
						return answer(replaced, "canvas construction")
					end
				end
				fx.canvases[#fx.canvases + 1] = canvas
				return canvas
			end,
		},
		eventtap = { event = { types = { mouseMoved = 5 } } },
	}
end

--- Adds the log question the scenarios ask.
local function add_log_queries(fx)
	--- Tells whether one line of this level contains every fragment.
	function fx.logged(level, ...)
		for _, line in ipairs(fx.logs) do
			if line:sub(1, #level + 1) == level .. " " then
				local all = true
				for _, fragment in ipairs({ ... }) do
					all = all and line:find(fragment, 1, true) ~= nil
				end
				if all then return true end
			end
		end
		return false
	end
end

--- Publishes the doubles of one scenario and loads the real module over them.
local function load_subject()
	local fx = {
		logs = {}, tags = {}, notifications = {}, spoken = {}, canvases = {}, taps = {}, timers = {},
		processes = {}, strokes = {}, moves = {}, offers = {}, locks = 0, loans = {}, lend_result = true,
		python = "/opt/native/python3", stroke_result = true, move_result = true,
		lock_result = nil, cursor = { x = 250.5, y = 320.25 },
	}
	fx.screens = {
		M.screen(7, { x = 0, y = 0, w = 1001, h = 801 }, "Built-in"),
		M.screen(9, { x = 1001, y = -100, w = 1921, h = 1081 }, "Desk"),
	}
	fx.current = fx.screens[1]

	install_ports(fx)
	install_native(fx)
	fx.subject = require("shortcuts.engine.actions.system_mouse")
	add_log_queries(fx)
	return fx
end

--- Runs one scenario with an isolated module and restores every cache entry.
--- @param scenario function Receives the fixture.
function M.with_mouse(scenario)
	helpers.with_stub_scope(MODULES, function()
		scenario(load_subject())
	end)
end

return M
