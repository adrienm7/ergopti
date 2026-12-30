--- tests/support/platform/uinput_writer_channel.lua

--- ==============================================================================
--- MODULE: Modelled uinput Channel
--- DESCRIPTION:
--- Loads a private copy of the Writer over a model of the uinput node: each open
--- is one device that remembers its requests and its events, and any call can be
--- answered by the test instead. The Writer's log is recorded beside it.
---
--- FEATURES & RATIONALE:
--- 1. A call on a descriptor nobody holds is kept as stray, because a recycled
---    descriptor belongs to someone else: check() refuses any.
--- 2. The module cache is left as it was found, whatever a case does.
--- ==============================================================================

local M = {}
local helpers = require("tests.helpers")
local Input = require("platform.input.event")

local WRITER = "platform.input.uinput_writer"
local LOGGER = "core.logger.engine.shim"
local LOG_LEVELS = { "debug", "trace", "done", "info", "start", "success", "warn", "error" }




-- ============================================
-- ============================================
-- ======= 1/ Private module loading ==========
-- ============================================
-- ============================================

--- Runs a body while some cached modules are replaced, then restores them.
--- @param modules table Module name to stand-in; false makes its require fail.
--- @param body function Its first three results are returned.
function M.with_modules(modules, body)
	local saved = {}
	for name, value in pairs(modules) do
		saved[#saved + 1] = { name = name, loaded = package.loaded[name], preload = package.preload[name] }
		package.loaded[name] = value or nil
		if value == false then package.preload[name] = function() error("this module is not installed") end end
	end
	local ok, first, second, third = pcall(body)
	for _, entry in ipairs(saved) do
		package.loaded[entry.name], package.preload[entry.name] = entry.loaded, entry.preload
	end
	if not ok then error(first, 0) end
	return first, second, third
end

--- Records the level, the tag and the arguments of every log line.
--- @return table log { port, rows, take }
local function recording_logger()
	local log = { port = {}, rows = {} }
	for _, level in ipairs(LOG_LEVELS) do
		log.port[level] = function(tag, _, ...)
			log.rows[#log.rows + 1] = { level = level, tag = tag, args = { ... } }
		end
	end
	--- The levels written since the last call, in order.
	function log.take()
		local levels = {}
		for index, row in ipairs(log.rows) do levels[index] = row.level end
		log.rows = {}
		return table.concat(levels, " ")
	end
	return log
end

--- Loads a private Writer with a recorded log and no backend.
--- @param modules table|nil Further stand-ins, only while it loads.
--- @return table writer, table log
function M.load(modules)
	local log = recording_logger()
	local doubles = { [LOGGER] = log.port }
	for name, value in pairs(modules or {}) do doubles[name] = value end
	return M.with_modules(doubles, function() return helpers.fresh_module(WRITER) end), log
end




-- ============================================
-- ============================================
-- ======= 2/ The modelled node ===============
-- ============================================
-- ============================================

--- Answers one call, through the test's handler when its turn has come.
local function answer(session, operation, default, ...)
	local handler = session.handlers[operation]
	if not handler then return default end
	handler.wait = handler.wait - 1
	if handler.wait > 0 then return default end
	if handler.once then session.handlers[operation] = nil end
	return handler.run(default, ...)
end

--- The open device of a descriptor; anything else is a stray call.
local function held(session, operation, fd)
	local device = session.by_fd[fd or "none"]
	if not device then session.stray[#session.stray + 1] = operation end
	return device or { requests = {}, frames = {} }
end

--- Builds the four syscalls over the session's devices.
local function build_backend(session)
	return {
		open = function(path, flags)
			session.opened = session.opened + 1
			local fd = answer(session, "open", session.next_fd, path, flags)
			if not fd then return fd end
			session.next_fd = session.next_fd + 1
			local device = { fd = fd, path = path, flags = flags, requests = {}, frames = {}, closed = 0 }
			session.by_fd[fd] = device
			session.devices[#session.devices + 1] = device
			return fd
		end,
		ioctl = function(fd, request, argument)
			local device = held(session, "ioctl", fd)
			device.requests[#device.requests + 1] = { request, argument }
			return answer(session, "ioctl", true, request, argument)
		end,
		write = function(fd, bytes)
			local device = held(session, "write", fd)
			device.frames[#device.frames + 1] = bytes
			return answer(session, "write", true, bytes)
		end,
		close = function(fd)
			local device = held(session, "close", fd)
			device.closed = (device.closed or 0) + 1
			session.by_fd[fd or "none"] = nil
			return answer(session, "close", true)
		end,
	}
end

--- Creates a Writer bound to a modelled node; nothing is open yet.
--- @return table session
function M.new()
	local writer, log = M.load()
	local session = { writer = writer, log = log, handlers = {}, devices = {}, by_fd = {}, stray = {},
		opened = 0, next_fd = 40 }
	session.backend = build_backend(session)

	--- Lets the test answer the nth next call of an operation, once.
	function session.on(operation, run, nth)
		session.handlers[operation] = { run = run, wait = nth or 1, once = true }
	end
	--- Lets the test answer every next call of an operation; nil restores the model.
	function session.always(operation, run)
		session.handlers[operation] = run and { run = run, wait = 0 } or nil
	end
	--- Opens the keyboard and gives its device.
	function session.open()
		helpers.assert_eq(writer.open(), true, "the modelled node admits the keyboard")
		return session.devices[#session.devices]
	end
	--- Opens the keyboard and captures its output.
	function session.own()
		local device = session.open()
		local capability = writer.capture_output()
		helpers.assert_type(capability, "table", "a fresh strict channel is captured")
		return capability, device
	end
	--- No call may have reached a descriptor nobody holds.
	function session.check()
		helpers.assert_eq(table.concat(session.stray, " "), "", "a call reached a descriptor nobody holds")
	end

	writer._set_backend(session.backend)
	log.take()
	return session
end

--- The events a device received, as "type:code:value" with the SYN left out;
--- a SYN that does not follow its event shows as "syn".
--- @param device table One of the session's devices.
--- @return string
function M.trace(device)
	local rows, pending = {}, false
	for _, bytes in ipairs(device.frames) do
		local event = Input.decode(bytes)
		local synchronised = event.type == 0 and event.code == 0 and event.value == 0
		if synchronised and pending then pending = false
		elseif synchronised then rows[#rows + 1] = "syn"
		else
			if pending then rows[#rows] = rows[#rows] .. "!" end
			rows[#rows + 1], pending = event.type .. ":" .. event.code .. ":" .. event.value, true
		end
	end
	if pending then rows[#rows] = rows[#rows] .. "!" end
	return table.concat(rows, " ")
end

return M
