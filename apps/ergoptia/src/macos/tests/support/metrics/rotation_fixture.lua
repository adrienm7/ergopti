--- tests/support/metrics/rotation_fixture.lua

--- ==============================================================================
--- MODULE: Journal Rotation Fixture
--- DESCRIPTION:
--- Runs the real today.log rotation over a temporary file whose handles can be
--- told to refuse one method, and records every formatted line it logs.
--- ==============================================================================

local helpers = require("tests.helpers")
local journal = require("tests.support.metrics.journal_ports")

local M = {}

M.STAMP = "2026-03-04 10:00:00.000"
local DEFAULT_TURN_BYTES = 65536

--- A handle that behaves as the real one except where a fault says otherwise.
local function wrapped(handle, faults)
	local function method(name)
		return function(_, ...)
			if faults[name] then return faults[name](handle, ...) end
			return handle[name](handle, ...)
		end
	end
	return { seek = method("seek"), read = method("read"), write = method("write"),
		close = method("close"), setvbuf = method("setvbuf") }
end

--- A logger that keeps warnings and errors apart from the full record.
local function recording_logger(world)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "start", "success", "info", "warn", "error" }) do
		logger[level] = function(tag, message, ...)
			local line = string.format(message, ...)
			world.records[#world.records + 1] = { level = level, tag = tag, line = line }
			if level == "warn" or level == "error" then world.logs[#world.logs + 1] = line end
			if world.on_log then world.on_log(level, line) end
		end
	end
	return logger
end

--- Creates the temporary journal and routes its opens through the faults.
--- @return function restore Puts io.open back and removes the files.
local function install_file(world, bytes)
	world.path = os.tmpname()
	local real_open = io.open
	if bytes == false then
		os.remove(world.path)
	else
		local file = assert(real_open(world.path, "wb"))
		assert(file:write(bytes or ""))
		assert(file:close())
	end
	io.open = function(target, mode)
		local handle, detail, code = real_open(target, mode)
		if not handle or target ~= world.path then return handle, detail, code end
		world.handles[#world.handles + 1] = handle
		local faults = world.faults[mode]
		if faults then return wrapped(handle, faults), detail, code end
		return handle, detail, code
	end
	return function()
		io.open = real_open
		os.remove(world.path)
		os.remove(world.path .. ".sealed")
	end
end

--- @param options table { bytes (false for no file), ledger, date, offset, turn_bytes,
---        no_init, faults = { r = {}, ["a+"] = {} } }
--- @param body function Receives the rotation and the world
---        { path, logs, records, faults, handles, on_log }.
function M.run(options, body)
	helpers.with_stub_scope(journal.SLOTS, function()
		local world = { logs = {}, records = {}, handles = {}, faults = options.faults or {} }
		journal.install(recording_logger(world))
		if options.ledger then package.loaded["core.fs.adapters.ledger_append"] = options.ledger end
		local restore = install_file(world, options.bytes)
		local ok, failure = xpcall(function()
			package.loaded["metrics.engine.journal.rotation"] = nil
			local rotation = require("metrics.engine.journal.rotation")
			if not options.no_init then
				rotation.init({ paths = { today_log_path = world.path }, state = {},
					recovery_turn_bytes = options.turn_bytes or DEFAULT_TURN_BYTES,
					today_log_date = options.date, today_log_offset = options.offset })
			end
			body(rotation, world)
		end, debug.traceback)
		restore()
		if not ok then error(failure, 0) end
	end)
end

--- A shortcut row, the smallest thing the journal takes.
function M.row(key)
	return { type = "shortcut", timestamp = M.STAMP, key = key }
end

--- The journal line a former session left for that key.
function M.line(key)
	return '{"type":"shortcut","timestamp":"' .. M.STAMP .. '","key":"' .. key .. '"}\n'
end

--- The bytes on disk, or nil when there is no file.
function M.read_file(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local bytes = file:read("a")
	file:close()
	return bytes
end

--- A disk that takes `count` bytes of the first write, then refuses it; every
--- later write succeeds.
function M.torn_write(count)
	local torn = false
	return function(handle, bytes)
		if torn then return handle:write(bytes) end
		torn = true
		if count > 0 then assert(handle:write(bytes:sub(1, count))) end
		return nil, "disk full"
	end
end

--- A disk that is full until `disk.full` is cleared; counts the writes asked of it.
function M.full_disk()
	local disk = { full = true, writes = 0 }
	function disk.write(handle, bytes)
		disk.writes = disk.writes + 1
		if disk.full then return nil, "disk full" end
		return handle:write(bytes)
	end
	return disk
end

--- Whether some warning or error says `text`.
function M.said(world, text)
	for _, line in ipairs(world.logs) do
		if line:find(text, 1, true) then return true end
	end
	return false
end

return setmetatable(M, { __call = function(_, options, body) return M.run(options, body) end })
