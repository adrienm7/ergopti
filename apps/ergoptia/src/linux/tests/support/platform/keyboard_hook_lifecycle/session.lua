--- tests/support/platform/keyboard_hook_lifecycle/session.lua

--- ==============================================================================
--- MODULE: Keyboard Hook Lifecycle Session
--- DESCRIPTION:
--- Runs the real keyboard hook over modelled neighbours: the device reader, the
--- device finder, the XKB capture, the output broker and the remap engine. Only
--- the hook under test is the product's.
---
--- FEATURES & RATIONALE:
--- 1. Every neighbour writes what it was asked into one trail, so a case can
---    assert an order (a key released before its device closes).
--- 2. world.on[name] replaces one port for one case, which is where a case
---    makes a call refuse, raise, or change the hook while it is running.
--- 3. The package table is put back whatever happens.
--- ==============================================================================

local helpers = require("tests.helpers")
local Custody = require("platform.input.modifier_custody")
local EvdevCodes = require("platform.input.evdev_codes")
local Reader = require("tests.support.platform.keyboard_hook_lifecycle.reader")

local M = {}

local HOOK = "platform.input.keyboard_hook"
local TAKEN = "platform.input.taken_presses"
local READER = "platform.input.evdev_reader"
local WRITER = "platform.input.uinput_writer"
local REPLACED = { HOOK, READER, WRITER, "platform.input.modifier_broker", "layouts.adapters.xkb_capture",
	"hotstrings.engine.device_finder", "keyboard.engine.keys.combination_engine", "core.logger.engine.shim",
	"platform.focus.window_info", "hotstrings.engine.input_reader",
	TAKEN }
local WRITER_PORTS = { "capture_output", "capture_output_observer", "output_view", "acquire_transaction",
	"transaction_view", "transaction_current", "transaction_emit", "dispatch_transaction", "commit_transaction",
	"retire_transaction", "close_owned" }
local SYN_DROPPED, SYN_REPORT = 3, 0
local LEVELS = { "debug", "trace", "done", "info", "start", "success", "warn", "error" }
local LETTERS = { [30] = "a", [48] = "b", [46] = "c" }

--- The state every neighbour of the hook shares.
--- @param options table The case's options.
--- @return table world
local function new_world(options)
	local world = { trail = {}, on = {}, kernel = {}, queues = {}, held = {}, leds = {}, masks = {}, names = {},
		virtual = {}, validated = {}, log = {}, said = {}, stamp = 0, map = 1,
		keyboards = options.keyboards or { "/dev/input/event1" }, pointers = options.pointers or {},
		refused = { open = {}, grab = {}, ungrab = {}, available = {}, kind = {}, lease = {}, retire = {}, emit = {} },
		output = { current = true, retired = false, retires = true } }
	function world.note(text) world.trail[#world.trail + 1] = text end
	return world
end

--- A port answered by the case's replacement when it set one.
--- @param world table
--- @param name string Name in world.on.
--- @param modelled function
--- @return function
local function port(world, name, modelled)
	return function(...)
		local replacement = world.on[name]
		if replacement then return replacement(modelled, ...) end
		return modelled(...)
	end
end

--- The XKB capture: Shift capitals, a CapsLock that locks, one inverse per map.
--- @param world table
--- @return table module
local function new_capture(world)
	local down, locked, receipts = {}, false, {}
	return {
		is_ready = port(world, "is_ready", function() return true end),
		reset_state = port(world, "reset_state", function()
			world.note("xkb reset")
			down, locked = {}, false
			return true
		end),
		modifier_role = port(world, "modifier_role", function(code) return EvdevCodes.MODIFIER_OF[code] end),
		caps_locked = function() return locked end,
		restore_compose = function() return true end,
		peek_text = function(code) return LETTERS[code] end,
		process = port(world, "process", function(code, value)
			world.note("xkb " .. code .. ":" .. value)
			if code == EvdevCodes.KEY_CAPSLOCK and value == 1 then locked = not locked end
			down[code] = value ~= 0 or nil
			local letter = value ~= 0 and LETTERS[code] or nil
			if letter and (down[42] or down[54]) then letter = letter:upper() end
			return letter, letter
		end),
		inverse_table = port(world, "inverse_table", function(require_source)
			if require_source ~= false then return nil, "no desktop source", nil end
			local receipt = {}
			receipts[receipt] = world.map
			return {}, nil, receipt
		end),
		inverse_current = port(world, "inverse_current", function(receipt) return receipts[receipt] == world.map end),
	}
end

--- The output broker the writer is bound to: the real custody, with the native
--- answers (current, retired) the case chooses.
--- @param world table
--- @return table broker
local function new_broker(world)
	local broker = Custody.new(nil, nil)
	broker.output_current = port(world, "output_current", function() return world.output.current end)
	broker.output_retired = port(world, "output_retired", function() return world.output.retired end)
	broker.retire = port(world, "retire_output", function()
		world.note("retire output")
		return world.output.retires
	end)
	broker.view = port(world, "view", broker.view)
	broker.has_debt = port(world, "has_debt", broker.has_debt)
	return broker
end

--- The broker module: the writer's own broker and its binding observer.
--- @param world table
--- @return table module
local function new_brokers(world)
	world.binding = function(broker) return broker == world.broker and world.unbound ~= true end
	return {
		for_channel = port(world, "for_channel", function(writer)
			if writer ~= world.writer or not world.broker then return nil end
			return world.broker, world.binding
		end),
		attach = function() return nil end,
		controlled = function() return Custody.new(nil, nil) end,
	}
end

--- The issuer of input rights for an engine that owns key combinations.
--- @param world table
--- @return table module
local function new_issuer(world)
	local receipts = {}
	local function current(receipt) return receipts[receipt] ~= nil and receipts[receipt].engine.epoch == receipts[receipt].epoch end
	return {
		capture_input_owner = port(world, "capture_input_owner", function(engine)
			if not engine.has_combinations then return nil end
			local receipt = {}
			receipts[receipt] = { engine = engine, epoch = engine.epoch }
			return receipt
		end),
		input_owner_current = port(world, "input_owner_current", current),
		capture_input_guard = function() return nil end,
		arm_one_shot = function() return false end,
		arm_sticky = function() return false end,
		input_owner_state = function() return nil end,
		clear_input_arm = function() return true end,
		buffered_request_current = function() return false end,
	}
end

--- A remap engine: each key of `keys` sends another key for as long as it is
--- held. With `combinations`, it delivers in owned frames that must be
--- acknowledged, as the ordered-pair engine does.
--- @param world table
--- @param keys table Physical code to sent code.
--- @param combinations boolean|nil
--- @return table engine
function M.engine(world, keys, combinations)
	local engine = { epoch = 0, sent = {}, has_combinations = combinations or nil }
	function engine.process(_, code, value)
		local target = keys[code]
		if not target then return nil end
		engine.sent[code] = value ~= 0 and target or nil
		return { { code = target, value = value, holder = "key" .. code } }
	end
	function engine.handles(_, code) return keys[code] ~= nil end
	function engine.tick() return {} end
	function engine.activity() end
	engine.activate = port(world, "activate", function()
		world.note("engine activate")
		engine.epoch = engine.epoch + 1
		return true
	end)
	engine.release_all = port(world, "release_all", function()
		local rows = {}
		for code, target in pairs(engine.sent) do rows[#rows + 1] = { code = target, value = 0, holder = "key" .. code } end
		engine.sent = {}
		world.note("engine release " .. #rows)
		return rows
	end)
	if combinations then
		function engine.begin_delivery(_, rows) return { rows = rows } end
		function engine.end_delivery() return true end
		engine.ack_retirement = port(world, "ack_retirement", function(_, accepted)
			world.note("engine ack " .. tostring(accepted))
			return accepted == true
		end)
	end
	return engine
end

--- A logger that keeps the level and the text of every line.
--- @param world table
--- @return table module
local function new_logger(world)
	local logger = {}
	for _, level in ipairs(LEVELS) do
		logger[level] = function(_, format, ...)
			world.log[level] = (world.log[level] or 0) + 1
			world.said[#world.said + 1] = string.format(format, ...)
		end
	end
	return logger
end

--- Installs the neighbours and loads a cold hook over them.
--- @param world table
--- @param options table The case's options.
local function install(world, options)
	world.reader, world.finder = Reader.new(world), Reader.finder(world)
	world.writer = {}
	for _, name in ipairs(WRITER_PORTS) do world.writer[name] = function() return nil end end
	world.broker = new_broker(world)
	world.capture, world.brokers, world.issuer = new_capture(world), new_brokers(world), new_issuer(world)
	for _, name in ipairs(options.lacks or {}) do world.capture[name] = nil end
	package.loaded[WRITER] = world.writer
	package.loaded["platform.input.modifier_broker"] = world.brokers
	package.loaded["layouts.adapters.xkb_capture"] = world.capture
	package.loaded["hotstrings.engine.device_finder"] = world.finder
	package.loaded["keyboard.engine.keys.combination_engine"] = world.issuer
	package.loaded["core.logger.engine.shim"] = new_logger(world)
	package.loaded["platform.focus.window_info"] = { getFocused = function() return world.focused end }
	package.loaded["hotstrings.engine.input_reader"] = { get_layouts = function() return { qwerty = {}, azerty = {} } end }
	-- A reader already loaded by something else proves no input right.
	package.loaded[READER] = options.warm_reader and world.reader or nil
	package.preload[READER] = function() return world.reader end
	package.loaded[HOOK], package.loaded[TAKEN] = nil, nil
	world.hook = require(HOOK)
end

--- The options the case starts the hook with.
--- @param world table
--- @param options table The case's options.
--- @return table
local function start_options(world, options)
	local start = {
		intercept = options.observe ~= true,
		onEmitRaw = port(world, "emit", function(code, value)
			if world.refused.emit[code .. ":" .. value] then return false end
			world.note("emit " .. code .. ":" .. value)
			return true
		end),
		onDesync = port(world, "desync", function() world.note("desync") end),
	}
	if options.managed then
		start.onCaptureReacquired = port(world, "publish", function()
			world.note("publish")
			return true
		end)
	end
	for name, value in pairs(options.start or {}) do start[name] = value end
	return start
end

--- Gives a world the actions a case drives the hook with.
--- @param world table
local function add_actions(world)
	--- Queues one key event on a device.
	function world.key(path, code, value)
		world.stamp = world.stamp + 1000
		world.queues[path] = world.queues[path] or {}
		table.insert(world.queues[path], { type = 1, code = code, value = value, timestamp_us = world.stamp })
	end
	--- Sends key events of one device through the hook at once.
	function world.type(path, ...)
		for _, edge in ipairs({ ... }) do world.key(path, edge[1], edge[2]) end
		world.hook.pump()
	end
	--- Tells the hook that the queue of a device lost events, then that it is whole.
	function world.lose_events(path)
		for _, code in ipairs({ SYN_DROPPED, SYN_REPORT }) do
			world.stamp = world.stamp + 1000
			world.queues[path] = world.queues[path] or {}
			table.insert(world.queues[path], { type = 0, code = code, value = 0, timestamp_us = world.stamp })
		end
		world.hook.pump()
	end
	--- Runs the periodic check up to and including the tick it is due on.
	function world.check()
		local answer
		for _ = 1, world.hook.DEVICE_CHECK_TICKS do answer = world.hook.check_device() end
		return answer
	end
	--- What happened since the last call, in order.
	function world.happened()
		local since = world.trail
		world.trail = {}
		return since
	end
	--- How many lines of a level were written.
	function world.lines(level) return world.log[level] or 0 end
end

--- Runs one case over a fresh hook and restores the package table.
--- @param options table|nil keyboards, pointers, observe, managed, warm_reader, start, engine
---   (function(world) returning the engine), idle (do not start the hook), lacks (the layout ports missing).
--- @param body function Receives the world.
function M.run(options, body)
	options = options or {}
	local restore, preloaded = helpers.keep_loaded(REPLACED), package.preload[READER]
	local world = new_world(options)
	local ok, failure = xpcall(function()
		install(world, options)
		add_actions(world)
		world.start_options = start_options(world, options)
		if options.engine then
			world.engine = options.engine(world)
			assert(world.hook.set_remapper(world.engine), "the engine must install")
		end
		if not options.idle then
			assert(world.hook.start(world.start_options) == true, "the modelled hook must start")
			world.happened()
			world.log, world.validated = {}, {}
		end
		body(world)
	end, debug.traceback)
	package.preload[READER] = preloaded
	restore()
	if not ok then error(failure, 0) end
end

return M
