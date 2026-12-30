--- tests/support/platform/input/keyboard_hook/keyboard_hook_dispatch_fixture.lua

--- ==============================================================================
--- MODULE: One Capture Session For The Hook's Dispatch Tests
--- DESCRIPTION:
--- Runs the real hook, modifier broker and virtual-keyboard writer between a
--- scripted reader and a recorded wire. The layout, the device finder, the
--- combination issuer, the clock and the logger are doubles a test scripts; it
--- feeds kernel events and reads what the desktop and the callbacks received.
--- Every module the session replaces is put back when its body returns.
--- ==============================================================================

local helpers = require("tests.helpers")
local Readers = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_reader")

local M = {}

local HOOK, READER, WRITER = "platform.input.keyboard_hook", "platform.input.evdev_reader", "platform.input.uinput_writer"
local XKB, FINDER, ISSUER = "layouts.adapters.xkb_capture", "hotstrings.engine.device_finder", "keyboard.engine.keys.combination_engine"
local CLOCK, LOGGER, PERF = "core.logger.engine.monotonic", "core.logger.engine.shim", "core.logger.engine.perf_counters"
local FOCUS, TAKEN = "platform.focus.window_info", "platform.input.taken_presses"
local REPLACED = { HOOK, READER, WRITER, XKB, FINDER, ISSUER, CLOCK, LOGGER, PERF, FOCUS, TAKEN }

M.EV_SYN, M.EV_KEY, M.EV_REL, M.EV_ABS = 0, 1, 2, 3
M.KEYBOARD, M.SECOND, M.MOUSE = "/dev/input/kb0", "/dev/input/kb1", "/dev/input/mouse0"
M.KEYBOARD_SLOT, M.SECOND_SLOT = "keyboard:" .. M.KEYBOARD, "keyboard:" .. M.SECOND
M.MOUSE_SLOT = "pointer:" .. M.MOUSE

--- A home row whose A is Ctrl when held.
M.HOME_ROW = { keys = { [30] = "ctrl" }, hands = {}, flow = {}, modifiers = { [42] = true }, escape = 1, tap_hold = true,
	opposite_hand = false, hold_ms = 200, prior_idle_ms = 0, quick_tap_ms = 0, lone_tap_ms = 400 }

-- What the fake layout types: { plain, shifted }.
local TEXT = { [30] = { "a", "A" }, [31] = { "s", "S" }, [48] = { "b", "B" }, [2] = { "1", "!" }, [3] = { "2", "@" },
	[57] = { " ", " " } }
local ROLES = { [42] = "shift", [54] = "shift", [29] = "ctrl", [97] = "ctrl", [56] = "alt", [100] = "altgr",
	[125] = "meta", [126] = "meta" }

local function layout_ports(s)
	local down = {}
	return {
		is_ready = function() return true end,
		reset_state = function() down = {}; return true end,
		modifier_role = function(code) return ROLES[code], nil end,
		caps_locked = function() return false end,
		restore_compose = function(mark) s.restored[#s.restored + 1] = mark; return true end,
		inverse_table = function() return {}, nil, { map = s.map } end,
		inverse_current = function(receipt) return receipt.map == s.map end,
		peek_text = function(code) return TEXT[code] and TEXT[code][1], nil end,
		process = function(code, value)
			s.captures[#s.captures + 1] = code .. ":" .. value
			down[code] = value ~= 0 or nil
			local row = value ~= 0 and TEXT[code]
			if not row then return nil, nil, nil end
			return (down[42] or down[54]) and row[2] or row[1], row[1], nil, nil, nil
		end,
	}
end

local function finder_ports(s)
	return {
		find_devices = function() return s.keyboards, s.pointers end,
		find_pointers = function() return s.pointers end,
		is_key_device = function() return true end,
		is_interceptable_key_device = function() return true end,
		is_interceptable_event_mask = function() return true end,
		physical_sources = function(paths)
			local rows = {}
			for index, path in ipairs(paths) do
				rows[index] = { path = path, sysfs = "/sys/controlled", name = "controlled keyboard", physical = true }
			end
			return rows
		end,
	}
end

local function issuer_ports(s)
	local owners = {}
	return {
		capture_input_owner = function(engine)
			if not engine or engine.has_combinations ~= true then return nil end
			owners[engine] = owners[engine] or {}
			return owners[engine]
		end,
		input_owner_current = function(owner) return owner ~= nil end,
		capture_input_guard = function() return function() return true end end,
		arm_one_shot = function(_, at_ms, current)
			s.armed = { at_ms = at_ms, current = current }
			s.owner_state = "armed"
			return true
		end,
		arm_sticky = function() return true end,
		input_owner_state = function() return s.owner_state end,
		clear_input_arm = function() s.cleared = (s.cleared or 0) + 1; s.owner_state = nil; return true end,
		buffered_request_current = function() return true end,
	}
end

local function recording_logger(s)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "trace", "done", "info", "start", "success", "warn", "error", "evidence" }) do
		logger[level] = function(_, format, ...)
			local ok, text = pcall(string.format, format, ...)
			s.logs[#s.logs + 1] = { level = level, text = ok and text or tostring(format) }
		end
	end
	return logger
end

--- The virtual keyboard's transport: each key row is recorded, `s.refuse`
--- makes one fail as a full or closed device does.
local function wire_backend(s)
	local Input = require("platform.input.event")
	return {
		open = function() return 7 end,
		ioctl = function() return true end,
		close = function() return true end,
		write = function(_, bytes)
			local row = Input.decode(bytes)
			if row.type == M.EV_KEY then
				if s.refuse and s.refuse(row.code, row.value) then return false end
				s.wire[#s.wire + 1] = row.code .. ":" .. row.value
				if s.on_wire then s.on_wire(row.code, row.value) end
			end
			return true
		end,
	}
end

local function install(s, options)
	local on = s.on
	local reader, reader_state = Readers.new(on.reader)
	s.reader, s.slots, s.queues, s.device = reader, reader_state.slots, reader_state.queues, reader_state
	package.loaded[LOGGER] = recording_logger(s)
	package.loaded[CLOCK] = { now_ms = function() return s.now end, now_sec = function() return s.now / 1000 end,
		resolution_ms = function() return s.resolution end, has_hires = function() return true end,
		backend = function() return "controlled" end }
	package.loaded[PERF] = nil
	s.perf = require(PERF)
	s.layout = options.layout or Readers.replaceable(layout_ports(s), on.layout)
	-- The hook accepts this port only from the layout adapter's own file.
	s.layout.source_generation = s.layout.source_generation or options.layout_source or assert(loadstring("local answer = ... return function() return answer() end",
		"@" .. helpers.driver_module_path(XKB)))(function() return s.source_generation() end)
	package.loaded[XKB] = s.layout
	s.finder = Readers.replaceable(finder_ports(s), on.finder)
	package.loaded[FINDER] = s.finder
	s.issuer = Readers.replaceable(issuer_ports(s), on.issuer)
	package.loaded[ISSUER] = s.issuer
	package.loaded[FOCUS] = { getFocused = function() return s.focused end }
	-- The hook trusts only a reader its own load built.
	package.loaded[READER], package.loaded[HOOK], package.loaded[TAKEN] = options.warm_reader and reader or nil, nil, nil
	package.preload[READER] = function() return reader end
	s.writer = helpers.load_module(WRITER)
	s.writer._set_backend(wire_backend(s))
	assert(s.writer.open())
	s.output = assert(s.writer.capture_output())
	s.hook = require(HOOK)
end

--- The start options: every callback records what it was told, then runs the
--- test's own from options.start.
local function start_options(s, options)
	local wanted = options.start or {}
	local function recorder(list, own)
		return function(...)
			list[#list + 1] = { n = select("#", ...), ... }
			if own then return own(...) end
		end
	end
	local start = { intercept = options.observe ~= true,
		onEmitRaw = function(code, value)
			if s.on.emit then return s.on.emit(s.writer.emit, code, value) end
			return s.writer.emit(code, value)
		end }
	for name, value in pairs(wanted) do start[name] = value end
	for name, list in pairs({ onChar = s.chars, onKey = s.keys, onPhysical = s.physical, onHold = s.holds }) do
		if wanted[name] ~= false then start[name] = recorder(list, wanted[name]) end
	end
	for name, list in pairs({ onClick = s.clicks, onPointerEvent = s.reports }) do
		if wanted[name] then start[name] = recorder(list, wanted[name] ~= true and wanted[name] or nil) end
	end
	return start
end

local function event_methods(s)
	--- Queues kernel events { type, code, value, at_us } on one source's slot.
	function s.queue(slot, ...)
		for _, row in ipairs({ ... }) do
			s.queues[slot][#s.queues[slot] + 1] = row.fatal and row
				or { type = row[1], code = row[2], value = row[3], timestamp_us = row[4] or 0 }
		end
	end
	--- Queues events on the first keyboard and drains them.
	function s.keyboard(...)
		s.queue(M.KEYBOARD_SLOT, ...)
		s.hook.pump()
	end
	--- Drains key edges { code, value } of the first keyboard.
	function s.type(...)
		for _, edge in ipairs({ ... }) do s.queue(M.KEYBOARD_SLOT, { M.EV_KEY, edge[1], edge[2], edge[3] }) end
		s.hook.pump()
	end
	--- Drains events of the mouse.
	function s.mouse(...)
		s.queue(M.MOUSE_SLOT, ...)
		s.hook.pump()
	end
	--- Lets every reader port answer for itself again.
	function s.heal() for name in pairs(s.on.reader) do s.on.reader[name] = nil end end
	--- What the desktop received so far, as a list that later keys leave alone.
	function s.written(from)
		local rows = {}
		for index = from or 1, #s.wire do rows[#rows + 1] = s.wire[index] end
		return rows
	end
	--- How many lines of one level were logged.
	function s.logged(level)
		local count = 0
		for _, line in ipairs(s.logs) do if line.level == level then count = count + 1 end end
		return count
	end
	--- The names of the reported control keys, or the characters, in order.
	function s.first(list)
		local values = {}
		for index, call in ipairs(list) do values[index] = call[1] end
		return values
	end
end

local function new_session(options)
	local s = { on = { reader = {}, layout = {}, finder = {}, issuer = {} }, now = options.now or 1000, resolution = 0,
		keyboards = options.keyboards or { M.KEYBOARD }, pointers = options.pointers or {},
		logs = {}, wire = {}, chars = {}, keys = {}, physical = {}, holds = {}, clicks = {}, reports = {},
		captures = {}, restored = {}, map = 1,
		source_generation = function() return 1, nil, function() return true end end }
	event_methods(s)
	return s
end

local function close(s, saved, preloaded)
	if s.heal then s.heal() end
	s.refuse, s.on_wire = nil, nil
	if s.hook then
		pcall(s.hook.stop)
		pcall(s.hook.set_remapper, nil)
	end
	if s.writer and s.output then pcall(s.writer.close_owned, s.output) end
	for _, name in ipairs(REPLACED) do package.loaded[name] = saved[name] end
	package.preload[READER] = preloaded
end

--- Runs `body(session)` with the hook capturing the scripted keyboard.
--- @param options table|nil { start?, engine?, on_tap?, observe?, keyboards?, pointers?, layout?, layout_source?, warm_reader?, before?(s), idle? }
---   `start` adds or replaces start options (false removes a recorder), `idle`
---   leaves the hook stopped.
--- @param body function
function M.session(options, body)
	options = options or {}
	local saved, preloaded = {}, package.preload[READER]
	for _, name in ipairs(REPLACED) do saved[name] = package.loaded[name] end
	local s = new_session(options)
	local ok, err = pcall(function()
		install(s, options)
		if options.before then options.before(s) end
		if options.engine then assert(s.hook.set_remapper(options.engine, options.on_tap)) end
		s.start = start_options(s, options)
		if not options.idle then
			s.hook.start(s.start)
			assert(s.hook.isRunning(), "the controlled capture did not start")
			s.captures, s.wire = {}, {}
			s.device.grabs = {}
		end
		body(s)
	end)
	close(s, saved, preloaded)
	if not ok then error(err, 0) end
end

return M
