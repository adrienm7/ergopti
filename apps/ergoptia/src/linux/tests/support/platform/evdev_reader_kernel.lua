--- tests/support/platform/evdev_reader_kernel.lua

--- ==============================================================================
--- MODULE: Controlled Input Kernel (evdev reader tests)
--- DESCRIPTION:
--- Loads the evdev reader over an `ffi` module whose C symbols are a small model
--- of the kernel's input devices: open files, EVIOCGRAB, the state ioctls, the
--- event queue and poll(2).
---
--- FEATURES & RATIONALE:
--- 1. Checked memory. A buffer knows its size and refuses an index outside it, a
---    write of the kernel past it, and a type or a symbol the reader never
---    declared, so an off-by-one is an error here instead of a corrupted heap.
--- 2. The kernel's own answers: a second grab is EBUSY, an empty queue EAGAIN, an
---    unplugged device ENODEV, and a state ioctl returns the bytes it copied.
--- 3. `faults` replaces the answer of one symbol, `before` runs a callback inside
---    it, which is how a test re-enters the reader from a syscall.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local READER = "platform.input.evdev_reader"
local EVENT_BYTES = 24
local EVIOCGRAB = 0x40044590
local ERRNO = { EINTR = 4, EAGAIN = 11, EBUSY = 16, ENODEV = 19, EINVAL = 22, ENOENT = 2, EBADF = 9 }
local POLL = { IN = 1, OUT = 4, HUP = 16 }
local ELEMENT_BYTES = { char = 1, uint8_t = 1, int32_t = 4 }

M.ERRNO = ERRNO
M.POLL = POLL




-- ===================================
-- ===================================
-- ======= 1/ Checked Memory =========
-- ===================================
-- ===================================

--- A zero-filled C array that refuses any access outside its bounds.
--- @param kind string Element type.
--- @param count integer Elements.
--- @return table array
local function array(kind, count)
	assert(type(count) == "number" and count >= 0 and count % 1 == 0, "an array length is a whole number")
	local cells = {}
	for index = 0, count - 1 do
		cells[index] = kind == "struct pollfd" and { fd = 0, events = 0, revents = 0 } or 0
	end
	return setmetatable({}, {
		kind = kind, count = count,
		__index = function(_, index)
			if cells[index] == nil then error("read outside the array at " .. tostring(index), 2) end
			return cells[index]
		end,
		__newindex = function(_, index, value)
			if cells[index] == nil then error("write outside the array at " .. tostring(index), 2) end
			cells[index] = value
		end,
	})
end

--- The bytes an array holds.
--- @param memory table
--- @return integer bytes
local function byte_size(memory)
	local shape = getmetatable(memory)
	return shape.count * assert(ELEMENT_BYTES[shape.kind], "the kernel copies plain integers")
end

--- Copies one string into an array, as copy_to_user does.
--- @param memory table
--- @param bytes string
local function copy_out(memory, bytes)
	for index = 1, #bytes do memory[index - 1] = bytes:byte(index) end
end

--- A pollfd array a wait companion owns.
--- @param rows table { { fd, events }, ... }
--- @return table records
function M.records(rows)
	local records = array("struct pollfd", #rows)
	for index, row in ipairs(rows) do records[index - 1].fd, records[index - 1].events = row[1], row[2] end
	return records
end




-- ===================================
-- ===================================
-- ======= 2/ Devices ================
-- ===================================
-- ===================================

--- A bitmap with the given bits set.
--- @param size integer Bytes.
--- @param codes integer[]|nil Bits to set.
--- @return string bytes
function M.bitmap(size, codes)
	local bytes = {}
	for index = 1, size do bytes[index] = 0 end
	for _, code in ipairs(codes or {}) do
		local index = math.floor(code / 8) + 1
		bytes[index] = bytes[index] + 2 ^ (code % 8)
	end
	for index, value in ipairs(bytes) do bytes[index] = string.char(value) end
	return table.concat(bytes)
end

--- Encodes one event, with a kernel timestamp in microseconds.
--- @return string bytes
function M.event(kind, code, value, timestamp_us)
	return require("platform.input.event").encode(kind, code, value, EVENT_BYTES, timestamp_us)
end

--- The answer of one state ioctl whose reply is a bitmap: the bytes copied.
--- @param device table
--- @param number integer ioctl number.
--- @param size integer Bytes the request names.
--- @param memory table
--- @return integer|nil copied nil for another kind of request.
local function bitmap_ioctl(device, number, size, memory)
	local source
	if number == 0x18 then source = M.bitmap(96, device.keys)
	elseif number == 0x19 then source = M.bitmap(8, device.leds)
	elseif number == 0x20 then source = M.bitmap(8, device.types)
	elseif number == 0x24 then source = M.bitmap(8, device.misc)
	else return nil end
	assert(byte_size(memory) == size, "the request must name the size of its buffer")
	local copied = math.min(size, #source)
	copy_out(memory, source:sub(1, copied))
	return copied
end

--- The answer of the axis ioctls: struct input_absinfo, or one value per slot.
--- @return integer|nil status 0, or nil when the device has no such axis.
local function axis_ioctl(device, number, size, memory)
	assert(byte_size(memory) == size, "the request must name the size of its buffer")
	if number == 0x0a then
		local values = (device.slots or {})[memory[0]]
		if not values then return nil end
		for index = 1, size / 4 - 1 do memory[index] = values[index] or 0 end
		return 0
	end
	local info = (device.axes or {})[number - 0x40]
	if not info or size ~= 24 then return nil end
	for index = 1, 6 do memory[index - 1] = info[index] end
	return 0
end

--- EVIOCGRAB: one open file holds a device at a time.
--- @return integer status, integer|nil errno
local function grab_ioctl(device, fd, argument)
	if argument ~= 0 then
		if device.holder then return -1, ERRNO.EBUSY end
		device.holder = fd
		return 0
	end
	if device.holder ~= fd then return -1, ERRNO.EINVAL end
	device.holder = nil
	return 0
end




-- ===================================
-- ===================================
-- ======= 3/ System Calls ===========
-- ===================================
-- ===================================

--- Builds the C symbols over one kernel's state. A symbol answers its value,
--- then the errno it leaves.
--- @param kernel table
--- @return table symbols
local function system_calls(kernel)
	local symbols = {}
	function symbols.open(path, flags)
		local device = kernel.devices[path]
		if not device then return -1, ERRNO.ENOENT end
		local fd = kernel.next_fd
		kernel.next_fd = fd + 1
		kernel.files[fd] = { device = device, path = path, flags = flags }
		return fd
	end
	function symbols.close(fd)
		local file = kernel.files[fd]
		if not file then return -1, ERRNO.EBADF end
		if file.device.holder == fd then file.device.holder = nil end
		kernel.files[fd] = nil
		return 0
	end
	function symbols.ioctl(fd, request, argument)
		local file = kernel.files[fd]
		if not file then return -1, ERRNO.EBADF end
		if request == EVIOCGRAB then return grab_ioctl(file.device, fd, argument) end
		local direction, size = math.floor(request / 0x40000000), math.floor(request / 0x10000) % 0x4000
		local kind, number = math.floor(request / 0x100) % 0x100, request % 0x100
		if direction ~= 2 or kind ~= 0x45 then return -1, ERRNO.EINVAL end
		local answer = bitmap_ioctl(file.device, number, size, argument) or axis_ioctl(file.device, number, size, argument)
		if not answer then return -1, ERRNO.EINVAL end
		return answer
	end
	function symbols.read(fd, memory, count)
		local file = kernel.files[fd]
		if not file then return -1, ERRNO.EBADF end
		if file.device.unplugged then return -1, ERRNO.ENODEV end
		assert(byte_size(memory) == count, "the read must name the size of its buffer")
		local bytes = table.remove(file.device.queue or {}, 1)
		if not bytes then return -1, ERRNO.EAGAIN end
		copy_out(memory, bytes)
		return #bytes
	end
	-- evdev delivers a written event as the device's own: to its holder alone when
	-- it is grabbed, else to every reader. A key already in that state is dropped.
	function symbols.write(fd, bytes, count)
		local file = kernel.files[fd]
		if not file or file.flags % 4 == 0 then return -1, ERRNO.EBADF end
		assert(#bytes == count and count % EVENT_BYTES == 0, "a write holds whole events")
		local device = file.device
		if device.holder then return count end
		device.desktop = device.desktop or {}
		for at = 1, count, EVENT_BYTES do
			local event = require("platform.input.event").decode(bytes:sub(at, at + EVENT_BYTES - 1), EVENT_BYTES)
			for index, code in ipairs(device.keys or {}) do
				if event.type == 1 and event.code == code and event.value == 0 then
					table.remove(device.keys, index)
					device.desktop[#device.desktop + 1] = code
					break
				end
			end
		end
		return count
	end
	function symbols.poll(records, count, timeout_ms)
		local ready, asked = 0, {}
		for index = 0, count - 1 do
			local record = records[index]
			local file, state = kernel.files[record.fd], kernel.ready[record.fd] or 0
			if file then
				state = file.device.unplugged and POLL.HUP or (file.device.queue or {})[1] and POLL.IN or 0
			end
			asked[#asked + 1] = { fd = record.fd, events = record.events }
			local wanted = state == POLL.HUP or math.floor(record.events / math.max(state, 1)) % 2 == 1
			record.revents = wanted and state or 0
			if record.revents ~= 0 then ready = ready + 1 end
		end
		kernel.waits[#kernel.waits + 1] = { records = asked, timeout_ms = timeout_ms }
		return ready
	end
	return symbols
end

--- The `ffi` module over a kernel: only what a cdef declared exists.
--- @param kernel table
--- @return table ffi
local function foreign_functions(kernel)
	local symbols, declared = system_calls(kernel), {}
	local function call(name)
		return function(...)
			kernel.calls[#kernel.calls + 1] = { name = name, ... }
			if kernel.before[name] then kernel.before[name](...) end
			local answer, errno = nil, nil
			if kernel.faults[name] then answer, errno = kernel.faults[name](...) end
			if answer == nil then answer, errno = symbols[name](...) end
			if errno then kernel.errno = errno end
			if answer == "nothing" then return nil end
			return answer
		end
	end
	return {
		cdef = function(text)
			if kernel.cdef_error then error(kernel.cdef_error, 0) end
			for name in text:gmatch("([%w_]+)%s*%(") do declared[name] = true end
			for name in text:gmatch("(struct [%w_]+)%s*{") do declared[name] = true end
		end,
		sizeof = function(kind) assert(declared[kind], "undeclared " .. kind); return EVENT_BYTES end,
		new = function(kind, count)
			if kernel.new_error then error(kernel.new_error, 0) end
			local element, fixed = kind:match("^([%w_ ]+)%[([%d?]+)%]$")
			assert(ELEMENT_BYTES[element] or element == "struct pollfd" and declared[element], "undeclared type")
			kernel.allocations[#kernel.allocations + 1] = kind
			return array(element, fixed == "?" and count or tonumber(fixed))
		end,
		cast = function(kind, value) assert(kind == "int", "an ioctl argument is an int"); return value end,
		string = function(memory, count)
			local bytes = {}
			for index = 0, count - 1 do bytes[index + 1] = string.char(memory[index]) end
			if kernel.before.string then kernel.before.string() end
			return table.concat(bytes)
		end,
		errno = function() return kernel.errno end,
		C = setmetatable({}, { __index = function(_, name)
			return assert(declared[name] and call(name), "missing declaration for symbol " .. tostring(name))
		end }),
	}
end




-- ===================================
-- ===================================
-- ======= 4/ Loading ================
-- ===================================
-- ===================================

--- Collects what the module logs, as { level, tag, text }.
--- @param logger table The shared logger.
--- @return table lines, function restore
local function record_log(logger)
	local lines, saved = {}, {}
	for _, level in ipairs({ "debug", "info", "success", "done", "warn", "error" }) do
		saved[level] = logger[level]
		logger[level] = function(tag, format, ...)
			lines[#lines + 1] = { level = level, tag = tag, text = string.format(format, ...) }
		end
	end
	return lines, function() for level, original in pairs(saved) do logger[level] = original end end
end

--- Loads a fresh reader over a fresh kernel, and puts every replaced module back.
--- @param devices table Device models by path.
--- @param body function Called with (reader, kernel).
function M.with_reader(devices, body)
	local kernel = { devices = devices, files = {}, next_fd = 0, ready = {}, faults = {}, before = {}, calls = {},
		waits = {}, allocations = {}, errno = 0 }
	local codec, logger = require("platform.input.event"), require("core.logger.engine.shim")
	local restore_modules = helpers.keep_loaded({ "ffi", "luv", READER })
	local saved_preload = package.preload.ffi
	package.loaded.ffi, package.loaded.luv = nil, nil
	package.preload.ffi = function()
		if kernel.no_ffi then error("module 'ffi' not found", 0) end
		return foreign_functions(kernel)
	end
	package.loaded.luv = { fs_fstat = function(fd)
		local file = kernel.files[fd]
		if not file then return nil, "EBADF: bad file descriptor", "EBADF" end
		return { type = file.device.node or "char", rdev = file.device.number }
	end }
	local restore_log
	kernel.log, restore_log = record_log(logger)
	codec._reset_measurement()
	local called, reason = pcall(function()
		local reader = helpers.load_module(READER)
		kernel.reader = reader
		body(reader, kernel)
	end)
	restore_log()
	package.preload.ffi = saved_preload
	restore_modules()
	codec._reset_measurement()
	if not called then error(reason, 0) end
end

--- Opens and grabs one device in a slot, as the keyboard hook does.
--- @param reader table
--- @param path string
--- @param slot any|nil
function M.hold(reader, path, slot)
	helpers.assert_eq(reader.open(path, slot), true, "the device opens")
	helpers.assert_eq(reader.grab(slot), true, "the device is grabbed")
end

--- Runs a function while the runtime has no foreign function interface.
--- @param kernel table
--- @param body function
function M.without_ffi(kernel, body)
	local loaded = package.loaded.ffi
	package.loaded.ffi, kernel.no_ffi = nil, true
	local called, reason = pcall(body)
	-- LuaJIT leaves a marker behind a failed require.
	package.loaded.ffi, kernel.no_ffi = loaded, false
	if not called then error(reason, 0) end
end

--- The levels logged so far, and forgets them.
--- @param kernel table
--- @return string[] levels
function M.take_levels(kernel)
	local levels = {}
	for index, line in ipairs(kernel.log) do levels[index], kernel.log[index] = line.level, nil end
	return levels
end

return M
